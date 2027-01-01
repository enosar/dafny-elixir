{ pkgs }:

let
  inherit (pkgs) lib;
  dafny = pkgs.dafny;
  dotnet = pkgs.dotnet-sdk_8;
  erlang = pkgs.beam.interpreters.erlang_28;
  elixir = pkgs.beam.packages.erlang_28.elixir_1_18;
  python = pkgs.python3;

  # Keep the compiler and its reference assemblies from the SAME maintained
  # package. Its apphost/runtime and Z3 are built and wrapped for Nix, rather
  # than executing an unpatched Ubuntu release binary.
  dafnyHome = pkgs.runCommand "dafny-${dafny.version}-plugin-bundle" { } ''
    mkdir -p "$out"
    cp -rs ${dafny}/lib/Dafny/. "$out/"
    ln -s ${dafny}/bin/dafny "$out/dafny"
    test -x "$out/dafny"
    for assembly in DafnyCore DafnyRuntime DafnyPipeline Boogie.Core Boogie.BaseTypes Boogie.ExecutionEngine System.CommandLine OmniSharp.Extensions.LanguageProtocol; do
      if ! test -f "$out/$assembly.dll"; then
        echo "Dafny ${dafny.version} package is missing required plugin reference $assembly.dll" >&2
        exit 1
      fi
    done
  '';
in
assert lib.assertMsg (dafny.version == "4.11.0") "The plugin requires exactly Dafny 4.11.0";
assert lib.assertMsg (lib.versionAtLeast dotnet.version "8.0.400" && lib.versionOlder dotnet.version "9") ".NET must satisfy global.json (8.0.400/latestFeature)";
assert lib.assertMsg (lib.versionAtLeast elixir.version "1.18" && lib.versionAtLeast erlang.version "27") "Native JSON/Code APIs require Elixir 1.18+ and OTP 27+";
assert lib.assertMsg (lib.versionAtLeast python.version "3.10") "The test runner requires Python 3.10+";
{
  packages = [ dafny dotnet elixir erlang python pkgs.z3 ];

  environment = {
    DAFNY_HOME = "${dafnyHome}";
    DOTNET = "${dotnet}/bin/dotnet";
    DOTNET_ROOT = "${dotnet}/share/dotnet";
    DOTNET_CLI_TELEMETRY_OPTOUT = "1";
    DOTNET_NOLOGO = "1";
    DOTNET_SKIP_FIRST_TIME_EXPERIENCE = "1";
    DOTNET_CLI_WORKLOAD_UPDATE_NOTIFY_DISABLE = "1";
    PYTHONDONTWRITEBYTECODE = "1";
  };
}
