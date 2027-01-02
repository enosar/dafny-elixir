**Experimental software. Not production-ready. Support is incomplete, and verified Dafny source is not proof that this compiler generates correct Elixir.**

# Dafny Elixir

An experimental compiler for running verified Dafny decision logic in Elixir.
This started for an agent orchestrator I'm working on: I wanted to check rules
about authorization, replay and recovery before putting them into a live system.

Write the rules in Dafny, prove their contracts, then compile them into an Elixir
library. The generated code runs on BEAM without a Python, Go or .NET service.
The compiler still needs testing: a correct source proof cannot rule out a bug
in the translation.

To try it, [enter the locked Nix environment](docs/nix.md#develop-and-test), then
compile the arithmetic example below. To see the motivating case, compile the
checkpoint example and read its contracts. It checks when a saved job may resume
and prevents a second acceptance when the consumed state is retained. It does
not prove that a database saved that state or that an external service ran once.

[Elixir language support and rationale](docs/elixir-support.md) · [Dafny compatibility](docs/dafny-compatibility.md) · [Setup and checks](docs/development.md) · [License](LICENSE)

## Try a verified function

With [Nix installed](docs/nix.md#prerequisites-and-first-use), run from the repository
root. The locked environment currently targets x86-64 Linux.

```sh
nix develop
python3 tools/build_backend.py
python3 tools/compile.py examples/BehavioralMatrix.dfy --output generated/matrix.ex
elixir -r generated/matrix.ex -e 'IO.inspect(DafnyElixir.M_Matrix.df_Arithmetic(-5, 2))'
```

The result is `{-3, -7, -10, -3, 1, 5}`: addition, subtraction, multiplication,
Euclidean division, remainder and negation. Negative division is worth checking;
Dafny's rules are not the same as Elixir's truncating `div`.

## Try checkpoint recovery

```sh
python3 tools/compile.py examples/CheckpointResume.dfy --output generated/checkpoint.ex
```

The [source](examples/CheckpointResume.dfy) describes eligible requests, stale
claims and repeated attempts. Its proofs apply to that model. The checks compare
complete generated results—not just an accepted/rejected flag—against Dafny's
Python backend.

Use the [native calling convention](docs/development.md#calling-the-generated-library)
when calling generated functions from Elixir. Sequences are tuples, and datatype
constructors have explicit tags. Native callers still need to supply valid types
and satisfy the Dafny preconditions.

## Use modules and functions

To compile a source unit with includes, aliases and higher-order functions:

```sh
python3 tools/compile.py examples/advanced/HigherOrder.dfy examples/advanced/AdditionalRoot.dfy --output generated/advanced.ex
```

Closures, named function values and cross-module calls run as native Elixir.
[Native interoperability](docs/development.md#explicit-native-interoperability)
is a separate opt-in: adapters, macros and OTP hosts are trusted code, not
verified implementations. The checks run generated policy inside a real
GenServer and compile it with native modules in a clean Mix project.

## Use value types and collections

The value profile includes sets, maps, multisets, source tuples, type aliases,
custom subsets/newtypes, characters/strings, exact rational reals, bitvectors and
compiled ordinals. Sequences support construction, partitions and prefix tests.
Bounded comprehensions and quantifiers run natively too.

```sh
python3 tools/compile.py examples/values/Collections.dfy --output generated/collections.ex
elixir -r generated/collections.ex -e 'IO.inspect(DafnyElixir.M_ValueCollections.df_Maps(1, 2))'
python3 tests/check_value_collections.py
```

The [value calling convention](docs/development.md#calling-the-generated-library)
keeps native maps and `MapSet`s explicit. Strings remain character-sequence
tuples, and exact reals are not floats. See the
[compatibility limits](docs/dafny-compatibility.md#value-profile-evidence-and-upstream-limitations)
for the pinned upstream rotation-value and legacy Python character issues.
Heap-backed arrays/objects/traits, lazy co-datatypes and iterators remain unsupported.

## Compare ten small projects

The [paired sample projects](examples/paired/README.md) implement ten decision
libraries twice: handwritten Elixir and verified Dafny compiled to Elixir. All
twenty are real Mix projects with shared acceptance tests. Examples include
multi-module command interpreters and multi-stage `|>` pipelines that call
generated functions, not just native wrappers around a single result.

```sh
python3 tests/check_projects.py
```

The comparison runs all twenty projects against independent expected results,
including command traces, intermediate pipeline stages, invalid inputs, rounding,
large integers and state boundaries. It is also part of the full Nix gate below.

## Check a change

```sh
nix flake check --print-build-logs
```

The gate proves the examples, compiles and runs their Elixir output, compares it
with the official Python backend, and checks rejection and failure behavior.
[GitHub Actions](https://github.com/enosar/dafny-elixir/actions/workflows/verify.yml)
runs the same command. The [development guide](docs/development.md#verification)
explains the evidence and its limits.

This is not a full Dafny backend yet. Read the [compatibility guide](docs/dafny-compatibility.md)
before choosing a language feature. The [Elixir guide](docs/elixir-support.md)
separates generated features from native interoperability, explains unsupported
parts, and records which additions are likely and why.

## Propose a change

Use the [issue form](https://github.com/enosar/dafny-elixir/issues/new/choose) to
explain the problem, why it matters, and what you observed. Include a small Dafny
example or native Elixir reproduction when possible. Pull requests use the
Thinkingsand review template, adapted to this compiler's checks. Keep proposed
support separate from tested support.

## License

Licensed under the [MIT License](LICENSE).
Dafny, .NET, Elixir and other external dependencies retain their own licenses.
