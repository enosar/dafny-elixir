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

Compilation runs audit, proof analysis, determinism checking and actual native
compilation. Structured compiler diagnostics are checked explicitly: warnings,
including undefined native bindings, fail publication. The wrapper has no
skip-verification option, and the backend rejects unverified/forced compilation.
Unsupported source must fail rather than produce an invented implementation.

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
in any argument position; other runtime arguments can carry changing state.
Commuted zero equality and the explicit slice upper bound `|xs|` also match.

The head may read `xs[0]` or `|xs|`, including inside captured closures, but may
not expose the whole current sequence or select another index/slice. Multiple
output heads, reversed concatenation and different guards retain the original
lowering. Helpers requiring more than 255 BEAM arguments also retain it.
Ghost arguments remain erased.

Structural filters/filter-maps also match this empty base followed by a
conditional whose retained branch prepends exactly one element to the same
unit-tail self call and whose discarded branch is just that call. Either
predicate polarity is supported. Predicate and mapped head may read only the
current head and remaining length from the sequence, including in closures;
the entire suffix must not escape even through a deferred closure. Both branch
calls advance the same unit tail; their other arguments may update differently.
Recursive function references in the predicate/head, binding/ghost-only guards,
nonunit or unequal tails and helper arity overflow retain ordinary lowering.
No function name has special meaning and no source algorithm or extern trust
policy is changed.

Updated runtime arguments may use the current head and remaining length, but
cannot expose the whole primary suffix or contain direct/first-class self
references. Such nonmatching updates retain ordinary lowering. Arguments to the
next call are evaluated once, left-to-right, using the old parameter bindings;
state updates are simultaneous, not sequential assignments.

For matches, the public function still accepts/returns tuple-backed sequences.
A private tail-recursive helper traverses the original tuple by index, evaluates
each head once in source order, accumulates a native list and converts once at
the end. This removes repeated tail-slice/concatenation copies without changing
the value ABI or relaxing checked runtime helpers. Callback exceptions/effects
are not hoisted, duplicated or reordered. This is not general loop/fold lowering,
automatic fusion, native algorithm substitution or a hot-code-upgrade protocol.

For filters the helper evaluates the predicate exactly once, then evaluates
the mapped head only in the retained branch. A fresh local head binding ensures
it runs **before** any changed recursive arguments, even though the private
accumulator parameter comes last. Only the selected branch's updates run;
failures prevent later arguments and iterations. The inverted shape swaps
branches without negating the predicate. Callback effects/exceptions and deferred
closure captures retain ordinary expression order; discarded heads are not eager.

The sequence regression gate checks values, callback order/failure, closures,
adjacent nonmatching forms and reductions scaling rather than elapsed-time limits:

```sh
nix develop --command python3 tests/check_sequences.py
nix develop --command python3 tests/check_filters.py
nix develop --command python3 tests/check_stateful.py
```

The filter gate verifies `examples/optimization/FilterKernels.dfy`, compares
independent expectations with the official Python backend and generated Elixir,
and exercises actual native callbacks, opt-in extern predicate/head calls and
exception traces, captured cursors, strict values, invalid inputs, nearby
nonmatches and the 253-argument fallback.
It also retains proof/type-failure publication checks. Fresh-process median
reductions at 128/512 elements guard selection (all/none), mapped/inverted
selection and existing map scaling with a loose 8x bound, never a time limit.
`tests/check.py`, and therefore `nix flake check`, runs these gates plus the
state-carrying cursor gate, which compares official-Python/native results and
exercises ordered updates, failures, deferred captures and fallback behavior.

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

## Profiler-driven generated workloads

`tools/profile_generated.py` audits, verifies and compiles all ten paired source
applications together, then runs their actual public adapters and the actual
generated eligibility helper in loops. There are no handwritten optimized
alternatives. At baseline `6a929dd5478132752f96bf1abc7c5c19c032fafd`, this produced
55,089 bytes / 2,155 lines of Elixir across 31 generated domain modules and
78 exported `df_` functions. Source verification reported 89 verified, zero
errors and zero audit findings; generated Elixir compiled with warnings-as-errors.
These are code-volume counts, not a claim that every export executes.

