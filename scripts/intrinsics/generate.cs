// Generates every copy of the declared intrinsic table, caldril-contracts/intrinsics.json
// (engineering/intrinsic-table-design.html), and with --check
// fails when a checked-in copy differs from what the table gives.
//
//   dotnet run scripts/intrinsics/generate.cs -- --root <repository> [--check]
//
// Run through `rl run intrinsics.generate` and `rl run intrinsics.check`.
// The copies:
//   components/caldril-vm/src/runtime/vm/intrinsic_table.generated.h     ids, arities, retired set, grants, flags, names
//   components/caldril-vm/src/runtime/vm/intrinsic_dispatch.generated.h  the switch from id to handler, grant checks first
//   components/caldril-compiler/src/csharp/Caldril.Rmod.Assembler/IntrinsicCatalog.generated.cs
//   components/caldril-contracts/IntrinsicLifecycle.json  the ledger the compiler tests read
//   components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Library/lib.profile.d.ts  String's intrinsic members

using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;

var root = Directory.GetCurrentDirectory();
var check = false;
for (var i = 0; i < args.Length; i++)
{
    if (args[i] == "--root" && i + 1 < args.Length) root = args[++i];
    else if (args[i] == "--check") check = true;
    else { Console.Error.WriteLine($"intrinsics: unknown argument {args[i]}"); return 2; }
}

const string TablePath = "components/caldril-contracts/intrinsics.json";
var table = JsonNode.Parse(File.ReadAllText(Path.Combine(root, TablePath)))!.AsObject();
var entries = table["intrinsics"]!.AsArray().Select(node => new Entry(node!.AsObject())).ToList();
var problems = Validate(entries);
// INTRINSIC-004(3): the dispatch checks an intrinsic's grant. Only the
// headers the table names may read the isolate's ambient authority, each for
// the reason it gives.
var ambientReaders = table["ambientReaders"]!.AsObject().Select(pair => pair.Key).ToHashSet();
foreach (var header in Directory.GetFiles(Path.Combine(root, "components/caldril-vm/src/runtime/vm/intrinsics"), "*.h").Order(StringComparer.Ordinal))
{
    var source = File.ReadAllText(header);
    if ((source.Contains("ambientRights(", StringComparison.Ordinal) || source.Contains("ambientCapability(", StringComparison.Ordinal)) &&
        !ambientReaders.Contains(Path.GetFileName(header)))
        problems.Add($"{Path.GetFileName(header)} reads the isolate's ambient authority: declare the intrinsic's grant in the table instead (INTRINSIC-004(3)), or name the header in ambientReaders with its reason");
}
if (problems.Count > 0)
{
    foreach (var problem in problems) Console.Error.WriteLine($"{TablePath}: {problem}");
    return 1;
}

var outputs = new List<(string Path, string Text)>
{
    ("components/caldril-vm/src/runtime/vm/intrinsic_table.generated.h", CppTable(entries)),
    ("components/caldril-vm/src/runtime/vm/intrinsic_dispatch.generated.h", CppDispatch(entries, table["handlerHeaders"]!.AsArray().Select(h => (string)h!).ToList())),
    ("components/caldril-compiler/src/csharp/Caldril.Rmod.Assembler/IntrinsicCatalog.generated.cs", CSharpCatalog(entries)),
    ("components/caldril-contracts/IntrinsicLifecycle.json", Ledger(entries)),
};
const string ProfilePath = "components/caldril-compiler/src/csharp/Caldril.TypeScript.Frontend/Library/lib.profile.d.ts";
// A Windows checkout may hold these files with CRLF line ends (.gitattributes
// pins only *.sh to LF), as eng/generate-conformance.ps1 allows for: the
// generator reads and compares in LF, and writes a file back with the line
// ends it had.
static string ReadLf(string path) => File.ReadAllText(path).Replace("\r\n", "\n", StringComparison.Ordinal);
try
{
    outputs.Add((ProfilePath, Profile(ReadLf(Path.Combine(root, ProfilePath)), entries)));
}
catch (InvalidOperationException failure)
{
    Console.Error.WriteLine($"intrinsics: {failure.Message}");
    return 1;
}

