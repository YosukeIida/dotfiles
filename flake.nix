{
  description = "Yosuke's nix-darwin system";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-26.05-darwin";
    # stable (nixpkgs-26.05-darwin) にはまだ入っていない/入らない新しいパッケージ用。
    # 新規パッケージは基本的に stable リリースブランチにはバックポートされないため、
    # 個別に unstable から引く（例: agent-browser。packages.nix 参照）。
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url = "github:nix-darwin/nix-darwin/nix-darwin-26.05";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    home-manager.url = "github:nix-community/home-manager/release-26.11";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    # public では使わない。private の flake に agenix の input を持たせない: 版が public とずれ、lock が二重になる
    agenix.url = "github:ryantm/agenix";
    agenix.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      nix-darwin,
      nixpkgs,
      nixpkgs-unstable,
      home-manager,
      ...
    }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};
      pkgsUnstable = nixpkgs-unstable.legacyPackages.${system};

      nodejs = if pkgs ? nodejs_22 then pkgs.nodejs_22 else pkgs.nodejs;
    in
    {
      formatter.${system} = pkgs.writeShellApplication {
        name = "dotfiles-format";
        runtimeInputs = [ pkgs.nixfmt-rfc-style ];
        text = ''
          if [ "$#" -gt 0 ]; then
            exec nixfmt "$@"
          fi

          find . \
            -path ./.git -prune -o \
            -path ./.direnv -prune -o \
            -name '*.nix' -print0 \
            | xargs -0 nixfmt
        '';
      };

      darwinFunctions = {
        common = import ./nix/hosts/darwin/common;
        homeManagerModule = home-manager.darwinModules.home-manager;
      };

      darwinConfigurations = {
        # 他の人がこのリポジトリを fork するときの土台（agenix を import しない）。
        example = nix-darwin.lib.darwinSystem {
          inherit system;
          modules = [
            home-manager.darwinModules.home-manager
            (import ./nix/hosts/darwin/common {
              username = "example";
              homedir = "/Users/example";
              darwinPublicConfigDir = "/Users/example/workspace/dotfiles";
              inherit pkgsUnstable;
            })
          ];
        };
      };

      checks.${system} = {
        shell-common-bash-zsh =
          pkgs.runCommand "shell-common-bash-zsh" { nativeBuildInputs = [ pkgs.zsh ]; }
            ''
              bash -n ${./shell/common.sh}
              zsh -n ${./shell/common.sh}
              touch $out
            '';
        doc-paths-exist = pkgs.runCommand "doc-paths-exist" { } ''
          bash ${./scripts/check-doc-paths.sh} ${./.} \
            AGENTS.md agents/AGENTS.md tools/agent-switch/README.md docs/directory-conventions.md
          touch $out
        '';
      };

      devShells.${system} = {
        node = pkgs.mkShell {
          packages = [
            nodejs
          ];
        };
      };

      templates = {
        node = {
          path = ./templates/node;
          description = "Node.js devShell + direnv";
        };
      };
    };
}
