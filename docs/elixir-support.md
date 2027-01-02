# Elixir language support

This guide answers three different questions: what Dafny can currently generate,
what can be used in a native Elixir host, and what is likely to be added. They are
not interchangeable. Elixir itself supports much more than this compiler does.

**Verified profile:** pure decision logic generated through structural quoted AST,
multi-file source units, higher-order functions and explicit native interoperability.
The locked Nix gate exercises this profile. It is not full Dafny compatibility,
and an AST representation is not evidence that every native feature is a Dafny
source feature.

## Reading the tables

- **Generated** means the compiler emits it for supported Dafny source.
- **Native only** means it belongs in handwritten Elixir. This is not a claim
  that the compiler generates or verifies it, nor that every integration is tested.
- **AST representation** means the codec can express the native form. **AST
  exercised** additionally means a native compilation/behavior probe covers it.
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
| Floats | Native AST literal exercised; no Dafny `real` lowering | Exact rationals likely later; no real-to-float substitution | Dafny real arithmetic is exact. Floating-point rounding would change its meaning; native float adapters remain trusted. |
| UTF-8 binaries, strings, charlists and Unicode characters | Binary/Unicode AST literals exercised; no Dafny string lowering | Character/string support likely later | Byte indexes, Unicode scalar indexes and Dafny character sequences differ. Charlist/heredoc-specific behavior is not claimed from the binary probes. |
| Elixir lists and cons patterns | Native list AST exercised; Dafny sequences use tuples | Keep explicit native adapters; no silent representation change | Existing generated indexing/equality rely on the tuple ABI. List conversion belongs at a declared boundary; cons patterns are not a new Dafny source feature. |
| Tuples | Generated sequence/datatype values and native tuple AST exercised | Keep; source tuple types likely later | A Dafny tuple type is separate from the runtime's tuple representation. Raw AST tuples and generated tuple values are distinct constructions. |
| Maps, keyword lists and map patterns | Native map/keyword AST exercised; no Dafny maps | Dafny maps likely later | Mathematical map equality, keys, updates and iteration need checked semantics. Native keyword lists are API conventions, not Dafny maps. |
| Structs and struct patterns | Native AST exercised; not generated as Dafny data | Generated structs not currently planned | Tagged tuples already preserve constructor identity. Replacing them would change the ABI without a source guarantee; native wrappers can use structs. |
| Bitstrings, binary matching and segment modifiers | Sized native bitstring matching exercised | Packing APIs remain interop; bitvectors likely later | Layout, endianness and protocol matching are not implied by an integer/sequence. Dafny bitvector arithmetic is a separate source feature. |
| Sigils, regexes, interpolation and heredocs | Native forms are representable; no dedicated probes/lowering | Dedicated Dafny syntax not planned | These are native syntax/macros with no direct Dafny counterpart. Their general AST shape is not a claim about every sigil or external implementation. |

## Modules and functions

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| `defmodule` and public functions | Generated | Keep | Each supported Dafny module/function has a stable native module/function name. |
| Named, nested and default modules | Generated and tested across files | Keep whole-unit compilation | Cross-file resolution follows resolved Dafny symbols, not text-name guesses. |
| Cross-module calls, qualification and aliases | Includes and multiple root files tested | Independent precompiled-library linking later | Every declaration is linked and audited in one source unit. Linking precompiled contracts/ABIs is a different problem. |
| Ordinary and mutual recursion | Generated and exercised | Keep | Dafny checks termination of accepted source; module placement must preserve call targets. A termination proof does not rule out resource exhaustion. |
| Anonymous `fn`, closures and function values | Generated and tested, including nested/generic values; bounded immediate literal-lambda factory applications can omit creation/invocation round-trips | Keep capture and escaping callable identity | Creator/application inputs retain evaluation order. Unknown/effectful/native creators and nested escaping lambdas keep ordinary calls; source-unit inlining is not mixed-version hot-code equivalence. |
| Function captures and dynamic function invocation | Generated and tested | Keep resolved callable identity | Named functions become native callables. Arbitrarily selected module/function strings are not the same feature. |
| Multiple clauses, pattern matching and pins | Datatype `case` generated; native clauses/pins exercised | Dedicated multi-clause lowering only when useful | Clause order and binding identity matter; not every Dafny function needs multiple native clauses. |
| Guards | Native AST exercised; no automatic `requires` guards | Runtime contract checking would be a separate API decision | Preconditions remain proof assumptions. Adding guards changes native error/API behavior rather than proving arbitrary callers correct. |
| Default arguments and generated arities | Native AST exercised; no generated default-arity API | Optional wrappers later if needed | Extra native arities need collision checks and a defined default/precondition policy. |
| Private functions and delegation | Representable; not emitted or separately exercised | Emit only if useful | Fully qualified public generated calls already work; these spellings are not necessary for source correctness. |
| Quoted or punctuation-bearing names | Generated and tested without collisions | Keep exact names | Explicitly quoted definition heads preserve names through published-source formatting instead of lossy renaming. |
| Native Elixir/Erlang calls | Opt-in wrappers/functions/macros/callbacks exercised | Keep explicit trust and adapters | External contracts, purity, exceptions and representations are trusted, not proved. Default compilation still rejects extern permission. |
| Pipelines and `then`/`tap` style APIs | Native project pipelines, captures and `then` exercised; no dedicated source lowering | No dedicated code-generation requirement | Explicit calls express the same computation. Choosing pipeline syntax is an idiomatic formatting decision, not a language-support milestone. |

