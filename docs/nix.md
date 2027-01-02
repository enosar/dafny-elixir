# Locked development and CI environment

The repository's `flake.nix` and `flake.lock` define the canonical toolchain.
Developers and CI use the same Nix package set rather than independently
installing .NET, Elixir, Erlang/OTP or Dafny. The lock pins input revisions and
content hashes; the pinned package definitions fix source and dependency content.

## Prerequisites and first use

Install Nix using the [official installation instructions](https://nixos.org/download/)
if it is not already available. The repository does not install Nix or change
your machine's Nix configuration. Use a Nix installation with the `nix-command`
and `flakes` experimental features enabled. If your installation does not enable
them, pass `--extra-experimental-features 'nix-command flakes'` to each `nix`
command below; no persistent configuration change is required.

Clone this private repository using your normal authorized Git credentials, then
run commands from its root. Nix uses that local checkout; no repository access
token or test secret belongs in the flake, lock or test environment.

The first invocation needs network access to obtain locked inputs and package
sources or binary substitutes. Expect a substantial .NET/BEAM download and, for
uncached packages, a local build. Later invocations reuse the Nix store. A locked
environment is not a promise that a cold machine works offline: required sources
and store paths must already be available.

## Develop and test

Enter the default development shell:

```sh
nix develop
```

The shell supplies `DAFNY_HOME`, .NET SDK, Python, Elixir, `mix`, `elixirc` and
Erlang/OTP. The locked nixpkgs revision is
`b6018f87da91d19d0ab4cf979885689b469cdd41` (nixos-25.11). Its selected packages are:

| Tool | Locked version |
| --- | --- |
| Dafny | 4.11.0 |
| .NET SDK | 8.0.422 |
| Python | 3.13.12 |
| Elixir | 1.18.4 |
| Erlang/OTP | 28.5.0.2 |
| Z3 | 4.15.4 |

Dafny uses the maintained nixpkgs source-built package, with Nix-native .NET and
Z3, rather than running an Ubuntu release binary. `DAFNY_HOME` exposes its
`dafny` wrapper and assemblies, including `DafnyCore.dll` and `DafnyRuntime.dll`.
The SDK satisfies `global.json` (.NET 8.0.400 with `latestFeature` roll-forward).
The flake and lock remain authoritative; this table records their selection,
not a second installer script. Do not override them with local tool paths when
reporting reproducibility.

The legacy UTF-16 oracle verifies/translates with the official C# backend and
embeds its runtime source. A package-free `net8.0` harness compiles that source
unchanged against the pinned SDK's framework assemblies; a scratch `NuGet.Config`
clears all package feeds. Dafny's generated project requests old NuGet BCL
packages and is not used, so this reference check needs neither network access
nor a pre-populated package cache.

Run the real suite against your working tree without entering an interactive
shell:

```sh
nix develop --command python3 tests/check.py
```

Run the canonical CI gate:

```sh
nix flake check --print-build-logs
```

`checks.x86_64-linux.compiler` runs `python3 tests/check.py`, including proof,
compiler, Python/Elixir execution, native interoperability, structural sequence
map/filter behavior and reductions-scaling checks, scalar suffix-cursor
regressions (`tests/check_scalar_traversal.py`), the checked
[tuple-slicing gate](development.md#checked-tuple-slicing), the
[call/chain/pattern semantics gate](development.md#calls-chains-cases-and-pattern-matching)
(`tests/check_call_patterns.py`), the value-type/collection/scalar/bounded/sequence
gates (`tests/check_value_*.py`) and all twenty
[paired Mix projects](../examples/paired/README.md). Targeted gates also run as
`nix develop --command python3 tests/check_value_collections.py` or
`nix develop --command python3 tests/check_value_scalars.py`. Values compare with
the official Python backend and independent expectations; legacy UTF-16 uses the
official C# backend. Native behavior covers errors, callbacks and captures, never
source layout or timer thresholds. All gates use the same toolchain as
`devShells.x86_64-linux.default`. The build runs in a
writable clean source copy with temporary home, .NET CLI and NuGet cache
locations. Local `bin`, `obj`, `generated`, `__pycache__`, `.tools` and `.git`
content is excluded. Test execution needs neither network nor secrets; fetching
the toolchain is a separate prerequisite.

A successful check may reuse an already built Nix result for identical inputs;
it does not mean the suite executed again on that invocation. Changed source or
toolchain inputs produce a new build. Nix's Git-backed source snapshot includes
tracked files, including their current edits, but not newly created untracked
files. Add new project files to version control before using the flake check as
evidence for them. The development-shell command operates directly on the
working tree instead, so local files and environment can affect its result.

Build and compile examples are in the [development guide](development.md).

## Platforms and evidence

| Nix system | Support and execution evidence |
| --- | --- |
| `x86_64-linux` | Required compiler-check and development-shell target; CI runs it on `ubuntu-24.04`. A passing run at the relevant commit is the evidence, not merely flake evaluation. |
| Other Linux architectures and macOS | Not supported by this toolchain unless explicitly added to the flake and exercised; upstream package availability alone is not project support. |
| Windows | No native Nix output. An x86-64 Linux environment under WSL is not a separately tested platform. |

Local x86-64 Linux validation executed:

```sh
nix --extra-experimental-features 'nix-command flakes' develop --command dafny --version
nix --extra-experimental-features 'nix-command flakes' flake check --print-build-logs
```

The shell reported `4.11.0`; the check built a fresh compiler-check derivation
and passed the complete base and staged suite. That is local execution evidence,
not a substitute for checking CI at the published commit.

The previously observed manual Linux environment used Elixir 1.18.6 and OTP
28.5.0.10. The Nix selection deliberately differs: Elixir 1.18.4 on OTP
28.5.0.2 satisfies the native JSON/Code API requirements. Historical manual
results are not evidence that the locked Nix gate has passed or that its
dependency closure is identical. Inspect CI logs for actual execution. Do not
describe an evaluated or cross-platform output as tested
without running its compiler check.

## Updating the lock

Normal development must retain the committed `flake.lock`; entering a shell is
not an instruction to update it. Review toolchain upgrades as source changes.
To deliberately update the locked nixpkgs input:

```sh
nix flake update nixpkgs
nix flake check --print-build-logs
nix develop --command python3 tests/check.py
```

Use `nix flake update` instead to refresh all declared inputs. Review and commit
the resulting lock changes together with any required package-definition or
documentation changes. Dafny remains exactly 4.11.0 unless its source revision,
content hashes and assembly-ABI requirements are deliberately migrated together;
updating nixpkgs does not authorize a different Dafny release. Review the .NET
SDK against `global.json` and the Elixir/OTP requirements as part of an upgrade.
Do not hand-edit content hashes to bypass a mismatch.

## CI

`.github/workflows/verify.yml` checks out the repository, installs Nix and invokes
one gate: `nix flake check --print-build-logs`. There is no separate raw-installer
toolchain, skip-proof route or fallback test path. Its actions use full commit
SHAs, with only `contents: read` permission and no persisted checkout credentials.
The checkout action uses Node 24; the Nix installer is a composite shell action
whose pinned revision also fixes its installer URL and integrity hash. Neither
supplies a second set of project package versions.

## Native code and I/O trust

The lock makes dependencies repeatable, not formally verified or safe to execute
without trust. Flake evaluation and builds consume project and dependency code.
`nix develop --command` executes repository code with your user's permissions,
including access to files, processes and network permitted by the host. Do not
run an untrusted checkout in a shell containing credentials.

The compiler's explicit native-interop opt-in trusts the supplied Elixir
functions, macros and host code. Native macros can execute during compilation;
functions and OTP hosts can perform I/O or start processes at runtime. Dafny
does not prove their purity, native contracts, message ordering or effects.
Callers must preserve the documented Dafny/Elixir value ABI and source
preconditions. Nix build sandboxing, where enabled, limits build access; it is not
a proof of those properties and is not a deployment security boundary for the
generated application. See the [support guide](elixir-support.md) for the compiler
and native-interop boundaries.
