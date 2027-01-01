{
  description = "Reproducible Dafny-to-Elixir compiler toolchain";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-25.11";

  outputs = { self, nixpkgs }:
    let
      # Only this platform is supported by this repository's CI contract.
      # Adding another system requires exercising the real compiler check.
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      toolchains = forAllSystems (system:
        import ./nix/toolchain.nix {
          pkgs = import nixpkgs { inherit system; };
        });
      source = nixpkgs.lib.cleanSourceWith {
        src = nixpkgs.lib.cleanSource self;
        filter = path: _type:
          let name = builtins.baseNameOf path;
          in !(builtins.elem name [
            ".git" ".tools" "__pycache__" "bin" "obj" "generated"
            "_build" ".elixir_ls" ".venv" "result"
          ] || nixpkgs.lib.hasPrefix "result-" name
            || nixpkgs.lib.hasSuffix ".pyc" name
            || nixpkgs.lib.hasSuffix ".beam" name);
      };
    in {
      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          toolchain = toolchains.${system};
        in {
          default = pkgs.mkShell (toolchain.environment // {
            packages = toolchain.packages;
          });
        });

      checks = forAllSystems (system:
        let
          pkgs = import nixpkgs { inherit system; };
          toolchain = toolchains.${system};
        in {
          compiler = pkgs.runCommand "dafny-elixir-compiler-check"
            (toolchain.environment // {
              nativeBuildInputs = toolchain.packages;
              src = source;
              strictDeps = true;
            }) ''
              set -euo pipefail
              export HOME="$TMPDIR/home"
              export DOTNET_CLI_HOME="$TMPDIR/dotnet-home"
              export NUGET_PACKAGES="$TMPDIR/nuget/packages"
              export NUGET_HTTP_CACHE_PATH="$TMPDIR/nuget/http-cache"
              export NUGET_PLUGINS_CACHE_PATH="$TMPDIR/nuget/plugins-cache"
              export XDG_CACHE_HOME="$TMPDIR/cache"
              export MIX_HOME="$TMPDIR/mix"
              export HEX_HOME="$TMPDIR/hex"
              mkdir -p "$HOME/.nuget/NuGet" "$DOTNET_CLI_HOME" \
                "$NUGET_PACKAGES" "$NUGET_HTTP_CACHE_PATH" \
                "$NUGET_PLUGINS_CACHE_PATH" "$XDG_CACHE_HOME" "$MIX_HOME" "$HEX_HOME"
              cp -R "$src" source
              chmod -R u+w source
              cd source

              # This project has no PackageReferences. Resolve framework packs
              # from the pinned SDK; never consult a network NuGet source.
              cat > NuGet.Config <<'EOF'
              <?xml version="1.0" encoding="utf-8"?>
              <configuration>
                <packageSources><clear /></packageSources>
              </configuration>
              EOF

              mkdir -p "$out"
              python3 tests/check.py 2>&1 | tee "$out/compiler.log"
            '';
        });
    };
}
