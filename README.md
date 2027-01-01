**Experimental software. Not production-ready. Support is incomplete, and verified Dafny source is not proof that this compiler generates correct Elixir.**

# Dafny → Elixir

A private experiment: compile verified Dafny pure decision logic into native
Elixir. The official Dafny 4.11.0 frontend resolves, type-checks and verifies the
source; a C# compiler plugin walks that typed AST and emits Elixir. It is not a
regex translator, a Dafny prover written in Elixir, or an Elixir verification tool.
No Python, Go or .NET process is needed to execute the generated library on BEAM.

This project started as an experiment for an agent orchestrator the author is
working on, bringing verified policy, state-transition and recovery logic into an
Elixir system.

The motivating example is checkpoint recovery: accept only an eligible request,
reject stale or mismatched claims, and never accept a second resume when the
consumed returned state is retained. `examples/CheckpointResume.dfy` retains the
contracts and proofs from the user-owned thinkingsand checkpoint proof pilot.

## Run it

The checked toolchain is Linux, Dafny **4.11.0**, .NET **8** SDK, Python **3.10+**,
Elixir **1.18.6** and Erlang/OTP **28.5.0.10**. Other platforms are untested.
Elixir/OTP and `dotnet` must be on `PATH`; alternatively set `DOTNET` to the SDK
executable. `global.json` selects the .NET 8.0.4xx-or-later feature band within .NET 8.
There are no NuGet package dependencies, Mix dependencies or Python packages.
The build references the official Dafny bundle's assemblies directly.

