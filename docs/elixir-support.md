# Elixir language support

This guide answers three different questions: what Dafny can currently generate,
what can be used in a native Elixir host, and what is likely to be added. They are
not interchangeable. Elixir itself supports much more than this compiler does.

**Current published baseline:** the pure-function experiment. The approved next
release adds a structural quoted-AST generator, multi-file linking, higher-order
functions and explicit native interoperability. Those changes are still planned
here, not counted as supported until their execution checks pass.

## Reading the tables

- **Generated** means the compiler emits it for supported Dafny source.
- **Native only** means it belongs in handwritten Elixir. This is not a claim
  that the compiler generates or verifies it, nor that every integration is tested.
- **Planned now** means it belongs to the approved staged release.
- **Likely later** is an engineering assessment, not a commitment or delivery date.
- **Not planned** means there is no current reason to add that particular mapping;
  the justification is part of the decision, not a missing implementation hidden
  behind a success result.

The longer-term source-language target is in [Dafny compatibility](dafny-compatibility.md).
A full Dafny backend would not need to emit every Elixir construct: several native
forms express the same computation, and some have no Dafny counterpart at all.

## Values and data

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| Arbitrary-precision integers and booleans | Generated | Keep | These directly match Dafny integer/boolean values without narrowing or truthiness changes. |
| Atoms | Generated constructor tags | Keep compile-time tags; no arbitrary runtime atom creation | Source declarations provide a finite set of names. Turning external strings into atoms would introduce an unrelated VM-lifetime resource risk. |
| Floats | Native only | No mapping from Dafny `real` to float; exact rationals likely later | Dafny reals use exact mathematical arithmetic. Floating-point rounding would invalidate that meaning. A native float adapter must be explicitly trusted. |
| UTF-8 binaries, strings, charlists and Unicode characters | Native only | Character/string support likely later | Byte indexes, Unicode scalar indexes and Dafny character sequences differ. A representation and conversion policy must come before support claims. |
| Elixir lists and cons patterns | Native only; Dafny sequences use tuples | Native adapters planned now; no silent representation change | Existing generated sequence indexing and equality rely on the tuple ABI. List conversion should be explicit at the boundary. |
| Tuples | Generated for sequences and datatype values | Keep; native AST tuple forms planned now | A Dafny tuple type is a separate source feature, not automatically supported because the runtime uses Elixir tuples. |
| Maps, keyword lists and map patterns | Native only | Native AST forms planned now; Dafny maps likely later | Mathematical map equality, keys, updates and iteration need their own checked semantics. Keyword lists are Elixir API conventions, not Dafny maps. |
| Structs and struct patterns | Native only | Native AST forms planned now; generated structs not currently planned | Tagged tuples already preserve constructor identity. Replacing them with structs would change the ABI without yet adding a source-language guarantee. Native wrappers may use structs. |
| Bitstrings, binary matching and segment modifiers | Native only | Native AST forms planned now; packing APIs remain interop | Bit-level layout, byte order and binary protocol matching are not implied by a Dafny integer or sequence. Dafny bitvectors are a separate later source feature. |
| Sigils, regexes, interpolation and heredocs | Native only | Native AST representation planned now; dedicated Dafny syntax not planned | These are Elixir syntax/macros. Dafny source does not contain sigils or interpolation; adapters can expose specific operations with explicit contracts. |

