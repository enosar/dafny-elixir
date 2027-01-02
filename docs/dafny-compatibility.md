# Dafny compatibility

**This is not a full Dafny backend.** The long-term goal is broader compatibility,
but a feature is supported only when generated native behavior has been checked.
The value profile covers structural quoted AST, multi-file pure libraries,
higher-order functions, immutable collections and scalar value types. Heap/state
and lazy/suspended computation remain explicitly outside the current scope.

The current baseline is Dafny **4.11.0**, source revision
`fcb2042d6d043a2634f0854338c08feeaaaf4ae2`. The source language and Elixir's target
syntax are separate axes; see the [Elixir feature rationale](elixir-support.md).

## Source feature matrix

| Dafny family | Verified profile | Direction and reason |
| --- | --- | --- |
| `int`, `nat`, `bool` | Supported | Preserve arbitrary-precision and strict boolean semantics. |
| Pure functions and predicates | Supported | This is the first verified decision-logic target. |
| Generic pure functions and datatypes | Supported in the tested value subset | Preserve equality, default-value and parameter constraints; not every possible type argument is supported. |
| Inductive constructors, discriminators, destructors and matching | Supported for the compiled value subset | Tagged tuples preserve constructor identity and compiled fields. Ghost constructors, inheritance and runtime datatype members beyond fields remain unsupported. |
| Sequences: displays, construction, length, index, slices/partitions, concat, update, membership and prefixes | Supported | Tuple ABI and checked bounds retained. Construction evaluates its initializer once and invokes it in increasing index order; membership preserves operand order. Other recursion retains its ordinary lowering. |
| Conditionals, arithmetic, comparisons, exact `let`, record updates | Supported | Guard order, evaluation laziness and state projection are covered by native cases. |
| Ghost proofs, arguments and fields | Verified and erased | Ghost values must never be read as runtime data. |
| Modules and qualified calls within one source | Supported | Uses resolved declarations, not textual name matching. |
| Includes, multiple root files, cross-file calls and aliases | Supported as one compiled unit | All linked source is verified and audited; independent binary-library linking remains separate. |
| Arrow types, lambdas, closures, application and function references | Supported in the pure profile | Native comparisons exercise generics, captures, nesting, shadowing and function values inside datatypes/sequences. |
| Punctuation-bearing identifiers | Supported without lossy renaming | Atom-safe AST and quoted definition heads preserve distinct public names in published Elixir. |
| Pure native extern functions/macros | Explicit opt-in only | Native function/macro/Erlang bindings and callbacks are tested, but their implementations and contracts remain trusted. |
| Independently compiled Dafny libraries and translation records | Unsupported | Later linking needs stable ABI/version/contracts and ownership of dependencies; accepting unchecked signatures would be unsafe. |
| Characters and strings | Supported in Unicode-scalar and legacy UTF-16 modes | Characters are integers in the selected character domain; strings retain `seq<char>` semantics, not UTF-8 byte or Elixir grapheme indexing. |
| Reals | Supported as exact canonical rationals | No float substitution. Arithmetic, comparisons, `.Floor`, exact decimal literals and integral numeric conversions retain precision. |
| Finite sets, maps and multisets | Supported | Includes displays, mathematical equality/relations, cardinality, membership, updates, set algebra, multiset counts/conversions and map `Keys`/`Values`/tagged `Items`, merge and key removal. Map values need not support equality for basic operations. |
| `iset` and `imap` | Supported for executable finite-representable forms | Displays, bounded comprehensions and executable operations use finite runtime collections, as in the official compiled profile. General infinite mathematical enumeration is not invented; ghost uses still verify and erase. |
| Tuple types | Supported, including unit and ghost components | A distinct `$dafny.tuple` tag separates source tuples from sequence tuples. Constructor patterns, destructors, nested aliases and updates preserve ghost erasure. |
| Aliases, custom subsets, newtypes, witnesses and native representations | Supported for value types | Constraints and witnesses remain verified; aliases and representations erase without losing arrow semantics. All eleven integer native choices use exact BEAM integers. Runtime default initialization for method locals/arrays remains excluded with heap support. |
| Bitvectors, shifts and rotates | Supported, including zero and wide widths | Modular arithmetic, bitwise operators, comparisons and checked conversions/counts use arbitrary integers. Raw built-in rotation function values have a pinned upstream verifier limitation; see below. |
| Heap, object identity, fields and mutable arrays | Unsupported; deferred by scope | Requires an explicit state/identity, ownership and lifetime model. Immutable copying is not a substitute for aliased mutation. |
| Methods, out parameters, constructors and by-method functions | Unsupported; deferred by scope | Must preserve effects, return conventions and the executable method body. |
| Loops, early return, break and simultaneous assignment | Unsupported; deferred by scope | Requires a control-flow/state model. Updating values during a logically parallel assignment can change behavior. |
| Traits, inheritance, overrides, reference casts and runtime type tests | Unsupported; deferred by scope | Requires faithful dispatch/type identity; numeric value conversions do not supply this. |
| Co-datatypes and lazy/co-recursive values | Unsupported; deferred by scope | Evaluation timing, forcing and memoization need separate semantics; infinite streams are not truncated into lists. |
| Iterators and yields | Unsupported; deferred by scope | A suspended computation needs a state/lifetime model. The strict determinism profile also rejects iterator initialization. |
| Finite quantifiers and bounded set/map comprehensions | Supported for executable resolved bounds | Integer, boolean, character, collection, finite enum, singleton and powerset domains preserve scope, filters, short-circuiting and captures. Nondeterministic choice and general unbounded enumeration remain outside this profile. |
| Noncomputable/unbounded mathematical terms | No general executable support promised | Full backend compatibility means compilable programs, not evaluating every logical Dafny term. Ghost reasoning and executable computation differ. |
| Ordinals | Supported for the official compilable runtime domain | Runtime values are natural ordinals, including zero as a limit; fields, arithmetic and conversions follow that representation. This does not construct mathematical omega. |
| Main, printing and halting | Unsupported | A later executable-program profile needs entrypoint, output and failure conventions. Current output is a library. |
| Axioms, `assume`, verification bypasses and bodyless proof escapes | Rejected by verification policy | Not a missing emitter case. Opting into native contracts must not enable arbitrary proof bypasses. |
| Synthesis, runtime coverage and standard-library action externs | Unsupported | Optional compiler/tooling features need their own contracts; source-feature parity must not be claimed from their absence. |

