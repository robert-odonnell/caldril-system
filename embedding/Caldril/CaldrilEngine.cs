using System.Text;
using Caldril.Hosting;

namespace Caldril;

public enum ExecutionStatus
{
    Success, CompileError, CompileLimit, CompileTimeout, CompilerBusy, CompilerError,
    LoadError, Trapped, StepLimit, Timeout, Stalled, Cancelled, UnsupportedResult,
}

public sealed record ExecutionResult(ExecutionStatus Status, double? Value, ulong Steps,
    ulong PeakHeapBytes, string? Diagnostic)
{
    public bool Succeeded => Status == ExecutionStatus.Success;
    public bool? Boolean { get; init; }
    public string? Trap { get; init; }

    internal static ExecutionResult Error(ExecutionStatus status, string message) => new(status, null, 0, 0, message);
}

/// <summary>Compiles TypeScript in memory. Each execution uses a new VM.</summary>
public sealed class CaldrilEngine
{
    /// <summary>Loads the compiler's pinned inputs without compiling a guest program.</summary>
    public Task WarmAsync(CancellationToken cancellationToken = default) => Task.Run(NativeCompiler.Warm, cancellationToken);

    /// <summary>Returns the virtual host.ts module so it can be supplied to an editor.</summary>
    public string GuestBindings(Action<HostBuilder> configure) => HostBuilder.Configure(configure).Signature.Client;

    /// <summary>Compiles an exported, parameterless main and returns its result.</summary>
    public Task<ExecutionResult> ExecuteAsync(string source, Action<HostBuilder>? host = null,
        CancellationToken cancellationToken = default) =>
        ExecuteAsync(source, HostBuilder.Configure(host), script: false, cancellationToken);

    /// <summary>Runs a top-level script without an exported entry or return value.</summary>
    public Task<ExecutionResult> ExecuteScriptAsync(string source, Action<HostBuilder>? host = null,
        CancellationToken cancellationToken = default) =>
        ExecuteAsync(source, HostBuilder.Configure(host), script: true, cancellationToken);

    /// <summary>
    /// Checks and links once. The result retains the service signatures and Caldril level.
    /// Supply instances, permissions and limits again at each run.
    /// </summary>
    public Task<CompiledProgram> CompileAsync(string source, Action<HostBuilder>? host = null,
        CancellationToken cancellationToken = default) =>
        LoadAsync(source, HostBuilder.Configure(host), script: false, cancellationToken);

    /// <summary>
    /// Checks and links once, retaining these host objects, grants and limits for all runs.
    /// Dispose the program after the last run. Concurrent runs share the host objects.
    /// </summary>
    public async Task<PreparedProgram> PrepareAsync(string source, Action<HostBuilder>? host = null,
        CancellationToken cancellationToken = default)
    {
        var settings = HostBuilder.Configure(host);
        var program = await LoadAsync(source, settings, false, cancellationToken).ConfigureAwait(false);
        return new(program, settings);
    }

    private static async Task<CompiledProgram> LoadAsync(string source, Settings settings, bool script, CancellationToken token)
    {
        byte[] bytes;
        try { bytes = await NativeCompiler.BuildAsync(source, settings, script, token).ConfigureAwait(false); }
        catch (EncoderFallbackException)
        {
            throw new CompileException(ExecutionStatus.CompileError, "The source contains invalid Unicode.");
        }
        token.ThrowIfCancellationRequested();
        var program = RillProgram.Create();
        try
        {
            program.LoadModule(bytes);
            program.Prepare(script ? null : "guest.ts.main");
            token.ThrowIfCancellationRequested();
            return new(program, settings.Signature, script);
        }
        catch
        {
            program.Dispose();
            throw;
        }
    }

    private static async Task<ExecutionResult> ExecuteAsync(string source, Settings settings, bool script, CancellationToken token)
    {
        try
        {
            using var program = await LoadAsync(source, settings, script, token).ConfigureAwait(false);
            return await program.RunAsync(settings, token).ConfigureAwait(false);
        }
        catch (CompileException error) { return ExecutionResult.Error(error.Status, error.Message); }
        catch (RillException error) { return ExecutionResult.Error(ExecutionStatus.LoadError, error.Message); }
        catch (OperationCanceledException) when (token.IsCancellationRequested)
        {
            return ExecutionResult.Error(ExecutionStatus.Cancelled, "Cancelled.");
        }
    }
}