var differing = 0;
foreach (var (path, generated) in outputs)
{
    // Raw string literals can carry CRLF from a Windows checkout of this generator.
    var text = generated.Replace("\r\n", "\n", StringComparison.Ordinal);
    var full = Path.Combine(root, path);
    var raw = File.Exists(full) ? File.ReadAllText(full) : null;
    if (raw?.Replace("\r\n", "\n", StringComparison.Ordinal) == text) continue;
    if (check)
    {
        Console.Error.WriteLine($"intrinsics: {path} differs from what {TablePath} gives; run `rl run intrinsics.generate`");
        differing++;
    }
    else
    {
        var crlf = raw is not null && raw.Contains("\r\n", StringComparison.Ordinal);
        File.WriteAllText(full, crlf ? text.Replace("\n", "\r\n", StringComparison.Ordinal) : text, new UTF8Encoding(false));
        Console.WriteLine($"intrinsics: wrote {path}");
    }
}
if (check && differing > 0) return 1;
Console.WriteLine(check
    ? $"intrinsics: every generated copy agrees with {TablePath} ({entries.Count} intrinsics)"
    : $"intrinsics: {outputs.Count} copies are up to date with {TablePath} ({entries.Count} intrinsics)");
return 0;

// ---- the table ---------------------------------------------------------------

static List<string> Validate(List<Entry> entries)
{
    var problems = new List<string>();
    var ids = new HashSet<int>();
    var names = new HashSet<string>();
    var last = 0;
    foreach (var e in entries)
    {
        if (e.Id <= last) problems.Add($"intrinsic {e.Id}: entries are in increasing id order, and an id is listed once");
        last = e.Id;
        if (!ids.Add(e.Id)) problems.Add($"intrinsic {e.Id}: listed twice");
        if (!names.Add(e.Name)) problems.Add($"intrinsic {e.Id}: the name {e.Name} is taken");
        if (e.Lifecycle is not ("live" or "retired")) problems.Add($"intrinsic {e.Id}: lifecycle is live or retired");
        if (e.Surface is not ("public" or "internal" or "legacy" or "retired")) problems.Add($"intrinsic {e.Id}: surface is public, internal, legacy or retired");
        if ((e.Surface == "retired") != !e.Live) problems.Add($"intrinsic {e.Id}: a retired intrinsic, and only one, has the retired surface");
        if (e.Arity is < 0 or > 254) problems.Add($"intrinsic {e.Id}: arity is 0 to 254");
        if (e.Surface == "public" && e.Prelude is null) problems.Add($"intrinsic {e.Id}: a public intrinsic has a prelude name");
        if (e.Surface != "public" && e.Prelude is not null) problems.Add($"intrinsic {e.Id}: only a public intrinsic has a prelude name");
        // The signature is data the tools read: each parameter's type, and the result, is one whole type.
        foreach (var type in e.Parameters.Select(p => p.Type).Concat(e.Result is { } result ? [result] : []))
            if (!WholeType(type)) problems.Add($"intrinsic {e.Id}: `{type}` is not one whole type; a parameter's type and the result each close every bracket they open");
        if (e.StatesRegisters &&
            (e.Witnesses.Count + e.Parameters.Count != e.Arity || RegisterSignature(e).Contains('?')))
            problems.Add($"intrinsic {e.Id}: the verified call window needs a known representation for each operand");
        if (e.Live)
        {
            if (e.Handler is null && !e.Flags.Contains("opcode-only")) problems.Add($"intrinsic {e.Id}: a live intrinsic names its handler");
            if (!e.Node.ContainsKey("grant")) problems.Add($"intrinsic {e.Id}: a live intrinsic states its grant, null for none");
            if (e.FixedGrant is { } grant)
            {
                if (ServiceKind(grant.Service) is null) problems.Add($"intrinsic {e.Id}: unknown service {grant.Service}");
                if (grant.Rights.Count == 0 || grant.Rights.Any(r => Right(r) is null)) problems.Add($"intrinsic {e.Id}: a grant names one or more of read, write, invoke, delegate");
            }
            else if (e.Node["grant"] is JsonValue value && (string?)value is not ("capability" or "argument"))
                problems.Add($"intrinsic {e.Id}: a grant is null, a fixed grant, \"capability\" or \"argument\"");
            if (e.Documentation is { } doc && (doc.Contains('"') || doc.Contains('\\') || doc.Contains("; cost:")))
                problems.Add($"intrinsic {e.Id}: documentation has no quote or backslash or cost expression");
        }
        else if (e.Handler is not null || e.Node["grant"] is not null)
            problems.Add($"intrinsic {e.Id}: a retired intrinsic has no handler or grant");
    }
    return problems;
}

