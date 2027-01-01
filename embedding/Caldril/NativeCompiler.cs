using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Text;
using Caldril.Hosting;

namespace Caldril;

public sealed class CompileException(ExecutionStatus status, string message) : Exception(message)
{
    public ExecutionStatus Status { get; } = status;
}

internal static partial class NativeCompiler
{
    private const string Library = "caldril_compiler";
    private const int MaxSourceBytes = 1024 * 1024;
    private const int MaxBindingsBytes = 256 * 1024;
    private static readonly UTF8Encoding Utf8 = new(false, true);

    // Keep pending .NET callers off the thread pool. The native compiler also checks
    // capacity because C/C++ and other load contexts can share the same image.
    private static readonly SemaphoreSlim Capacity = new(16, 16);
    private static readonly SemaphoreSlim Workers = new(2, 2);

    [StructLayout(LayoutKind.Sequential)]
    private struct CompileOptions
    {
        internal uint Size;
        internal int Level;
        internal int Script;
        internal uint TimeoutMilliseconds;
        internal long MaxAllocatedBytes;
        internal nint Cancellation;
    }

    private enum Status { Ok, Invalid, Refused, Limit, Internal, Cancelled, Timeout, Busy }

    [LibraryImport(Library, EntryPoint = "caldril_compiler_abi")]
    private static partial uint Abi();

    [LibraryImport(Library, EntryPoint = "caldril_compiler_warm")]
    private static partial Status Initialize();

    [LibraryImport(Library, EntryPoint = "caldril_compile_utf8")]
    private static unsafe partial Status Compile(byte* code, nuint length, byte* host, nuint hostLength,
        in CompileOptions options, out nint data, out nuint size);

    [LibraryImport(Library, EntryPoint = "caldril_compiler_free")]
    private static partial void Free(nint data);

    [LibraryImport(Library, EntryPoint = "caldril_cancel_create")]
    private static partial nint CreateCancellation();

    [LibraryImport(Library, EntryPoint = "caldril_cancel_request")]
    private static partial Status RequestCancellation(nint handle);

    [LibraryImport(Library, EntryPoint = "caldril_cancel_free")]
    private static partial void FreeCancellation(nint handle);

    internal static void Check()
    {
        if ((!OperatingSystem.IsWindows() && !OperatingSystem.IsLinux()) ||
            RuntimeInformation.ProcessArchitecture != Architecture.X64)
            throw new PlatformNotSupportedException("This Caldril package supports Windows x64 and Linux x64 with glibc.");
        if (Abi() != 0x0001_0000 || RillRuntime.AbiVersion != 0x0005_0003)
            throw new InvalidOperationException("Load the native compiler and VM supplied by this Caldril package.");
    }

    internal static void Warm()
    {
        Check();
        if (Initialize() != Status.Ok)
            throw new InvalidOperationException("Cannot load the bundled declarations and standard library.");
    }

    internal static async Task<byte[]> BuildAsync(string source, Settings settings, bool script, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        if (string.IsNullOrEmpty(source))
            throw new CompileException(ExecutionStatus.CompileError, "Supply non-empty TypeScript.");
        if (source.Length > MaxSourceBytes || settings.Signature.Client.Length > MaxBindingsBytes)
            throw Failure(Status.Limit);
        var clock = Stopwatch.StartNew();
        if (!Capacity.Wait(0, token))
            throw Failure(Status.Busy);
        try
        {
            if (!await Workers.WaitAsync(settings.CompileTimeout, token).ConfigureAwait(false))
                throw Failure(Status.Timeout);
            try
            {
                return await Task.Run(() => Build(source, settings, script, clock, token), token).ConfigureAwait(false);
            }
            finally { Workers.Release(); }
        }
        finally { Capacity.Release(); }
    }

    private static unsafe byte[] Build(string source, Settings settings, bool script, Stopwatch clock, CancellationToken token)
    {
        Check();
        var client = settings.Signature.Client;
        if (Utf8.GetByteCount(source) > MaxSourceBytes || Utf8.GetByteCount(client) > MaxBindingsBytes)
            throw Failure(Status.Limit);
        var code = Utf8.GetBytes(source);
        var host = Utf8.GetBytes(client);
        var remaining = (settings.CompileTimeout - clock.Elapsed).TotalMilliseconds;
        if (remaining <= 0)
            throw Failure(Status.Timeout);

        var options = new CompileOptions
        {
            Size = (uint)sizeof(CompileOptions), Level = settings.Signature.Level, Script = script ? 1 : 0,
            TimeoutMilliseconds = (uint)Math.Ceiling(remaining), MaxAllocatedBytes = settings.CompilerAllocations,
            Cancellation = token.CanBeCanceled ? CreateCancellation() : 0,
        };
        if (token.CanBeCanceled && options.Cancellation == 0)
            throw Failure(Status.Internal);
        try
        {
            // Dispose the registration before releasing its handle, including when an
            // in-flight cancellation is finishing on a different host thread.
            using var registration = token.CanBeCanceled
                ? token.UnsafeRegister(static handle => RequestCancellation((nint)handle!), options.Cancellation)
                : default;
            token.ThrowIfCancellationRequested();
            fixed (byte* s = code, h = host)
            {
                var status = Compile(s, (nuint)code.Length, h, (nuint)host.Length, options, out var data, out var size);
                try
                {
                    token.ThrowIfCancellationRequested();
                    var bytes = new ReadOnlySpan<byte>((void*)data, checked((int)size));
                    if (status != Status.Ok)
                        throw Failure(status, bytes.IsEmpty ? null : Utf8.GetString(bytes));
                    if (clock.Elapsed >= settings.CompileTimeout)
                        throw Failure(Status.Timeout);
                    return bytes.ToArray();
                }
                finally { Free(data); }
            }
        }
        finally { FreeCancellation(options.Cancellation); }
    }

    private static CompileException Failure(Status status, string? details = null) => status switch
    {
        Status.Timeout => new(ExecutionStatus.CompileTimeout, "The compilation deadline expired."),
        Status.Limit => new(ExecutionStatus.CompileLimit, details ?? "Source exceeds 1 MiB or host bindings exceed 256 KiB of UTF-8."),
        Status.Busy => new(ExecutionStatus.CompilerBusy, "The compiler queue is full."),
        Status.Cancelled => new(ExecutionStatus.Cancelled, "Compilation cancelled."),
        Status.Internal => new(ExecutionStatus.CompilerError, "The native compiler could not complete the request."),
        _ => new(ExecutionStatus.CompileError, details ?? "The compiler refused the input."),
    };
}