The baseline profiling suite executed 7,744 public application evaluations,
plus three 32-iteration eligibility workloads of 4,096 elements each. OTP
`eprof` recorded 179,591,290 calls. Application inputs are deterministic bounded
valid cases from the existing independent project oracles, including a larger
256-score ranking case. The JSON retains complete inputs/expected results,
corpus and generated-code hashes, all function-attribution rows and loop counts.

The profiles expose real copying costs: eligibility spent over 90% of its
instrumented attributed time in `tuple_to_list`/`list_to_tuple`. The ranking
application batch also spent 31.97% in `Enum.map_range` and 19.86% in the
runtime's small-window slice lambda. Those are separate remaining costs, not
speedups claimed for this change.

The eligibility cause was structural: `start + 1` prevented the old invariant-
argument filter matcher from selecting a cursor. The state-carrying map/filter
lowering now preserves those updates while traversing one immutable input tuple
and building one output tuple. It does not replace the source algorithm or
special-case the eligibility function's name.

Profiling and measurement run in **separate VMs**. `eprof` is worker-only
call-time instrumentation, not sampling, allocation-byte accounting or an
unprofiled speedup clock. Measurements use seven fresh monitored workers, two
warmups and calibrated repetitions. Independent full outputs are checked before
and after loops. Startup, compilation, input creation and checks are outside
the measured loop; native adapter conversions remain inside public operations.
There are no elapsed-time CI thresholds.

```sh
git worktree add --detach ../dafny-elixir-profile-base \
  6a929dd5478132752f96bf1abc7c5c19c032fafd
nix develop --command python3 tools/profile_generated.py \
  --repository ../dafny-elixir-profile-base --label baseline
nix develop --command python3 tools/profile_generated.py --label candidate
git worktree remove ../dafny-elixir-profile-base
```

Select `--mode profile` or `--mode measure` to run only that phase, or
`--workloads eligibility ranked_selection` to select workloads. The invoking
worktree supplies the common harness/oracles even with `--repository`, so
baseline and candidate share the same input fingerprint.

As with the existing private map/filter helpers, an active optimized traversal
continues in its compiled kernel version. Per-recursive-call public hot-code
replacement, stack shape and tracing are not preserved protocols. Public entry
names and cross-module dispatch remain unchanged; deploying mixed versions while
a traversal is active requires a separate upgrade policy.

### Measured state-carrying cursor results

The final candidate used the same corpus hash and unchanged Dafny application
algorithms as the baseline above. These are unprofiled median microseconds per
operation, not ratios of instrumented `eprof` times:

| Actual generated operation | Before µs | After µs | Speedup |
|---|---:|---:|---:|
| Eligible, all kept, 128 scores | 192.977 | 3.891 | 49.59× |
| Eligible, all kept, 512 scores | 1915.113 | 18.874 | 101.47× |
| Eligible, all kept, 2048 scores | 33301.544 | 81.971 | 406.26× |
| Eligible, all kept, 4096 scores | 170062.595 | 253.321 | 671.33× |
| Eligible, half kept, 4096 scores | 91139.897 | 105.861 | 860.94× |
| Eligible, none kept, 4096 scores | 66975.893 | 48.645 | 1376.83× |
| Inventory public adapter, 12-input batch | 4330.584 | 2824.103 | 1.53× |
| Ranking public adapter, 13-input batch | 64088.618 | 62277.504 | 1.03× |
| Access policy public adapter, 12-input batch | 372.007 | 373.324 | 0.996× |
| Telemetry public adapter, 12-input batch | 199.833 | 205.701 | 0.971× |

These are machine/workload-specific observations, not universal gains or
confidence intervals. The other six public application batches ranged from
1.01× to 1.09×; those small changes are not attributed to this pass. The ranking
pipeline is still dominated by ordinary insertion/slicing work. A helper's large
speedup must not be extrapolated to full application latency.

