using System.Collections.ObjectModel;
using System.Diagnostics;
using DafnyCore;
using Microsoft.Dafny;
using Microsoft.Dafny.Compilers;
using Microsoft.Dafny.Plugins;
using DafnyProgram = Microsoft.Dafny.Program;

namespace DafnyElixir;

public sealed class ElixirPluginConfiguration : PluginConfiguration {
  public override void ParseArguments(string[] args) {
    if (args.Length != 0) {
      throw new ArgumentException("The Elixir backend does not accept plugin arguments.");
    }
  }

  public override IExecutableBackend[] GetCompilers(DafnyOptions options) => [new ElixirBackend(options)];
}

public sealed class ElixirBackend(DafnyOptions options) : IExecutableBackend(options) {
  public override IReadOnlySet<string> SupportedExtensions => new HashSet<string>();
  public override IReadOnlySet<string> SupportedNativeTypes => new HashSet<string>();
  public override string TargetName => "Elixir (experimental pure-functional subset)";
  public override bool IsStable => false;
  public override string TargetExtension => "ex";
  public override bool TextualTargetIsExecutable => false;
  public override bool SupportsInMemoryCompilation => true;
  public override bool SupportsDatatypeWrapperErasure => false;
  public override string ModuleSeparator => ".";
  public override string PublicIdProtect(string name) => name;

  private void Error(IOrigin origin, string message) =>
    Reporter!.Error(MessageSource.Compiler, origin, "Elixir backend: unsupported " + message);

  public override void Compile(DafnyProgram dafnyProgram, string dafnyProgramName, ConcreteSyntaxTree output) {
    try {
      if (OtherFileNames is { Count: > 0 }) {
        throw new Unsupported(dafnyProgram.DefaultModule.Origin, "additional source files");
      }
      if (!Options.DafnyVerify || Options.ForceCompile) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "compilation without successful verification");
      }
      if (Options.LibraryFiles.Count != 0 || Options.Get(CommonOptionBag.UseStandardLibraries) ||
          Options.Get(TranslationRecords) is { Count: > 0 } ||
          Options.Get(TranslationRecordOutput) != null || !string.IsNullOrEmpty(Options.Get(OuterModule))) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "libraries, translation records or outer-module overrides");
      }
      if (Options.Get(CommonOptionBag.ExecutionCoverageReport) != null || Options.CoverageLegendFile != null) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "runtime coverage instrumentation");
      }
      if (dafnyProgram.Compilation.RootSourceUris.Count != 1) {
        throw new Unsupported(dafnyProgram.GetStartOfFirstFileToken(), "multiple input sources; this experiment accepts one audited source file");
      }
      var source = new ElixirEmitter(dafnyProgram).Emit();
      // Do not expose a partially generated program when any declaration or expression is unsupported.
      output.Write(source);
    } catch (Unsupported error) {
      Error(error.Origin, error.Message);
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
    if (otherFileNames.Count != 0 || !string.IsNullOrEmpty(callToMain) || runAfterCompile) {
      await errors.WriteLineAsync("Elixir backend: unsupported additional sources or execution of Main; only pure libraries are supported.");
      return (false, false);
    }
    var directory = Path.Combine(Path.GetTempPath(), "dafny-elixir-" + Guid.NewGuid().ToString("N"));
    try {
      Directory.CreateDirectory(directory);
      var sourceFile = Path.Combine(directory, "library.ex");
      await File.WriteAllTextAsync(sourceFile, targetProgramText);
      var beamDirectory = Path.Combine(directory, "beam");
      Directory.CreateDirectory(beamDirectory);
      var start = new ProcessStartInfo("elixirc") {
        WorkingDirectory = directory,
        RedirectStandardOutput = true,
        RedirectStandardError = true,
        UseShellExecute = false
      };
      start.ArgumentList.Add("--warnings-as-errors");
      start.ArgumentList.Add("-o");
      start.ArgumentList.Add(beamDirectory);
      start.ArgumentList.Add(sourceFile);
      using var process = Process.Start(start) ?? throw new IOException("Could not start elixirc.");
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