## Modules and functions

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| `defmodule` and public functions | Generated | Keep | Each supported Dafny module/function has a stable native module/function name. |
| Named, nested and default modules | Generated within one Dafny source | Multi-file units planned now | Cross-file resolution must follow Dafny's resolved symbols, not guessed text names. |
| Cross-module calls, qualification and aliases | Generated for a single source unit | Includes and multiple root files planned now | All declarations must be linked and audited together. Independent precompiled Dafny-library linking is a different, later problem. |
| Ordinary and mutual recursion | Ordinary recursion generated | Cross-file recursive calls planned now | Dafny checks termination for accepted source; module placement must not change call targets or argument order. Resource exhaustion is not ruled out by a termination proof. |
| Anonymous `fn`, closures and function values | Not generated | Planned now | Dafny arrow types, lambdas and applications have direct native counterparts, provided lexical binding, captured values and arity are preserved. |
| Function captures and dynamic function invocation | Not generated | Planned now | A resolved named function can become a native callable. Arbitrary dynamically named modules/functions are not the same feature. |
| Multiple clauses, pattern matching and pins | `case` patterns generated for datatypes | Full native AST forms planned now | Clause order and binding identity matter. Dafny matching can use `case` without turning every function into a multi-clause definition. |
| Guards | Native only | Native AST forms planned now; do not turn `requires` into guards | Dafny preconditions are proof assumptions. Adding native guards would be a separate runtime API/error-policy choice, not automatic contract enforcement. |
| Default arguments and generated arities | No Elixir defaults emitted | Native AST forms planned now; optional wrapper APIs later | Dafny resolves its own calls. Extra native arities would need collision checks and a defined default/precondition policy. |
| Private functions and delegation | No private/delegate syntax emitted | Native AST forms planned now; emit only if useful | Fully qualified public generated calls already work. `defp` or `defdelegate` is not necessary for source correctness. |
| Quoted or punctuation-bearing names | Restricted in the original emitter | Planned now through atom-safe AST | Names should be preserved rather than lossy-renamed into collisions or interpolated into source strings. |
| Native Elixir/Erlang calls | Rejected as Dafny externs | Explicit opt-in planned now | External contracts, argument representation, exceptions and purity are trusted assumptions, not verified implementations. Adapters must make conversions explicit. |
| Pipelines and `then`/`tap` style APIs | Native only | No dedicated code-generation requirement | Explicit calls express the same computation. Choosing pipeline syntax is an idiomatic formatting decision, not a language-support milestone. |

## Control flow and matching

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| `if`, `case` and short-circuit boolean operations | Generated | Keep | Branch selection and lazy evaluation preserve well-formedness checks such as avoiding division by zero. Dafny booleans do not use Elixir's general truthiness rules. |
| `unless`, `cond` and `with` | Native only | Native AST forms planned now; dedicated lowering only when useful | Existing conditional/match forms can represent supported Dafny computations. These native spellings do not by themselves add Dafny source semantics. |
| Match assignment, rebinding and lexical scopes | Internal bindings generated | Full AST/hygiene checks planned now | Elixir rebinding is not a mutable Dafny variable store. Each source binding needs an identity; same-spelled variables must not capture one another. |
| Comprehensions, generators, filters and `reduce` | Native only | Native AST forms planned now; finite Dafny comprehensions likely later | Source bounds, evaluation order and collection semantics must be specified. The compiler must not assume an unbounded mathematical domain is enumerable. |
| `Enum` and `Stream` | Native only | Explicit native adapters planned now | These libraries use native Enumerable values and laziness. A tuple-backed Dafny sequence cannot silently be treated as a native list or stream. |
| Exceptions, `raise`, `try`, `rescue`, `catch` and `after` | Runtime domain errors exist; no Dafny exception lowering | Native AST forms planned now | Native exceptions and cleanup must be tested at the boundary. Catching an error and returning an invented Dafny success value would be wrong. |
| `throw` and `exit` | Native only | Interop only unless a source lowering needs them | Control-transfer signals and process exits have different meanings. They should not appear as accidental substitutes for source return values. |
| Imperative loops and mutable variables | Not supported as Dafny source | Likely later with a defined state/control-flow model | BEAM values are immutable. A faithful lowering must preserve loop state, early returns, breaks and simultaneous assignments. Syntax generation alone does not do that. |
| `send`, `receive`, selective matching and `after` timeouts | Native only | Native AST/host tests planned now; no automatic actor lowering | A sequential Dafny function does not specify mailbox order, process ownership or a timeout policy. The compiler should not invent them. |

