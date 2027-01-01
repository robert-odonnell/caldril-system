using System.Buffers.Binary;
using System.Collections.Immutable;
using System.Text.Json;
using Caldril.Bytecode;
using Caldril.Modules;
using Caldril.Rmod;

if (args is ["dump", var input])
{
    var module = ModuleReader.Read(File.ReadAllBytes(input));
    Dump(module);
}
else if (args is ["rewrite", var source, var edits, var output])
{
    var module = ModuleReader.Read(File.ReadAllBytes(source));
    await Rewrite(module, edits, output);
}
else
{
    throw new ArgumentException("Use dump INPUT or rewrite INPUT EDITS OUTPUT.");
}

static void Dump(ModuleImage module)
{
    // spec: RMOD-ORIGINS-001(2). The VM reports the original module at
    // trace sites even when several libraries share a single image.
    var origins = module.Origins.SelectMany(origin => origin.Files.Select(file =>
        (Scope: origin.Identity.Value + "/" + file, Name: origin.Identity.Value)))
        .ToDictionary(entry => entry.Scope, entry => entry.Name, StringComparer.Ordinal);
    var typeIds = new Dictionary<ModuleTypeReference, int>();
    object Slot(ValueSlotDescriptor slot)
    {
        if (!typeIds.TryGetValue(slot.SemanticType, out var id))
            typeIds.Add(slot.SemanticType, id = typeIds.Count);
        return new
        {
            id,
            kind = slot.Kind.ToString(),
            role = slot.Role.ToString(),
            type = slot.SemanticType.ToString()
        };
    }

    uint? StampedArity(BodyPatchSite.CallTemplate patch)
    {
        if (module.Instantiations[patch.Request].Template is not TemplateTargetIdentity.Callable callable)
            throw new InvalidDataException("CALL patch does not name a callable.");
        var arities = module.Templates.Where(template => template.Identity == callable.Identity)
            .Select(template => template.Body.Frame.ArgumentCount).Distinct().ToArray();
        return arities.Length == 1 ? arities[0] : null;
    }

    object Function(CompiledFunction function)
    {
        var scope = function.Identity.Owner switch
        {
            SymbolOwnerIdentity.Namespace ns => ns.Path.Segments,
            SymbolOwnerIdentity.Type type => type.Definition.Namespace.Segments,
            _ => throw new InvalidDataException("Unknown function owner.")
        };
        var frame = function.Body.Frame;
        var indirectArities = function.Body.IndirectCalls.ToDictionary(
            site => (int)site.Instruction.Value, site => site.Signature.Parameters.Length + 1);
        var stampedCalls = function.Body.Patches.OfType<BodyPatchSite.CallTemplate>()
            .ToDictionary(patch => (int)patch.Instruction.Value, StampedArity);
        return new
        {
            name = function.Identity.Name,
            origin = scope.Length > 0 && origins.TryGetValue(scope[0], out var name) ? name : module.Identity.Value,
            args = frame.ArgumentCount,
            codeBytes = function.Body.Code.Length,
            memory = frame.LocalMemorySize,
            registers = frame.Registers.Select(Slot),
            locals = frame.Locals.Select(Slot),
            storage = frame.LocalStorage.Select(slot => slot.Kind.ToString()),
            handlers = function.Body.Handlers.Length,
            instructions = Decode(function.Body.Code).Select(inst => new
            {
                pc = inst.Pc,
                next = inst.Next,
                stampedArity = stampedCalls.GetValueOrDefault(inst.Pc),
                indirectArity = indirectArities.GetValueOrDefault(inst.Pc),
                op = inst.Description.Mnemonic,
                operands = inst.Operands,
                roles = inst.Description.Operands.Select(role => role.ToString())
            })
        };
    }

    Console.WriteLine(JsonSerializer.Serialize(new
    {
        name = module.Identity.Value,
        functions = module.Functions.Select(Function),
        templates = module.Templates.Select(template =>
            Function(new CompiledFunction(template.Identity, template.Signature, template.Body))),
        imports = module.Imports.Select(import => import is ModuleImport.Callable function
            ? (int?)function.ExpectedSignature.Parameters.Length : null)
    }));
}