/// <summary>A reusable program with no bound service instances, grants or budget state.</summary>
public sealed class CompiledProgram : IDisposable
{
    private readonly RillProgram program;
    private readonly Signature signature;
    private readonly bool script;

    internal CompiledProgram(RillProgram program, Signature signature, bool script)
    {
        this.program = program;
        this.signature = signature;
        this.script = script;
    }

    /// <summary>Creates a fresh machine. The host must declare the same client and compiler level as at compilation.</summary>
    public Task<ExecutionResult> RunAsync(Action<HostBuilder>? host = null, CancellationToken cancellationToken = default) =>
        RunAsync(HostBuilder.Configure(host), cancellationToken);

    internal Task<ExecutionResult> RunAsync(Settings settings, CancellationToken token)
    {
        if (settings.Signature != signature)
            throw new ArgumentException("The service signatures or Caldril level differ from the compiled program.", nameof(settings));
        return Task.Run(() => RunCoreAsync(settings, token));
    }

    private async Task<ExecutionResult> RunCoreAsync(Settings settings, CancellationToken token)
    {
        if (token.IsCancellationRequested)
            return ExecutionResult.Error(ExecutionStatus.Cancelled, "Cancelled.");
        try
        {
            using var machine = program.CreateMachine();
            machine.SetBudget(settings.Budget);
            foreach (var (dispatcher, rights) in settings.Routes)
            {
                machine.RegisterService(dispatcher);
                if (rights != 0)
                    machine.GrantRoot(dispatcher.Contract.Kind, rights);
            }
            var exit = await machine.RunAsync(settings.Limits, token).ConfigureAwait(false);
            var usage = machine.Accounting();
            ExecutionResult Result(ExecutionStatus status, double? value = null, string? diagnostic = null) =>
                new(status, value, usage.Steps, usage.PeakHeapBytes, diagnostic);
            if (exit.Status == RillExitStatus.Stopped)
            {
                var status = exit.StopReason switch
                {
                    RillStopReason.StepLimit => ExecutionStatus.StepLimit,
                    RillStopReason.Cancelled => ExecutionStatus.Cancelled,
                    RillStopReason.Deadline => ExecutionStatus.Timeout,
                    RillStopReason.Stalled => ExecutionStatus.Stalled,
                    _ => ExecutionStatus.Trapped,
                };
                return Result(status, diagnostic: exit.StopReason.ToString());
            }
            if (exit.Status != RillExitStatus.Returned)
                return Result(ExecutionStatus.Trapped, diagnostic: exit.TrapName + " " + exit.Report) with { Trap = exit.TrapName };
            if (script)
                return Result(ExecutionStatus.Success);

            var result = machine.Result();
            if (result.Kind == RillResultKind.None)
                return Result(ExecutionStatus.Success);
            if (result.Kind == RillResultKind.Scalar)
            {
                if (result.ValueKind == RillTypeKind.F64)
                    return Result(ExecutionStatus.Success, result.Value.AsDouble());
                if (result.ValueKind == RillTypeKind.Bool)
                    return Result(ExecutionStatus.Success) with { Boolean = result.Value.AsBoolean() };
            }
            return Result(ExecutionStatus.UnsupportedResult, diagnostic: "Return a number, a boolean or void from main.");
        }
        catch (RillException error) { return ExecutionResult.Error(ExecutionStatus.LoadError, error.Message); }
    }

    public void Dispose() => program.Dispose();
}

/// <summary>A program bound to the services, grants and limits from PrepareAsync.</summary>
public sealed class PreparedProgram : IDisposable
{
    private readonly CompiledProgram program;
    private readonly Settings settings;

    internal PreparedProgram(CompiledProgram program, Settings settings)
    {
        this.program = program;
        this.settings = settings;
    }

    public Task<ExecutionResult> RunAsync(CancellationToken cancellationToken = default) =>
        program.RunAsync(settings, cancellationToken);

    public void Dispose() => program.Dispose();
}
