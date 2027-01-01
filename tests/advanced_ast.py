"""Behavioral native-syntax probes, constructed entirely as typed AST terms."""
from ast_terms import (
    assert_equal as eq, atom as a, binary as b, block, call as c, clause,
    define, floating, fn, integer as i, invoke, keywords as kw, listing as ls,
    match, module, remote as r, tuple_term as pair, value_tuple as tup, var as v,
)

# Each entry names actual assertions in positive_program(), not inferred support.
AST_COVERAGE = {
    "literal_transport": "exact bytes, Unicode, 180-digit integer, float, list and tuples",
    "data_constructors": "map update/access, struct field and sized bitstring match",
    "binding": "pin, guard, multiple clauses, captures and distinct variable contexts",
    "calls": "local, remote, anonymous/dynamic module calls and default arities",
    "control": "case, if, cond, with, comprehension, rescue/catch/after and receive",
    "compile_time": "alias/import/require and macro quote/unquote expansion",
    "native_extensions": "protocol dispatch, behaviour callback and live GenServer call",
}


def positive_program():
    x, n = v("x"), v("n")
    increment = define("inc", [x], c("+", x, i(1)))
    guarded = c("def", c("when", c("classify", x), c("is_integer", x)), kw(do=c("+", x, i(10))))
    fallback = define("classify", [v("_other")], i(-1))
    default = define("defaulted", [c("\\\\", x, i(7))], c("+", x, i(2)))
    macro = module("AdvancedAst.Macros", c("defmacro", c("twice", x), kw(do=c("quote", kw(do=c("+", c("unquote", x), c("unquote", x)))))))
    behaviour = module("AdvancedAst.Behaviour", c("@", c("callback", c("::", c("run", c("integer")), c("integer")))))
    implementation = module("AdvancedAst.Implementation", c("@", c("behaviour", a("Elixir.AdvancedAst.Behaviour"))), define("run", [x], c("*", x, i(3))))
    protocol = c("defprotocol", a("Elixir.AdvancedAst.Measure"), kw(do=c("def", c("measure", v("value")))))
    protocol_impl = c("defimpl", a("Elixir.AdvancedAst.Measure"), kw(**{"for": a("Elixir.Tuple")}), kw(do=define("measure", [x], r(":erlang", "tuple_size", x))))
    server = module("AdvancedAst.Server",
        c("use", a("Elixir.GenServer")),
        define("init", [x], tup(a("ok"), x)),
        define("handle_call", [a("read"), v("_from"), v("state")], tup(a("reply"), v("state"), v("state"))))
    probe = module("AdvancedAst.Probe",
        c("alias", a("Elixir.AdvancedAst.Implementation"), kw(**{"as": a("Elixir.Worker")})),
        c("import", a("Elixir.Integer"), kw(only=ls(pair(a("is_even"), i(1))))),
        c("require", a("Elixir.AdvancedAst.Macros")),
        increment, guarded, fallback, default,
        define("local", [x], c("inc", x)),
        define("named_capture", [x], invoke(c("&", c("/", v("inc"), i(1))), x)),
        define("anonymous_capture", [x], invoke(c("&", c("+", c("&", i(1)), i(4))), x)),
        define("macro_value", [x], r("AdvancedAst.Macros", "twice", x)),
        define("alias_value", [x], c(c(".", c("__aliases__", a("Worker")), a("run")), x)),
        define("import_value", [x], c("is_even", x)),
        define("dynamic", [v("m"), x], c(c(".", v("m"), a("inc")), x)),
        define("struct_value", [], c("%", a("Elixir.AdvancedAst.Record"), c("%{}", pair(a("value"), i(19))))),
        define("hygiene", [], block(match(v("x"), i(10)), match(v("x", "Elixir.AdvancedAst.Context"), i(31)), c("+", v("x"), v("x", "Elixir.AdvancedAst.Context"))))
    )
    pin_case = block(match(v("pinned"), i(8)), c("case", i(8), kw(do=ls(clause([c("^", v("pinned"))], i(1)), clause([v("_")], i(0))))))
    rescue = c("try", kw(do=c("raise", b("expected")), rescue=ls(clause([c("in", v("_error"), ls(a("Elixir.RuntimeError")))], i(41))), after=r("Process", "put", a("advanced_after"), i(73))))
    thrown = c("try", kw(do=c("throw", i(12)), catch=ls(clause([a("throw"), v("caught")], c("+", v("caught"), i(1))))))
    receive = block(c("send", c("self"), tup(a("advanced_message"), i(37))), c("receive", kw(do=ls(clause([tup(a("advanced_message"), v("received"))], v("received"))), after=ls(clause([i(0)], i(-1))))))
    bits = block(match(c("<<>>", c("::", v("byte"), c("size", i(8))), c("::", v("word"), c("size", i(16)))), b(bytes([255, 1, 2]))), tup(v("byte"), v("word")))
    observations = [
        eq(b(bytes([0, 255, 128, 10, 34, 92])), c("<<>>", i(0), i(255), i(128), i(10), i(34), i(92))),
        eq(r("String", "length", b("λ雪🙂")), i(3)),
        eq(c("+", i(10**180), i(17)), i(10**180 + 17)),
        eq(c("/", floating(7.5), floating(2.5)), floating(3.0)),
        eq(ls(i(1), i(2)), ls(i(1), i(2))),
        eq(pair(a("ok"), i(9)), tup(a("ok"), i(9))),
        eq(r(":erlang", "tuple_size", tup(i(1), i(2), i(3), i(4))), i(4)),
        eq(r("Map", "fetch!", c("%{}", pair(a("key"), i(5))), a("key")), i(5)),
        eq(r("Map", "fetch!", c("%{}", c("|", c("%{}", pair(a("key"), i(5))), ls(pair(a("key"), i(6))))), a("key")), i(6)),
        eq(r("Map", "fetch!", r("AdvancedAst.Probe", "struct_value"), a("value")), i(19)),
        eq(bits, tup(i(255), i(258))), eq(pin_case, i(1)),
        eq(r("AdvancedAst.Probe", "classify", i(4)), i(14)),
        eq(r("AdvancedAst.Probe", "classify", a("other")), i(-1)),
        eq(r("AdvancedAst.Probe", "defaulted"), i(9)),
        eq(r("AdvancedAst.Probe", "defaulted", i(20)), i(22)),
        eq(r("AdvancedAst.Probe", "local", i(5)), i(6)),
        eq(r("AdvancedAst.Probe", "named_capture", i(5)), i(6)),
        eq(r("AdvancedAst.Probe", "anonymous_capture", i(5)), i(9)),
        eq(invoke(fn([n], c("*", n, i(2))), i(6)), i(12)),
        eq(r("AdvancedAst.Probe", "dynamic", a("Elixir.AdvancedAst.Probe"), i(8)), i(9)),
        eq(r("AdvancedAst.Probe", "macro_value", i(6)), i(12)),
        eq(r("AdvancedAst.Probe", "alias_value", i(6)), i(18)),
        eq(r("AdvancedAst.Probe", "import_value", i(6)), a("true")),
        eq(r("AdvancedAst.Probe", "hygiene"), i(41)),
        eq(c("if", a("false"), kw(**{"do": i(1), "else": i(2)})), i(2)),
        eq(c("cond", kw(do=ls(clause([a("false")], i(1)), clause([a("true")], i(3))))), i(3)),
        eq(c("with", c("<-", tup(a("ok"), v("bound")), tup(a("ok"), i(7))), kw(**{"do": c("+", v("bound"), i(1)), "else": ls(clause([v("_")], i(-1)))})), i(8)),
        eq(c("for", c("<-", n, ls(i(1), i(2), i(3))), c(">", n, i(1)), kw(do=c("*", n, i(2)))), ls(i(4), i(6))),
        eq(rescue, i(41)), eq(r("Process", "get", a("advanced_after")), i(73)),
        eq(thrown, i(13)), eq(receive, i(37)),
        eq(r("AdvancedAst.Measure", "measure", tup(i(1), i(2), i(3))), i(3)),
        match(tup(a("ok"), v("server")), r("GenServer", "start_link", a("Elixir.AdvancedAst.Server"), i(91))),
        eq(r("GenServer", "call", v("server"), a("read")), i(91)),
        eq(r("GenServer", "stop", v("server")), a("ok")),
    ]
    record = module("AdvancedAst.Record", c("defstruct", ls(pair(a("value"), i(0)))))
    return block(record, macro, behaviour, implementation, protocol, protocol_impl, server, probe, *observations)


