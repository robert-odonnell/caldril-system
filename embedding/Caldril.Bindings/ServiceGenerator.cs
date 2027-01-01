using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
using Caldril.ServiceGen.Embedding;
using Microsoft.CodeAnalysis;
using Microsoft.CodeAnalysis.CSharp;
using Microsoft.CodeAnalysis.CSharp.Syntax;
using Microsoft.CodeAnalysis.Text;
using Operation = Caldril.ServiceGen.Embedding.Operation;

namespace Caldril.Bindings;

[Generator(LanguageNames.CSharp)]
public sealed class ServiceGenerator : IIncrementalGenerator
{
    private static readonly DiagnosticDescriptor Invalid = new("CAL001", "Invalid Caldril service",
        "{0}", "Caldril", DiagnosticSeverity.Error, isEnabledByDefault: true);

    public void Initialize(IncrementalGeneratorInitializationContext context)
    {
        var services = context.SyntaxProvider.ForAttributeWithMetadataName("Caldril.GuestServiceAttribute",
            static (node, _) => node is InterfaceDeclarationSyntax,
            static (input, _) => (INamedTypeSymbol)input.TargetSymbol);
        context.RegisterSourceOutput(services.Collect(), static (output, interfaces) =>
        {
            for (var index = 0; index < interfaces.Length; ++index)
            {
                var service = interfaces[index];
                try { Generate(output, service, index.ToString(CultureInfo.InvariantCulture)); }
                catch (InvalidContract problem)
                {
                    output.ReportDiagnostic(Diagnostic.Create(Invalid, problem.Symbol.Locations.FirstOrDefault(), problem.Message));
                }
            }
        });
    }

    private sealed class InvalidContract(ISymbol symbol, string message) : Exception(message)
    {
        internal ISymbol Symbol { get; } = symbol;
    }

    private static string Camel(string name) => string.IsNullOrEmpty(name) ? "" : char.ToLowerInvariant(name[0]) + name.Substring(1);
    private static string FullType(ITypeSymbol type) => type.ToDisplayString(SymbolDisplayFormat.FullyQualifiedFormat);
    private static string Literal(string value) => SymbolDisplay.FormatLiteral(value, quote: true);
    private static string UInt(uint value) => value.ToString(CultureInfo.InvariantCulture) + "u";

