{
  pkgs,
  config,
  lib,
  ...
}:
with lib;
with builtins;
let
  cfg = config.vim.languages.tailwindcss;

  defaultServer = "tailwindcss-language-server";
  servers = {
    tailwindcss-language-server = {
      package = [ "tailwindcss-language-server" ];

      lspConfig = # lua
        ''
          vim.lsp.config('tailwindcss', {
            cmd = {"${nvim.languages.commandOptToCmd cfg.lsp.package "tailwindcss-language-server"}", "--stdio"},
            filetypes = {
              ${concatStringsSep ", " (map (ft: ''"${ft}"'') cfg.lsp.filetypes)},
            },
            root_markers = { "tailwind.config.js", "tailwind.config.cjs", "tailwind.config.mjs", "tailwind.config.ts", "postcss.config.js", "postcss.config.cjs", "postcss.config.mjs", "postcss.config.ts", ".git" },
          })

          vim.lsp.enable('tailwindcss')

          vim.api.nvim_create_autocmd('LspAttach', {
            callback = function(args)
              local client = vim.lsp.get_client_by_id(args.data.client_id)
              if client.name ~= 'tailwindcss' then return end
              default_on_attach(client, args.buf)
            end,
          })
        '';
    };
  };
in
{
  options.vim.languages.tailwindcss = {
    enable = mkEnableOption "TailwindCSS language support";

    lsp = {
      enable = mkOption {
        description = "Enable TailwindCSS LSP support";
        type = types.bool;
        default = config.vim.languages.enableLSP;
      };
      server = mkOption {
        description = "TailwindCSS LSP server to use";
        type = with types; enum (attrNames servers);
        default = defaultServer;
      };
      package = nvim.options.mkCommandOption pkgs {
        description = "TailwindCSS LSP server";
        inherit (servers.${cfg.lsp.server}) package;
      };
      filetypes = mkOption {
        description = ''
          Filetypes the TailwindCSS LSP attaches to. Upstream lspconfig
          defaults include dozens of template languages (clojure, elixir,
          php, ruby templates, markdown, ...) which spawn a heavyweight
          node server on every matching buffer. Default here is web-only.
        '';
        type = with types; listOf str;
        default = [
          "html"
          "css"
          "less"
          "sass"
          "scss"
          "stylus"
          "sugarss"
          "javascript"
          "javascriptreact"
          "typescript"
          "typescriptreact"
          "vue"
          "svelte"
          "astro"
        ];
      };
    };

    treesitter = {
      enable = mkOption {
        description = "Enable Tailwind treesitter";
        type = types.bool;
        default = config.vim.languages.enableTreesitter;
      };
      package = nvim.options.mkGrammarOption pkgs "tailwindcss";
    };
  };

  config = mkIf cfg.enable (mkMerge [
    (mkIf cfg.lsp.enable {
      vim.lsp.lspconfig.enable = true;
      vim.lsp.lspconfig.sources.tailwindcss-lsp = servers.${cfg.lsp.server}.lspConfig;
    })
  ]);
}