def negative_programs():
    return [
        ("illegal_guard", module("AdvancedAst.BadGuard", c("def", c("when", c("bad", v("x")), r("String", "length", v("x"))), kw(do=i(1)))), r"guard|cannot invoke"),
        ("unbound_name", module("AdvancedAst.Unbound", define("bad", [], v("not_bound"))), r"not_bound|undefined variable|undefined function"),
        ("missing_macro", module("AdvancedAst.MissingMacro", c("require", a("Elixir.AdvancedAst.DoesNotExist")), define("bad", [], r("AdvancedAst.DoesNotExist", "expand"))), r"not loaded|could not be found|not available"),
        ("invalid_ast", pair(i(1), ls(), i(2)), r"AST|quoted|invalid|malformed"),
    ]


def invalid_envelopes():
    return [
        {"ast": {"type": "source", "value": "1 + 1"}},
        {"ast": {"type": "integer", "value": 17}},
        {"ast": {"type": "integer", "value": "1.5"}},
        {"ast": {"type": "float", "value": "NaN"}},
        {"ast": {"type": "binary", "value": "!invalid-base64!"}},
        {"ast": {"type": "atom", "value": "ok", "extra": True}},
        {"ast": {"type": "tuple", "items": [None]}},
        {"ast": {"type": "list", "items": {}}},
        {"ast": 1},
        {},
    ]