// Patch per-instruction edits keyed by old PC. Branches and link-time evidence keep
// their old target identity and are relocated after the hand-written edits are laid out.
static async Task Rewrite(ModuleImage module, string editsPath, string output)
{
    var edits = JsonSerializer.Deserialize<Dictionary<string, Edit>>(File.ReadAllText(editsPath))
        ?? throw new InvalidDataException("No functions in edit file.");
    var functions = module.Functions.Select(function =>
    {
        if (!edits.Remove(function.Identity.Name, out var edit))
            return function;
        var body = function.Body;
        if (!body.TryRegions.IsEmpty || !body.Handlers.IsEmpty || !body.Relocations.IsEmpty)
            throw new InvalidDataException("Example rewriter requires functions without handlers or relocations.");
        var original = Decode(body.Code).ToArray();
        var target = new Dictionary<int, int>();
        var kept = new List<(int Start, Instruction Inst)>();
        int pc = 0;
        foreach (var old in original)
        {
            target.Add(old.Pc, pc);
            edit.Instructions.Remove(old.Pc.ToString("x"), out var change);
            if (change is { Length: 0 })
                continue;
            Instruction[] replacements = change == null
                ? [old]
                : change.Split('|').Select(piece => ParseEdit(old, piece)).ToArray();
            foreach (var inst in replacements)
            {
                int size = 1 + Widths(inst.Description.Layout).Sum();
                kept.Add((pc, inst with { Next = pc + size }));
                pc += size;
            }
        }
        if (edit.Instructions.Count != 0)
            throw new InvalidDataException("Edits reference absent instruction PCs.");
        target.Add(body.Code.Length, pc);
        InstructionOffset Remap(InstructionOffset old) => new((uint)target[(int)old.Value]);
        var bytes = new byte[pc];
        foreach (var (start, inst) in kept)
        {
            int offset = start;
            bytes[offset++] = (byte)inst.Description.OpCode;
            int index = 0;
            foreach (var width in Widths(inst.Description.Layout))
            {
                long value = inst.Operands[index];
                if (inst.Description.Operands[index] == OperandRole.BranchDisplacement)
                    value = target[(int)value] - inst.Next;
                WriteOperand(bytes.AsSpan(offset, width), value);
                offset += width;
                index++;
            }
        }
        var frame = body.Frame;
        var registers = edit.Registers.Select(i => i >= 0 ? frame.Registers[i] : frame.Locals[-1 - i])
            .ToImmutableArray();
        var locals = edit.Locals.Select(i => frame.Locals[i]).ToImmutableArray();
        var storage = edit.Locals.Select(i => frame.LocalStorage[i]).ToImmutableArray();
        return function with { Body = body with
        {
            Frame = frame with
            {
                RegisterCount = (uint)registers.Length,
                LocalCount = (uint)locals.Length,
                Registers = registers,
                Locals = locals,
                LocalStorage = storage
            },
            Code = [.. bytes],
            DebugSpans = [],
            Patches = [.. body.Patches.Select(patch => patch switch
            {
                BodyPatchSite.ConstTid tid => (BodyPatchSite)(tid with
                {
                    Destination = tid.Destination with { Instruction = Remap(tid.Destination.Instruction) }
                }),
                BodyPatchSite.CallTemplate call => call with { Instruction = Remap(call.Instruction) },
                BodyPatchSite.VirtualTemplate call => call with { Instruction = Remap(call.Instruction) },
                _ => throw new InvalidDataException("Unknown patch.")
            })],
            IndirectCalls = [.. body.IndirectCalls.Select(call => call with { Instruction = Remap(call.Instruction) })]
        }};
    }).ToImmutableArray();
    if (edits.Count != 0)
        throw new InvalidDataException("Edit names absent functions: " + string.Join(", ", edits.Keys));
    var rewritten = module with { Functions = functions };
    var verification = ModuleVerifier.Verify(rewritten);
    if (!verification.IsValid)
        throw new InvalidDataException(string.Join(Environment.NewLine, verification.Errors));
    await RmodV6Writer.WriteFileAsync(output, rewritten, default);
}

