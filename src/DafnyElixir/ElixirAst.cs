using System.Collections.ObjectModel;
using System.Globalization;
using System.Numerics;
using System.Text;
using System.Text.Json;

namespace DafnyElixir;

/// <summary>A native Elixir term, not a source fragment. Tuples retain their exact arity.</summary>
public abstract class AstTerm {
  internal abstract void WriteJson(Utf8JsonWriter writer);
}

public sealed class AstAtom : AstTerm {
  public string Value { get; }
  internal AstAtom(string value) {
    ArgumentNullException.ThrowIfNull(value);
    // Reject invalid UTF-16 rather than changing an atom's identity during UTF-8 encoding.
    Ast.Utf8.GetByteCount(value);
    Value = value;
  }
  internal override void WriteJson(Utf8JsonWriter writer) => Ast.WriteScalar(writer, "atom", Value);
}

public sealed class AstInteger : AstTerm {
  public BigInteger Value { get; }
  internal AstInteger(BigInteger value) => Value = value;
  internal override void WriteJson(Utf8JsonWriter writer) =>
    Ast.WriteScalar(writer, "integer", Value.ToString(CultureInfo.InvariantCulture));
}

public sealed class AstFloat : AstTerm {
  public double Value { get; }
  internal AstFloat(double value) {
    if (!double.IsFinite(value)) {
      throw new ArgumentOutOfRangeException(nameof(value), "Elixir quoted floats must be finite.");
    }
    Value = value;
  }
  internal override void WriteJson(Utf8JsonWriter writer) {
    var value = Value.ToString("R", CultureInfo.InvariantCulture);
    // Erlang's float parser requires a decimal point, including before an exponent.
    if (!value.Contains('.')) {
      var exponent = value.IndexOfAny(['e', 'E']);
      value = exponent < 0 ? value + ".0" : value.Insert(exponent, ".0");
    }
    Ast.WriteScalar(writer, "float", value);
  }
}

public sealed class AstBinary : AstTerm {
  private readonly byte[] bytes;
  public ReadOnlySpan<byte> Value => bytes;
  internal AstBinary(byte[] value) {
    ArgumentNullException.ThrowIfNull(value);
    bytes = (byte[])value.Clone();
  }
  internal override void WriteJson(Utf8JsonWriter writer) =>
    Ast.WriteScalar(writer, "binary", Convert.ToBase64String(bytes));
}

public sealed class AstList : AstTerm {
  public ReadOnlyCollection<AstTerm> Items { get; }
  internal AstList(IEnumerable<AstTerm> items) => Items = Ast.CopyItems(items);
  internal override void WriteJson(Utf8JsonWriter writer) => Ast.WriteItems(writer, "list", Items);
}

public sealed class AstTuple : AstTerm {
  public ReadOnlyCollection<AstTerm> Items { get; }
  internal AstTuple(IEnumerable<AstTerm> items) => Items = Ast.CopyItems(items);
  internal override void WriteJson(Utf8JsonWriter writer) => Ast.WriteItems(writer, "tuple", Items);
}

/// <summary>
/// Structural factories for the complete native quoted-term vocabulary. This API deliberately
/// does not impose a Dafny syntax whitelist or interpret strings as Elixir source.
/// </summary>
public static class Ast {
  internal static readonly UTF8Encoding Utf8 = new(false, true);
  private static readonly AstList EmptyMetadata = new(Array.Empty<AstTerm>());
  private static readonly AstAtom Nil = new("nil");

  public static AstTerm Atom(string value) => new AstAtom(value);
  public static AstTerm Int(BigInteger value) => new AstInteger(value);
  public static AstTerm Float(double value) => new AstFloat(value);
  public static AstTerm Binary(byte[] value) => new AstBinary(value);
  public static AstTerm String(string value) {
    ArgumentNullException.ThrowIfNull(value);
    return Binary(Utf8.GetBytes(value));
  }
  public static AstTerm List(IEnumerable<AstTerm> items) => new AstList(items);
  public static AstTerm List(params AstTerm[] items) => new AstList(items);
  public static AstTerm Tuple(IEnumerable<AstTerm> items) => new AstTuple(items);
  public static AstTerm Tuple(params AstTerm[] items) => new AstTuple(items);
  public static AstTerm Keyword(params (string Key, AstTerm Value)[] items) {
    ArgumentNullException.ThrowIfNull(items);
    return List(items.Select(item => Tuple(Atom(item.Key), item.Value)));
  }

