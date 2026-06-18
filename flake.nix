{
  description = "Odin Development Environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs =
    {
      self,
      nixpkgs,
      flake-utils,
      ...
    }:
    flake-utils.lib.eachDefaultSystem (
      system:
      let
        pkgs = import nixpkgs {
          inherit system;
          config.allowUnfree = true;
          config.android_sdk.accept_license = true;
        };

        libPath = pkgs.lib.makeLibraryPath [
          pkgs.libx11
          pkgs.libGL
          pkgs.glfw
        ];

      in
      {
        devShells.default = pkgs.mkShell {
          # Tools needed at build time
          nativeBuildInputs = with pkgs; [
          ];

          # Libraries to link against
          buildInputs = with pkgs; [
            pkgs.libGL
            pkgs.glfw
          ];

          shellHook = ''
            # PS1="\033[32mNix Develop Shell\033[0m:\$ "
            echo "================================================="
            echo "Odin Development Shell"
            echo "================================================="

            export LD_LIBRARY_PATH=${libPath}:$LD_LIBRARY_PATH
          '';
        };
      }
    );
}