static Instruction ParseEdit(Instruction old, string change)
{
    var pieces = change.Split(' ', StringSplitOptions.RemoveEmptyEntries);
    var description = Enum.GetValues<OpCode>().Select(RmodV6Catalog.Describe)
        .Single(op => op.Mnemonic == pieces[0]);
    long[] operands = pieces.Skip(1).Select(long.Parse).ToArray();
    if (operands.Length != description.Operands.Count)
        throw new InvalidDataException($"Wrong operand count for {change} at {old.Pc:x}.");
    return old with { Description = description, Operands = operands };
}

static IEnumerable<Instruction> Decode(ImmutableArray<byte> code)
{
    int pc = 0;
    while (pc < code.Length)
    {
        int start = pc;
        var descriptor = RmodV6Catalog.Describe((OpCode)code[pc++]);
        var widths = Widths(descriptor.Layout);
        var operands = new long[widths.Length];
        for (int index = 0; index < widths.Length; index++)
        {
            var width = widths[index];
            operands[index] = ReadOperand(code.AsSpan(pc, width), descriptor.Operands[index]);
            pc += width;
        }
        for (int index = 0; index < widths.Length; index++)
            if (descriptor.Operands[index] == OperandRole.BranchDisplacement)
                operands[index] += pc;
        yield return new Instruction(start, pc, descriptor, operands);
    }
}

static int[] Widths(OperandLayout layout) => layout switch
{
    OperandLayout.None => [],
    OperandLayout.U16 => [2],
    OperandLayout.U16U16 => [2, 2],
    OperandLayout.U16U16U16 => [2, 2, 2],
    OperandLayout.U16I32 or OperandLayout.U16U32 => [2, 4],
    OperandLayout.U16U8 => [2, 1],
    OperandLayout.I32 => [4],
    OperandLayout.U16U16U32U32 => [2, 2, 4, 4],
    OperandLayout.U16U16U32 => [2, 2, 4],
    OperandLayout.U16U16U16U32 => [2, 2, 2, 4],
    OperandLayout.U16I64 => [2, 8],
    _ => throw new InvalidDataException("Unknown operand layout.")
};

static long ReadOperand(ReadOnlySpan<byte> bytes, OperandRole role) => bytes.Length switch
{
    1 => bytes[0],
    2 => BinaryPrimitives.ReadUInt16LittleEndian(bytes),
    4 when role is OperandRole.BranchDisplacement or OperandRole.SignedImmediate32
        => BinaryPrimitives.ReadInt32LittleEndian(bytes),
    4 => BinaryPrimitives.ReadUInt32LittleEndian(bytes),
    8 => BinaryPrimitives.ReadInt64LittleEndian(bytes),
    _ => throw new InvalidDataException("Unknown operand width.")
};

static void WriteOperand(Span<byte> bytes, long value)
{
    switch (bytes.Length)
    {
        case 1: bytes[0] = checked((byte)value); break;
        case 2: BinaryPrimitives.WriteUInt16LittleEndian(bytes, checked((ushort)value)); break;
        case 4: BinaryPrimitives.WriteUInt32LittleEndian(bytes, unchecked((uint)value)); break;
        case 8: BinaryPrimitives.WriteInt64LittleEndian(bytes, value); break;
        default: throw new InvalidDataException("Unknown operand width.");
    }
}

record Instruction(int Pc, int Next, OpCodeDescriptor Description, long[] Operands);
record Edit(int[] Registers, int[] Locals, Dictionary<string, string> Instructions);
