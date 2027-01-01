"""Native Elixir terms encoded with the six-tag quoted-AST transport.

These constructors build data, never translate or parse Elixir source fragments.
"""
from __future__ import annotations

import base64
import math


def atom(value):
    return {"type": "atom", "value": value}


def integer(value):
    return {"type": "integer", "value": str(value)}


def floating(value):
    if not math.isfinite(value):
        raise ValueError("Only finite AST floats are transportable")
    return {"type": "float", "value": repr(value)}


def binary(value):
    if isinstance(value, str):
        value = value.encode("utf-8")
    return {"type": "binary", "value": base64.b64encode(value).decode("ascii")}


def listing(*items):
    return {"type": "list", "items": list(items)}


def tuple_term(*items):
    return {"type": "tuple", "items": list(items)}


def keywords(**items):
    return listing(*(tuple_term(atom(key), value) for key, value in items.items()))


def var(name, context="nil"):
    return tuple_term(atom(name), listing(), atom(context))


def call(name, *args):
    form = atom(name) if isinstance(name, str) else name
    return tuple_term(form, listing(), listing(*args))


def remote(module, name, *args):
    module = module if module.startswith("Elixir.") or module.startswith(":") else "Elixir." + module
    if module.startswith(":"):
        module = module[1:]
    return call(call(".", atom(module), atom(name)), *args)


def invoke(function, *args):
    return call(call(".", function), *args)


def value_tuple(*items):
    return call("{}", *items)


def block(*items):
    return call("__block__", *items)


def clause(patterns, body):
    return call("->", listing(*patterns), body)


def fn(parameters, body):
    return call("fn", clause(parameters, body))


def define(name, parameters, body):
    return call("def", call(name, *parameters), keywords(do=body))


def module(name, *definitions):
    return call("defmodule", atom("Elixir." + name), keywords(do=block(*definitions)))


def match(left, right):
    return call("=", left, right)


def assert_equal(actual, expected):
    # A false observation raises MatchError inside Code.compile_quoted.
    return match(atom("true"), call("===", actual, expected))
