{
  pkgs,
  config,
  lib,
  ...
}:
with lib;
with builtins;
let
  cfg = config.vim.languages.lfe;

  # lfmt ships only an Erlang API (lfmt:format/1), so wrap it in an escript that
  # formats stdin to stdout. Compiled with erlc because rebar.config pulls
  # project_plugins from hex, which the sandbox can't reach.
  lfmt =
    let
      erlang = pkgs.beamPackages.erlang;
      ebin = "${placeholder "out"}/lib/lfmt/ebin";
    in
    pkgs.stdenv.mkDerivation {
      pname = "lfmt";
      version = "0.4.0-unstable-2026-06-27";
      src = pkgs.fetchFromGitHub {
        owner = "lfe";
        repo = "fmt";
        rev = "2870622c72c32e62244bc26abe7502abee52678d";
        hash = "sha256-XZYzYY7fwQHa5R8Z2QdAV4PubuhGgJE0GvOQYEiea1w=";
      };
      nativeBuildInputs = [ erlang ];
      buildPhase = ''
        runHook preBuild
        mkdir -p ebin
        erlc -I src -o ebin src/*.erl
        cp src/lfmt.app.src ebin/lfmt.app
        runHook postBuild
      '';
      installPhase = ''
        runHook preInstall
        mkdir -p $out/lib/lfmt $out/bin
        cp -r ebin $out/lib/lfmt/
        cat > $out/bin/lfmt <<'EOF'
        #!${erlang}/bin/escript
        %%! -pa ${ebin}
        main(_) ->
            ok = io:setopts(standard_io, [binary, {encoding, unicode}]),
            case lfmt:format(read_all([])) of
                {ok, Formatted} ->
                    io:put_chars(standard_io, unicode:characters_to_binary(Formatted));
                {error, Reason} ->
                    io:format(standard_error, "lfmt: ~p~n", [Reason]),
                    halt(1)
            end.

        read_all(Acc) ->
            case io:get_chars(standard_io, "", 65536) of
                eof -> unicode:characters_to_binary(lists:reverse(Acc));
                Chunk -> read_all([Chunk | Acc])
            end.
        EOF
        chmod +x $out/bin/lfmt
        runHook postInstall
      '';
      meta = {
        description = "A code formatter for LFE";
        homepage = "https://github.com/lfe/fmt";
        license = licenses.asl20;
        mainProgram = "lfmt";
      };
    };

  defaultFormat = "lfmt";
  formats = {
    lfmt = {
      package = lfmt;
      nullConfig = # lua
        ''
          table.insert(
            ls_sources,
            null_helpers.make_builtin({
              name = "lfmt",
              meta = { url = "https://github.com/lfe/fmt", description = "A code formatter for LFE" },
              method = null_methods.internal.FORMATTING,
              filetypes = { "lfe" },
              generator_opts = {
                command = "${nvim.languages.commandOptToCmd cfg.format.package "lfmt"}",
                to_stdin = true,
              },
              factory = null_helpers.formatter_factory,
            })
          )
        '';
    };
  };
in
{
  options.vim.languages.lfe = {
    enable = mkEnableOption "LFE (Lisp Flavoured Erlang) language support";

    format = {
      enable = mkOption {
        description = "Enable LFE formatting";
        type = types.bool;
        default = config.vim.languages.enableFormat;
      };
      type = mkOption {
        description = "LFE formatter to use";
        type = with types; enum (attrNames formats);
        default = defaultFormat;
      };
      package = mkOption {
        description = "LFE formatter package. Providing null will use command in $PATH.";
        type = with types; nullOr package;
        default = formats.${cfg.format.type}.package;
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      vim.luaConfigRC.lfe-filetype =
        nvim.dag.entryAnywhere # lua
          ''
            vim.filetype.add({
              extension = { lfe = "lfe" },
            })

            -- No LFE treesitter grammar exists; the bundled lisp syntax and indent cover it
            vim.api.nvim_create_autocmd("FileType", {
              pattern = "lfe",
              callback = function(args)
                vim.bo[args.buf].syntax = "lisp"
                vim.bo[args.buf].lisp = true
                vim.bo[args.buf].commentstring = ";; %s"
              end,
            })
          '';
    }

    (mkIf cfg.format.enable {
      vim.lsp.null-ls.enable = true;
      vim.lsp.null-ls.sources.lfe-format = formats.${cfg.format.type}.nullConfig;
    })
  ]);
}