Install the official [Dafny release](https://github.com/dafny-lang/dafny/releases/tag/v4.11.0).
For Linux x64:

```sh
mkdir -p .tools
curl --fail --location https://github.com/dafny-lang/dafny/releases/download/v4.11.0/dafny-4.11.0-x64-ubuntu-22.04.zip --output .tools/dafny.zip
echo 'a46a9ff7cdd720f7955854c78e95df13f4cfe6b80691b05f8654fe19e8267179  .tools/dafny.zip' | sha256sum --check
unzip -q .tools/dafny.zip -d .tools
export DAFNY_HOME="$PWD/.tools/dafny"
```

`DAFNY_HOME` is the directory containing `dafny`, `DafnyCore.dll` and the bundled
solver, not its parent. Build the backend, then compile and call a real library:

```sh
python3 tools/build_backend.py
python3 tools/compile.py examples/BehavioralMatrix.dfy --output generated/matrix.ex
elixir -r generated/matrix.ex -e 'IO.inspect(DafnyElixir.M_Matrix.df_Arithmetic(-5, 2))'
# {-3, -7, -10, -3, 1, 5}

python3 tools/compile.py examples/CheckpointResume.dfy --output generated/checkpoint.ex
```

Compilation uses audit, proof analysis, determinism checking, and actual
`elixirc --warnings-as-errors` compilation. The wrapper has no skip-verification
option. The backend also rejects unverified/forced compilation and checks audit
findings on the exact tree it emits. Output is staged and atomically published
only after success. A failure leaves any previous output untouched: check the
exit status rather than treating an existing `.ex` file as a new successful build.

## Supported subset

- Arbitrary-precision `int`, `nat` and `bool`.
- Inductive, parametric datatypes, constructor tests and field selection.
- Immutable `seq<T>` construction, equality, length, indexing, slicing,
  concatenation, updates and membership.
- Pure top-level functions and predicates, generic calls and terminating
  recursion; named/nested/default modules and resolved same-file qualification.
- Conditionals, short-circuit boolean operators, arithmetic/comparisons,
  exact `let`, datatype matching and record updates.
- Verified ghost proofs, arguments and fields are erased. Runtime use of ghost
  values must not compile.

Unsupported input fails explicitly with a source-located diagnostic, including
unused unsupported runtime declarations. This is not a full Dafny implementation.
Runtime methods/`Main`, imperative loops, heap/classes/arrays, higher-order
functions, maps/sets/multisets, strings/chars/reals/bitvectors, tuples, custom
subsets/newtypes/native representations, coinduction, by-method functions,
nondeterministic choices and external bodies are outside the subset. Runtime
declaration names are restricted to ASCII letters, digits and underscores.
Attributes with unknown runtime implications are rejected rather than ignored.

Includes and external libraries are intentionally rejected: Dafny 4.11's audit
omits included members, so accepting them without a separate dependency-audit
strategy would leave a trust gap. Same-file concrete module aliases do not
introduce external code. Abstract/replacement modules and translation overrides
are unsupported. There is no PL/pgSQL backend in this repository.

## Native ABI

| Dafny value | Elixir representation |
| --- | --- |
| `int` / `nat` | Integer; no fixed-width narrowing |
| `bool` | `true` / `false` |
| `seq<T>` | Immutable tuple; the empty sequence is `{}` |
| `Module.Type.Ctor(a, b)` | `{:"Module.Type.Ctor", a, b}` |
| Nullary `Module.Type.Ctor` | `{:"Module.Type.Ctor"}` |

Named module `Foo.Bar` becomes `DafnyElixir.M_Foo.M_Bar`. The implicit default
module becomes `DafnyElixir.Default`, with `$default` as its datatype tag prefix.
Function `Decide` is exported as `df_Decide`; generic and ghost arguments have no
runtime representation. Constructor tags are static atoms, never generated from
untrusted runtime strings. Equality is structural and strict (`===`).

Sequences use tuples, not Elixir lists. Integer division/modulus follow Dafny's
Euclidean rules even for negative divisors: `a = b*q + r`, `0 <= r < abs(b)`.
Elixir's truncating `div` alone would be incorrect. Runtime sequence bounds and
arithmetic-domain violations raise `ArgumentError` instead of returning invented
values. Native callers must still satisfy Dafny types and function preconditions;
the backend does not synthesize a full runtime contract validator for foreign
Elixir calls.

## Verification

```sh
python3 tests/check.py
```

The gate builds the plugin once, verifies the two real examples, compiles each
through both this backend and the official Python backend, then compares actual
Elixir execution against the Python oracle. The checkpoint cases compare full
state/outcome/facts for two attempts, not just success flags. Deterministic cases
cover signed/large integers, lazy guards, generics, ghost erasure, lexical
shadowing, module qualification, recursive datatypes and sequence boundaries.

Independent arithmetic and checkpoint expectations supplement the oracle.
Negative checks require real proof failures for false postconditions and broken
checkpoint implementations; parser errors cannot masquerade as proof rejection.
Unsupported features, proof/trust escapes, runtime-domain errors and preservation
of previously runnable output on compilation failure are also exercised.
Generated sources, beams, Python oracles and mutations stay in temporary folders.
GitHub Actions runs the same gate with pinned action commits and a checksum-checked
Dafny release.

Observed locally on the pinned toolchain:

| Check | Passing observations |
| --- | ---: |
| Behavioral Python/Elixir comparisons | 705 |
| Checkpoint full-result comparisons | 32,494 |
| Runtime-domain/strict-equality checks | 26 |
| Negative proof/compiler/publication checks | 33 |

The checkpoint partition contains 16,247 inputs, all 14 outcomes, 14 accepted first
attempts and zero accepted repeats. The behavioral matrix includes 110 independently
checked Euclidean-division boundaries. These are finite measured counts, not a
claim that the compiler or deployed Elixir system is formally proved.

## What this establishes—and does not

Universal contracts establish properties of the **Dafny program**, conditional on
its preconditions and the verifier's trusted toolchain. Differential/native tests
provide **finite evidence about this compiler's translation**. The new emitter and
runtime are not themselves formally verified: a translation bug can invalidate
source-level guarantees despite a successful Dafny proof. The official Python
oracle, protocol bridge, compiler/runtime and interpretation of the specification
are additional trust boundaries.

The checkpoint example treats identity/fingerprint values as equality tokens and
liveness/post-lock admission as supplied facts. Accept-once assumes the returned
consumed state is retained, not that a caller cannot restore an old snapshot.
There is no claim about PostgreSQL atomicity/durability, provider effects,
revocation timing, wire parsing, distributed concurrency or eventual progress.
This repository does not change or replace thinkingsand's Lean proofs or runtime.

The upstream extension points are [IExecutableBackend](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Plugins/IExecutableBackend.cs)
and [PluginConfiguration](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Plugins/PluginConfiguration.cs).
The pinned source revision is `fcb2042d6d043a2634f0854338c08feeaaaf4ae2`.

## License

Copyright 2027 Erik Nosar.

Licensed under the [Apache License, Version 2.0](LICENSE). External dependencies,
including Dafny, .NET and Elixir, retain their own licenses.