For 32 all-kept 4096-score profile iterations, tuple conversion calls fell from
653,184 to **32 output conversions**, with no traced `seq_slice` or `seq_concat`
calls in the optimized eligibility traversal. Full app profiling still includes
other copying paths. The new inventory `Decode` cursor retains slicing of its
separately advancing quantity sequence; it does not claim lockstep multi-cursor
lowering. Allocation bytes and peak memory were not measured.

The first implementation unnecessarily changed invariant-argument helper
instruction order. An access-policy timing warning prompted an alternating
baseline/candidate control and a BEAM comparison; opcode counts matched but
register/GC liveness and instruction order differed. The final emitter retains
the original invariant path and binds a head only when state arguments change.
The three access-policy map helper instruction streams then matched baseline
exactly apart from line metadata. This was a report-only experiment, not a
permanent code-shape test.

`tests/check_stateful.py` passed 222 independent expected/official-Python/native
comparisons, callback/update/failure and deferred-capture checks, unsafe-shape
fallbacks, 252/253-runtime-argument boundaries and four negative publication
checks. Existing sequence and filter gates also passed. The canonical gate
includes these behavioral checks, not profiler percentages or speedup thresholds.

## Call-heavy factory application experiment

`examples/optimization/call_heavy/Main.dfy` adds eight modules and 89 exported
functions: shared higher-order factories, four distinct twelve-stage lanes,
datatype-based routing, context/packet records and two retained processing
passes plus summaries. Both passes execute the lane stages; the example does
not inflate its function count with unused copies.

The explicit `--workloads call_heavy` profiler workload compiles these sources
alongside all ten paired applications. Against generator
`2277866f0244bd9ffc5cf1116cb85ad58e4f231a`, the combined library contained
94,298 bytes / 3,900 lines and 167 exported `df_` functions. Dafny reported
101 verified, zero errors and zero audit findings. Empty inputs, negative
positions and arbitrary-size signed values have untimed exact checks; timed
inputs use 128/512/2048 elements. Independent closed-form Python lane equations
check both complete intermediate sequences and the summary.

Eight profiled 2048-element runs recorded 2,662,634 calls. Literal-lambda maker
exports accounted for 598,016 calls and 15.17% of instrumented self attribution;
the full factory module, including required arithmetic/callback bodies,
accounted for 33.26%. That entire fraction is not removable overhead.

The generator now recognizes immediately applied, resolved factory calls whose
body is a literal lambda. It binds every non-ghost creator input first, then every
application input, once and left-to-right, even when unused. It emits the lambda
body in a fresh variable environment with caller cursor contexts suspended;
bindings and cursor contexts are restored after code generation. Opaque
callbacks inside the body retain their order and may still throw or raise.
This is bounded factory beta reduction, not general function inlining or an
assumption that arbitrary creators are pure.

Unknown/dynamic factories, native extern overrides, nonliteral creator bodies,
active recursive expansions and budget overflow retain ordinary invocation.
Bodies containing another lambda also retain their original maker: relocating
an escaping lambda could change native function identity. Passing through an
already captured function preserves that exact callable. The expansion limit
is eight distinct active factories and 256 body-node/input units per source
function; recursive/deep/branching factories keep working through fallbacks.
Public maker definitions and arities remain available for native/escaping use.

Separate untraced VMs, seven fresh monitored workers and the existing warmup/
calibration protocol produced these full two-pass pipeline measurements:

| Input elements | Before µs | After µs | Speedup |
|---|---:|---:|---:|
| 128 | 205.421 | 99.137 | 2.07× |
| 512 | 770.323 | 354.607 | 2.17× |
| 2048 | 2376.863 | 2070.482 | 1.15× |

The same profile fell to 1,777,898 calls, with 155,648 maker-export calls left
for ordinary/escaping paths. The final combined source was 98,819 bytes /
4,471 lines. Raw samples vary substantially, particularly at 2048 elements;
these medians are observations, not confidence intervals, universal 2× gains
or ratios of profiler times. Allocation bytes were not measured. Named stage
calls, dynamic Apply wrappers, arithmetic and record operations still survive.

