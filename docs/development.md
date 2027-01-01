# Development and verification

The README is the short path through the project. This guide records the exact
toolchain, commands, calling convention and evidence boundary.

## Install the toolchain

The checked environment is Linux with Dafny **4.11.0**, .NET **8** SDK, Python
**3.10+**, Elixir **1.18.6** and Erlang/OTP **28.5.0.10**. Other platforms are
untested. Put Elixir/OTP and `dotnet` on `PATH`; alternatively set `DOTNET` to the
SDK executable. `global.json` selects the .NET 8.0.4xx-or-later feature band within
.NET 8. There are no project NuGet packages, Mix dependencies or Python packages;
the plugin references assemblies from the installed Dafny distribution.

Install the official [Dafny 4.11.0 release](https://github.com/dafny-lang/dafny/releases/tag/v4.11.0).
For Linux x64:

```sh
mkdir -p .tools
curl --fail --location https://github.com/dafny-lang/dafny/releases/download/v4.11.0/dafny-4.11.0-x64-ubuntu-22.04.zip --output .tools/dafny.zip
echo 'a46a9ff7cdd720f7955854c78e95df13f4cfe6b80691b05f8654fe19e8267179  .tools/dafny.zip' | sha256sum --check
unzip -q .tools/dafny.zip -d .tools
export DAFNY_HOME="$PWD/.tools/dafny"
```

`DAFNY_HOME` is the directory containing the `dafny` executable, `DafnyCore.dll`
and bundled solver—not its parent. The pinned source revision is
`fcb2042d6d043a2634f0854338c08feeaaaf4ae2`.

## Build and compile

```sh
python3 tools/build_backend.py
python3 tools/compile.py examples/BehavioralMatrix.dfy --output generated/matrix.ex
elixir -r generated/matrix.ex -e 'IO.inspect(DafnyElixir.M_Matrix.df_Arithmetic(-5, 2))'
```

Compilation runs audit, proof analysis, determinism checking and actual
`elixirc --warnings-as-errors` compilation. The wrapper has no skip-verification
option, and the backend rejects unverified/forced compilation. Unsupported input
must fail explicitly rather than produce an empty or fabricated implementation.

The output is staged and atomically published only after success. Failure leaves
any previous output untouched. Check the exit status: an old `.ex` file is not
proof that the latest compilation succeeded.

## Calling the generated library

| Dafny value | Elixir representation |
| --- | --- |
| `int` / `nat` | Arbitrary-precision integer |
| `bool` | `true` / `false` |
| `seq<T>` | Immutable tuple; empty sequence `{}` |
| `Module.Type.Ctor(a, b)` | `{:"Module.Type.Ctor", a, b}` |
| Nullary `Module.Type.Ctor` | `{:"Module.Type.Ctor"}` |

Named module `Foo.Bar` becomes `DafnyElixir.M_Foo.M_Bar`. The implicit default
module becomes `DafnyElixir.Default`, with `$default` as its datatype-tag prefix.
Function `Decide` is exported as `df_Decide`; type arguments and ghost arguments
have no runtime representation. Constructor tags are compile-time atoms, not
atoms made from untrusted runtime strings. Equality is structural and strict.

Sequences are not Elixir lists. Integer division/modulus obey
`a = b*q + r`, `0 <= r < abs(b)` even for negative divisors. Runtime integer-domain
and sequence-bound violations raise `ArgumentError`. This is not a general runtime
contract checker: native callers must supply Dafny-typed inputs and satisfy each
function's preconditions.

## Verification

```sh
python3 tests/check.py
```

The gate builds the plugin, verifies the examples, compiles them with this backend
and the official Python backend, then compares actual execution. Checkpoint cases
compare complete state/outcome/facts over two attempts. Independent arithmetic
and checkpoint expectations supplement the oracle.

False postconditions and broken checkpoint implementations must produce real
proof failures; parser errors cannot stand in for rejected proofs. Unsupported
features, proof escapes, runtime-domain errors and preservation of previously
runnable output on failure are also checked. Generated source, beams, Python
oracles and mutations stay in temporary directories.

Observed for the original pure-function release:

| Check | Passing observations |
| --- | ---: |
| Behavioral Python/Elixir comparisons | 705 |
| Checkpoint full-result comparisons | 32,494 |
| Runtime-domain/strict-equality checks | 26 |
| Negative proof/compiler/publication checks | 33 |

The checkpoint partition has 16,247 inputs covering all 14 outcomes, 14 accepted
first attempts and zero accepted repeats. The arithmetic matrix includes 110
independent Euclidean-division boundaries. These are measured finite cases, not
a theorem about the compiler. Check CI output for the counts at the current head.

## What is proved

Dafny proves contracts about the **Dafny source**, assuming its preconditions and
the verifier's trusted toolchain. Differential tests provide finite evidence
about **translation into Elixir**. The emitter, runtime, Python oracle and test
bridges are not themselves formally proved correct.

The checkpoint model uses equality tokens for identities/fingerprints and supplied
facts for liveness/post-lock admission. Accept-once assumes the returned consumed
state is retained. It does not protect against restoring a previous snapshot or
prove PostgreSQL atomicity, storage durability, provider effects, revocation
timing, parsing, concurrent execution or eventual progress.

## Compiler reference

The official [IExecutableBackend](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Plugins/IExecutableBackend.cs)
and [PluginConfiguration](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Plugins/PluginConfiguration.cs)
APIs are the extension points. The [Dafny compatibility guide](dafny-compatibility.md)
records why an intermediate-AST schema is not, by itself, full source support.
