# Same behavior, two implementations

These are ten small decision libraries implemented twice: once as handwritten
Elixir, and once as a verified Dafny model compiled to Elixir. All twenty are real,
dependency-free Mix projects. They expose the same `Sample.evaluate/1` API within
each pair, so you can compare complete results rather than just check that the
compiler produced a file.

| Pair | Handwritten project | Dafny project | What it exercises |
| --- | --- | --- | --- |
| Invoice pricing | [invoice/elixir](invoice/elixir) | [invoice/dafny](invoice/dafny) | Arbitrary-precision arithmetic, separate discount/tax rounding, conservation contracts |
| Batch admission | [batch_admission/elixir](batch_admission/elixir) | [batch_admission/dafny](batch_admission/dafny) | Ordered decisions, recursive datatypes/sequences, higher-order mapping, budget conservation |
| Workflow transitions | [workflow/elixir](workflow/elixir) | [workflow/dafny](workflow/dafny) | Cross-module calls, datatypes, pattern matching, attempt bounds and terminal-state rejection |
| Inventory reservation | [inventory_reservation/elixir](inventory_reservation/elixir) | [inventory_reservation/dafny](inventory_reservation/dafny) | Reserve/release/ship command chains, cross-module state transitions, conservation and snapshots |
| Ledger commands | [ledger_commands/elixir](ledger_commands/elixir) | [ledger_commands/dafny](ledger_commands/dafny) | Credit/debit/freeze/recovery chains, rejection reasons and immutable history |
| Retry scheduling | [retry_schedule/elixir](retry_schedule/elixir) | [retry_schedule/dafny](retry_schedule/dafny) | Backoff → deadline → outcome stages, capped arithmetic and early-success termination |
| Telemetry pipeline | [telemetry_pipeline/elixir](telemetry_pipeline/elixir) | [telemetry_pipeline/dafny](telemetry_pipeline/dafny) | Calibration → filtering → aggregation, cross-module higher-order functions and closures |
| Access policy | [access_policy/elixir](access_policy/elixir) | [access_policy/dafny](access_policy/dafny) | Role → account → lock checks, denial precedence and permission monotonicity |
| Ranked selection | [ranked_selection/elixir](ranked_selection/elixir) | [ranked_selection/dafny](ranked_selection/dafny) | Filter → stable sort → prefix selection, datatypes and order-sensitive ties |
| Round-robin routing | [round_robin/elixir](round_robin/elixir) | [round_robin/dafny](round_robin/dafny) | Assignment → load/report stages, modulo rollover and duplicate job preservation |

These are pure decision libraries, not HTTP services, database integrations or
complete orchestrators. Each project deliberately uses the module name `Sample`;
run the projects separately, not together in a single BEAM VM.

## Run the comparison

From the repository root:

```sh
nix develop
python3 tests/check_projects.py
```

The script builds the backend once, copies the projects into temporary directories,
verifies and audits every Dafny source unit, compiles native Elixir, and runs both
Mix acceptance suites in each pair. It sends the same deterministic JSON inputs
to both projects and checks each complete response against independent Python
expectations. Booleans and integers remain distinct in the comparison.

The cases include normal results, malformed inputs, integer/type boundaries,
rounding, integers larger than machine words, every workflow state/event
combination, and small ordered batches enumerated exhaustively over a bounded
cost/budget domain. Workflow acceptance tests also feed returned states into
multi-step retry/success/cancellation scenarios.

The additional projects check intermediate pipeline values and command histories,
not just terminal totals: reversed commands, rejection followed by recovery,
stable ranking ties, filtering before aggregation, permission-denial precedence
and round-robin rollover all have observable consequences.

The shared [runner](runner.exs) only transports JSON; it contains no domain
algorithms. The shared ExUnit suite in each pair's `test/` directory is run against
each implementation separately. The Dafny-side Elixir adapters validate native
inputs and translate representations; the compiled model makes the decisions.
No external function contracts or verification bypasses are needed.

To run selected pairs without executing the entire matrix:

```sh
python3 tests/check_projects.py --project telemetry_pipeline --project ledger_commands
```

The normal CI gate includes these projects:

```sh
nix flake check --print-build-logs
```

## Native Elixir feature stress

The same comparison command also exercises every project through five native
feature hosts, using additional deterministic adversarial and larger inputs.
Each mode must return every complete domain result unchanged:

| Mode | Native features and behavior checked |
| --- | --- |
| `capture_pipe` | Named captures, nested closures and functional composition |
| `lazy_stream` | Lazy Stream pipelines, chunking/comprehensions and exactly-once evaluation |
| `protocol_macro` | Request structs, protocol dispatch and hygienic single-evaluation macros |
| `tasks` | Bounded unordered concurrent evaluation and explicit worker-failure isolation |
| `supervised_restart` | Stateful GenServer calls, explicit supervised child termination/restart and counter reset |

