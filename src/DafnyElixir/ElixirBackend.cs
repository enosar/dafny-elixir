using System.Collections.ObjectModel;
using System.Diagnostics;
using DafnyCore;
using Microsoft.Dafny;
using Microsoft.Dafny.Compilers;
using Microsoft.Dafny.Plugins;
using DafnyProgram = Microsoft.Dafny.Program;
using Microsoft.Dafny.Auditor;

namespace DafnyElixir;

public sealed class ElixirPluginConfiguration : PluginConfiguration {
  private bool allowExterns;

  public override void ParseArguments(string[] args) {
    if (args.Length > 1 || (args.Length == 1 && args[0] != "allow-externs")) {
      throw new ArgumentException("The only supported Elixir plugin argument is allow-externs.");
    }
    allowExterns = args.Length == 1;
  }

  public override IExecutableBackend[] GetCompilers(DafnyOptions options) => [new ElixirBackend(options, allowExterns)];
}

public sealed class ElixirBackend(DafnyOptions options, bool allowExterns = false) : IExecutableBackend(options) {
  public override IReadOnlySet<string> SupportedExtensions { get; } = new HashSet<string> { ".ex" };
  public override IReadOnlySet<string> SupportedNativeTypes => ElixirEmitter.ValueNativeTypes;
  public override string TargetName => "Elixir (experimental functional backend)";
  public override bool IsStable => false;
  public override string TargetExtension => "ex";
  public override bool TextualTargetIsExecutable => false;
  public override bool SupportsInMemoryCompilation => true;
  public override bool SupportsDatatypeWrapperErasure => false;
  public override string ModuleSeparator => ".";
  public override string PublicIdProtect(string name) => name;

  private void Error(IOrigin origin, string message) =>
    Reporter!.Error(MessageSource.Compiler, origin, "Elixir backend: unsupported " + message);

  private static readonly Lazy<string> RuntimeSource = new(() => string.Join("\n\n",
    new[] { "Runtime", "Values", "Collections", "Enumeration" }.Select(name => {
      using var stream = typeof(ElixirBackend).Assembly.GetManifestResourceStream($"DafnyElixir.{name}.ex")
        ?? throw new IOException($"Embedded Elixir runtime {name} is missing.");
      using var reader = new StreamReader(stream);
      return reader.ReadToEnd();
    })));

  private void CheckAssumptions(DafnyProgram program) {
    var trusted = new HashSet<string>(StringComparer.Ordinal);
    // AuditReport.BuildReport omits included members. Inspect the exact complete
    // source tree instead; explicit native permission never admits proof escapes.
    foreach (var assumption in program.Assumptions(null)) {
      if (allowExterns && assumption.decl is Function { IsGhost: false } function &&
          Attributes.Contains(function.Attributes, "extern") &&
          (assumption.desc == AssumptionDescription.ExternFunction ||
           assumption.desc == AssumptionDescription.ExternWithPrecondition ||
           assumption.desc == AssumptionDescription.ExternWithPostcondition ||
           assumption.desc == AssumptionDescription.NoBody(false))) {
        trusted.Add(function.EnclosingClass.EnclosingModuleDefinition.FullDafnyName + "." + function.Name);
        continue;
      }
      throw new Unsupported(assumption.Tok, "verification trust escape: " + assumption.desc.Issue);
    }
    if (trusted.Count != 0) {
      Options.OutputWriter.Status("Trusted native extern contracts (implementations not verified): " +
        string.Join(", ", trusted.Order(StringComparer.Ordinal))).GetAwaiter().GetResult();
    }
    Options.OutputWriter.Status("Elixir assumption audit passed: complete linked source tree, no disallowed assumptions.")
      .GetAwaiter().GetResult();
  }