// One type: every bracket it opens it closes, and no `,` or `:` stands
// outside them (an arrow's `>` is not a bracket).
static bool WholeType(string type)
{
    var depth = 0;
    foreach (var c in type.Replace("->", "", StringComparison.Ordinal))
    {
        if (c is '(' or '<' or '[') depth++;
        else if (c is ')' or '>' or ']') { if (--depth < 0) return false; }
        else if (c is ',' or ':' && depth == 0) return false;
    }
    return depth == 0 && type.Trim().Length > 0;
}

static string? ServiceKind(string service) => service switch
{
    "console" => "Console",
    "file-system" => "FileSystem",
    "clock" => "Clock",
    "args" => "Args",
    "spawn" => "Spawn",
    _ => null,
};

static string? Right(string right) => right switch
{
    "read" => "kRead",
    "write" => "kWrite",
    "invoke" => "kInvoke",
    "delegate" => "kDelegate",
    _ => null,
};

static string GrantText(Entry e, Grant grant) =>
    $"{e.Prelude ?? e.Name} requires {grant.Service}:{string.Join('+', grant.Rights)}";

// ---- C++ ---------------------------------------------------------------------

static string Header(string comment) =>
    $"{comment} Generated from caldril-contracts/intrinsics.json by `rl run intrinsics.generate`.\n" +
    $"{comment} Do not edit: change the table and regenerate (`rl run intrinsics.check` holds them equal).\n";

