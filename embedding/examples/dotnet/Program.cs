using Caldril;

var caldril = new CaldrilEngine();
var catalog = new Catalog();
const string source = """
    import { catalog } from "./host.ts";
    export function main(): number { return catalog.price("SKU-42") * 2; }
    """;

var result = await caldril.ExecuteAsync(
    source,
    host => host
        .Expose<ICatalog>(catalog)
        .Grant("catalog:read")
        .LimitSteps(500_000)
        .LimitMemory(32.Megabytes())
        .Timeout(TimeSpan.FromSeconds(1)));

Console.WriteLine(result.Succeeded ? $"Total = {result.Value}" : $"{result.Status} {result.Diagnostic}");
return result.Succeeded && result.Value == 42 ? 0 : 1;

[GuestService("catalog")]
public interface ICatalog
{
    [Read] ValueTask<int> PriceAsync(string sku, CancellationToken cancellation);
}
public sealed class Catalog : ICatalog
{
    public async ValueTask<int> PriceAsync(string sku, CancellationToken cancellation)
    {
        await Task.Delay(1, cancellation);
        return sku == "SKU-42" ? 21 : 0;
    }
}
