using Caldril;
using System.Diagnostics;
using System.Globalization;

var engine = new CaldrilEngine();
const string code = """
    import { catalog } from "./host.ts";
    export function main(): number { return catalog.price("SKU-42") * 2; }
    """;
var cat = new Probe();
void Bind(HostBuilder options) => options.Expose<ICatalog>(cat).Grant("catalog:read");
int count = 0;
void Check(bool ok, string name) { if (!ok) throw new Exception("failed: " + name); Console.WriteLine("ok " + name); count++; }
void Show(string label, ExecutionResult r) => Console.WriteLine($"{label} {r.Status} value={r.Value} steps={r.Steps} heap={r.PeakHeapBytes} {r.Diagnostic?[..Math.Min(134, r.Diagnostic.Length)]}");
var clock = Stopwatch.StartNew();
var success = await engine.ExecuteAsync(code, Bind);
Console.WriteLine($"first_ms={clock.Elapsed.TotalMilliseconds:F1}"); Show("success", success);
Check(success.Succeeded && success.Value == 42 && cat.ReadCount == 1, "one package");
var source = engine.GuestBindings(Bind);
if (args.Length > 0) File.WriteAllText(args[0], source);
var no = await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(cat));
Show("denied", no);
Check(!no.Succeeded && cat.ReadCount == 1, "exposure is separate from grant");
var write = await engine.ExecuteAsync(code.Replace("catalog.price", "catalog.change"), h => h.Expose<IMixed>(cat).Grant("catalog:read"));
Show("write", write);
Check(write.Status == ExecutionStatus.Trapped && cat.Changes == 0, "read cannot write");
var allowed = await engine.ExecuteAsync(code.Replace("catalog.price", "catalog.change"), h => h.Expose<IMixed>(cat).Grant("catalog:write"));
Check(allowed.Succeeded && allowed.Value == 400 && cat.Changes == 1, "explicit write");
try { await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(cat).Grant("catalog:reed")); throw new Exception("grant accepted"); }
catch (ArgumentException) { Check(true, "grant typo refused"); }
var missing = await engine.ExecuteAsync(code);
Show("unbound", missing);
Check(missing.Status == ExecutionStatus.CompileError, "unregistered binding absent");
var wrong = await engine.ExecuteAsync("export function main(): number { return \"a\"; }");
Show("bad source", wrong);
Check(wrong.Status == ExecutionStatus.CompileError && wrong.Diagnostic!.Contains("guest.ts"), "diagnostic in guest source");
var capped = await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(cat).Grant("catalog:read").LimitSteps(1));
Show("steps", capped);
Check(capped.Status == ExecutionStatus.StepLimit && cat.ReadCount == 1, "work limit");
var memory = await engine.ExecuteAsync("export function main(): number { const b = new Uint8Array(2097152); return b.length; }", h => h.LimitMemory(1.Megabytes()));
Show("memory", memory);
Check(memory.Status == ExecutionStatus.Trapped, "guest memory limit");
var script = await engine.ExecuteScriptAsync("const a = 10 + 2;");
Show("script", script);
Check(script.Succeeded, "ordinary top level program");
var num = await engine.ExecuteAsync("import { calc } from \"./host.ts\"; export function main(): number { return calc.double(19); }", h => h.Expose<ICalc>(cat).Grant("calc:read"));
Show("numbers", num);
Check(num.Succeeded && num.Value == 38, "integer argument and synchronous result");
var slow = new Probe { Slow = true };
var timed = await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(slow).Grant("catalog:read").Timeout(TimeSpan.FromMilliseconds(70)));
Show("timed", timed);
Check(timed.Status == ExecutionStatus.Timeout, "wall deadline while parked");
await slow.Stopped.Task.WaitAsync(TimeSpan.FromSeconds(2));
Check(slow.ReadCount == 1, "host received cancellation");
var cancelled = await engine.ExecuteAsync(code, Bind, new CancellationToken(true));
Check(cancelled.Status == ExecutionStatus.Cancelled, "cancel before compile");
using (var during = new CancellationTokenSource())
{
    var longSource = "export function main(): number { let n = 0; " +
        string.Concat(Enumerable.Repeat("n += 1; ", 16_000)) + "return n; }";
    var compiling = engine.ExecuteAsync(longSource, cancellationToken: during.Token);
    during.CancelAfter(TimeSpan.FromMilliseconds(5));
    var interrupted = await compiling.WaitAsync(TimeSpan.FromSeconds(10));
    Check(interrupted.Status == ExecutionStatus.Cancelled && interrupted.Steps == 0, "cancel while compiling");
}
using var prepared = await engine.PrepareAsync(code, Bind);
var runs = await Task.WhenAll(Enumerable.Range(0, 8).Select(_ => prepared.RunAsync()));
Check(runs.All(r => r.Succeeded && r.Value == 42 && r.Steps == success.Steps) && cat.ReadCount == 9, "one prepared program, eight fresh machines");
foreach (int level in new[] { 2, 3, 4 })
{
    var r = await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(cat).Grant("catalog:read").Level(level));
    Show("level " + level, r); Check(r.Succeeded && r.Value == 42, "level " + level);
}
var scalar = await engine.ExecuteAsync("export function main(): number { return 42.25; }");
Check(scalar.Value == 42.25, "typed scalar retains fraction");
var preCancelled = await prepared.RunAsync(new CancellationToken(true));
Check(preCancelled.Status == ExecutionStatus.Cancelled, "cancel before run");
// In this isolated test process, allow only four pool workers.
ThreadPool.GetMinThreads(out var minWorker, out var minIo);
ThreadPool.GetMaxThreads(out var maxWorker, out var maxIo);
try
{
    Check(ThreadPool.SetMinThreads(2, minIo) && ThreadPool.SetMaxThreads(4, maxIo), "four-worker test environment");
    var gate = new Gate(32);
    using var many = await engine.PrepareAsync(code, h => h.Expose<ICatalog>(gate).Grant("catalog:read").Timeout(TimeSpan.FromSeconds(20)));
    var pending = Enumerable.Range(0, 32).Select(_ => many.RunAsync()).ToArray();
    await gate.Started.Task.WaitAsync(TimeSpan.FromSeconds(12));
    Check(pending.All(t => !t.IsCompleted), "32 simultaneous service waits with four workers");
    gate.Release.TrySetResult(21);
    var done = await Task.WhenAll(pending).WaitAsync(TimeSpan.FromSeconds(12));
    Check(done.All(r => r.Succeeded && r.Value == 42), "32 independent completions");
    var cancelGate = new Gate(1);
    using var one = await engine.PrepareAsync(code, h => h.Expose<ICatalog>(cancelGate).Grant("catalog:read").Timeout(TimeSpan.FromSeconds(10)));
    using var cts = new CancellationTokenSource();
    var task = one.RunAsync(cts.Token);
    await cancelGate.Started.Task.WaitAsync(TimeSpan.FromSeconds(5));
    cts.Cancel();
    var stop = await task.WaitAsync(TimeSpan.FromSeconds(4));
    Check(stop.Status == ExecutionStatus.Cancelled, "cancellation while service parked");
    cancelGate.Release.TrySetResult(99);
    Check((await one.RunAsync()).Value == 198, "late reply does not contaminate next run");
}
finally
{
    ThreadPool.SetMaxThreads(maxWorker, maxIo);
    ThreadPool.SetMinThreads(minWorker, minIo);
}
// The reusable form binds permissions anew, even when the original compile supplied them.
using var unbound = await engine.CompileAsync(code, Bind);
var second = new Probe();
var denied = await unbound.RunAsync(h => h.Expose<ICatalog>(second));
Check(denied.Trap == "GrantMissing" && second.ReadCount == 0, "a compiled program retains no authority");
var rebound = await unbound.RunAsync(h => h.Expose<ICatalog>(second).Grant("catalog:read"));
Check(rebound.Value == 42 && second.ReadCount == 1, "bind a different service at run time");
try
{
    await unbound.RunAsync(h => h.Expose<IDifferent>(second).Grant("catalog:write"));
    throw new Exception("changed rights accepted");
}
catch (ArgumentException) { Check(true, "a changed admission table requires recompilation"); }

