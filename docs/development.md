# Development and verification

The README is the short path through the project. This guide records the exact
toolchain, commands, calling convention and evidence boundary.

## Enter the locked toolchain

The canonical development and CI environment is the checked-in Nix flake and
`flake.lock`. See the [Nix guide](nix.md) for installation prerequisites, supported
platforms, first-download expectations and lock updates.

From the repository root:

```sh
nix develop
```

Run the build and compile commands below inside that shell. It supplies the same
package set used by the flake check, including `DAFNY_HOME`, .NET, Python,
Elixir and Erlang/OTP. Do not override these with a separate local installation
when checking reproducibility.

### Manual setup (secondary, not the locked environment)

The previously exercised manual Linux environment used Dafny **4.11.0**, .NET
**8** SDK, Python **3.10+**, Elixir **1.18.6** and Erlang/OTP **28.5.0.10**.
That observation is not evidence that a manually installed toolchain has the
flake's exact package versions or dependency closure.

If you deliberately work outside Nix, install the official
[Dafny 4.11.0 release](https://github.com/dafny-lang/dafny/releases/tag/v4.11.0)
and supply compatible .NET, Python and BEAM tools yourself. Put `dotnet`,
`elixir`, `elixirc` and `mix` on `PATH`; alternatively set `DOTNET` to the SDK
executable. `global.json` requires the .NET 8.0.400 feature band or a later .NET 8
feature band. Elixir must provide the native JSON APIs (1.18+) on OTP 27+.
`DAFNY_HOME` must contain the official `dafny` executable, `DafnyCore.dll`,
`DafnyRuntime.dll` and bundled solver, not their parent directory.
The mandatory Dafny source revision is
`fcb2042d6d043a2634f0854338c08feeaaaf4ae2`.

There are no project NuGet packages, Mix dependencies or Python packages; the
plugin references the Dafny distribution's assemblies. The Nix environment uses
the maintained source-built Dafny package, not the manual Ubuntu binary bundle.
Manual setup does not replace the Nix CI gate.

## Build and compile

```sh
python3 tools/build_backend.py
python3 tools/compile.py examples/BehavioralMatrix.dfy --output generated/matrix.ex
elixir -r generated/matrix.ex -e 'IO.inspect(DafnyElixir.M_Matrix.df_Arithmetic(-5, 2))'
```

Compilation runs proof analysis, determinism checking, a complete linked-tree
assumption audit inside the selected Elixir backend, and actual native compilation.
The audit uses the same resolved target-specific program, not a second parse under
the standalone auditor's default C# target. Structured diagnostics, including
undefined native bindings, fail publication. There is no skip-verification option;
unverified/forced compilation and every disallowed assumption remain errors.

The output is staged and atomically published only after success. Failure leaves
any previous output untouched. Check the exit status: an old `.ex` file is not
proof that the latest compilation succeeded.

### Multiple source files and functions

```sh
python3 tools/compile.py examples/advanced/HigherOrder.dfy examples/advanced/AdditionalRoot.dfy --output generated/advanced.ex
```

Includes and roots form one verified compilation unit. The example exercises
aliases, nested/default modules, mutual recursion, generic higher-order calls,
captures and nested closures. This is not independent binary-library linking.

### Explicit native interoperability

```sh
python3 tools/compile.py examples/advanced/Interop.dfy --output generated/interop.ex --native tests/advanced_native.ex --native tests/advanced_host.ex --allow-externs
```

`--native` supplies trusted `.ex` inputs; repeat it for additional files.
`--allow-externs` separately authorizes explicit non-ghost pure functions declared
`{:extern "Native.Module", "function"}` (or an Erlang module such as `":erlang"`).
It enables the designated external-contract profile, not arbitrary proof escapes.
Macros and `require` can execute code during compilation. False verification,
axioms and assumed proofs stay forbidden, including in transitive includes.

Adapters must use the documented value ABI; conversions are explicit. Native
functions are compiled with the generated code and must also be available when
the library runs. Native exceptions propagate rather than becoming fake results.
The gate tests callbacks in both directions, a live GenServer and a clean
dependency-free Mix project with generated and native modules under `lib/`.

## Calling the generated library

| Dafny value | Elixir representation |
| --- | --- |
| `int` / `nat` | Arbitrary-precision integer |
| `bool` | `true` / `false` |
| `seq<T>` | Immutable tuple; empty sequence `{}` |
| `Module.Type.Ctor(a, b)` | `{:"Module.Type.Ctor", a, b}` |
| Nullary `Module.Type.Ctor` | `{:"Module.Type.Ctor"}` |
| `(T, U)` / `()` | `{:"$dafny.tuple", t, u}` / `{:"$dafny.tuple"}`; ghost fields omitted |
| `set<T>` / executable `iset<T>` | `MapSet` with canonical Dafny values |
| `map<K,V>` / executable `imap<K,V>` | Plain immutable Elixir map |
| `multiset<T>` | `{:"$dafny.multiset", %{value => positive_count}}`; zero counts absent |
| `real` | `{:"$dafny.real", numerator, denominator}`; coprime integers, denominator positive |
| `char` / `string` | Integer in configured character domain / tuple of those characters |
| `bvN` | Nonnegative integer smaller than `2^N`; `bv0` is zero |
| Compiled `ORDINAL` | Nonnegative integer; zero is a limit, no runtime omega |
| Value aliases/subsets/newtypes | Underlying value representation; source constraints/witnesses stay verified |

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

### Value operations and boundaries

Sets support mathematical equality, subset/superset/proper relations,
disjointness, union/intersection/difference, membership and cardinality.
Multisets retain multiplicities: union adds counts, intersection takes minima,
difference saturates at zero, cardinality sums counts, and zero updates remove
entries. Sequence/set conversions preserve the appropriate occurrence counts.

Maps retain immutable old versions. Literal duplicate keys and merge conflicts
use the rightmost value. Missing-key lookup raises `ArgumentError`, never an
invented `nil` default. `Keys`/`Values` return sets and `Items` returns a set of
tagged Dafny pairs, not untagged native `{key,value}` entries. Basic maps can store
functions; operations needing value equality remain subject to Dafny's checks.
Unordered collection operations do not expose a promised iteration order.

Use `DafnyElixir.Runtime.Values.real(n, d)` for native rational construction.
Canonical normalization is required for equality, including nested collection
keys. Native callers must not fabricate unreduced or negative-denominator tuples.
Arithmetic remains exact; `.Floor` rounds toward negative infinity and an
integral cast is not a substitute for flooring a fraction.

Characters follow the actual Dafny Unicode option: scalar values exclude
surrogates, while legacy UTF-16 permits individual surrogate units. Strings keep
sequence indexing/prefix semantics; they are neither UTF-8 binaries nor
grapheme-normalized text. Bitvectors use modular arithmetic at their declared
width, including widths greater than a machine word; casts and shift/rotation
counts retain their verified range obligations.

Custom subsets/newtypes erase to their value representation. Dafny still checks
constraints, casts and witnesses. Integer `nativeType` choices describe valid
ranges, not narrowed machine integers on BEAM. The native catalog covers byte,
sbyte, ushort, short, uint, int, number, ulong, long, udoublelong and doublelong.
Witnesses do not introduce default initializers for excluded arrays/method locals.

Bounded set/map comprehensions and `forall`/`exists` use the resolver's executable
integer, boolean, character, collection, enum, singleton or powerset pools.
Reversed integer bounds are empty, dependent ranges retain binder scope, and
quantifiers short-circuit. Powersets may be exponentially expensive: there is
no arbitrary cardinality cap or truncation pretending to preserve semantics.
This correctness-first profile has no general runtime-performance guarantee.

Run individual value gates with:

```sh
python3 tests/check_value_types.py
python3 tests/check_value_collections.py
python3 tests/check_value_scalars.py
python3 tests/check_value_bounds.py
python3 tests/check_value_sequences.py
```

These gates include complete official-backend/independent/native values,
opaque callbacks and failure prefixes, closures, Unicode/legacy boundaries,
exact arithmetic and failed-proof/publication checks. Legacy UTF-16 uses the
official C# oracle because the pinned Python backend mishandles an astral literal
in that mode. The [compatibility guide](dafny-compatibility.md#value-profile-evidence-and-upstream-limitations)
records the separate upstream verifier crash for raw rotation-method values;
mandatory verification is never bypassed to make that form compile.

Heap-backed arrays/objects/traits, methods/loops, lazy co-datatypes and iterators
remain rejected. Immutable values are not a substitute for shared mutable
identity or a suspended computation.

## Verification

The reproducible CI gate is:

```sh
nix flake check --print-build-logs
```

To run the same test entry point against your working tree in the locked shell:

```sh
nix develop --command python3 tests/check.py
```

The latter is useful while editing; unlike the flake check, it does not run in a
clean Nix build sandbox. The [Nix guide](nix.md) explains that distinction.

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

Observed in the locked Nix environment for the staged release:

| Check | Passing observations |
| --- | ---: |
| Additional source-level Python/Elixir comparisons | 39 |
| Native quoted-AST probe families with assertions | 7 |
| Malformed/invalid native AST rejections | 14 |
| Advanced negative/publication cases | 26 |

All 33,199 original value/checkpoint comparisons still pass. The base rejection
count is now 30, not 33: higher-order functions, punctuation-bearing names and
clean includes moved from rejection cases into positive execution coverage.
Native FFI/macros, GenServer use and a clean Mix build execute in the same gate.
The codec represents native AST as typed terms; the generated program is checked
by the native compiler. Neither the codec nor that compilation is a proof of
translation correctness or a sandbox.

### Paired application projects

The [paired samples](../examples/paired/README.md) include ten independently
implemented Elixir/Dafny project pairs, each side a real Mix project. Beyond
arithmetic and workflow examples, multi-module command interpreters and staged
`|>` pipelines exercise generated calls, immutable state threading, closures,
ordering and intermediate results. Shared ExUnit acceptance suites run separately
against both implementations; larger matrices compare complete results with
independent Python expectations.

Run just these projects in the locked environment:

```sh
nix develop --command python3 tests/check_projects.py
```

To isolate particular command/pipeline examples:

```sh
nix develop --command python3 tests/check_projects.py \
  --project inventory_reservation --project telemetry_pipeline
```

The full gate invokes the same `run_projects` checks after the existing backend
checks. Generated code and Mix projects stay in scratch directories; local
generated files cannot substitute for compiling the verified source. Invalid
native inputs must return the specified domain error before invoking a Dafny
function with unmet preconditions. Source proofs cover arithmetic and resource
conservation, command/rejection invariants, permission monotonicity and pipeline
bounds as specified by each model. The host's Elixir `|>` syntax orchestrates
generated functions; Dafny composition itself uses function calls. These
comparisons do not formally prove the handwritten Elixir, host pipelines or codecs.

The paired gate additionally compiles native feature hosts into each temporary
Mix project and compares larger/adversarial inputs through captures, lazy streams,
protocols/macros, concurrent tasks and supervised restart. It checks complete
results and native lifecycle assertions, preserving expected failure diagnostics.
Printed host wall times include VM startup and are not benchmark claims or flaky
timing assertions. See the [feature-stress modes](../examples/paired/README.md#native-elixir-feature-stress).

## Indexed sequence-recursion lowering

The compiler recognizes a conservative structural map, independent of its name:
an empty-sequence test returning `[]`, otherwise a singleton head concatenated
with a call to the same function on `xs[1..]`. The sequence parameter can appear
in any argument position; other runtime arguments must be unchanged variables.
Commuted zero equality and the explicit slice upper bound `|xs|` also match.

The head may read `xs[0]` or `|xs|`, including inside captured closures, but may
not expose the whole current sequence or select another index/slice. Changed
arguments, multiple output heads, reversed concatenation and different guards
retain the original lowering. Helpers requiring more than 255 BEAM arguments
also retain it. Ghost arguments remain erased.

Structural filters/filter-maps also match this empty base followed by a
conditional whose retained branch prepends exactly one element to the same
unit-tail self call and whose discarded branch is just that call. Either
predicate polarity is supported. Predicate and mapped head may read only the
current head and remaining length from the sequence, including in closures;
the entire suffix must not escape even through a deferred closure. Both branch
calls must leave every other runtime argument unchanged. Recursive function
references in the predicate/head, binding/ghost-only guards, nonunit or unequal
tails and helper arity overflow retain ordinary lowering. No function name has
special meaning and no source algorithm or extern trust policy is changed.

For matches, the public function still accepts/returns tuple-backed sequences.
A private tail-recursive helper traverses the original tuple by index, evaluates
each head once in source order, accumulates a native list and converts once at
the end. This removes repeated tail-slice/concatenation copies without changing
the value ABI or relaxing checked runtime helpers. Callback exceptions/effects
are not hoisted, duplicated or reordered. This is not general loop/fold lowering,
automatic fusion, native algorithm substitution or a hot-code-upgrade protocol.

For filters the helper evaluates the predicate exactly once, then evaluates
the mapped head only in the retained branch, before the next predicate.
The inverted shape swaps branches without negating the predicate. Callback
effects/exceptions and closure captures therefore retain the ordinary
expression order; discarded heads are never runtime-evaluated eagerly.

The sequence regression gate checks values, callback order/failure, closures,
adjacent nonmatching forms and reductions scaling rather than elapsed-time limits:

```sh
nix develop --command python3 tests/check_sequences.py
nix develop --command python3 tests/check_filters.py
```

The filter gate verifies `examples/optimization/FilterKernels.dfy`, compares
independent expectations with the official Python backend and generated Elixir,
and exercises actual native callbacks, opt-in extern predicate/head calls and
exception traces, captured cursors, strict values, invalid inputs, nearby
nonmatches and the 253-argument fallback.
It also retains proof/type-failure publication checks. Fresh-process median
reductions at 128/512 elements guard selection (all/none), mapped/inverted
selection and existing map scaling with a loose 8x bound, never a time limit.
`tests/check.py`, and therefore `nix flake check`, runs both gates.

Reproducible filter measurement entrypoints after `tools/compile.py
examples/optimization/FilterKernels.dfy --output /tmp/filters.ex` are
`DafnyElixir.M_FilterKernels.df_Select(tuple, predicate)`,
`df_Choose(predicate, tuple, mapper)`, `df_Inverted(predicate, mapper, tuple)`
and `df_GhostChoose(tuple, predicate, mapper)`; the ghost argument is erased.
The unchanged real application kernel is
`DafnyElixir.M_TelemetryFiltering.df_Keep(tuple, threshold)`.
Compare exact outputs before collecting measurements; the gate reports only
reductions and makes no elapsed-time speedup claim.

Measure the actual generated map against native tuple-in/tuple-out mapping:

```sh
nix develop --command python3 tools/benchmark_sequences.py
```

For a before/after comparison, retain a generated telemetry library from the
earlier compiler and pass `--baseline /path/to/previous.ex`. The benchmark uses
the same source algorithm and pinned environment, but loads the baseline in a
separate VM to avoid module replacement. It verifies exact results and reports
seven fresh-process trials after warmup. Kernel clocks exclude VM startup,
input construction and correctness checks; timings are observations, not CI
thresholds or a compiler-wide speedup claim.

### Scalar suffix cursors

Scalar `int`/`bool` recursion with an outer `|xs| == 0` or `|xs| == 1`
base case can also use a private tuple/index/size helper. The original expression
tree is retained: subtraction, right-associated sums, short-circuit booleans,
let-bound recursive results, and opaque calls before/after recursion are not
reassociated into a fold. This includes the actual `TelemetrySummary.Sum`,
`Minimum` and `Maximum` definitions, without editing their source algorithms.
The helper need not be tail recursive and does not promise constant stack.

Only `xs[0]`, `|xs|`, and direct self calls on `xs[1..]` (optionally ending at
`|xs|`) may reference the sequence. All other runtime arguments must be unchanged
variables. Commuted length equality, any sequence-argument position, erased ghost
arguments and multiple direct tail references are accepted; each tail reference
still evaluates independently. Actual recursion is required, and the base branch
must not recurse. Whole-sequence escapes, other indexes/slices, changed arguments,
noncanonical guards, first-class self references and self recursion inside lambdas
retain ordinary lowering. Helpers adding two arguments must fit the BEAM 255-argument
limit; public exports and tuple ABI are unchanged.

For base-one functions, an empty native input executes the **original** ordinary
expression, preserving callbacks and the established checked slice/index error.
Caching length does not waive runtime checks or source preconditions. These are
targeted suffix-copy removals, not arithmetic reassociation, general recursion
fusion, compiler verification, or an exception-policy change.

The Nix compiler gate includes source proof, independent expected/official-Python/
native values, real telemetry kernels, callback/exception/closure ordering,
base-one invalid-empty paths, adjacent nonmatches, arity boundaries and 128/512
median-reductions guards (no wall-time assertions). Run it independently:

```sh
nix develop --command python3 tests/check_scalar_traversal.py
```

For kernel measurements, compile `examples/optimization/ScalarKernels.dfy`; invoke
`DafnyElixir.M_TelemetrySummary.df_Sum/1`, `df_Minimum/1`, `df_Maximum/1`,
`DafnyElixir.M_ScalarKernels.df_Subtract/1` and `df_LetTail/1` on tuple inputs.
The real telemetry end-to-end entrypoint remains unchanged. No timing improvement
is claimed without a same-input before/after measurement.

## Checked tuple slicing

`DafnyElixir.Runtime.seq_slice/3` retains the tuple ABI, exact integer/bound
validation and established `ArgumentError` message. Empty slices return `{}`;
full slices return the original tuple. Other windows of at least 64 elements
covering at least half the input use native tuple-to-list conversion,
`:lists.nthtail/2`, a bounded `:lists.sublist/2` for non-tail windows, and one
list-to-tuple conversion. Suffixes reuse the converted list tail without copying
it into another intermediate list. Smaller or sparse windows still select only
their requested elements by index, rather than copying a giant tuple to obtain
a tiny result. The cutoff is a conservative experimental shape strategy, not a
measured universal crossover or a source-algorithm rewrite; repeated recursive
tail slicing still has quadratic total copying.

The slice gate verifies `examples/optimization/SliceKernels.dfy` through the
normal audited compiler path, then exercises actual generated and native
entrypoints. It covers every valid range for all sequences of length 0–5 over
`[-1, 0, true]`, adjacent invalid integer bounds, noninteger bounds/non-tuples,
both sides of the shape cutoffs, tiny windows in a large tuple, nested values
and closures whose effects/exceptions remain deferred until invocation. It runs
inside `tests/check.py`, hence inside the Nix compiler gate; run it alone with:

```sh
nix develop --command python3 tests/check_slices.py
```

For measurements, compile the fixture without changing its source algorithm:

```sh
nix develop --command python3 tools/build_backend.py
nix develop --command python3 tools/compile.py \
  examples/optimization/SliceKernels.dfy --output /tmp/slice-kernels.ex
```

Load that generated library in a fresh Elixir VM (`elixir -r
/tmp/slice-kernels.ex ...`). The generated kernel entrypoints are
`DafnyElixir.M_SliceKernels.df_Window(tuple, first, limit)` and
`DafnyElixir.M_SliceKernels.df_Tail(tuple, first)`; the native checked kernel is
`DafnyElixir.Runtime.seq_slice(tuple, first, limit)`. A native tuple-I/O reference
is `Tuple.to_list(tuple) |> Enum.slice(first, limit - first) |> List.to_tuple()`.
Measure large suffixes, broad interiors/prefixes and tiny windows separately,
with setup/checks outside the kernel clock. No wall-time or reduction thresholds
are added to the semantic gate, and no speedup is claimed before measurement.

## Measured combined performance

The scalar cursors, structural filters and checked slicing optimization use exact
integer/boolean/tuple operations; they do not introduce approximate arithmetic.
The benchmark checks independent expected values before and after every timed
loop. Correctness gates separately exercise arbitrary-size integers, callback
order, exceptions, invalid inputs, captures and ordinary-lowering nonmatches.
This is finite test evidence, not a proof of compiler correctness.

The following local measurements compare the combined implementation with
`33b136670de8bf7b9890c0db249a9e0e1afa3d66`, using unchanged Dafny algorithms and
public project entrypoints. Environment: Linux x64, Elixir 1.18.4, OTP 28, six
schedulers. Each row is a median of seven fresh monitored BEAM processes, with
two warmup calls per trial. Kernel clocks exclude VM startup, compilation, input
construction and correctness checks.

| Public pipeline | Elements | Before µs | Combined µs | Speedup |
|---|---:|---:|---:|---:|
| Telemetry | 128 | 537.289 | 14.790 | 36.33× |
| Telemetry | 512 | 9,562.681 | 100.969 | 94.71× |
| Telemetry | 2,048 | 221,609.814 | 433.215 | 511.55× |
| Ranking | 256 | 61,228.975 | 41,720.828 | 1.47× |

At 2,048 telemetry elements, caller-process reductions fell from 25,876,848 to
54,711 per evaluation. These are workload- and machine-specific observations,
not universal speedup guarantees or a comparison with a different native sorting
algorithm. Individual-PR speedups are not multiplied to obtain these results.
Allocation bytes were not measured; scalar right folds still need not be tail
recursive, and unmatched recursive algorithms retain their original costs.

Reproduce both reports from the optimized worktree in the pinned shell:

```sh
git worktree add --detach ../dafny-elixir-performance-base \
  33b136670de8bf7b9890c0db249a9e0e1afa3d66
nix develop --command python3 tools/benchmark_traversals.py \
  --repository ../dafny-elixir-performance-base --label baseline
nix develop --command python3 tools/benchmark_traversals.py --label combined
git worktree remove ../dafny-elixir-performance-base
```

Build/proof diagnostics go to stderr; stdout is a JSON report including runtime
environment, repetition counts, timing medians and reductions. Generated
libraries remain in temporary directories. Timing is never a unit-test threshold.

## Calls, chains, cases and pattern matching

This focused investigation compares unchanged generated code at
`6a929dd5478132752f96bf1abc7c5c19c032fafd` with complete native prototypes.
**No call-specialization, case-rewriting or pipeline-fusion pass is implemented
by these probes.** Removing source-level wrappers is not automatically a runtime
improvement: inspect the compiled BEAM before adding an emitter optimization.

The call/pattern fixtures checked 193 independent exact cases and 39 observable
callback/order/throw/exception scenarios. Empty inputs, signed and arbitrary-size
integers, captured environments, overlapping patterns and unused-but-evaluated
arguments are included. Fifty-seven cases were timed in the locked Elixir
1.18.4 / OTP 28 environment with six schedulers, using the same seven-trial,
fresh-process protocol as the opportunity harness. Both composed-map variants
retain the same checked sequence-length/index helpers. Setup inside each
candidate, intermediate-stage work, builders and final tuples are charged.

| Focus | Observed generated/native speedup | Interpretation |
|---|---:|---|
| Same-module dispatch | 1.00–1.20× | Small; remote/local replacement is not semantics-neutral |
| Static wrapper chains, depths 4/16/32 | 1.53–3.43× | Bounded known-body specialization is worth investigating |
| Known higher-order target/capture | 1.80–2.92× | Separate literal function captures from real environments |
| Per-element composed closure | 1.19–1.45× | Preserve opaque `f` then `g`; handwritten cursor also differs |
| Closed access-policy stage fusion | 1.57–2.18× | Existing multi-module example, not a generic callback pipeline |
| Closed access-policy scalar replacement | 1.63–3.22× | Preserve all decision fields and the final tuple ABI |
| Eight-way ADT cases | 0.88–1.23× | Native function clauses are not a reliable improvement |
| Repeated record projections | 1.005× | BEAM already shares tag checks and field extraction |
| Nested constructor patterns | 0.82–1.15× | Smaller dispatch code is not a consistent timing win |
| Small let/captured arithmetic | 1.006× | BEAM already removes these wrappers |
| Closed constructor-to-projection chain | 2.62× | Real calls/temporary record can be removed for this pure fixture |

These are microbenchmark ranges, including regressions—not 10× results, additive
gains, confidence intervals or whole-application latency estimates. The last
constructor row still evaluates every original field expression in order.
Allocation bytes were not measured.

The report-only disassembler found:

- Generated eight-way dispatch and native body `case` have the same opcode
  counts, including one `select_val`. The emitter already uses native cases.
- Ten record projections over eight fields compile to one tag test and eight
  extractions in both variants. The small-let example has no calls, closures or
  tuple allocation in either variant.
- A named external function capture is a literal, not a new captured closure.
  `Make` and `Compose` do contain `make_fun3` with one and two captured registers;
  `Apply` contains `call_fun`. The inspector follows same-module static calls and
  closure bodies, including the generated private map cursor.
- Source remote tail calls can already use `call_ext_only`; qualification does
  not inherently defeat tail-call elimination.
- Native `|>` syntax and equivalent nested calls have the same opcode counts
  and call instructions. Optimize surviving work, not the pipe operator.

Three counterexamples constrain any implementation. A retained remote-call
closure observes newly loaded code while its local-call counterpart retains the
old callee. Replacing public body cases with function-head patterns changes
unmatched-input `CaseClauseError` into `FunctionClauseError`. Fusing two maps with
opaque callbacks changes both the callback tape and where a throw stops work.
The harness executes these observations; equal returned values alone are not
enough. Dafny does not prove the native callbacks pure.

Proposed production work must therefore be separate, conservative PRs: first
known immediate closure/application beta reduction with once-only ordered
argument/capture bindings; then bounded closed-body specialization with explicit
hot-code policy, recursion/SCC and code-growth limits; then fusion/scalar
replacement only for a proved closed effect-free stage graph. Keep generic
dynamic dispatch, validation, failure behavior and the public ABI as fallbacks.
Preserve first-match priority and ignored subtrees when considering nested
patterns; do not add case/getter/let rewrites that BEAM already performs.

```sh
nix develop --command python3 tests/check_call_patterns.py
nix develop --command python3 tools/benchmark_opportunities.py --inspect-beam \
  --families static_wrapper_chains per_element_composed_closure closed_chain_scalar_replacement
nix develop --command python3 tools/benchmark_opportunities.py --inspect-beam \
  --families native_case_dispatch record_projection_binding nested_constructor_patterns let_and_constructor_projection
```

The semantic gate is part of `tests/check.py`; it never asserts timings or BEAM
layout. `--inspect-beam` adds full instruction listings, opcode/guard/call/closure
summaries, reachable same-module bodies and the two-version hot-code observation.
It is optional and deliberately report-only. The complete catalog now contains
25 families; default check-only mode checked 348 exact cases and 39 semantic
observations without running timers or loading the disassembler/hot-code probe.

## Additional 10× opportunities — prototypes, not implemented passes

The preceding section measures changes already implemented in the backend.
This investigation instead compares current generated code at
`6a929dd5478132752f96bf1abc7c5c19c032fafd` against complete native Elixir
optimization prototypes. **These are potential improvements, not fifteen new
compiler features or end-to-end speedup guarantees.** Nine families use existing
example kernels; six use new representative, verified Dafny patterns that are
not claimed to be existing application hot spots.

The production audit found zero findings; Dafny reported `58 verified, 0 errors`.
Generated code and all native probes compiled with Elixir warnings-as-errors.
The harness checked 155 exact-result cases, including empty/singleton inputs,
negative and arbitrary-size integers, constructor tags, stable ties and domain
boundaries. It measured 74 nontrivial cases with seven fresh monitored processes
per variant, two warmups and separately calibrated repetition counts. Candidate
index construction, invariant computation and representation conversions are
included in its clock; input construction, compilation, startup and checks are
excluded. These local observations used Elixir 1.18.4 / OTP 28, six schedulers.

Each row below is a qualifying example, not the minimum improvement over all
inputs. Related call sites share one family: Eligible/Schedule are grouped, as
are Zeros/Backoff. Several families can share future cursor/builder machinery;
they are not additive, independent compiler passes.

| Area | Source scope | Size | Generated µs | Prototype µs | Speedup |
|---|---|---:|---:|---:|---:|
| State-carrying sequence traversal | existing | 2048 | 15875.462 | 49.105 | 323.30× |
| Lockstep traversal of two sequences | existing | 2048 | 39260.595 | 65.478 | 599.60× |
| Counted sequence construction | existing | 16 | 1.318 | 0.034 | 38.71× |
| Linked-ADT construction | existing | 2048 | 12092.152 | 68.512 | 176.50× |
| ADT-to-sequence collection | existing | 2048 | 11315.228 | 24.035 | 470.79× |
| Sorted prefix splice/insertion | existing | 2048 | 33949.711 | 75.017 | 452.56× |
| Pure sorting algorithm recognition | existing | 512 | 175646.928 | 59.957 | 2929.55× |
| Sequence inside a returned record | existing | 2048 | 54082.304 | 122.934 | 439.93× |
| Histogram/count-update fusion | existing | 2048 | 46252.353 | 316.509 | 146.13× |
| Repeated membership index | representative | 2048 | 12375.834 | 403.394 | 30.68× |
| Pure loop-invariant hoisting | representative | 2048 | 53795.173 | 69.737 | 771.40× |
| Identical recursive-call reuse | representative | 12 | 37.559 | 0.051 | 732.21× |
| Batched independent tuple updates | representative | 2048 | 4015.977 | 37.704 | 106.51× |
| Count-to-length algebraic identity | representative | 128 | 0.584 | 0.008 | 76.68× |
| Right-append reverse builder | representative | 2048 | 71587.080 | 21.788 | 3285.59× |

Most sizes are sequence lengths. The counted-construction row uses the existing
Zeros helper at 16 workers, within the real caller's 1–16 worker domain; recursive
call reuse uses a bounded exponential example of depth 12. Tiny length/count
operations are microbenchmarks, not application latency estimates.

**Non-wins and bounds matter.** Backoff has a real `count <= 32` contract: its
largest tested uncapped/capped cases improved only 6.62×/6.24×, so it is not counted
as a separate 10× win. Membership indexing improved only 3.30× at the smallest
tested size and reached 10× only at 2048. Some small update cases also missed 10×.
Large helper results are never extrapolated past a caller's bounded domain.

Reproduce the complete report, or just verify selected exact cases:

```sh
nix develop --command python3 tools/benchmark_opportunities.py
nix develop --command python3 tools/benchmark_opportunities.py \
  --check-only --families closed_form_length_fold
```

The JSON report retains every measured row, repetition counts, reductions and
environment, rather than only the examples above. The catalog at
`tools/opportunities/catalog.json` records exact source locations, proposed
changes, provenance, safety requirements and limits. Generated libraries and
BEAM files stay in temporary directories. Unknown family names fail explicitly;
check-only mode does not run timing trials.

Before any production optimization, a separate PR must implement conservative
AST matching and preserve the public tuple/ADT ABI, validation/errors, callback
order, captures and fallback behavior. CSE/hoisting require a closed effect-free
call graph, not an assumption that native or opaque callbacks are pure.
Sort/histogram recognition changes algorithm/evaluation order and needs its own
equivalence argument. These probes exercise valid source domains, not every
invalid foreign input; they are not proofs of translation or native correctness.
Allocation bytes and full application/service latency were not measured.

## What is proved

Dafny proves contracts about the **Dafny source**, assuming its preconditions and
the verifier's trusted toolchain. Differential tests provide finite evidence
about **translation into Elixir**. The emitter, runtime, Python oracle and test
bridges are not themselves formally proved correct.

Native Elixir functions, macros and host code are explicitly trusted when native
interop is enabled. Their purity, I/O, process behavior and contracts are not
proved by Dafny. Native callers must respect the documented value ABI and source
preconditions. Neither `nix develop` nor a successful test run turns native code
into a security sandbox; see the [native-code trust scope](nix.md#native-code-and-io-trust).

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