  public static AstTerm Var(string name) => Var(name, Nil);
  public static AstTerm Var(string name, AstTerm context) {
    ArgumentNullException.ThrowIfNull(context);
    if (context is not AstAtom) {
      throw new ArgumentException("A variable context must be an atom (including nil).", nameof(context));
    }
    return Tuple(Atom(name), EmptyMetadata, context);
  }
  public static AstTerm Call(string name, params AstTerm[] args) => Call(Atom(name), args);
  public static AstTerm Call(string name, IEnumerable<AstTerm> args) => Call(Atom(name), args);
  public static AstTerm Call(AstTerm form, IEnumerable<AstTerm> args) =>
    Tuple(form, EmptyMetadata, List(args));

  /// <summary>Calls an Elixir module atom, or an Erlang module spelled with a leading colon.</summary>
  public static AstTerm Remote(string module, string name, IEnumerable<AstTerm> args) {
    ArgumentNullException.ThrowIfNull(module);
    var nativeName = module.StartsWith(':') ? module[1..] :
      module.StartsWith("Elixir.", StringComparison.Ordinal) ? module : "Elixir." + module;
    return Call(Call(".", Atom(nativeName), Atom(name)), args);
  }
  public static AstTerm Invoke(AstTerm function, IEnumerable<AstTerm> args) =>
    Call(Call(".", function), args);
  public static AstTerm TupleValue(IEnumerable<AstTerm> items) => Call("{}", items);
  public static AstTerm Block(IEnumerable<AstTerm> expressions) {
    var items = CopyItems(expressions);
    return items.Count switch {
      0 => Nil,
      1 => items[0],
      _ => Call("__block__", items)
    };
  }
  public static AstTerm Module(string nativeModuleName, IEnumerable<AstTerm> definitions) {
    ArgumentNullException.ThrowIfNull(nativeModuleName);
    var name = nativeModuleName.StartsWith("Elixir.", StringComparison.Ordinal)
      ? nativeModuleName : "Elixir." + nativeModuleName;
    return Call("defmodule", Atom(name), Keyword(("do", Block(definitions))));
  }
  public static AstTerm Def(string functionName, IEnumerable<AstTerm> parameters, AstTerm body) {
    AstTerm name = Atom(functionName);
    // Quoted AST accepts arbitrary atom names, but the native source formatter
    // does not quote every def head. Preserve those names explicitly so the
    // published .ex has the same callable symbol as direct quoted compilation.
    if (!IsIdentifier(functionName)) {
      name = Call("unquote", name);
    }
    return Call("def", Call(name, parameters), Keyword(("do", body)));
  }

  private static bool IsIdentifier(string name) {
    var span = name.AsSpan();
    if (!span.IsEmpty && span[^1] is '!' or '?') {
      span = span[..^1];
    }
    if (span.IsEmpty || !(span[0] is >= 'a' and <= 'z' or '_')) {
      return false;
    }
    foreach (var character in span) {
      if (!(character is >= 'a' and <= 'z' or >= 'A' and <= 'Z' or >= '0' and <= '9' or '_')) {
        return false;
      }
    }
    return true;
  }

  public static string Serialize(AstTerm term) {
    ArgumentNullException.ThrowIfNull(term);
    using var stream = new MemoryStream();
    using (var writer = new Utf8JsonWriter(stream, new JsonWriterOptions { MaxDepth = int.MaxValue })) {
      term.WriteJson(writer);
    }
    return Utf8.GetString(stream.GetBuffer(), 0, checked((int)stream.Length));
  }

  internal static ReadOnlyCollection<AstTerm> CopyItems(IEnumerable<AstTerm> items) {
    ArgumentNullException.ThrowIfNull(items);
    var copy = items.ToArray();
    if (Array.Exists(copy, item => item is null)) {
      throw new ArgumentException("AST items cannot be null; use Ast.Atom(\"nil\").", nameof(items));
    }
    return Array.AsReadOnly(copy);
  }
  internal static void WriteScalar(Utf8JsonWriter writer, string type, string value) {
    writer.WriteStartObject();
    writer.WriteString("type", type);
    writer.WriteString("value", value);
    writer.WriteEndObject();
  }
  internal static void WriteItems(Utf8JsonWriter writer, string type, IEnumerable<AstTerm> items) {
    writer.WriteStartObject();
    writer.WriteString("type", type);
    writer.WriteStartArray("items");
    foreach (var item in items) {
      item.WriteJson(writer);
    }
    writer.WriteEndArray();
    writer.WriteEndObject();
  }
}