  public override void Compile(DafnyProgram dafnyProgram, string dafnyProgramName, ConcreteSyntaxTree output) {
    try {
      if (OtherFileNames is not null && OtherFileNames.Any(file =>
          !string.Equals(Path.GetExtension(file), ".ex", StringComparison.OrdinalIgnoreCase) || !File.Exists(file))) {
        throw new Unsupported(dafnyProgram.DefaultModule.Origin, "native inputs other than existing .ex files");
      }
      if (!Options.DafnyVerify || Options.ForceCompile) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "compilation without successful verification");
      }
      if (Options.LibraryFiles.Count != 0 || Options.Get(CommonOptionBag.UseStandardLibraries) ||
          Options.Get(TranslationRecords) is { Count: > 0 } ||
          Options.Get(TranslationRecordOutput) != null || !string.IsNullOrEmpty(Options.Get(OuterModule))) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "precompiled libraries, translation records or outer-module overrides");
      }
      if (Options.Get(CommonOptionBag.ExecutionCoverageReport) != null || Options.CoverageLegendFile != null) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "runtime coverage instrumentation");
      }
      var includes = dafnyProgram.Compilation.Includes.Concat(dafnyProgram.DefaultModuleDef.Includes)
        .Concat(dafnyProgram.Files.SelectMany(file => file.Includes));
      if (includes.Any() && !Options.VerifyAllModules) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "linked sources without --verify-included-files");
      }
      CheckAssumptions(dafnyProgram);
      var ast = new ElixirEmitter(dafnyProgram, allowExterns).Emit();
      var source = QuotedAstHost.Render(ast, RuntimeSource.Value);
      // Neither unsupported source nor invalid generated AST publishes partial code.
      output.Write(source);
    } catch (Unsupported error) {
      Error(error.Origin, error.Message);
    } catch (Exception error) when (error is IOException or InvalidOperationException) {
      Reporter!.Error(MessageSource.Compiler, dafnyProgram.GetStartOfFirstFileToken(),
        "Elixir AST generation failed: " + error.Message);
    }
  }

  public override void EmitCallToMain(Method mainMethod, string baseName, ConcreteSyntaxTree callToMainTree) =>
    Error(mainMethod.Origin, "runtime methods and Main; this backend compiles pure libraries only");

  public override Task<bool> OnPostGenerate(string dafnyProgramName, string targetDirectory, IDafnyOutputWriter outputWriter) =>
    Task.FromResult(Reporter is not null && !Reporter.HasErrors);

  public override void InstrumentCompiler(CompilerInstrumenter instrumenter, DafnyProgram dafnyProgram) =>
    dafnyProgram.Reporter.Error(MessageSource.Compiler, dafnyProgram.DefaultModule.Origin,
      "Elixir backend: unsupported compiler instrumentation");

  public override async Task<(bool Success, object CompilationResult)> CompileTargetProgram(
    string dafnyProgramName, string targetProgramText, string callToMain, string targetFilename,
    ReadOnlyCollection<string> otherFileNames, bool runAfterCompile, IDafnyOutputWriter outputWriter) {
    await using var errors = outputWriter.ErrorWriter();
    if (!string.IsNullOrEmpty(callToMain) || runAfterCompile) {
      await errors.WriteLineAsync("Elixir backend: unsupported execution of Main; only functional libraries are supported.");
      return (false, false);
    }
    var directory = Path.Combine(Path.GetTempPath(), "dafny-elixir-" + Guid.NewGuid().ToString("N"));
    try {
      Directory.CreateDirectory(directory);
      var sourceFile = Path.Combine(directory, "library.ex");
      await File.WriteAllTextAsync(sourceFile, targetProgramText);
      var beamDirectory = Path.Combine(directory, "beam");
      Directory.CreateDirectory(beamDirectory);
      var start = new ProcessStartInfo("elixir") {
        WorkingDirectory = directory,
        RedirectStandardOutput = true,
        RedirectStandardError = true,
        UseShellExecute = false
      };
      start.ArgumentList.Add("-e");
      start.ArgumentList.Add("""
        [output | files] = System.argv()
        {result, diagnostics} = Code.with_diagnostics([log: true], fn ->
          Kernel.ParallelCompiler.compile_to_path(files, output)
        end)
        warned = Enum.any?(diagnostics, fn diagnostic -> diagnostic.severity == :warning end)
        case result do
          {:ok, _modules, []} when not warned -> :ok
          {:ok, _modules, _warnings} ->
            IO.puts(:stderr, "Elixir compilation rejected compiler warnings.")
            System.halt(1)
          {:error, _errors, _warnings} -> System.halt(1)
        end
        """);
      start.ArgumentList.Add("--");
      start.ArgumentList.Add(beamDirectory);
      foreach (var nativeFile in otherFileNames) {
        start.ArgumentList.Add(Path.GetFullPath(nativeFile));
      }
      start.ArgumentList.Add(sourceFile);
      using var process = Process.Start(start) ?? throw new IOException("Could not start the Elixir compiler.");
      var stdout = process.StandardOutput.ReadToEndAsync();
      var stderr = process.StandardError.ReadToEndAsync();
      await process.WaitForExitAsync();
      await using var status = outputWriter.StatusWriter();
      await status.WriteAsync(await stdout);
      await errors.WriteAsync(await stderr);
      return (process.ExitCode == 0, process.ExitCode == 0);
    } catch (Exception error) when (error is IOException or System.ComponentModel.Win32Exception or UnauthorizedAccessException) {
      await errors.WriteLineAsync("Elixir compilation failed: " + error.Message);
      return (false, false);
    } finally {
      if (Directory.Exists(directory)) {
        Directory.Delete(directory, true);
      }
    }
  }

  public override async Task<bool> RunTargetProgram(string dafnyProgramName, string targetProgramText,
    string callToMain, string pathsFilename, ReadOnlyCollection<string> otherFileNames,
    object compilationResult, IDafnyOutputWriter outputWriter) {
    await using var errors = outputWriter.ErrorWriter();
    await errors.WriteLineAsync("Elixir backend: unsupported execution hook; generated pure libraries must be called by native Elixir code.");
    return false;
  }
}

internal sealed class Unsupported(IOrigin origin, string message) : Exception(message) {
  public IOrigin Origin { get; } = origin;
}