static string CppTable(List<Entry> entries)
{
    var last = entries.Max(e => e.Id);
    var byId = entries.ToDictionary(e => e.Id);
    var s = new StringBuilder();
    s.Append(Header("//"));
    s.Append("""
#pragma once

#include <array>
#include <cstdint>
#include <optional>

#include "runtime/vm/grants.h"

namespace caldril::vm {

// Stable RMOD v6 intrinsic identifiers consumed by CALL_INTRINSIC.
enum class IntrinsicId : uint16_t {
  None = 0,

""");
    foreach (var e in entries)
        s.Append($"  {e.Name} = {e.Id},{(e.Live ? "" : " // retired")}\n");
    s.Append("};\n\n");
    s.Append($"constexpr uint16_t kLastIntrinsicId = {last};\n\n");
    s.Append("""
// Retired identities stay reserved (INTRINSIC-005) and both verifiers refuse
// a call to one.
constexpr bool isRetiredIntrinsicId(uint16_t id) {
  switch (id) {

""");
    foreach (var e in entries.Where(e => !e.Live))
        s.Append($"    case {e.Id}: // {e.Name}\n");
    s.Append("      return true;\n    default:\n      return false;\n  }\n}\n\n");
    s.Append("// Machine argument counts, indexed by IntrinsicId. Entry zero is invalid.\n");
    s.Append("constexpr uint8_t kUnassignedArity = 0xff;\n");
    s.Append("constexpr std::array<uint8_t, kLastIntrinsicId + 1> kIntrinsicArgumentCounts = {{\n");
    for (var id = 0; id <= last; id++)
    {
        var value = id == 0 ? "0" : byId.TryGetValue(id, out var e) ? e.Arity.ToString() : "kUnassignedArity";
        s.Append($"  {value},{(byId.TryGetValue(id, out var named) ? $" // {id} {named.Name}" : $" // {id}")}\n");
    }
    s.Append("}};\n\n");
    s.Append("""
// spec: INTRINSIC-003(1)
constexpr std::optional<uint8_t> intrinsicArgumentCountFromId(uint16_t id) {
  if (id == 0 || id > kLastIntrinsicId || kIntrinsicArgumentCounts[id] == kUnassignedArity)
    return std::nullopt;
  return kIntrinsicArgumentCounts[id];
}

// The name a diagnostic or a disassembly gives an intrinsic: its Prelude name
// when it has one, its table name otherwise; nullptr for an unassigned id.
constexpr const char* intrinsicName(uint16_t id) {
  switch (id) {

""");
    foreach (var e in entries)
        s.Append($"    case {e.Id}: return \"{e.Prelude ?? e.Name}\";\n");
    s.Append("    default: return nullptr;\n  }\n}\n\n");
    s.Append("""
// A fixed grant an intrinsic requires (the table's `grant`): the dispatch
// checks it before the handler runs and traps GrantMissing with `text`
// (INTRINSIC-004(3)). Intrinsics whose authority is a capability operand, or
// the service an operand names, have none here.
struct IntrinsicFixedGrant {
  ServiceKind service;
  uint32_t rights;
  const char* text;
};

constexpr std::optional<IntrinsicFixedGrant> intrinsicFixedGrant(uint16_t id) {
  switch (id) {

""");
    foreach (var e in entries.Where(e => e.FixedGrant is not null))
    {
        var grant = e.FixedGrant!;
        var rights = string.Join(" | ", grant.Rights.Select(r => "service_rights::" + Right(r)));
        s.Append($"    case {e.Id}: return IntrinsicFixedGrant{{ServiceKind::{ServiceKind(grant.Service)}, {rights}, \"{GrantText(e, grant)}\"}};\n");
    }
    s.Append("    default: return std::nullopt;\n  }\n}\n\n");
    s.Append("// The verifier's special cases, as the table's flags name them.\n");
    s.Append(FlagFunction(entries, "intrinsicNeedsModuleInit", "needs-module-init", "// spec: VM-VER-018(1): module state exists only for a module that carries MODULE_INIT."));
    s.Append(FlagFunction(entries, "intrinsicIsOpcodeOnly", "opcode-only", "// spec: INTRINSIC-006(2): lowered to its own opcode; never an intrinsic call."));
    s.Append("// spec: VM-TRAP-012(2): the register that must hold a reference-typed value, if any.\n");
    s.Append("constexpr std::optional<uint16_t> intrinsicReferenceOperand(uint16_t id) {\n  switch (id) {\n");
    foreach (var e in entries)
        foreach (var flag in e.Flags.Where(f => f.StartsWith("reference-operand:", StringComparison.Ordinal)))
            s.Append($"    case {e.Id}: return {flag["reference-operand:".Length..]};\n");
    s.Append("    default: return std::nullopt;\n  }\n}\n\n");
    s.Append("// The registers that must be declared Handle, as a bit set.\n");
    var handleMasks = entries.Select(e => (e.Id, Mask: HandleRegisters(e))).Where(e => e.Mask != 0).ToArray();
    if (handleMasks.Length == 0)
        s.Append("constexpr uint32_t intrinsicHandleRegisters(uint16_t) {\n  return 0;\n}\n\n");
    else
    {
        s.Append("constexpr uint32_t intrinsicHandleRegisters(uint16_t id) {\n  switch (id) {\n");
        foreach (var (id, mask) in handleMasks)
            s.Append($"    case {id}: return 0x{mask:x}u;\n");
        s.Append("    default: return 0;\n  }\n}\n\n");
    }
    s.Append(RegisterSignatureComment("// "));
    s.Append("constexpr const char* intrinsicRegisterSignature(uint16_t id) {\n  switch (id) {\n");
    foreach (var e in entries.Where(e => e.StatesRegisters))
        s.Append($"    case {e.Id}: return \"{RegisterSignature(e)}\";\n");
    s.Append("    default: return nullptr;\n  }\n}\n\n");
    s.Append("} // namespace caldril::vm\n");
    return s.ToString();
}

static uint HandleRegisters(Entry entry) =>
    entry.Flags.Where(flag => flag.StartsWith("handle-registers:", StringComparison.Ordinal))
        .SelectMany(flag => flag["handle-registers:".Length..].Split(',').Select(int.Parse))
        .Aggregate(0u, (mask, register) => mask | (1u << register));

// Registers r0 through rN: the result, the type witnesses, then the parameters.
static string RegisterSignature(Entry entry) =>
    new([RegisterKind(entry.Result), .. entry.Witnesses.Select(w => w.StartsWith("array_element_reference_flag", StringComparison.Ordinal) ? 'b' : 't'), .. entry.Parameters.Select(p => RegisterKind(p.Type))]);

static char RegisterKind(string? type) => type?.TrimEnd('?') switch
{
    "void" => '-',
    "object" or "bigint" or "result" => 'o',
    "string" => 's',
    "i32" => 'i',
    "u8" => 'u',
    "i64" => 'l',
    "bool" => 'b',
    "f32" => 'f',
    "f64" => 'd',
    "handle" => 'h',
    "T" or "I" => '*',
    { } array when array.StartsWith("array<", StringComparison.Ordinal) => 'a',
    { } capability when capability.StartsWith("Cap<", StringComparison.Ordinal) => 'c',
    _ => '?',
};

static string RegisterSignatureComment(string indent) =>
    $"{indent}VM-VER-009(3): the declared kinds of registers r0 to rN, for every public intrinsic CALL_INTRINSIC may name.\n" +
    $"{indent}o object, a array, s string, h any reference, c capability, t type witness, i i32, u u8,\n" +
    $"{indent}l i64, b bool, f f32, d f64; * is a type parameter, whose kind its witness decides when the call runs;\n" +
    $"{indent}- is a void result. The last two put no condition on their register.\n";

static string FlagFunction(List<Entry> entries, string function, string flag, string comment)
{
    var s = new StringBuilder();
    s.Append(comment).Append('\n');
    s.Append($"constexpr bool {function}(uint16_t id) {{\n  switch (id) {{\n");
    foreach (var e in entries.Where(e => e.Flags.Contains(flag)))
        s.Append($"    case {e.Id}: // {e.Name}\n");
    s.Append("      return true;\n    default:\n      return false;\n  }\n}\n\n");
    return s.ToString();
}

static string CppDispatch(List<Entry> entries, List<string> headers)
{
    var s = new StringBuilder();
    s.Append(Header("//"));
    s.Append("\n#pragma once\n\n#include <optional>\n\n");
    s.Append("#include \"runtime/vm/intrinsic_abi.h\"\n");
    s.Append("#include \"runtime/vm/intrinsics/intrinsic_handler.h\"\n");
    foreach (var header in headers)
        s.Append($"#include \"runtime/vm/intrinsics/{header}\"\n");
    s.Append("""

namespace caldril::vm::intrinsics {

// An intrinsic's fixed grant, checked before its handler runs
// (INTRINSIC-004(3)): one text for every intrinsic, from the table.
inline void requireIntrinsicGrant(ValueContext& v, ControlContext& c, ServiceKind service,
                                  uint32_t rights, const char* text) {
  if ((v.isolate.ambientRights(service) & rights) != rights)
    throw TrapException(c.instPc, TrapCode::GrantMissing, text);
}

// One case for every live intrinsic, and none for a retired one: the
// verifier refuses a call to a retired or unassigned id before it can run.
inline Step dispatchIntrinsic(IntrinsicId id, ValueContext& v, ControlContext& c) {
  switch (id) {

""");
    foreach (var e in entries.Where(e => e.Live && e.Handler is not null))
    {
        s.Append($"    case IntrinsicId::{e.Name}:\n");
        if (e.FixedGrant is { } grant)
        {
            var rights = string.Join(" | ", grant.Rights.Select(r => "service_rights::" + Right(r)));
            s.Append($"      requireIntrinsicGrant(v, c, ServiceKind::{ServiceKind(grant.Service)}, {rights},\n");
            s.Append($"                            \"{GrantText(e, grant)}\");\n");
        }
        s.Append($"      return {e.Handler}(v, c).execute();\n");
    }
    s.Append("""
    default:
      throw TrapException(c.instPc, TrapCode::InvalidIntrinsic, "unknown intrinsic");
  }
}

} // namespace caldril::vm::intrinsics

""");
    return s.ToString();
}

// ---- C# ----------------------------------------------------------------------

static string CSharpCatalog(List<Entry> entries)
{
    var last = entries.Max(e => e.Id);
    var byId = entries.ToDictionary(e => e.Id);
    var s = new StringBuilder();
    s.Append("// <auto-generated/>\n");
    s.Append(Header("//"));
    s.Append("\nnamespace Caldril.Rmod;\n\npublic enum IntrinsicId : ushort\n{\n");
    for (var i = 0; i < entries.Count; i++)
        s.Append($"    {entries[i].Name} = {entries[i].Id}{(i < entries.Count - 1 ? "," : "")}\n");
    s.Append("}\n\npublic readonly record struct IntrinsicAbiEntry(IntrinsicId Id, byte RuntimeArity);\n\n");
    s.Append("public static class IntrinsicCatalog\n{\n    private const byte Unassigned = byte.MaxValue;\n\n");
    s.Append("    // Machine argument counts, indexed by id; entry zero is invalid.\n");
    s.Append("    private static readonly byte[] arities =\n    [\n");
    for (var id = 0; id <= last; id++)
    {
        var value = id == 0 ? "0" : byId.TryGetValue(id, out var e) ? e.Arity.ToString() : "Unassigned";
        s.Append($"        {value},{(byId.TryGetValue(id, out var named) ? $" // {id} {named.Name}" : $" // {id}")}\n");
    }
    s.Append("    ];\n\n");
    s.Append("    public static bool IsUnassigned(int id) => (uint)id < (uint)arities.Length && arities[id] == Unassigned;\n\n");
    s.Append(RegisterSignatureComment("    // "));
    s.Append("    public static string RegisterSignature(IntrinsicId id) => id switch\n    {\n");
    foreach (var e in entries.Where(e => e.StatesRegisters))
        s.Append($"        IntrinsicId.{e.Name} => \"{RegisterSignature(e)}\",\n");
    s.Append("        _ => \"\",\n    };\n\n");
    s.Append("    // Retired identities stay reserved (INTRINSIC-005); a verifier refuses a call to one.\n");
    s.Append("    public static bool IsRetired(int id) => id switch\n    {\n");
    var retired = entries.Where(e => !e.Live).Select(e => e.Id.ToString()).ToList();
    for (var i = 0; i < retired.Count; i += 12)
        s.Append($"        {string.Join(" or ", retired.Skip(i).Take(12))}{(i + 12 < retired.Count ? " or" : " => true,")}\n");
    s.Append("        _ => false,\n    };\n\n");
    s.Append("""
    public static bool TryGet(IntrinsicId id, out IntrinsicAbiEntry entry)
    {
        var index = (int)id;
        if ((uint)(index - 1) >= (uint)(arities.Length - 1) || IsUnassigned(index))
        {
            entry = default;
            return false;
        }

        entry = new IntrinsicAbiEntry(id, arities[index]);
        return true;
    }
}

""");
    return s.ToString();
}

static string Ledger(List<Entry> entries)
{
    var LedgerJson = new JsonSerializerOptions { Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
    // The ledger's own shape, which IntrinsicLifecycleTests reads.
    var s = new StringBuilder();
    s.Append("{\n");
    s.Append("  \"schemaVersion\": 1,\n");
    s.Append("  \"abiContract\": \"Std Intrinsics v0\",\n");
    s.Append("  \"status\": \"generated from caldril-contracts/intrinsics.json\",\n");
    s.Append($"  \"catalogIdRange\": {{\n    \"first\": {entries.Min(e => e.Id)},\n    \"last\": {entries.Max(e => e.Id)}\n  }},\n");
    s.Append("  \"surfaceCounts\": {\n");
    s.Append($"    \"publicPrelude\": {entries.Count(e => e.Surface == "public")},\n");
    s.Append($"    \"legacyInternal\": {entries.Count(e => e.Surface is "internal" or "legacy")},\n");
    s.Append($"    \"retired\": {entries.Count(e => !e.Live)}\n  }},\n");
    s.Append("  \"entries\": [\n");
    for (var i = 0; i < entries.Count; i++)
    {
        var e = entries[i];
        var surface = e.Surface switch
        {
            "public" => "public-prelude",
            "internal" => "internal-handler",
            "legacy" => "legacy-handler",
            _ => "retired",
        };
        var line = new StringBuilder();
        line.Append($"    {{ \"id\": {e.Id}, \"catalogName\": \"{e.Name}\", \"runtimeArity\": {e.Arity}, ");
        line.Append($"\"lifecycle\": \"{(e.Live ? "active" : "retired")}\", \"surface\": \"{surface}\"");
        if (e.Prelude is not null) line.Append($", \"preludeName\": \"{e.Prelude}\"");
        if (e.Node["replacement"] is { } replacement) line.Append($", \"replacementId\": {replacement.ToJsonString()}");
        var note = (string?)e.Node["note"] ?? (e.Surface is "internal" or "legacy" ? e.Documentation : null);
        if (note is not null) line.Append($", \"note\": {JsonValue.Create(note).ToJsonString(LedgerJson)}");
        line.Append(" }");
        if (i < entries.Count - 1) line.Append(',');
        s.Append(line).Append('\n');
    }
    s.Append("  ]\n}\n");
    return s.ToString();
}

// ---- the TypeScript profile --------------------------------------------------

static string Profile(string text, List<Entry> entries)
{
    const string Begin = "    // <generated by rl run intrinsics.generate from caldril-contracts/intrinsics.json>\n";
    const string End = "    // </generated>\n";
    var start = text.IndexOf(Begin, StringComparison.Ordinal);
    var end = text.IndexOf(End, StringComparison.Ordinal);
    if (start < 0 || end < start)
        throw new InvalidOperationException($"lib.profile.d.ts: the String interface has no generated markers");
    var s = new StringBuilder();
    foreach (var e in entries.Where(e => e.TypeScript is not null).OrderBy(e => e.TypeScript!.Order))
    {
        foreach (var line in Wrap(e.TypeScript!.Documentation, 100 - "    // ".Length))
            s.Append("    // ").Append(line).Append('\n');
        // A row of the profile's differences from JavaScript that the member shows (03-profile.html section 13).
        if (e.TypeScript.Difference is { } row)
            s.Append("    /** @caldril-difference ").Append(row).Append(" */\n");
        s.Append("    ").Append(e.TypeScript.Member).Append(";\n");
    }
    return text[..(start + Begin.Length)] + s + text[end..];
}

static IEnumerable<string> Wrap(string text, int width)
{
    var line = new StringBuilder();
    foreach (var word in text.Split(' '))
    {
        if (line.Length > 0 && line.Length + 1 + word.Length > width)
        {
            yield return line.ToString();
            line.Clear();
        }
        if (line.Length > 0) line.Append(' ');
        line.Append(word);
    }
    if (line.Length > 0) yield return line.ToString();
}

// ---- entries -----------------------------------------------------------------

sealed record Grant(string Service, List<string> Rights);
sealed record Method(string Interface, string Name);
sealed record Parameter(string Name, string Type);
sealed record TypeScriptView(int Order, string Member, string Documentation, string? Difference);

sealed class Entry(JsonObject node)
{
    public JsonObject Node { get; } = node;
    public int Id => (int)Node["id"]!;
    public string Name => (string)Node["name"]!;
    public string Lifecycle => (string)Node["lifecycle"]!;
    public bool Live => Lifecycle == "live";
    public string Surface => (string)Node["surface"]!;
    // Whether CALL_INTRINSIC may name it with the types the table states (VM-VER-009(3)). The
    // handle-registers flag states another window (VM-VER-009(1)).
    public bool StatesRegisters => Live && Surface == "public" && !Flags.Contains("opcode-only") &&
        !Flags.Any(flag => flag.StartsWith("handle-registers:", StringComparison.Ordinal));
    public int Arity => (int)Node["arity"]!;
    public string? Prelude => (string?)Node["prelude"];
    public string? Tier => (string?)Node["tier"];
    public string? Failure => (string?)Node["failure"];
    public string? Documentation => (string?)Node["documentation"];
    public string? Handler => (string?)Node["handler"];
    public string? Result => (string?)Node["result"];
    public List<string> Flags => Node["flags"]?.AsArray().Select(f => (string)f!).ToList() ?? [];
    public List<string> Witnesses => Node["witnesses"]?.AsArray().Select(f => (string)f!).ToList() ?? [];
    public List<string> TypeParameters => Node["typeParameters"]?.AsArray().Select(f => (string)f!).ToList() ?? [];
    public List<Parameter> Parameters => Node["parameters"]?.AsArray()
        .Select(p => new Parameter((string)p!["name"]!, (string)p["type"]!)).ToList() ?? [];
    public Method? Method => Node["method"] is JsonObject m ? new Method((string)m["interface"]!, (string)m["name"]!) : null;
    public Grant? FixedGrant => Node["grant"] is JsonObject g
        ? new Grant((string)g["service"]!, g["rights"]!.AsArray().Select(r => (string)r!).ToList())
        : null;
    public TypeScriptView? TypeScript => Node["views"]?["typescript"] is JsonObject t
        ? new TypeScriptView((int)t["order"]!, (string)t["member"]!, (string)t["documentation"]!, (string?)t["difference"])
        : null;
}