var compilerMemory = await engine.ExecuteAsync(code, h => h.Expose<ICatalog>(second).LimitCompilerAllocations(1));
Check(compilerMemory.Status == ExecutionStatus.CompileLimit && compilerMemory.Steps == 0, "separate compiler allocation budget");
var compilerTime = await engine.ExecuteAsync(code, h => h.CompileTimeout(TimeSpan.FromTicks(1)));
Check(compilerTime.Status == ExecutionStatus.CompileTimeout && compilerTime.Steps == 0, "compile deadline");
var huge = await engine.ExecuteAsync(new string('x', 1_048_577));
Check(huge.Status == ExecutionStatus.CompileLimit, "source length limit");
var invalid = await engine.ExecuteAsync("export function main(): number {return 0;} //\ud800");
Check(invalid.Status == ExecutionStatus.CompileError, "invalid Unicode is a refusal");
var library = await engine.ExecuteAsync("export function main(): number {return [5,7,9].map(p => p*2).reduce((s,v) => s+v, 0);}");
Check(library.Value == 42, "bundled standard library");
var concurrent = await Task.WhenAll(Enumerable.Range(0, 6).Select(i =>
    engine.ExecuteAsync($"export function main(): number {{ return {i}; }}")));
Check(concurrent.Select((r, i) => r.Value == i).All(ok => ok), "independent concurrent compilations");

