using System.ComponentModel;
using System.Diagnostics;
using System.Reflection;
using System.Text;
using System.Text.Json;

namespace DafnyElixir;

/// <summary>
/// Runs the native quoted-AST formatter in a short-lived, trusted Elixir compiler VM.
/// Native validation establishes AST shape, not linking, purity, or sandbox safety.
/// </summary>
public static class QuotedAstHost {
  private static readonly Lazy<string> Script = new(ReadScript);

  public static string Render(AstTerm program, string runtimeSource) {
    ArgumentNullException.ThrowIfNull(program);
    ArgumentNullException.ThrowIfNull(runtimeSource);
    return RunAsync(program, runtimeSource).GetAwaiter().GetResult();
  }

  private static string ReadScript() {
    using var stream = Assembly.GetExecutingAssembly()
      .GetManifestResourceStream("DafnyElixir.QuotedAstHost.exs")
      ?? throw new IOException("Embedded quoted AST host resource is missing.");
    using var reader = new StreamReader(stream, Ast.Utf8, detectEncodingFromByteOrderMarks: false);
    return reader.ReadToEnd();
  }

  private static string Envelope(AstTerm program, string runtimeSource) {
    Ast.Utf8.GetByteCount(runtimeSource);
    using var stream = new MemoryStream();
    using (var writer = new Utf8JsonWriter(stream, new JsonWriterOptions { MaxDepth = int.MaxValue })) {
      writer.WriteStartObject();
      writer.WritePropertyName("ast");
      program.WriteJson(writer);
      writer.WriteString("runtime_source", runtimeSource);
      writer.WriteEndObject();
    }
    return Ast.Utf8.GetString(stream.GetBuffer(), 0, checked((int)stream.Length));
  }

  private static async Task<string> RunAsync(AstTerm program, string runtimeSource) {
    var envelope = Envelope(program, runtimeSource);
    var startInfo = new ProcessStartInfo("elixir") {
      UseShellExecute = false,
      RedirectStandardInput = true,
      RedirectStandardOutput = true,
      RedirectStandardError = true,
      StandardInputEncoding = new UTF8Encoding(false),
      StandardOutputEncoding = Ast.Utf8,
      StandardErrorEncoding = Ast.Utf8,
      CreateNoWindow = true
    };
    startInfo.ArgumentList.Add("-e");
    startInfo.ArgumentList.Add(Script.Value);
    startInfo.ArgumentList.Add("--");
    startInfo.ArgumentList.Add("render");

    using var process = new Process { StartInfo = startInfo };
    try {
      if (!process.Start()) {
        throw new IOException("Unable to start the Elixir quoted AST host.");
      }
    } catch (Win32Exception error) {
      throw new IOException("Unable to start Elixir; ensure elixir is available on PATH.", error);
    }

    // Both pipes are drained before stdin is written: large diagnostics/source cannot
    // deadlock the compiler against a full pipe while it is consuming the envelope.
    var stdoutTask = process.StandardOutput.ReadToEndAsync();
    var stderrTask = process.StandardError.ReadToEndAsync();
    IOException? inputError = null;
    try {
      await process.StandardInput.WriteAsync(envelope).ConfigureAwait(false);
      await process.StandardInput.FlushAsync().ConfigureAwait(false);
    } catch (IOException error) {
      inputError = error;
    } finally {
      try {
        process.StandardInput.Close();
      } catch (IOException error) {
        inputError ??= error;
      }
    }

    await process.WaitForExitAsync().ConfigureAwait(false);
    var stdout = await stdoutTask.ConfigureAwait(false);
    var stderr = await stderrTask.ConfigureAwait(false);
    if (process.ExitCode != 0) {
      throw new InvalidOperationException(
        $"Elixir quoted AST host failed (exit {process.ExitCode}):\n{stderr.TrimEnd()}", inputError);
    }
    if (inputError is not null) {
      throw new IOException("Unable to send AST data to the Elixir quoted AST host.", inputError);
    }
    if (stderr.Length != 0) {
      // Successful native compiler/formatter warnings must remain visible to callers.
      Console.Error.Write(stderr);
    }
    return stdout;
  }
}