    private static void Generate(SourceProductionContext output, INamedTypeSymbol service, string index)
    {
        var attribute = service.GetAttributes().First(a => a.AttributeClass?.ToDisplayString() == "Caldril.GuestServiceAttribute");
        var alias = attribute.ConstructorArguments.FirstOrDefault().Value as string ?? "";
        if (!GuestModule.Identifier(alias) || service.Arity != 0 || service.ContainingType != null ||
            service.Interfaces.Length != 0 || service.IsFileLocal)
            throw new InvalidContract(service, "Use a top-level, non-generic interface without inheritance and a lower camel case guest name.");
        byte kind = 0;
        uint version = 1;
        foreach (var property in attribute.NamedArguments)
        {
            if (property.Key == "Kind" && property.Value.Value is byte k) kind = k;
            if (property.Key == "Version" && property.Value.Value is uint v) version = v;
        }
        if (kind is > 0 and < 16 || version == 0)
            throw new InvalidContract(service, "Choose a service kind from 16 to 255 and a positive version.");

        var operations = new List<Operation>();
        var cases = new StringBuilder();
        bool? explicitIds = null;
        foreach (var method in service.GetMembers().OfType<IMethodSymbol>().OrderBy(m => m.Name, StringComparer.Ordinal))
        {
            var access = method.GetAttributes().Where(a => a.AttributeClass?.ToDisplayString() is
                "Caldril.ReadAttribute" or "Caldril.WriteAttribute" or "Caldril.InvokeAttribute").ToArray();
            if (access.Length == 0)
                continue;
            if (access.Length != 1 || method.IsStatic || method.Arity != 0 || method.MethodKind != MethodKind.Ordinary ||
                method.RefKind != RefKind.None || method.DeclaredAccessibility != Accessibility.Public ||
                method.Parameters.Any(p => p.RefKind != RefKind.None || p.IsParams || p.IsOptional))
                throw new InvalidContract(method, "Choose exactly one of [Read], [Write] and [Invoke] on a public instance method with ordinary parameters.");
            var rights = access[0].AttributeClass!.Name switch { "ReadAttribute" => 32u, "WriteAttribute" => 64u, _ => 16u };
            var waits = access[0].NamedArguments.Any(p => p.Key == "Waits" && p.Value.Value is true);
            var id = access[0].ConstructorArguments.FirstOrDefault().Value is uint number ? number : 0;
            explicitIds ??= id != 0;
            if (explicitIds != (id != 0))
                throw new InvalidContract(method, "Specify operation IDs for every exposed method or leave them all implicit.");
            if (id == 0)
                id = (uint)operations.Count + 1;
            var name = Camel(method.Name.EndsWith("Async", StringComparison.Ordinal)
                ? method.Name.Substring(0, method.Name.Length - 5) : method.Name);
            if (!GuestModule.Identifier(name) || operations.Any(op => op.Name == name || op.Id == id))
                throw new InvalidContract(method, "Guest method names and operation IDs must each be unique. Overloads are not supported.");

            var parameters = new List<Field>();
            var arguments = new List<string>();
            foreach (var p in method.Parameters)
            {
                if (p.Type.ToDisplayString() == "System.Threading.CancellationToken" && p.Ordinal == method.Parameters.Length - 1)
                {
                    arguments.Add("cancel");
                    continue;
                }
                var paramName = Camel(p.Name);
                if (!GuestModule.Identifier(paramName) || parameters.Any(f => f.Name == paramName))
                    throw new InvalidContract(p, "Use distinct parameter names that are valid TypeScript identifiers.");
                var arg = Describe(p, p.Type);
                parameters.Add(new(paramName, arg.Wire));
                arguments.Add(arg.Read());
            }

            var resultType = method.ReturnType;
            var async = false;
            if (resultType is INamedTypeSymbol task && task.ContainingNamespace.ToDisplayString() == "System.Threading.Tasks"
                && task.Name is "Task" or "ValueTask")
            {
                async = true;
                resultType = task.TypeArguments.Length == 0 ? null : task.TypeArguments[0];
            }
            var result = resultType == null || resultType.SpecialType == SpecialType.System_Void ? null : Describe(method, resultType);
            operations.Add(new(name, id, rights, waits, parameters.ToArray(), result?.Wire ?? new("void")));
            cases.Append("                case ").Append(UInt(id)).AppendLine(":").AppendLine("                {");
            for (var i = 0; i < parameters.Count; ++i)
            {
                var local = "arg" + i.ToString(CultureInfo.InvariantCulture);
                cases.Append("                    var ").Append(local).Append(" = ").Append(arguments[i]).AppendLine(";");
                arguments[i] = local;
            }
            cases.AppendLine("                    if (reader.Remaining != 0) return global::Caldril.Hosting.ServiceAnswer.Error(1);");
            var call = "service.@" + method.Name + "(" + string.Join(", ", arguments) + ")";
            if (async)
                call = "await " + call + ".ConfigureAwait(false)";
            if (result == null)
            {
                cases.Append("                    ").Append(call).AppendLine(";");
                cases.AppendLine("                    return global::Caldril.Hosting.ServiceAnswer.Response(global::System.Array.Empty<byte>());");
            }
            else
            {
                cases.Append("                    var result = ").Append(call).AppendLine(";");
                cases.AppendLine("                    var writer = new global::Caldril.Hosting.ServiceWriter();");
                result.Write(cases, "result");
                cases.AppendLine("                    return global::Caldril.Hosting.ServiceAnswer.Response(writer.ToArray());");
            }
            cases.AppendLine("                }");
        }
        if (operations.Count == 0)
            throw new InvalidContract(service, "Mark each operation available to guests with [Read], [Write] or [Invoke].");

        var module = GuestModule.Render(alias, GuestModule.KindToken, version, operations);
        var descriptor = string.Join(", ", operations.Select(op =>
            "new global::Caldril.Hosting.ServiceOperationDescriptor(" + UInt(op.Id) + ", " +
            UInt(op.Rights) + (op.Waits ? ", true" : "") + ")"));
        var code = $$"""
            // <auto-generated/>
            #nullable enable
            namespace Caldril.GeneratedBindings
            {
                internal static class Binding{{index}}
                {
                    [global::System.Runtime.CompilerServices.ModuleInitializer]
                    internal static void Register() =>
                        global::Caldril.GeneratedService<{{FullType(service)}}>.Register(static (host, service) =>
                            host.Bind({{Literal(alias)}}, {{kind.ToString(CultureInfo.InvariantCulture)}}, {{UInt(GuestModule.ContractId(alias))}},
                                {{UInt(version)}}, {{Literal(module)}},
                                new global::Caldril.Hosting.ServiceOperationDescriptor[] { {{descriptor}} },
                                async (op, payload, cancel) =>
                                {
                                    await global::System.Threading.Tasks.Task.Yield();
                                    cancel.ThrowIfCancellationRequested();
                                    var reader = new global::Caldril.Hosting.ServiceReader(payload);
                                    switch (op)
                                    {
            {{cases}}
                                        default: return global::Caldril.Hosting.ServiceAnswer.Error(1);
                                    }
                                }));
                }
            }
            """;
        output.AddSource($"Caldril.Binding{index}.g.cs", SourceText.From(code, Encoding.UTF8));
    }