The test host is compiled into temporary project copies with warnings as errors.
It does not replace either implementation's domain algorithms. Independent
reference results check malformed inputs as well as valid cases; keyed receipts
prevent unordered tasks from being compared to the wrong request.

Host wall times include VM startup and all modes. They are observations, not a
benchmark or a throughput/latency guarantee, and no timing threshold gates CI.
These tests do not turn native macros, protocols, processes or supervision into
generated/proved Dafny features.

## Work with an individual project

To generate all ten Dafny libraries into the example projects, from the
repository root inside `nix develop`:

```sh
python3 tools/build_backend.py
for model in examples/paired/*/dafny/model/Main.dfy; do
  python3 tools/compile.py "$model" \
    --output "${model%/model/Main.dfy}/generated/model.ex"
done
```

Generated source and Mix build artifacts are ignored by Git. Handwritten projects
do not need this generation step. To build and test each project in place:

```sh
for project in examples/paired/*/elixir examples/paired/*/dafny; do
  (cd "$project" && \
    mix compile --warnings-as-errors && mix test --warnings-as-errors --seed 0)
done
```

For example, after building the batch projects:

```sh
printf '%s\n' '{"id":"demo","input":{"budget":6,"costs":[8,3,5,2,1]}}' | \
  (cd examples/paired/batch_admission/elixir && mix run --no-compile ../../runner.exs)
printf '%s\n' '{"id":"demo","input":{"budget":6,"costs":[8,3,5,2,1]}}' | \
  (cd examples/paired/batch_admission/dafny && mix run --no-compile ../../runner.exs)
```

Both responses contain this value (JSON object key order is not significant):

```json
{"status":"ok","remaining":0,"accepted":[false,true,false,true,true]}
```

## What the `|>` chains exercise

The [telemetry adapter](telemetry_pipeline/dafny/lib/sample.ex) feeds native data
through three different generated modules:

```elixir
values
|> List.to_tuple()
|> DafnyElixir.M_TelemetryCalibration.df_Calibrate(offset, scale)
|> DafnyElixir.M_TelemetryFiltering.df_Filter(threshold)
|> DafnyElixir.M_TelemetrySummary.df_Summarize()
```

Calibration itself calls a generated generic map in another source module with
a closure capturing offset and scale. The other pipelines exercise stateful
command folds over immutable data, stable ranking, permission attenuation and
early-stop retry plans. Their result records retain intermediate observations,
so swapping stages or discarding state can change an asserted result.

These are real Elixir host pipes through generated functions. Dafny expresses
its own composition with ordinary cross-module function calls; this does not add
a pipe operator to Dafny or claim that the compiler pretty-prints all calls as
`|>`. The source files are linked, verified and audited as one compilation unit,
not independently compiled binary modules. No external contract opt-in is used.

## The rules being compared

### Invoice pricing

Inputs are integer minor-unit `unit_price`, `quantity`, `discount_bps` and `tax_bps`.
Price and quantity must be nonnegative; both basis-point rates must be between
zero and 10,000 inclusive. Calculate subtotal, floor the discount, subtract it,
then floor the tax on that net amount. Never combine the two rounding steps or
use floating point. The result names `subtotal`, `discount`, `net`, `tax` and
`total`, with `status: "ok"`.

The model proves nonnegative amounts, bounded discount/tax, the floor bounds and
subtotal/total conservation. This is a deliberately specified pricing policy,
not a claim about jurisdiction-specific tax rules.

### Ordered batch admission

Inputs are a nonnegative integer `budget` and a list of nonnegative integer
`costs`. Consider each item in original order. Accept it if it fits, then deduct
its cost. Skip an oversized item and continue; do not sort the list or stop early.
A zero-cost item fits even when no budget remains. The result includes a Boolean
`accepted` flag for every item and the final `remaining` budget.

The model proves the exact per-item policy, preservation of item order/cardinality,
budget conservation and a nonnegative remainder. Its internal decision datatype
is recursive; a generic higher-order map encodes flags at the native boundary.

### Workflow transitions

Inputs are `state`, `event`, `attempt` and `max_attempts`. Known states are
`queued`, `running`, `succeeded`, `failed` and `cancelled`; known events are
`start`, `succeed`, `fail`, `retry` and `cancel`. Integer counters satisfy
`0 <= attempt <= max_attempts`; zero maximum is allowed. No additional
state/counter consistency condition is assumed by this small model.

- `queued` + `start` enters `running` and increments the attempt, if one remains.
- `running` + `succeed` enters `succeeded`; `running` + `fail` enters `failed`.
- `failed` + `retry` returns to `queued` without incrementing the attempt, if
  another attempt remains. A later `start` consumes that attempt.