```sh
git worktree add --detach ../dafny-elixir-call-base \
  2277866f0244bd9ffc5cf1116cb85ad58e4f231a
nix develop --command python3 tools/profile_generated.py \
  --repository ../dafny-elixir-call-base --label baseline --workloads call_heavy
nix develop --command python3 tools/profile_generated.py \
  --label candidate --workloads call_heavy
nix develop --command python3 tests/check_factory_apply.py
git worktree remove ../dafny-elixir-call-base
```

The invoking checkout supplies the exercise and common oracle even when the
baseline repository predates them. The original default `all` workload/corpus
selection is unchanged. Canonical CI also compiles the exercise and compares
small routing/signed/bignum cases with the official Python backend. The factory
gate additionally checks creator/application/body callback order, failures,
unused arguments, ghost erasure, lexical shadowing, native callable identity,
cursor hygiene, explicit native overrides, recursion/depth limits and failed
publication. It never asserts instruction layout or timing.

Inlining uses the source factory definition from the compiled unit. Independently
hot-loading a replacement factory without its callers no longer replaces those
optimized call sites; deploy/reload the compiled unit consistently. Public native
maker calls still dispatch normally. Trace counts and stack frames are not stable
contracts. The comparison assumes one fixed source program, not mixed-version
hot-code equivalence.

## Native collection representations and recursion

The public data ABI is deliberate: Dafny sequences are immutable tuples,
inductive datatypes are tagged tuples, and recognized sequence traversals use
private native list builders. Native lists/maps/keyword lists are available at
explicit Elixir boundaries; **Dafny map/set types are not lowered**. JSON schema
maps and the small operation lookup maps in adapters are not generated domain
indexes. Replacing tagged records with maps or sequences with lists would change
constructor identity, ordering, indexing, equality and every native caller.
Keyword lists also retain order/duplicate-key semantics that ordinary maps do not.

`--workloads collections` profiles actual generated concat/window/membership/
reverse exports and the existing `BatchAdmission.Flags` linked-datatype collector.
`--workloads collections_native` is a separately labeled representation study,
not a compiler optimization claim. Both reuse the exact-output and separate
profiling/untraced measurement engine. The native study includes sizes 32 and 33
around BEAM's small-map boundary, but that boundary alone predicts no speedup.

At generator `afc69b105e37e7dd199b4ed9308a04099547054b`, these local seven-worker
medians show why each operation needs its own representation decision:

| Native study operation | Representation/path | Median µs |
|---|---|---:|
| Five known-position reads, 2048 values | Tuple + checked indexing | 0.128 |
| Five known-position reads, 2048 values | List + `Enum.at` | 13.056 |
| Five known-position reads, 2048 values | Map + `Map.fetch!` | 0.174 |
| Build 2048 values and return ordered tuple | List cons/reverse/materialize | 58.750 |
| Build 2048 values and return ordered tuple | Incremental tuple growth | 2079.522 |
| Build 2048 values and return ordered tuple | Map put/ordered materialize | 737.275 |
| 32 ordered membership queries, 2048 members | Generated sequence scan | 190.536 |
| 32 ordered membership queries, 2048 members | Fresh MapSet/indexed queries | 359.913 |

Read-only structures are prepared outside their clocks. Builder rows include
all accumulation and ordered tuple materialization. The MapSet row includes
fresh index construction and tuple-to-list conversion on **every** invocation;
it lost to scanning on this dataset. There is no hidden persistent cache. These
are valid integer-domain representation probes, not new Dafny map support,
allocation-byte measurements or application-wide latency estimates.

The recursive collector profile exposed a concrete generated-code problem:
32 calls to actual `BatchAdmission.Flags` over 2048 linked nodes made 131,008
`tuple_to_list` and 65,504 `list_to_tuple` calls, accounting for 91.19% of
instrumented self attribution. The ADT tail itself is a cheap tuple-field
reference; repeatedly concatenating singleton output tuples is the quadratic
work. The datatype-to-sequence lowering targets that construction while retaining
the actual input nodes and public tuple result.

