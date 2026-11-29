{
  pkgs,
  config,
  lib,
  ...
}:
with lib;
with builtins;
let
  cfg = config.vim.languages.fsharp;

  defaultServer = "fsautocomplete";
  servers = {
    fsautocomplete = {
      package = [ "fsautocomplete" ];
      lspConfig = # lua
        ''
          vim.lsp.config("fsautocomplete", {
            capabilities = capabilities;
            on_attach = function(client, bufnr)
              attach_keymaps(client, bufnr)
          ${optionalString cfg.format.enable # lua
            ''
              -- Fantomas runs through null-ls (see fsharp-format). FSAC's own formatting
              -- would instead try to `dotnet tool install fantomas`, so keep it out of the way.
              client.server_capabilities.documentFormattingProvider = false
              client.server_capabilities.documentRangeFormattingProvider = false
            ''
          }
            end,
            -- Run the dll through the `dotnet` on PATH: the apphost is linked against
            -- this flake's glibc, which clashes with newer SDKs from project devShells.
            cmd = {
              "dotnet",
              "${dirOf (nvim.languages.commandOptToCmd cfg.lsp.package "fsautocomplete")}/../lib/fsautocomplete/fsautocomplete.dll",
              "--adaptive-lsp-server-enabled",
            },
          })
          vim.lsp.enable("fsautocomplete")
        '';
    };
  };

  defaultFormat = "fantomas";
  formats = {
    fantomas = {
      package = [ "fantomas" ];
      nullConfig = # lua
        ''
          table.insert(
            ls_sources,
            null_ls.builtins.formatting.fantomas.with({
              command = "${nvim.languages.commandOptToCmd cfg.format.package "fantomas"}",
            })
          )
        '';
    };
  };
in
{
  options.vim.languages.fsharp = {
    enable = mkEnableOption "F# language support";

    treesitter = {
      enable = mkOption {
        description = "Enable F# treesitter";
        type = types.bool;
        default = config.vim.languages.enableTreesitter;
      };
      package = nvim.options.mkGrammarOption pkgs "fsharp";
    };

    lsp = {
      enable = mkOption {
        description = "Enable F# LSP support";
        type = types.bool;
        default = config.vim.languages.enableLSP;
      };
      server = mkOption {
        description = "F# LSP server to use";
        type = with types; enum (attrNames servers);
        default = defaultServer;
      };
      package = nvim.options.mkCommandOption pkgs {
        description = "F# LSP server";
        inherit (servers.${cfg.lsp.server}) package;
      };
    };

    format = {
      enable = mkOption {
        description = "Enable F# formatting";
        type = types.bool;
        default = config.vim.languages.enableFormat;
      };
      type = mkOption {
        description = "F# formatter to use";
        type = with types; enum (attrNames formats);
        default = defaultFormat;
      };
      package = nvim.options.mkCommandOption pkgs {
        description = "F# formatter package";
        inherit (formats.${cfg.format.type}) package;
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    (mkIf cfg.treesitter.enable {
      vim.treesitter.enable = true;
      vim.treesitter.grammars = [ cfg.treesitter.package ];
    })

    (mkIf cfg.lsp.enable {
      vim.lsp.lspconfig.enable = true;
      vim.lsp.lspconfig.sources.fsharp-lsp = servers.${cfg.lsp.server}.lspConfig;
    })

    (mkIf cfg.format.enable {
      vim.lsp.null-ls.enable = true;
      vim.lsp.null-ls.sources.fsharp-format = formats.${cfg.format.type}.nullConfig;
    })
  ]);
}