- Any nonterminal state can be cancelled.
- Terminal states reject all known events with `terminal` before any other rule.
  Exhausted starts/retries use `attempts_exhausted`; other forbidden combinations
  use `invalid_transition`. Rejection never changes state or attempt.

Well-formed responses include `status: "ok"`, `accepted`, `state`, `attempt` and
`reason`; accepted transitions use reason `ok`. The imported Dafny policy proves
positive admission conditions, attempt bounds, rejection immutability and terminal
rejection. The integer-code entry point and native adapters only bridge labels.

### Inventory reservation

Input `stock` is nonnegative and `commands` contains `{op, quantity}` objects;
`op` is `reserve`, `release` or `ship` and quantity is nonnegative. Reservation
moves available stock to reserved; release moves reserved back to available;
shipping moves reserved to shipped. Insufficient stock rejects only that command
without changing state; later commands still run. Zero-quantity commands succeed.
Every result includes acceptance flags and all three counters after every command.
The model preserves `available + reserved + shipped == stock`.

### Ledger commands

Input `balance` is nonnegative, `frozen` is Boolean and `commands` contains
`{op, amount}` objects. Credit/debit require a nonnegative amount; freeze/unfreeze
require amount zero. Frozen accounts reject credits/debits before checking funds.
Unfrozen debits cannot overdraw. Freeze/unfreeze are accepted even if already in
that state. Processing continues after rejection, exposing final state, reasons
and a `[balance, frozen]` snapshot after every command.

### Retry scheduling

Generate `max_attempts` delays `min(cap, base_delay * 2^index)`, then accumulate
absolute times starting from `elapsed`. Keep the prefix no later than `deadline`.
Pair that plan with Boolean `outcomes`, attempting until the first success
inclusive or until the plan/outcomes run out. Results expose delays, schedule,
actual attempts and success. All numeric parameters are nonnegative and the
explicit policy domain limits `max_attempts` to 0–32; outcomes may be longer.
Zero delays are allowed, but an elapsed time already past the deadline cannot
schedule an attempt.

### Telemetry pipeline

For integer `values`, calibrate each as `(value + offset) * scale`, retain values
whose absolute magnitude is at least nonnegative `threshold`, then calculate
count, sum, minimum and maximum. Empty minimum/maximum are explicitly zero.
Signed offset/scale and arbitrary-precision values are supported. Calibrated,
retained and aggregate outputs expose stage ordering instead of hiding it.

### Access policy

For commands `read`, `write` and `delete`, first calculate grants for `role`
(`viewer`, `operator`, `admin`), then apply Boolean `enabled`, then Boolean
`resource_locked`/`owner`. Everyone may read; operators/admins may write; only
admins may delete. Disabled accounts deny everything. Locks deny non-read
commands unless owner, but cannot restore an earlier denial. Final reasons have
precedence `disabled`, `role`, `locked`, `ok`; all stage permission arrays are
returned, so reordered checks cannot silently pass.

### Ranked selection

Tag every integer score with its original index, retain `score >= threshold`,
sort descending by score with original-index order for ties, then take up to
nonnegative `limit`. Results expose eligible, ranked and selected `[index, score]`
pairs. The generated implementation performs the sorting; its adapter does not
delegate the algorithm to native `Enum.sort`.

### Round-robin routing

Assign integer `jobs` in original order to worker `(start + index) % workers`,
then report assignment pairs, per-worker loads and the next worker. Duplicate
and negative job IDs remain intact. The explicit pool domain is 1–16 workers
with `0 <= start < workers`. Empty input preserves the starting worker.

All pairs ignore unknown extra object fields but reject missing fields, unknown
labels, parameters outside their declared ranges and wrong JSON types—including numeric
strings, floats and Booleans in integer positions. Malformed domain inputs return
`{"status":"error","reason":"invalid_invoice"}`, `invalid_batch`,
`invalid_workflow`, or `invalid_<directory_name>` for the seven additional pairs.
Syntax-invalid JSON itself is a transport error, not a domain result.

## What passing means

Passing establishes agreement on the tested inputs among handwritten Elixir,
Dafny-generated Elixir and independent expected results. The Dafny proofs cover
all typed model inputs satisfying their preconditions; native validation and
representation conversion are exercised by tests, not proved by those contracts.

This does **not** formally prove compiler correctness, Elixir equivalence, JSON
adapter correctness, persistence, concurrency or external side effects. Both
implementations could still share a misunderstanding of a real application's
requirements. Read the [language support guide](../../docs/elixir-support.md)
before treating these examples as evidence for other Dafny or Elixir features.