Other measured opportunities remain separate: ranking's insertion/suffix copying
must retain stable tie order; ordinary recursive reverse still copies; singleton
concat could use native tuple BIF fast paths; repeated membership only warrants an
index when its build cost amortizes. Adapter validation/conversion fusion must not
run generated policy on invalid input or reorder callbacks. Fixed-size schema
maps and the three-entry command lookup have no demonstrated indexing problem.

```sh
nix develop --command python3 tools/profile_generated.py --workloads collections
nix develop --command python3 tools/profile_generated.py --workloads collections_native
```

### Datatype collector lowering

The matcher in `DatatypeRecursion.cs` recognizes a runtime match on an inductive
datatype argument, with `[]` terminals and `[head] + self(nextField, ...)` steps.
It follows exact constructor-field aliases introduced by Dafny's match flattening;
their original let scopes are emitted, not substituted into callback expressions.
Other arguments may change and may inspect/capture the actual current node.
Each head is bound once before recursive arguments are evaluated in source order.
Only the selected clause runs. The private tail-recursive kernel accumulates
native cons cells and reverses/materializes one public tuple on termination.
No arbitrary recursive call is redirected to an accumulator entry point.

Multihead output, reversed concatenation, indirect next-node transformations,
extra-work lets and self calls inside heads/updated arguments fall back to ordinary
emission. Ghost fields/formals remain erased. Public runtime arity 254 fits one
extra accumulator argument; arity 255 retains ordinary emission.

| Actual generated operation | Before µs | After µs | Observed ratio |
|---|---:|---:|---:|
| `Flags`, 128 linked nodes | 79.739 | 1.852 | 43.05× |
| `Flags`, 512 linked nodes | 1060.140 | 9.449 | 112.19× |
| `Flags`, 2048 linked nodes | 15186.555 | 31.011 | 489.71× |
| Whole `Sample.evaluate/1` batch, 12 inputs / 452 elements | 723.139 | 355.353 | 2.03× |
| Untargeted recursive reverse, 2048 values | 103285.844 | 133076.070 | 0.78×; not improved |

The before compiler is the revision above; the after compiler adds this lowering.
Both runs use the invoking worktree's same profiler/corpus. Collection corpus
SHA-256 is `c8c142935e7814dda1829057ed967a3b259c3b53cdaa84d8af6dc2f3ecb29a1b`;
whole-application corpus is
`2c45d3b7dacf8b846fe9e15dbb3192df9e5b72353b7dad726b46428662700839`.
Generated collection source changes from 57,807 bytes / 2340 lines to
58,459 bytes / 2374 lines. The profile's 32 direct `Flags` invocations now make
zero tuple-to-list/concat calls and only 32 list-to-tuple calls, versus
131,008/65,536/65,504 before. Median per-call reductions at 2048 nodes fall from
96,425 to 2160. Whole-application reductions fall only 7.41%; `Admit` still copies
sequence suffixes. **The 490× collector result is not a 490× application claim.**
Untargeted/native control timings vary materially; the reverse control is slower
in this run. These are local observations, not universal latency guarantees or
evidence that any untargeted primitive improved.

`tests/check_datatype_collectors.py` compares 83 independent expected results
with official Dafny Python and native Elixir results. Native checks cover
constructor/ghost ABI, generic and arbitrary-integer values, selected/early-stop
clauses, opaque callback order, old-state/current-node identity, deferred/reused
closures, malformed tags/arities/tails, exceptions/throws and ordinary fallback
effects (including extra-work lets and recursive state arguments). It also checks
254/255-argument boundaries, four false-contract/unsupported-publication failures,
and direct-native-ADT reductions: 2315 at 128 nodes versus 9201 at 512, with
16 invocations and nine fresh workers per size. Input-chain construction is
outside that reductions interval. Neither wall-clock thresholds nor generated
source layout are permanent test assertions.

Like the existing sequence/factory kernels, this optimization assumes one fixed
compiled unit. Independently replacing the public recursive function between
nodes, or observing exact per-node public trace/stack shape, is not an equivalence
guarantee. Public values, call order, returned functions and ordinary error classes
remain the tested boundary; source verification is not a proof of the compiler.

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