var shop = new Shop();
const string records = """
    import { shop, calc } from "./host.ts";
    export function main(): number {
        const quote = shop.quote({ name: "kiwi🥝", items: 3 }, 1.25);
        if (!quote.ok || quote.label !== "kiwi🥝!" || quote.total !== 3.75) return -1;
        const data = shop.echo(new Uint8Array([1, 4, 7]));
        if (data.length !== 3 || data[2] !== 7) return -2;
        shop.store(true, quote.label);
        return calc.double(21);
    }
    """;
void ConfigureShop(HostBuilder b) => b.Expose<IShop>(shop).Grant("shop:read").Grant("shop:write")
    .Expose<ICalc>(cat).Grant("calc:read");
var shopping = await engine.ExecuteAsync(records, ConfigureShop);
Show("structured values", shopping);
if (!shopping.Succeeded) Console.WriteLine(shopping.Diagnostic);
Check(shopping.Value == 42 && shop.Saved == "kiwi🥝!", "multiple services, records, byte arrays, booleans and asynchronous return");
const string whole = """
    import { numbers } from "./host.ts";
    export function main(): boolean {
        return numbers.next(-4294967301, 0.5) === -4294967300 && numbers.ready();
    }
    """;
var booleans = await engine.ExecuteAsync(whole, h => h.Expose<INumbers>(shop).Grant("numbers:invoke"));
Show("boolean", booleans);
if (!booleans.Succeeded) Console.WriteLine(booleans.Diagnostic);
Check(booleans.Boolean == true, "64-bit integers, float and boolean entry");
var imprecise = await engine.ExecuteAsync(whole.Replace("-4294967301", "9007199254740992", StringComparison.Ordinal),
    h => h.Expose<INumbers>(shop).Grant("numbers:invoke"));
Check(imprecise.Status == ExecutionStatus.Trapped && shop.Invoked == 1, "unsafe integer rejected before dispatch");

Console.WriteLine($"PASS {count} checks");


[GuestService("catalog")] public interface ICatalog { [Read] ValueTask<int> PriceAsync(string sku, CancellationToken token); }
[GuestService("catalog")] public interface IMixed { [Read] ValueTask<int> PriceAsync(string sku, CancellationToken token); [Write] int Change(string sku); }
[GuestService("calc")] public interface ICalc { [Read] int Double(int x); }
sealed class Probe : ICatalog, IMixed, ICalc, IDifferent
{
    public bool Slow;
    public int ReadCount, Changes;
    public TaskCompletionSource<bool> Stopped = new(TaskCreationOptions.RunContinuationsAsynchronously);
    public async ValueTask<int> PriceAsync(string sku, CancellationToken token)
    {
        Interlocked.Increment(ref ReadCount);
        if (Slow)
        {
            try { await Task.Delay(TimeSpan.FromSeconds(8), token); }
            finally { if (token.IsCancellationRequested) Stopped.TrySetResult(true); }
        }
        return sku == "SKU-42" ? 21 : -1;
    }
    public int Change(string sku) { Interlocked.Increment(ref Changes); return 200; }
    public int Double(int x) => 2 * x;
}

sealed class Gate(int count) : ICatalog
{
    private int seen;
    public readonly TaskCompletionSource<bool> Started = new(TaskCreationOptions.RunContinuationsAsynchronously);
    public readonly TaskCompletionSource<int> Release = new(TaskCreationOptions.RunContinuationsAsynchronously);
    public async ValueTask<int> PriceAsync(string sku, CancellationToken token)
    {
        if (Interlocked.Increment(ref seen) == count) Started.TrySetResult(true);
        // Deliberately allow a late response after cancellation.
        return await Release.Task.ConfigureAwait(false);
    }
}

[GuestService("catalog")]
public interface IDifferent
{
    [Write] ValueTask<int> PriceAsync(string sku, CancellationToken token);
}

public sealed record Basket(string Name, int Items);
public sealed record Quote(bool Ok, string Label, double Total);

[GuestService("shop", Kind = 18, Version = 3)]
public interface IShop
{
    [Read(3, Waits = true)] Task<Quote> QuoteAsync(Basket basket, double amount, CancellationToken token);
    [Write(7)] void Store(bool valid, string label);
    [Read(4)] byte[] Echo(byte[] data);
}

[GuestService("numbers")]
public interface INumbers
{
    [Invoke] long Next(long x, float y);
    [Invoke] bool Ready();
}

sealed class Shop : IShop, INumbers
{
    public string? Saved;
    public int Invoked;
    public Task<Quote> QuoteAsync(Basket basket, double amount, CancellationToken token) =>
        Task.FromResult(new Quote(basket.Items == 3, basket.Name + "!", basket.Items * amount));
    public void Store(bool valid, string label) => Saved = valid ? label : null;
    public byte[] Echo(byte[] data) => data;
    public long Next(long x, float y)
    {
        Invoked++;
        return x + (y == 0.5f ? 1 : 0);
    }
    public bool Ready() => true;
}
