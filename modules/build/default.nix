{
  config,
  lib,
  pkgs,
  currentModules,
  ...
}:
with lib;
with builtins;
let
  cfgBuild = config.build;
  cfgBuilt = config.built;
  cfgVim = config.vim;

  inputsSubmodule =
    { ... }:
    {
      options.src = mkOption {
        description = "The plugin source";
        type = types.package;
      };
    };
in
{
  options = {
    assertions = lib.mkOption {
      type = types.listOf types.unspecified;
      internal = true;
      default = [ ];
      example = [
        {
          assertion = false;
          message = "you can't enable this for that reason";
        }
      ];
    };

    warnings = mkOption {
      internal = true;
      default = [ ];
      type = types.listOf types.str;
      example = [ "The `foo' service is deprecated and will go away soon!" ];
      description = ''
        This option allows modules to show warnings to users during
        the evaluation of the system configuration.
      '';
    };

    build = {
      viAlias = mkOption {
        description = "Enable vi alias";
        type = types.bool;
        default = true;
      };

      vimAlias = mkOption {
        description = "Enable vim alias";
        type = types.bool;
        default = true;
      };

      rawPlugins = mkOption {
        description = "Plugins that are just the source, usually from a flake input";
        type = with types; attrsOf (submodule inputsSubmodule);
        default = { };
      };

      nixpkgsPlugins = mkOption {
        description = ''
          Plugins sourced straight from nixpkgs' `vimPlugins` instead of a
          `plugin-*` flake input. Keyed by the name used in `vim.startPlugins`
          / `vim.optPlugins`, valued by the attribute name under
          `pkgs.vimPlugins`. Modules that want to use a nixpkgs-provided
          plugin should add an entry here instead of special-casing the name
          in `built.startPlugins`/`built.optPlugins`.
        '';
        type = with types; attrsOf str;
        default = { };
      };

      devPlugins = mkOption {
        description = ''
          Local plugin development: attrset of plugin name -> absolute path to a
          live checkout. Any plugin referenced by this name in
          `vim.startPlugins`/`vim.optPlugins` is NOT built from its flake input;
          instead it becomes an out-of-store symlink pointing at the given
          directory, so edits are picked up on :restart without rebuilding.
        '';
        type = with types; attrsOf path;
        default = { };
      };

      package = mkOption {
        description = "Neovim to use for neovim-flake";
        type = types.package;
        default = pkgs.neovim-unwrapped;
      };
    };

    built = {
      configRC = mkOption {
        description = "The final built config";
        type = types.lines;
        readOnly = true;
      };

      startPlugins = mkOption {
        description = "The final built start plugins";
        type = with types; listOf package;
        readOnly = true;
      };

      optPlugins = mkOption {
        description = "The final built opt plugins";
        type = with types; listOf package;
        readOnly = true;
      };

      package = mkOption {
        description = "The final wrapped and configured neovim package";
        type = types.package;
        readOnly = true;
      };
    };
  };

  config =
    let
      buildPlug =
        name:
        pkgs.vimUtils.buildVimPlugin rec {
          pname = name;
          version = "master";
          src = cfgBuild.rawPlugins.${pname}.src;
          doCheck = false;
        };

      buildPlugCodeium =
        name:
        pkgs.vimUtils.buildVimPlugin rec {
          pname = name;
          version = "master";
          src = cfgBuild.rawPlugins.${pname}.src;
          patches = [ ./patches/codeium.patch ];
        };

      # Out-of-store symlink plugin: $out is a symlink into $HOME, like
      # home-manager's outOfStoreSymlink, so the live checkout is loaded
      # directly on the runtimepath without any rebuild.
      buildDevPlug =
        name: dir:
        pkgs.runCommand name { } ''
          ln -s ${toString dir} $out
        '';

      # User provided grammars & override the bundled grammars with nvim-treesitter compatible ones
      # Override rather than overriding `treesitter-parsers` and rebuilding neovim-unwrapped
      # https://github.com/NixOS/nixpkgs/pull/227159
      treeSitterPlug = pkgs.vimPlugins.nvim-treesitter.withAllGrammars;

      buildConfigPlugins = map (
        plug:
        (
          if isString plug then
            (
              if (cfgBuild.devPlugins ? ${plug}) then
                buildDevPlug plug cfgBuild.devPlugins.${plug}
              else if (plug == "nvim-treesitter") then
                treeSitterPlug
              else if (plug == "codeium") then
                buildPlugCodeium "codeium"
              else if (cfgBuild.nixpkgsPlugins ? ${plug}) then
                pkgs.vimPlugins.${cfgBuild.nixpkgsPlugins.${plug}}
              else
                buildPlug plug
            )
          else
            plug
        )
      );

      normalizedPlugins =
        let
          mapPlugins = f: map f cfgBuilt.optPlugins;
        in
        cfgBuilt.startPlugins
        ++ (mapPlugins (plugin: {
          inherit plugin;
          optional = true;
        }));

      failedAssertions = map (x: x.message) (filter (x: !x.assertion) config.assertions);

      baseSystemAssertWarn =
        if failedAssertions != [ ] then
          throw "\nFailed assertions:\n${concatStringsSep "\n" (map (x: "- ${x}") failedAssertions)}"
        else
          lib.showWarnings config.warnings;
    in
    {
      built = baseSystemAssertWarn {
        configRC =
          let
            mkSection = r: ''
              " SECTION: ${r.name}
              ${r.data}
            '';
            mapResult = r: (concatStringsSep "\n" (map mkSection r));
            vimConfig = nvim.dag.resolveDag {
              name = "vim config script";
              dag = cfgVim.configRC;
              inherit mapResult;
            };
          in
          vimConfig;

        startPlugins = buildConfigPlugins cfgVim.startPlugins;
        optPlugins = buildConfigPlugins cfgVim.optPlugins;

        package =
          (pkgs.wrapNeovimUnstable cfgBuild.package {
            inherit (cfgBuild) viAlias vimAlias;
            plugins = normalizedPlugins;
            neovimRcContent = cfgBuilt.configRC;
            wrapRc = true;
          }).overrideAttrs
            (oldAttrs: {
              passthru = oldAttrs.passthru // {
                extendConfiguration =
                  {
                    modules ? [ ],
                    pkgs ? config._module.args.pkgs,
                    lib ? pkgs.lib,
                    extraSpecialArgs ? { },
                    check ? config._module.args.check,
                  }:
                  import ../../modules {
                    modules = currentModules ++ modules;
                    # `config._module.specialArgs` carries a stale
                    # `currentModules` from the previous evaluation, which
                    # would clobber the fresh one computed from `modules`
                    # above and make chained extends drop middle modules.
                    extraSpecialArgs =
                      removeAttrs (config._module.specialArgs // extraSpecialArgs) [ "currentModules" ];
                    inherit pkgs lib;
                  };
              };
              meta = oldAttrs.meta // {
                module = {
                  inherit config options;
                };
              };
            });
      };
    };
}