## Control flow and matching

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| `if`, `case` and short-circuit boolean operations | Generated | Keep | Branch selection and lazy evaluation preserve well-formedness checks such as avoiding division by zero. Dafny booleans do not use Elixir's general truthiness rules. |
| `unless`, `cond` and `with` | `cond`/`with` AST exercised; `unless` representable | Dedicated lowering only when useful | Existing conditionals/matches express supported Dafny computations. Native spellings do not add source semantics. |
| Match assignment, rebinding and lexical scopes | Generated bindings and native hygiene probes exercised | Keep binding identities | Elixir rebinding is not a mutable Dafny store; same-spelled variables must not capture one another. |
| Comprehensions, generators, filters and `reduce` | Native `for` exercised; conservative recursive singleton/skip filters and filter-maps, including changing argument state, use indexed tuple helpers; no Dafny comprehension lowering | Finite Dafny comprehensions likely later | Structural filters preserve predicate/head/update order and tuple ABI; no general reduce/filter fusion or native `Enum.filter` substitution is claimed. |
| Structural datatype-to-sequence collection | Runtime matches with empty bases and singleton-plus-direct-tail steps use a private native list builder | Keep public tagged inputs and tuple results | Preserves generic payloads, ghost erasure, selected clauses, head-before-argument order and deferred captures. Flattened constructor-field aliases retain their scope. Multihead output, reverse concatenation, indirect next nodes and extra-work lets retain ordinary recursion. One accumulator argument limits eligibility to public arity 254; arity 255 falls back. This is not arbitrary recursion optimization or a translation proof. |
| `Enum` and `Stream` | Native project stress hosts exercise chunked lazy traversal and exactly-once consumption; Dafny sequences remain tuples | Keep conversions explicit | Enumerable traversal and laziness are native host behavior, not a silent replacement for generated sequence semantics. |
| Exceptions, `raise`, `try`, `rescue`, `catch` and `after` | Native AST and propagated FFI exception exercised | No Dafny exception lowering promised | Boundary failures and cleanup have observable behavior; an error must not become an invented success value. |
| `throw` and `exit` | Throw/catch exercised; exit remains native-only | Interop only unless a source lowering needs it | Control signals and process termination differ from ordinary source return values. |
| Imperative loops and mutable variables | Not supported as Dafny source | Likely later with a defined state/control-flow model | BEAM values are immutable. A faithful lowering must preserve loop state, early returns, breaks and simultaneous assignments. Syntax generation alone does not do that. |
| `send`, `receive`, selective matching and `after` timeouts | Native message/timeout AST exercised | No automatic actor lowering | A sequential function does not specify mailbox ordering, ownership or timeout policy. The compiler should not invent them. |

