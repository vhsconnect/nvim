Use with any flake enabled nixified system
```sh
export VIM_THEME=default
nix develop github:vhsconnect/nvim -c bash
```

Load plugins via out of store symlinks
```
devPlugins.<plugin> = <absolute-path>
```

dev build
```sh
nix run .#neovim-dev
```