## Value-profile evidence and upstream limitations

The canonical gate includes `check_value_types.py`, `check_value_scalars.py`,
`check_value_collections.py`, `check_value_bounds.py` and
`check_value_sequences.py`. They compile verified source, compare complete results
with independent expectations and official backends, exercise native ABI/effects/
errors/captures, and check failed proofs and atomic publication. The source examples
live under `examples/values/`. This is finite conformance evidence, not a compiler
correctness proof or a claim about unsupported heap/lazy programs.

Two Dafny 4.11 limitations are explicit:

- A raw built-in rotation method value, for example
  `function R(v: bv8): nat --> bv8 { v.RotateLeft }`, crashes the upstream
  auditor/verifier in `BoogieGenerator.TypeToTy` / `FunctionHandle` before our
  backend runs. Direct rotations and explicit callable lambdas are checked;
  verification is not disabled to accept the crashing form.
- The official Python backend does not preserve an astral literal as two code
  units in legacy UTF-16 mode. Legacy-mode differential checks therefore use
  the official C# backend; ordinary Unicode-scalar checks use Python.

Both Unicode modes preserve code-point/code-unit identity, not NFC normalization
or grapheme equivalence. Collection equality relies on canonical representations;
native callers must construct rationals with `DafnyElixir.Runtime.Values.real/2`.

## Why not just consume Dafny's shared AST?

The official compiler has a resolved/desugared intermediate language,
[DAST](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Backends/Dafny/AST.dfy).
The public `DafnyExecutableBackend`/`DafnyWrittenCodeGenerator` seam is reusable;
its producer and builder implementation are internal. DAST represents classes,
traits, higher-order expressions, co-datatypes and many other constructs.

Representation is not implementation. The common generator's declared
unsupported set includes ordinals, iterators, multisets, map comprehensions,
traits, some object/external forms, bitvector rotation, some sequence operations,
large tuple/array arities and other features. Reusing it would not make this a
full Dafny compiler, and could regress operations already supported here.

The current release therefore keeps the official verified resolved-AST boundary
and constructs structural Elixir AST instead of handwritten source fragments.
Moving to a shared IR remains an architectural option only if its actual
reachability and source coverage are demonstrated, not assumed.

## Auditing linked sources

Dafny 4.11's `AuditReport.BuildReport` skips members originating from include
files even though `Program.Assumptions(null)` has the complete assumption stream.
A root file's clean report therefore cannot establish that linked sources are
free of trust escapes.

The compiler inspects `Program.Assumptions(null)` on the exact compilation tree,
including transitive includes; it never filters out included origins. Linked
sources also require `--verify-included-files`. The explicit native profile permits
only external-function/precondition/postcondition/bodyless-function contract
categories for declared non-ghost extern functions. `verify false`, axioms and
arbitrary assumed proofs remain errors even on the same declaration.

The assumption audit runs inside the Elixir backend on the same target-resolved
program that is verified and emitted. A separate `dafny audit` invocation defaults
to C# native-type capabilities and cannot validate Elixir-only `number`/128-bit
native selections. Removing that mismatched preflight does not authorize trust
escapes: the complete-tree audit, successful verification, strict diagnostics and
atomic publication remain mandatory.

## Completeness gates

The staged scope is explicit. Before calling the project a full source backend,
we need a defined compatibility baseline against established Dafny backends,
coverage of every executable source family, meaningful upstream semantic cases,
positive/negative native execution and correct diagnostics for noncompilable
programs. A count of handled AST constructors alone is insufficient.

Relevant upstream compiled fixtures include `Datatype.dfy`, `Class.dfy`,
`ByMethodCompilation.dfy`, `Iterators.dfy`, `Forall.dfy`, `Comprehensions.dfy`,
`Numbers.dfy`, `Arrays.dfy`, `TypeParams.dfy`, `TailRecursion.dfy` and trait cases
under [the upstream compilation tests](https://github.com/dafny-lang/dafny/tree/v4.11.0/Source/IntegrationTests/TestFiles/LitTests/LitTest/comp).
The Elixir compiler must not use those names as evidence until those cases run.

## Source references

- [DafnyCodeGenerator and declared unsupported features](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Backends/Dafny/DafnyCodeGenerator.cs)
- [DAST schema](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Backends/Dafny/AST.dfy)
- [Reusable lowering backend](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Backends/DafnyExecutableBackend.cs)
- [Audit report inclusion policy](https://github.com/dafny-lang/dafny/blob/v4.11.0/Source/DafnyCore/Auditor/AuditReport.cs)