## Metaprogramming and contracts

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| Native quoted AST terms and metadata | Typed codec, validation, formatting and direct native compilation exercised | Keep structural generation | All native AST forms use the recursive term vocabulary. Formatting is not a general lossless metadata serialization contract, and valid syntax is not correct semantics. |
| `quote`, `unquote` and splicing | Quote/unquote expansion plus project-host macro hygiene/single evaluation exercised; splicing representable | Dafny metaprogramming not planned | These are compile-time native facilities, not proof terms. Splicing-specific execution is not separately claimed. |
| Macros, `require` and compile-time expansion | Native AST and opt-in extern macro exercised | Keep explicit trust | Expansion can execute arbitrary compile-time code; module ordering and the trust boundary must stay visible. |
| `alias` and `import` | Native AST exercised; Dafny aliases resolved statically | Keep qualified generated calls | Resolved calls avoid accidental import/shadowing; native spellings are not required for their correctness. |
| Module attributes and documentation | Callback/behaviour attributes exercised; generated docs not added | Generated docs likely later | Metadata can improve ergonomics, but unknown source attributes must not silently alter representation or verification policy. |
| Typespecs, `@spec`, `@type` and Dialyzer | Callback type AST exercised; general generated specs not emitted | Likely later as supplementary tooling | Native typespecs cannot express or prove every Dafny precondition. No Dialyzer proof claim is made. |
| Behaviours, callbacks and `@impl` | Native callback AST/host exercised | Keep native integration | Callback input contracts do not prove the framework, another process or its scheduling behavior. |
| Protocols, `defimpl` and deriving | Native AST dispatch and request-struct protocol dispatch in project hosts exercised; deriving not separately checked | Direct Dafny-trait mapping undecided | Inheritance, generic bounds, dispatch and type tests do not automatically match native protocols. |
| `__MODULE__`, `__ENV__`, `__DIR__`, `__CALLER__`, `super` | Representable in native AST; dedicated contextual cases not claimed | Automatic Dafny mapping not planned | These depend on native compilation/overridable-definition context, usually with no corresponding source operation. |
| Runtime source evaluation and arbitrary code injection | Not generated | Not planned as a verified backend feature | Evaluating source strings would bypass the typed source boundary. A native application may choose to do it, but that code remains outside Dafny's proof. |

## OTP and development tools

| Elixir feature | Current support | Direction | Why |
| --- | --- | --- | --- |
| Generated functions called from ordinary native modules | Documented ABI exercised | Keep | Native callers still need valid inputs and preconditions; source proofs do not validate arbitrary callers. |
| GenServer, Agent, Task and callbacks | Native project stress exercises GenServer calls, bounded unordered Task.Supervisor evaluation and worker-failure isolation; Agent remains native-only | No automatic process generation | Pure policy can run inside a native process. Mailboxes, server state, scheduling and recovery are not thereby proved. |
| Supervisors and applications | Native explicit child termination/restart and counter reset exercised; automatic crash-restart strategies not claimed | Native host integration, not automatic generation | Restart strategy and ownership are application decisions. Native counter reset is not business-state persistence or replay safety. |
| Mix projects, compilation and releases | Clean dependency-free Mix compilation/execution exercised | Keep source integration; no release generator promised | Builds must resolve modules and reject diagnostics. Generating an entire application's release policy is a separate concern. |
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

The gate currently exercises 39 source-level Python/Elixir comparisons, seven
native AST probe families, 14 malformed/invalid AST cases and 26 advanced
failure/publication cases, alongside the original behavioral/checkpoint tests.
It includes actual FFI, a live GenServer and a clean Mix build. The named
`SOURCE_COVERAGE` and `AST_COVERAGE` entries in `tests/check_advanced.py` and
`tests/advanced_ast.py` point to those behaviors. They are representative
execution evidence, not an exhaustive proof of every keyword/context combination.

All twenty paired Mix projects additionally run bounded adversarial workloads
through five native feature hosts: captures/closures, lazy Stream traversal,
protocol/macro dispatch, concurrent task evaluation and explicit supervised
restart. Complete outputs are checked against independent domain expectations.
The [sample guide](../examples/paired/README.md#native-elixir-feature-stress)
describes the native lifecycle assertions and wall-time measurement limits.
These hosts are not generated by Dafny and are not verified by its source proofs.

The [development guide](development.md#verification) links the executable gate.
Future changes must update this guide when their behavior changes; there is no
blanket promise to implement every Elixir spelling or automatically verify OTP.

## References

- [Elixir 1.18.6 syntax reference](https://hexdocs.pm/elixir/1.18.6/syntax-reference.html)
- [Kernel.SpecialForms](https://hexdocs.pm/elixir/1.18.6/Kernel.SpecialForms.html)
- [Macro](https://hexdocs.pm/elixir/1.18.6/Macro.html)
- [Code](https://hexdocs.pm/elixir/1.18.6/Code.html)
