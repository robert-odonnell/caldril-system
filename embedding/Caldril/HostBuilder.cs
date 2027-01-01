using System.ComponentModel;
using System.Globalization;
using System.Text;
using Caldril.Hosting;

namespace Caldril;

/// <summary>Names the interface in the guest's virtual host.ts module.</summary>
[AttributeUsage(AttributeTargets.Interface)]
public sealed class GuestServiceAttribute(string name) : Attribute
{
    public string Name { get; } = name;
    /// <summary>Set an explicit kind from 16 to 255 for a shared contract. Zero chooses a free kind.</summary>
    public byte Kind { get; set; }
    public uint Version { get; set; } = 1;
}

[AttributeUsage(AttributeTargets.Method)]
public abstract class GuestOperationAttribute(uint operation) : Attribute
{
    public uint Operation { get; } = operation;
    /// <summary>Allow other guest fibers to run while the host answers this operation.</summary>
    public bool Waits { get; set; }
}

public sealed class ReadAttribute(uint operation = 0) : GuestOperationAttribute(operation);
public sealed class WriteAttribute(uint operation = 0) : GuestOperationAttribute(operation);
public sealed class InvokeAttribute(uint operation = 0) : GuestOperationAttribute(operation);

public static class GuestMemory
{
    /// <summary>Converts a positive number of mebibytes to bytes.</summary>
    public static uint Megabytes(this int count)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(count);
        return checked((uint)count * 1024u * 1024u);
    }
}

// A module initializer registers a typed factory at build time. No service instance,
// access grant, dynamic code generation or runtime method lookup is involved.
[EditorBrowsable(EditorBrowsableState.Never)]
public static class GeneratedService<T> where T : class
{
    private static Action<HostBuilder, T>? factory;

    public static void Register(Action<HostBuilder, T> value)
    {
        ArgumentNullException.ThrowIfNull(value);
        if (Interlocked.CompareExchange(ref factory, value, null) is not null)
            throw new InvalidOperationException("The service interface already has a binding.");
    }

    internal static void Add(HostBuilder host, T instance)
    {
        var bind = Volatile.Read(ref factory) ?? throw new ArgumentException(
            "Pass the interface to Expose<T>. Mark it with [GuestService] and annotate each guest operation.");
        bind(host, instance);
    }
}

[EditorBrowsable(EditorBrowsableState.Never)]
public static class ServiceValues
{
    public static bool ReadBoolean(ref ServiceReader reader) => reader.ReadInt32() switch
    {
        0 => false,
        1 => true,
        _ => throw new ServiceRequestFormatException("Expected a boolean encoded as 0 or 1."),
    };
}

internal sealed class Binding(ServiceContractDescriptor contract,
    Func<uint, byte[], CancellationToken, ValueTask<ServiceAnswer>> dispatch) : IServiceDispatcher
{
    public ServiceContractDescriptor Contract { get; } = contract;

    public async ValueTask<ServiceAnswer> InvokeAsync(uint op, byte[] request, CancellationToken cancellationToken)
    {
        try { return await dispatch(op, request, cancellationToken).ConfigureAwait(false); }
        catch (ServiceErrorException error) when (error.Code > 0) { return ServiceAnswer.Error(error.Code); }
        catch (ServiceRequestFormatException) { return ServiceAnswer.Error(1); }
    }
}

/// <summary>Configures one program and its host rights. Nothing is exposed or granted by default.</summary>
public sealed class HostBuilder
{
    private sealed record Service(string Name, byte Kind, uint Contract, uint Version, string Client,
        ServiceOperationDescriptor[] Operations, Func<uint, byte[], CancellationToken, ValueTask<ServiceAnswer>> Dispatch);

    private readonly List<Service> services = [];
    private readonly HashSet<string> grants = new(StringComparer.Ordinal);
    private ulong steps = 500_000;
    private uint heap = 32.Megabytes();
    private TimeSpan timeout = TimeSpan.FromSeconds(1);
    private TimeSpan compileTimeout = TimeSpan.FromSeconds(30);
    private long compilerAllocations = 1024L * 1024 * 1024;
    private int level = 4;

    internal HostBuilder() { }

    public HostBuilder Expose<T>(T service) where T : class
    {
        ArgumentNullException.ThrowIfNull(service);
        GeneratedService<T>.Add(this, service);
        return this;
    }

    [EditorBrowsable(EditorBrowsableState.Never)]
    public void Bind(string name, byte kind, uint contract, uint version, string client,
        ServiceOperationDescriptor[] operations, Func<uint, byte[], CancellationToken, ValueTask<ServiceAnswer>> dispatch)
    {
        if (string.IsNullOrEmpty(name) || kind is > 0 and < 16 || contract == 0 || version == 0 ||
            operations.Length == 0 || services.Count >= 240 ||
            services.Any(s => s.Name == name || s.Contract == contract || (kind != 0 && s.Kind == kind)))
            throw new ArgumentException("A service requires a unique name, contract and available kind.");
        services.Add(new(name, kind, contract, version, client, [.. operations], dispatch));
    }

