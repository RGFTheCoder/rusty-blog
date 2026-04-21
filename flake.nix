{
  description = "A Rust project";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    naersk = {
      url = "github:nix-community/naersk";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    flake-utils = {
      url = "github:numtide/flake-utils";
    };
  };

  outputs = {
    flake-utils,
    naersk,
    nixpkgs,
    rust-overlay,
    ...
  }:
    flake-utils.lib.eachDefaultSystem (
      system: let
        # Configuration
        guiMode = false; # Set to true for GUI applications (Tauri, egui, etc.)

        # Extract package name and description from Cargo.toml, or use defaults
        cargoToml = fromTOML (
          if builtins.pathExists ./Cargo.toml
          then builtins.readFile ./Cargo.toml
          else ""
        );
        name = cargoToml.package.name or "app";
        description = cargoToml.package.description or "My Rust application";

        overlays = [
          rust-overlay.overlays.default
          naersk.overlays.default
        ];
        pkgs = import nixpkgs {
          inherit system overlays;
        };

        # Rust toolchain configuration
        rust = pkgs.rust-bin.stable.latest.default;
        rust-dev = rust.override {
          extensions = [
            "clippy"
            "rust-src"
            "rustfmt"
          ];
        };

        # Naersk with optional nightly cargo for faster builds
        naersk-lib = pkgs.naersk.override {
          cargo = pkgs.rust-bin.nightly.latest.cargo;
          rustc = rust;
        };

        # GUI dependencies (enabled when guiMode = true)
        guiDeps =
          if guiMode
          then
            with pkgs; [
              libGL
              xorg.libX11
              xorg.libXi
              libxkbcommon
              wayland
              pkg-config
              udev
              alsa-lib-with-plugins
            ]
          else [];

        # Build the package
        pkg = naersk-lib.buildPackage {
          pname = name;
          root = ./.;
        };
      in rec {
        # `nix build`
        packages.${name} = pkg;
        packages.default = packages.${name};

        # `nix run` or `nix run .#app`
        apps.${name} =
          (flake-utils.lib.mkApp {
            drv = packages.${name};
          })
          // {
            meta = {
              inherit description;
            };
          };
        apps.default = apps.${name};

        # `nix run .#watch` - Development watcher using bacon
        apps.watch =
          (flake-utils.lib.mkApp {
            drv = pkgs.writeShellApplication {
              name = "watch";
              runtimeInputs = [
                pkgs.bacon
                rust
              ];
              text = ''
                bacon
              '';
            };
          })
          // {
            meta = {
              description = "Development watcher for `${name}` using bacon";
            };
          };

        # `nix run .#dev` - Quick run using cargo (faster iteration in dev shell)
        apps.dev =
          (flake-utils.lib.mkApp {
            drv = pkgs.writeShellApplication {
              name = "dev-run";
              runtimeInputs = [rust];
              text = ''
                cargo run "$@"
              '';
            };
          })
          // {
            meta = {
              inherit description;
            };
          };

        # `nix develop` - Development shell
        devShells.default = pkgs.mkShell {
          buildInputs =
            [
              pkgs.bacon
              pkgs.rust-analyzer
            ]
            ++ guiDeps;
          nativeBuildInputs = [rust-dev];

          # Set library path for GUI apps
          LD_LIBRARY_PATH =
            if guiMode
            then pkgs.lib.makeLibraryPath guiDeps
            else "";
        };
      }
    );
}
