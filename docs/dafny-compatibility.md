# Dafny compatibility

**This is not a full Dafny backend.** The long-term goal is broader compatibility,
but a feature is supported only when generated native behavior has been checked.
The current staged release covers structural quoted AST, multi-file modules,
higher-order functions and explicit native interoperability. Other families
remain separate work, not successful placeholder implementations.

The current baseline is Dafny **4.11.0**, source revision
`fcb2042d6d043a2634f0854338c08feeaaaf4ae2`. The source language and Elixir's target
syntax are separate axes; see the [Elixir feature rationale](elixir-support.md).

## Source feature matrix

| Dafny family | Verified profile | Direction and reason |
| --- | --- | --- |
| `int`, `nat`, `bool` | Supported | Preserve arbitrary-precision and strict boolean semantics. |
| Pure functions and predicates | Supported | This is the first verified decision-logic target. |
| Generic pure functions and datatypes | Supported in the tested value subset | Preserve equality, default-value and parameter constraints; not every possible type argument is supported. |
| Inductive constructors, discriminators, destructors and matching | Supported | Tagged tuples preserve constructor identity and compiled fields. |
| Sequences: display, length, index, slice, concat, update, membership | Supported | Tuple ABI and explicit bounds retained. [Structural map recursion](development.md#indexed-sequence-recursion-lowering) uses indexed private kernels; other forms keep their existing lowering. |
| Conditionals, arithmetic, comparisons, exact `let`, record updates | Supported | Guard order, evaluation laziness and state projection are covered by native cases. |
| Ghost proofs, arguments and fields | Verified and erased | Ghost values must never be read as runtime data. |
| Modules and qualified calls within one source | Supported | Uses resolved declarations, not textual name matching. |
| Includes, multiple root files, cross-file calls and aliases | Supported as one compiled unit | All linked source is verified and audited; independent binary-library linking remains separate. |
| Arrow types, lambdas, closures, application and function references | Supported in the pure profile | Native comparisons exercise generics, captures, nesting, shadowing and function values inside datatypes/sequences. |
| Punctuation-bearing identifiers | Supported without lossy renaming | Atom-safe AST and quoted definition heads preserve distinct public names in published Elixir. |
| Pure native extern functions/macros | Explicit opt-in only | Native function/macro/Erlang bindings and callbacks are tested, but their implementations and contracts remain trusted. |
| Independently compiled Dafny libraries and translation records | Unsupported | Later linking needs stable ABI/version/contracts and ownership of dependencies; accepting unchecked signatures would be unsafe. |
| Characters and strings | Unsupported | Likely later, after specifying Unicode scalars and sequence/binary conversion. |
| Reals | Unsupported | Likely later as exact rationals; floats are not a faithful substitute. |
| Sets, maps and multisets | Unsupported | Likely later with mathematical collection equality, cardinality, update and iteration semantics. |
| Tuple types | Unsupported | Likely later with a distinct source representation; existing runtime tuples do not imply this support. |
| Newtypes, subsets, witnesses and native representations | Unsupported except built-in `nat` | Later work must preserve constraints, conversions, default witnesses and bit-width behavior. |
| Bitvectors, shifts and rotates | Unsupported | Likely later with modular arithmetic and width-specific boundary tests. |
| Heap, object identity, fields and mutable arrays | Unsupported | Requires an explicit runtime/state, ownership and lifetime model, not immutable-value substitution. |
| Methods, out parameters, constructors and by-method functions | Unsupported | Must preserve effects, return conventions and the executable method body. |
| Loops, early return, break, tail-call lowering and simultaneous assignment | Unsupported | Requires a control-flow/state model. Updating values during a logically parallel assignment can change behavior. |
| Traits, inheritance, overrides, casts and type tests | Unsupported | Requires faithful dispatch/type identity; native protocols are not an automatic replacement. |
| Co-datatypes and lazy/co-recursive values | Unsupported | Evaluation timing, forcing and memoization need separate semantics and tests. |
| Iterators and yields | Unsupported | A suspended computation needs a real state/lifetime model, not an ordinary list pretending to be lazy. |
| Finite quantifiers/comprehensions and bounded choice | Unsupported | Likely later using validated bounds; no unbounded enumeration disguised as a finite search. |
| Noncomputable/unbounded mathematical terms | No general executable support promised | Full backend compatibility means compilable programs, not evaluating every logical Dafny term. Ghost reasoning and executable computation differ. |
| Ordinals | Unsupported | Needs explicit compatibility semantics and upstream comparison; not silently interchangeable with integers. |
| Main, printing and halting | Unsupported | A later executable-program profile needs entrypoint, output and failure conventions. Current output is a library. |
| Axioms, `assume`, verification bypasses and bodyless proof escapes | Rejected by verification policy | Not a missing emitter case. Opting into native contracts must not enable arbitrary proof bypasses. |
| Synthesis, runtime coverage and standard-library action externs | Unsupported | Optional compiler/tooling features need their own contracts; source-feature parity must not be claimed from their absence. |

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