    /// <summary>Allows one declared right, for example "catalog:read". Unknown rights are configuration errors.</summary>
    public HostBuilder Grant(string permission)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(permission);
        grants.Add(permission);
        return this;
    }

    /// <summary>Sets the total charged work. An admitted instruction may complete past the limit.</summary>
    public HostBuilder LimitSteps(ulong units) { steps = units; return this; }

    /// <summary>Bounds the logical guest heap in bytes. Compiler and host memory are separate.</summary>
    public HostBuilder LimitMemory(uint bytes)
    {
        ArgumentOutOfRangeException.ThrowIfZero(bytes);
        heap = bytes;
        return this;
    }

    /// <summary>Sets the VM deadline, including waits for services. Compilation and preparation precede it.</summary>
    public HostBuilder Timeout(TimeSpan duration)
    {
        if (duration <= TimeSpan.Zero)
            throw new ArgumentOutOfRangeException(nameof(duration));
        timeout = duration;
        return this;
    }

    /// <summary>Sets the compiler's cooperative deadline, including its queue. Defaults to 30 seconds.</summary>
    public HostBuilder CompileTimeout(TimeSpan duration)
    {
        if (duration <= TimeSpan.Zero || duration.TotalMilliseconds > int.MaxValue)
            throw new ArgumentOutOfRangeException(nameof(duration));
        compileTimeout = duration;
        return this;
    }

    /// <summary>Limits cumulative compiler allocations during checking and linking. Defaults to 1 GiB.</summary>
    public HostBuilder LimitCompilerAllocations(long bytes)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(bytes);
        compilerAllocations = bytes;
        return this;
    }

    public HostBuilder Level(int value)
    {
        if (value is < 2 or > 4)
            throw new ArgumentOutOfRangeException(nameof(value), "Choose Caldril level 2, 3 or 4.");
        level = value;
        return this;
    }

    internal static Settings Configure(Action<HostBuilder>? configure)
    {
        var host = new HostBuilder();
        configure?.Invoke(host);
        return host.Freeze();
    }

    private Settings Freeze()
    {
        var missing = new HashSet<string>(grants, StringComparer.Ordinal);
        var routes = new List<Route>();
        var client = new StringBuilder();
        var table = new StringBuilder();
        var kinds = services.Select(s => s.Kind).ToHashSet();
        var available = 16;
        foreach (var service in services.OrderBy(s => s.Name, StringComparer.Ordinal))
        {
            var kind = service.Kind;
            if (kind == 0)
            {
                while (kinds.Contains(checked((byte)available)))
                    available++;
                kind = checked((byte)available++);
            }
            var domain = service.Operations.Aggregate(0u, (all, op) => all | op.AnyOfRights);
            var contract = new ServiceContractDescriptor(kind, service.Contract, service.Version,
                domain | ServiceRights.Delegate, service.Operations);
            var rights = Allow("read", ServiceRights.Read) | Allow("write", ServiceRights.Write) |
                Allow("invoke", ServiceRights.Invoke);
            table.Append(CultureInfo.InvariantCulture, $"{kind}:{service.Contract}:{service.Version}(");
            foreach (var op in service.Operations)
                table.Append(CultureInfo.InvariantCulture, $"{op.Op}/{op.AnyOfRights}/{op.Waits},");
            table.Append(')');
            routes.Add(new(new Binding(contract, service.Dispatch), rights));
            client.Append(service.Client.Replace("@@KIND@@", kind.ToString(CultureInfo.InvariantCulture), StringComparison.Ordinal));

            uint Allow(string right, uint bit) =>
                (domain & bit) != 0 && missing.Remove(service.Name + ":" + right) ? bit : 0;
        }
        if (missing.Count != 0)
            throw new ArgumentException("Unknown or unavailable grant " + missing.First());

        return new(new(level, client.ToString(), table.ToString()), compileTimeout, compilerAllocations, [.. routes],
            new RillBudget
            {
                MaxHeapBytes = heap, MaxSingleAllocationBytes = Math.Min(64.Megabytes(), heap),
                Isolates = 0, Fibers = 64, QueueCapacity = 256, InflightRequests = 16,
            },
            new RillRunLimits { MaxSteps = steps, Deadline = timeout, SliceSteps = 4096 });
    }
}

internal sealed record Signature(int Level, string Client, string Operations);
internal sealed record Route(IServiceDispatcher Dispatcher, uint Rights);
internal sealed record Settings(Signature Signature, TimeSpan CompileTimeout, long CompilerAllocations,
    Route[] Routes, RillBudget Budget, RillRunLimits Limits);