    private sealed record Shape(FieldType Wire, string Type, (string Property, Shape Shape)[]? Members = null)
    {
        internal string Read() => Members == null
            ? Wire.Wire == "bool" ? "global::Caldril.ServiceValues.ReadBoolean(ref reader)" : "reader.Read" + Method(Wire.Wire) + "()"
            : "new " + Type + "(" + string.Join(", ", Members.Select(p => p.Shape.Read())) + ")";

        internal void Write(StringBuilder code, string value)
        {
            if (Members == null)
                code.Append("                    writer.Write").Append(Method(Wire.Wire)).Append('(').Append(value)
                    .AppendLine(Wire.Wire == "bool" ? " ? 1 : 0);" : ");");
            else
                foreach (var (property, shape) in Members)
                    shape.Write(code, value + ".@" + property);
        }

        private static string Method(string type) => type switch
        {
            "i32" or "bool" => "Int32", "i64" => "Int64", "f64" => "Double", "f32" => "Single",
            "string" => "String", "bytes" => "Bytes", _ => throw new InvalidOperationException(type),
        };
    }

    private static Shape Describe(ISymbol location, ITypeSymbol type, int depth = 0)
    {
        if (type.NullableAnnotation == NullableAnnotation.Annotated)
            throw new InvalidContract(location, "Use non-null service values.");
        var wire = type.SpecialType switch
        {
            SpecialType.System_Int32 => "i32", SpecialType.System_Int64 => "i64",
            SpecialType.System_Boolean => "bool", SpecialType.System_String => "string",
            SpecialType.System_Double => "f64", SpecialType.System_Single => "f32",
            _ => type is IArrayTypeSymbol { Rank: 1, ElementType.SpecialType: SpecialType.System_Byte } ? "bytes" : null,
        };
        if (wire != null)
            return new(new(wire), FullType(type));
        if (type is not INamedTypeSymbol { IsRecord: true, Arity: 0 } record || depth >= 8)
            throw new InvalidContract(location, "Use int, long, float, double, bool, string, byte[] or a nonrecursive positional record.");
        var constructors = record.InstanceConstructors.Where(c => c.DeclaredAccessibility == Accessibility.Public && c.Parameters.Length > 0).ToArray();
        if (constructors.Length != 1)
            throw new InvalidContract(location, "Use a record with one public nonempty constructor.");
        var members = new List<(string, Shape)>();
        var fields = new List<Field>();
        foreach (var p in constructors[0].Parameters)
        {
            var property = record.GetMembers(p.Name).OfType<IPropertySymbol>().FirstOrDefault();
            var name = Camel(p.Name);
            if (property?.GetMethod?.DeclaredAccessibility != Accessibility.Public ||
                !SymbolEqualityComparer.Default.Equals(p.Type, property.Type) || !GuestModule.Identifier(name) ||
                fields.Any(field => field.Name == name))
                throw new InvalidContract(location, "Each record parameter needs a matching public property and a unique guest name.");
            var member = Describe(location, p.Type, depth + 1);
            members.Add((p.Name, member));
            fields.Add(new(name, member.Wire));
        }
        return new(new("record", fields.ToArray()), FullType(type), members.ToArray());
    }
}