## Metaprogramming and contracts

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| Native quoted AST terms and metadata | Emitter currently writes source text | Planned now | Structural terms avoid source escaping and give the native compiler authority over syntax. Valid AST is not proof of correct semantics. |
| `quote`, `unquote` and splicing | Native only | Native AST forms planned now; Dafny metaprogramming not planned | These are compile-time Elixir facilities, not Dafny proof terms. They can be represented without claiming a source-language equivalent. |
| Macros, `require` and compile-time expansion | Native only | Explicit trusted native integration planned now | Macro expansion can execute arbitrary compile-time code. It needs an explicit trust boundary and correct module ordering. |
| `alias` and `import` | Native host facilities; Dafny aliases resolved statically | Native AST forms planned now | Generated fully qualified calls avoid accidental imports and shadowing. Native alias/import syntax is not needed to preserve a resolved Dafny call. |
| Module attributes and documentation | Handwritten only | Native AST forms planned now; generated docs likely later | Useful developer metadata can be emitted, but unknown attributes must not silently alter generated representation or verification policy. |
| Typespecs, `@spec`, `@type` and Dialyzer | Not emitted | Likely later as supplementary tooling | Typespecs can improve native ergonomics but cannot express or prove every Dafny precondition. They must not be marketed as replacement proofs. |
| Behaviours, callbacks and `@impl` | Native only | Native host/AST checks planned now | A callback may run in another process and under framework rules. A verified callback's input contract is not proof of the surrounding framework. |
| Protocols, `defimpl` and deriving | Native only | Native AST forms planned now; direct Dafny-trait mapping undecided | Dafny inheritance, generic bounds, dispatch and type tests are not automatically equivalent to Elixir protocol dispatch. Those semantics need a separate design. |
| `__MODULE__`, `__ENV__`, `__DIR__`, `__CALLER__`, `super` | Native only | Contextual native AST tests planned now; automatic Dafny mapping not planned | These depend on Elixir compilation or overridable-definition context. Dafny source generally has no matching operation. |
| Runtime source evaluation and arbitrary code injection | Not generated | Not planned as a verified backend feature | Evaluating source strings would bypass the typed source boundary. A native application may choose to do it, but that code remains outside Dafny's proof. |

## OTP and development tools

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| Generated functions called from ordinary native modules | Available through the documented ABI | Integration checks planned now | Callers must supply the right values and satisfy preconditions; the source proof does not validate arbitrary native callers. |
| GenServer, Agent, Task and callbacks | Native only | Real GenServer/callback integration checks planned now | Pure generated policy functions can be used inside a native process. Mailbox behavior, mutable server state and failure recovery are not thereby proved. |
| Supervisors and applications | Native only | Native host integration, not automatic generation | Restart strategy and ownership are application decisions, not consequences of a Dafny function body. |
| Mix projects, compilation and releases | Manual source integration | Dependency-free Mix execution check planned now | A real build must resolve native/generated modules and report warnings/errors. Generating an entire application's release configuration is not necessary to be a compiler backend. |
| Distribution and remote nodes | Native only | Not planned as automatic source lowering | Network partitions, serialization, node identity and availability require a distributed protocol, not just module calls. |
| ETS, process dictionaries and `persistent_term` | Native only | A mutable-runtime design may use them later | Their ownership, lifetime and concurrency rules are not equivalent to a Dafny heap. No hidden store should be introduced without documenting that model. |
| Ports, NIFs and external resources | Native only | Explicit native adapters only | Native resource lifetime, failures and memory safety sit outside source proofs. A general backend cannot infer a safe resource policy. |
| ExUnit, compiler tracing, inspection and debugging | Native tools | Use where useful | These help test and diagnose generated code; they are not source-language features or proofs of translation correctness. |

## What counts as support

A table entry moves to **Generated** only after an accepted Dafny example runs as
native Elixir with observable results and adjacent negative checks. AST-only forms
need real quoted-AST compilation and behavior tests in their legal context. A
call to `Macro.validate/1` alone does not check guards, symbol resolution, macro
availability or semantic correctness.

The [development guide](development.md#verification) links the executable gate.
Future changes must update this guide when their behavior changes; there is no
blanket promise to implement every Elixir spelling or automatically verify OTP.

## References

- [Elixir 1.18.6 syntax reference](https://hexdocs.pm/elixir/1.18.6/syntax-reference.html)
- [Kernel.SpecialForms](https://hexdocs.pm/elixir/1.18.6/Kernel.SpecialForms.html)
- [Macro](https://hexdocs.pm/elixir/1.18.6/Macro.html)
- [Code](https://hexdocs.pm/elixir/1.18.6/Code.html)
