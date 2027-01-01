# Same behavior, two implementations

These are three small applications implemented twice: once as handwritten Elixir,
and once as a verified Dafny model compiled to Elixir. All six are real,
dependency-free Mix projects. They expose the same `Sample.evaluate/1` API within
each pair, so you can compare complete results rather than just check that the
compiler produced a file.

| Pair | Handwritten project | Dafny project | What it exercises |
| --- | --- | --- | --- |
| Invoice pricing | [invoice/elixir](invoice/elixir) | [invoice/dafny](invoice/dafny) | Arbitrary-precision arithmetic, separate discount/tax rounding, conservation contracts |
| Batch admission | [batch_admission/elixir](batch_admission/elixir) | [batch_admission/dafny](batch_admission/dafny) | Ordered decisions, recursive datatypes/sequences, higher-order mapping, budget conservation |
| Workflow transitions | [workflow/elixir](workflow/elixir) | [workflow/dafny](workflow/dafny) | Cross-module calls, datatypes, pattern matching, attempt bounds and terminal-state rejection |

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

The shared [runner](runner.exs) only transports JSON; it contains no domain
algorithms. The shared ExUnit suite in each pair's `test/` directory is run against
each implementation separately. The Dafny-side Elixir adapters validate native
inputs and translate representations; the compiled model makes the decisions.
No external function contracts or verification bypasses are needed.

The normal CI gate includes these projects:

```sh
nix flake check --print-build-logs
```

## Work with an individual project

To generate all three Dafny libraries into the example projects, from the
repository root inside `nix develop`:

```sh
python3 tools/build_backend.py
for sample in invoice batch_admission workflow; do
  python3 tools/compile.py "examples/paired/$sample/dafny/model/Main.dfy" \
    --output "examples/paired/$sample/dafny/generated/model.ex"
done
```

Generated source and Mix build artifacts are ignored by Git. Handwritten projects
do not need this generation step. To build and test each project in place:

```sh
for sample in invoice batch_admission workflow; do
  for implementation in elixir dafny; do
    (cd "examples/paired/$sample/$implementation" && \
      mix compile --warnings-as-errors && mix test --warnings-as-errors --seed 0)
  done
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

All pairs ignore unknown extra object fields but reject missing fields, unknown
labels, negative/out-of-range values and wrong JSON types—including numeric
strings, floats and Booleans in integer positions. Malformed domain inputs return
`{"status":"error","reason":"invalid_invoice"}`, `invalid_batch` or
`invalid_workflow`, respectively. Syntax-invalid JSON itself is a transport error,
not a domain result.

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
