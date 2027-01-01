# Caldril

Run a TypeScript guest inside your app. Your app chooses which services the guest can call and how much work it can do.

The `Caldril` NuGet package includes the Native AOT compiler, TypeScript declarations, standard library and VM for Windows x64 and Linux x64 with glibc. The compiler runs in your process. You don't need Node.js, a separate Caldril installation, a compiler server or a working directory for guest files.

## Start with .NET 10

Add `Caldril` to a C# project. For a local preview, use `dotnet add package Caldril --prerelease --source <folder-with-the-nupkg>`. Run this program to get `42`.

```csharp
using Caldril;

var caldril = new CaldrilEngine();
var result = await caldril.ExecuteAsync("export function main(): number { return 6 * 7; }");
Console.WriteLine(result.Succeeded ? result.Value.ToString() : result.Diagnostic);
```

The package includes a complete host in `examples/dotnet`. It exposes a catalog and allows price lookups.

```csharp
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
```

1. Mark a service interface with `[GuestService]` and its methods with `[Read]`, `[Write]` or `[Invoke]`. A C# source generator writes the binding at build time. An unsupported signature produces diagnostic `CAL001`. The generated code works with Native AOT.
2. Call `Expose<ICatalog>(catalog)` to add the typed client to the guest's virtual `./host.ts` module. `PriceAsync` becomes `price`. The host can await a response while the guest sees an ordinary call. Use `caldril.GuestBindings(host => host.Expose<ICatalog>(catalog))` to get the module text for an editor.
3. Call `Grant("catalog:read")` to allow the operation. An unknown grant is a configuration error. Without the grant, the VM stops the call before the host receives it.

Methods can return a value, `void`, `Task` or `ValueTask`, including their generic forms. A final `CancellationToken` receives host cancellation. Use `int`, `long` within the exact integer range of a JavaScript number, `float`, `double`, `bool`, `string`, `byte[]` or positional records of these types. Set a fixed kind and operation numbers when sharing a contract across languages, for example `[GuestService("catalog", Kind = 16, Version = 1)]` and `[Read(1)]`. Use `Waits = true` on a method to let other guest fibers run while it waits.

### Results and reuse

- Export a parameterless `main` that returns a number, boolean or nothing. Inspect `Status`, `Value`, `Boolean`, `Diagnostic`, `Trap`, `Steps` and `PeakHeapBytes`. Use `ExecuteScriptAsync` for top-level code with no result.
- `WarmAsync()` loads the compiler inputs early. `PrepareAsync(source, configure)` compiles once and keeps the configured service instances, permissions and limits. Each `RunAsync()` starts a fresh VM. Concurrent runs share those service instances.
- `CompileAsync(source, configure)` keeps only the compiled program and its service signatures. Call `RunAsync(configure)` with matching interfaces and Caldril level, supplying instances, grants and limits for that run. Use this form when callers have different permissions. A changed contract needs a new compilation.
- Dispose either program after its last run. `ExecuteAsync` returns a status on guest errors or cancellation. The two preparation methods throw on failure. Use a cancellation token to stop work, and make long-running service methods observe their token.

## Start with C or C++

Extract the `.nupkg` as a ZIP. From its root, use an x64 Visual C++ developer shell on Windows or GCC on Linux.

```sh
cmake -S examples/native -B demo -DCMAKE_BUILD_TYPE=Release
cmake --build demo --config Release
ctest --test-dir demo -C Release --output-on-failure
```

Both examples print a total of 42. For your own CMake project, point `Caldril_DIR` at the extracted `build/native` directory, then use `find_package(Caldril CONFIG REQUIRED)` and `caldril_embed(my_target)`. This links the adapter and copies the compiler and VM beside the executable. For Visual C++ projects, import `build/native/Caldril.targets`. Keep both shared libraries with your app. Keep the Native AOT compiler loaded for the life of the process.

- **C17** starts with `caldril_defaults()`. Call `caldril_expose`, `caldril_grant` and `caldril_execute`. Check `result.status` and `result.message`. See `examples/native/app.c` for the service callback.
- **C++17** can bind a class directly with `caldril::host{}.expose(caldril_bind_catalog(catalog)).grant("catalog:read")`. Use `.execute(source)` or keep the RAII program from `.prepare(source)`. See `examples/native/app.cpp`.
- **Event loops** can call `caldril_start` and `caldril_step` on a prepared program. When the result is `CALDRIL_WAITING`, return to the loop and step on completion, cancellation or the reported deadline. Call `caldril_execution_free` after each execution and `caldril_program_free` after the last run.

### Add a native service

Use `examples/contracts/catalog.json` as a starting point. Assign each service a unique kind from 16 through 255. Give each operation a number and a right. Generate the C header and TypeScript client using the .NET 10 tool included in the package.

```sh
dotnet tools/net10.0/any/caldril-servicegen.dll --contracts examples/contracts --embedding generated
```

Only generation needs .NET. The headers include the guest module. For scalar fields, C gets a typed callback table and C++ gets a typed wrapper. C callbacks can answer immediately or later. Use the raw `caldril_service_catalog` callback for structured payloads or custom dispatch. A C++ method that would be a keyword gets a trailing underscore. Integers and floating-point fields use little-endian encoding. Strings and byte arrays have a 32-bit byte count followed by the payload. Strings use UTF-8. Records follow field order. List fields are outside this preview.

Dispatch promptly and complete each request once with `caldril_reply` or `caldril_fail`, even if cancellation arrived first. A late reply is discarded. Keep service objects, callbacks and any cancellation handle alive until all users finish. The headers document ownership and the lower-level compile-only API.

## Defaults and limits

| Setting | Default |
| --- | --- |
| Caldril language level | 4. Choose 2, 3 or 4. |
| Services and permissions | None |
| VM work | 500,000 charged units |
| Guest heap | 32 MiB |
| Run deadline | 1 second including service waits |
| Compilation deadline | 30 seconds including queue time |
| Compiler allocation budget | 1 GiB of cumulative allocations during checking and linking |
| Source and generated host module | 1 MiB and 256 KiB of UTF-8 respectively |

The compiler checks the guest, builds a Caldril object and links it with the bundled standard library before execution. The run deadline starts after preparation. An instruction already admitted can take the count past the work limit. Compile limits are cooperative. The guest heap budget excludes host memory, compiler memory and the rest of the process. A host service can continue doing work after a timeout if it ignores cancellation. Waiting releases the managed worker and keeps the VM in memory.

Publish a .NET application with `-r win-x64` or `-r linux-x64` to select one native pair. Use `-p:PublishAot=true` when you also want the host compiled ahead of time.
