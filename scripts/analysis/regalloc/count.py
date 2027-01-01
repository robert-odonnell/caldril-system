"""Join executed PCs to the original RMOD and estimate disjoint instruction savings."""

import argparse
import collections
import csv
from pathlib import Path
import json
import re

TRACE = re.compile(r"^(.*?)!(.*?) pc=0x([0-9a-f]+) ([A-Z0-9_]+)")
MODULES = ("policy", "ScopePolicy", "grid-astar", "access-policies")
CASES = ("set", "3", "30", "grid-astar", "access-policies")
POLICY_ENTRIES = {"set": ("policy", "main"), "3": ("ScopePolicy", "check"),
                  "30": ("ScopePolicy", "check")}
D8 = {11: "ArrayGet", 12: "ArraySet", 13: "ArrayLength",
      85: "Cast", 86: "TypeTest", 140: "F64Remainder"}
MOVES = {"MOV", "LD_LOCAL", "ST_LOCAL"}
SAFE_KINDS = {"I32", "U8", "Bool", "F32", "I64", "F64", "Reference"}
RETURNS = {"RET", "THROW", "RETHROW", "RETHROW_HANDLER", "END_FINALLY"}
USES_ONLY = RETURNS | {"BR", "BR_TRUE", "BR_FALSE", "ENTER_FINALLY", "ENTER_STORE",
                      "EXIT_STORE", "CPY_MEM", "ST_FIELD", "ST_FIELD64", "ST_FIELD_WIDE",
                      "STIND_I32", "STIND_U8", "STIND_I64", "STIND_REF", "ST_LOCAL",
                      "UNBOX_STRUCT", "ARR_SET_I32", "ARR_SET_F64"}


def arity(row, module):
    op, ops = row["op"], row["operands"]
    if op in {"CALL", "CALL_WINDOW"}:
        return (module["functions"][ops[0]]["args"]
                if ops[0] < len(module["functions"]) else row["stampedArity"])
    if op in {"CALL_IMPORT", "CALL_IMPORT_WINDOW"}:
        return module["imports"][ops[0]] if ops[0] < len(module["imports"]) else None
    if op in {"CALL_INTRINSIC", "CALL_NATIVE"}:
        return ops[1]
    if "WindowBase" in row["roles"]:
        return row["indirectArity"]
    if op in {"CALL_CLOSURE", "CALL_IFACE", "CALL_VIRT"}:
        return ops[0]
    if op == "ISOLATE_SPAWN":
        return 3
    return None


def is_call(op):
    return op.startswith("CALL") or op == "ISOLATE_SPAWN"


def read_write(row, count, registers):
    op, ops = row["op"], row["operands"]
    if "WindowBase" in row["roles"]:
        base = ops[row["roles"].index("WindowBase")]
        result = ops[row["roles"].index("ResultRegister")]
        end = registers if count is None else base + count
        return set(range(base, end)), set() if result == 0xffff else {result}
    if is_call(op):
        # Unknown local template or import: conservatively reserve every register.
        return set(range(1, count + 1 if count is not None else registers)), {0}
    read = {value for value, role in zip(ops, row["roles"]) if role == "Register"}
    if op == "LD_LOCAL":
        return {registers + ops[1]}, {ops[0]}
    if op == "ST_LOCAL":
        return {ops[1]}, {registers + ops[0]}
    if op == "LD_LOCAL_ADDR":
        return {registers + ops[1]}, {ops[0]}
    if op in USES_ONLY or not read:
        return read, set()
    # The first register in this opcode family is the producer. Preserve
    # a simultaneous read when the same register occurs again as a source.
    dest = ops[0]
    read = {value for value, role in zip(ops[1:], row["roles"][1:]) if role == "Register"}
    return read, {dest}


def function_model(function, module, assume_preserved):
    rows = function["instructions"]
    size = len(function["registers"])
    addresses = {row["pc"]: i for i, row in enumerate(rows)}
    targets = set()
    successors = []
    arities = [arity(row, module) for row in rows]
    for i, row in enumerate(rows):
        edges = []
        if "BranchDisplacement" in row["roles"]:
            branch = row["operands"][row["roles"].index("BranchDisplacement")]
            if branch in addresses:
                targets.add(addresses[branch])
                edges.append(addresses[branch])
        if row["op"] not in RETURNS | {"BR"} and i + 1 < len(rows):
            edges.append(i + 1)
        successors.append(edges)
    rw = [read_write(row, count, size) for row, count in zip(rows, arities)]
    before = [set() for _ in rows]
    after = [set() for _ in rows]
    changed = True
    while changed:
        changed = False
        for i in reversed(range(len(rows))):
            end = set().union(*(before[j] for j in successors[i]))
            uses, defs = rw[i]
            start = uses | (end - defs)
            changed |= start != before[i]
            before[i], after[i] = start, end

    def ordinary(slot):
        return slot["role"] == "Ordinary" and slot["kind"] in SAFE_KINDS

    def same(a, b):
        return ordinary(a) and ordinary(b) and a == b

    def destination_uses(i, register):
        """First uses of the produced value along all CFG paths, until redefinition."""
        work = list(successors[i])
        visited = set()
        found = set()
        while work:
            j = work.pop()
            if j in visited or register not in before[j]:
                continue
            visited.add(j)
            reads, writes = rw[j]
            if register in reads:
                found.add(j)
            if register not in writes:
                work.extend(successors[j])
        return found

    def source_call(i):
        # The emitter takes r0 in the producing block. A second call or a
        # control-flow join ends this attribution.
        for j in reversed(range(i)):
            if j + 1 in targets or successors[j] != [j + 1]:
                break
            if 0 in rw[j][1]:
                return j if is_call(rows[j]["op"]) else None
        return None

    def intrinsic(j):
        return rows[j]["operands"][0] if rows[j]["op"] == "CALL_INTRINSIC" else None

    def unique_producer(i, register):
        for j in reversed(range(i)):
            if j + 1 in targets or successors[j] != [j + 1]:
                break
            if register in rw[j][1]:
                return j
        return None

    window = {}
    result_producer = {}
    argument_user = {}
    packs = collections.defaultdict(lambda: collections.defaultdict(list))
    for i, row in enumerate(rows):
        if row["op"] != "MOV":
            continue
        dest, source = row["operands"]
        if source == 0 and (call := source_call(i)) is not None:
            result_producer[i] = call
        if dest > 0:
            uses = destination_uses(i, dest)
            call_uses = {j for j in uses if is_call(rows[j]["op"])}
            if call_uses and function["registers"][dest]["role"] == "Transport":
                window[i] = "arg"
                if len(uses) == len(call_uses) == 1:
                    call = next(iter(call_uses))
                    argument_user[i] = call
                    packs[call][dest].append(i)
        if i in result_producer:
            window[i] = "result+arg" if i in window else "result"

    classification = ["e" if row["op"] in MOVES else "" for row in rows]
    staged_by_load = set()
    for i, row in enumerate(rows):
        if row["op"] != "MOV" or function["handlers"]:
            continue
        dest, source = row["operands"]
        kind = function["registers"][dest]["kind"]
        if dest == source or (i not in argument_user and ordinary(function["registers"][dest])
                              and kind != "Reference" and dest not in after[i]):
            classification[i] = "a"
            continue
        if i == 0 or i in targets:
            continue
        previous = rows[i - 1]
        if (i not in window and rw[i - 1][1] == {source} and source not in after[i]
              and not is_call(previous["op"])
              and same(function["registers"][dest], function["registers"][source])):
            classification[i] = "a"
        elif i in argument_user and source not in after[i]:
            # v6 permits these producers to write a Transport cell directly.
            # For an LD_LOCAL the typed source remains a GC root. Immediate
            # strings may allocate, and keep their original typed staging.
            j = unique_producer(i, source)
            if (j is not None and rows[j]["op"] in {"LD_LOCAL", "I32_CONST", "BOOL_CONST"}
                    and dest not in before[j] and destination_uses(j, source) == {i}
                    and not any(is_call(rows[k]["op"]) or dest in rw[k][0] | rw[k][1]
                                for k in range(j + 1, i))
                    and function["registers"][source]["kind"] in SAFE_KINDS):
                classification[i] = "a"
                staged_by_load.add(j)

    frame_locals = function["locals"]
    addressed = {row["operands"][1] for row in rows if row["op"] == "LD_LOCAL_ADDR"}
    promotable = {
        i for i, slot in enumerate(frame_locals)
        if ordinary(slot) and i not in addressed and not function["handlers"]
        and function["storage"][i] == "Slot"
    }
    if not assume_preserved:
        across_call = set().union(*(after[i] for i, row in enumerate(rows) if is_call(row["op"])))
        promotable -= {register - size for register in across_call if register >= size}
    promoted = set()
    for i, row in enumerate(rows):
        if row["op"] == "LD_LOCAL":
            dest, local = row["operands"]
            if (local in promotable and i not in staged_by_load
                    and same(function["registers"][dest], frame_locals[local])):
                # A block-local alias is valid until the source local is
                # rewritten; require the register dead at the first exit.
                for j in range(i + 1, len(rows) + 1):
                    if j == len(rows) or j in targets or successors[j - 1] != [j]:
                        if dest not in after[j - 1]:
                            classification[i] = "b"
                        break
                    reads, writes = rw[j]
                    if size + local in writes:
                        if dest not in after[j] or dest in writes:
                            classification[i] = "b"
                        break
                    if dest in writes:
                        classification[i] = "b"
                        break
                    if not assume_preserved and is_call(rows[j]["op"]) and dest in after[j]:
                        break
                if classification[i] == "b":
                    promoted.add(local)
        if row["op"] == "ST_LOCAL" and i > 0 and i not in targets:
            local, source = row["operands"]
            if (local in promotable and rw[i - 1][1] == {source}
                    and source not in after[i] and i - 1 not in staged_by_load
                    and rows[i - 1]["op"] != "LD_LOCAL"
                    and same(function["registers"][source], frame_locals[local])):
                classification[i] = "b"
                promoted.add(local)

    companion = [""] * len(rows)
    for call, arguments in packs.items():
        slots = {slot: origins[0] for slot, origins in arguments.items() if len(origins) == 1}
        if intrinsic(call) in D8:
            for origins in arguments.values():
                for i in origins:
                    if classification[i] == "e":
                        classification[i] = "d"
            if intrinsic(call) in {85, 86} and 1 in slots:
                i = slots[1]
                witness = rows[i]["operands"][1]
                source = unique_producer(i, witness)
                if (source is not None and rows[source]["op"] == "CONST_TID"
                        and destination_uses(source, witness) == {i}):
                    companion[source] = "d witness"
            if intrinsic(call) in {11, 12} and 2 in slots:
                # Match the entire exact-f64-index check by operands and
                # branch target. Include conditional -1 only if dispatched.
                i = slots[2]
                index = rows[i]["operands"][1]
                for k in reversed(range(max(0, i - 12), i - 4)):
                    convert, back, compare, branch, invalid = rows[k:k + 5]
                    if [row["op"] for row in rows[k:k+5]] != [
                            "F64_TO_I32", "I32_TO_F64", "F64_EQ", "BR_TRUE", "I32_CONST"]:
                        continue
                    rounded, original = convert["operands"]
                    widened, index_back = back["operands"]
                    equal, left, right = compare["operands"]
                    finish = branch["operands"][1]
                    if (index == rounded == index_back and {left, right} == {widened, original}
                            and branch["operands"][0] == equal
                            and invalid["operands"] == [index, -1] and finish == invalid["next"]
                            and not targets.intersection(range(k + 1, k + 5))
                            and not any(index in rw[j][0] | rw[j][1] for j in range(k + 5, i))
                            and index not in after[i] and widened not in after[k + 2]
                            and equal not in after[k + 3]):
                        for j in range(k, k + 5):
                            companion[j] = "d checked index"
                        break
        elif not function["handlers"] and len(slots) == arities[call] and arities[call] > 0:
            # A base operand represents a contiguous tuple. Credit only
            # existing contiguous typed tuples, and avoid double-counting
            # a tuple whose source is already routed into a v6 window slot.
            sources = [rows[slots[arg]]["operands"][1] for arg in range(1, arities[call] + 1)]
            if (sources == list(range(sources[0], sources[0] + len(sources)))
                    and all(ordinary(function["registers"][src]) for src in sources)
                    and all(classification[i] == "e" for i in slots.values())
                    and all(src not in rw[j][1]
                            for arg, src in enumerate(sources, start=1)
                            for j in range(slots[arg] + 1, call))):
                for i in slots.values():
                    classification[i] = "c"

    for i, call in result_producer.items():
        if classification[i] == "e" and i not in argument_user and not function["handlers"]:
            dest = rows[i]["operands"][0]
            if (ordinary(function["registers"][dest]) and i == call + 1
                    and i not in targets and destination_uses(call, 0) == {i}):
                classification[i] = "d" if intrinsic(call) in D8 else "c"
                if intrinsic(call) == 13 and i + 1 < len(rows):
                    nxt = rows[i + 1]
                    if (nxt["op"] == "I32_TO_F64" and nxt["operands"][1] == dest
                            and destination_uses(i, dest) == {i+1} and i+1 not in targets):
                        companion[i+1] = "d length conversion"

    # Count the one initial copy for each argument whose entry value is
    # shadowed. Parameter locals themselves still exist under v6.
    entry_copies = sum(size + local in before[0] and local < function["args"]
                       for local in promoted) if before else 0

    # Same-descriptor interference coloring of the issued register file.
    # No local promotion or instruction retargeting is used for this column.
    registers = function["registers"]
    colors = {}
    neighbors = collections.defaultdict(set)
    appeared = set()
    for i, (reads, writes) in enumerate(rw):
        appeared |= (reads | writes) & set(range(size))
        for group in (before[i], after[i] | writes):
            actual = sorted(r for r in group if r < size)
            for r in actual:
                neighbors[r].update(q for q in actual if q != r)
    fixed_window = max((count + 1 for count in arities if count is not None), default=1)
    for r in range(size):
        slot = registers[r]
        if not ordinary(slot) or r < fixed_window or function["handlers"]:
            colors[r] = r
    reusable = sorted(appeared - colors.keys(), key=lambda r: (-len(neighbors[r]), r))
    for r in reusable:
        unavailable = {colors[q] for q in neighbors[r] if q in colors}
        colors[r] = next((c for c in sorted(set(colors.values()) - unavailable)
                          if c >= fixed_window and same(registers[c], registers[r])), r)

    facts = [(row["pc"], row["op"], window.get(i, ""),
              classification[i], companion[i], intrinsic(i),
              tuple((rows[j]["pc"], rows[j]["op"]) for j in successors[i]))
             for i, row in enumerate(rows)]
    return facts, entry_copies, len(set(colors.values()))


def trace_counts(path):
    events = collections.Counter()
    for key in trace_events(path):
        events[key] += 1
    return events


def trace_events(path):
    with path.open() as trace:
        for line in trace:
            if match := TRACE.match(line):
                module, fn, pc, op = match.groups()
                yield module, fn, int(pc, 16), op
            elif not line.startswith(("exit ", "charged_units=")):
                raise ValueError(f"Unexpected trace line in {path}: {line.rstrip()}")


def observe(path, entry, ambiguous):
    """Join ambiguous display names using the next boundary in the same body."""
    groups = collections.defaultdict(collections.Counter)
    phase = "init" if entry else ""
    events = iter(trace_events(path))
    current = next(events, None)
    for following in events:
        if current[:2] == entry and current[2] == 0:
            phase = "entry"
        context = (following[2:] if current in ambiguous and current[:2] == following[:2]
                   and not is_call(current[3]) and current[3] not in RETURNS else None)
        groups[phase][current, context] += 1
        current = following
    if current is not None:
        groups[phase][current, None] += 1
    return groups


def report(directory):
    modules = [json.loads((directory / f"{name}.json").read_text()) for name in MODULES]
    models = [{}, {}]
    frame_rows = []
    unresolved_calls = set()
    for module in modules:
        bodies = [(i, fn) for i, fn in enumerate(module["functions"])]
        bodies += [(f"template:{i}", fn) for i, fn in enumerate(module["templates"])]
        for index, fn in bodies:
            name = fn["origin"]
            for row in fn["instructions"]:
                if is_call(row["op"]) and arity(row, module) is None:
                    unresolved_calls.add((name, fn["name"], row["pc"], row["op"]))
            for assume, model in enumerate(models):
                facts, copies, colored = function_model(fn, module, assume)
                for pc, op, window, category, companion, intrinsic, following in facts:
                    key = name, fn["name"], pc, op
                    model.setdefault(key, set()).add((window, category, companion, intrinsic, following))
                model.setdefault((name, fn["name"]), set()).add(copies)
            frame_rows.append([name, index, fn["name"], fn["codeBytes"], len(fn["registers"]),
                               len(fn["locals"]), colored, len(fn["locals"])])
    with (directory / "frames.csv").open("w") as file:
        writer = csv.writer(file)
        writer.writerow(["module", "index", "function", "code_bytes", "registers", "locals",
                         "colored_registers", "colored_locals"])
        writer.writerows(frame_rows)

    reports = {}
    ambiguous = {key for model in models for key, options in model.items()
                 if len(key) == 4 and len({row[:4] for row in options}) > 1}
    for case in CASES:
        phases = observe(directory / f"{case}.trace", POLICY_ENTRIES.get(case), ambiguous)
        events = sum(phases.values(), collections.Counter())
        opcodes = collections.Counter()
        functions = collections.Counter()
        for ((module, fn, pc, op), _), count in events.items():
            if (module, fn, pc, op) in unresolved_calls:
                raise ValueError(f"Executed call has no known arity: {module}!{fn} at {pc:x}")
            opcodes[op] += count
            functions[f"{module}!{fn}"] += count
        outcome = {"dispatches": sum(events.values()), "opcodes": dict(sorted(opcodes.items())),
                   "functions": dict(functions.most_common())}
        for name, model in zip(("strict", "caller_preserved"), models):
            results = collections.Counter()
            histograms = collections.defaultdict(collections.Counter)
            by_phase = {phase: collections.Counter(dispatches=sum(sites.values()))
                        for phase, sites in phases.items()}
            with (directory / f"{case}-{name}-sites.csv").open("w") as file:
                writer = csv.writer(file)
                writer.writerow(["module", "function", "pc", "op", "next_pc", "count", "window",
                                 "class", "companion", "intrinsic"])
                for (key, context), count in sorted(events.items(), key=lambda item: (
                        item[0][0], item[0][1] or (-1, ""))):
                    module, fn, pc, op = key
                    options = model.get(key)
                    if not options:
                        raise ValueError(f"Trace site missing from static RMOD: {key}")
                    matches = [row for row in options if context in row[4]]
                    fields = list(zip(*(row[:4] for row in matches or options)))
                    if any(len(set(values)) > 1 for values in fields):
                        results["ambiguous"] += count
                    if len(set(fields[0])) > 1:
                        results["window ambiguous"] += count
                    window, category, companion, intrinsic = [
                        values[0] if len(set(values)) == 1 else default
                        for values, default in zip(fields, ("", "e" if op in MOVES else "", "", None))]
                    if window:
                        results[window] += count
                    if category:
                        results[category] += count
                        histograms[category][op] += count
                    if companion:
                        results[companion] += count
                    if intrinsic in D8:
                        results[D8[intrinsic] + " calls"] += count
                    copies = max(model[module, fn]) if pc == 0 else 0
                    results["b entry copies"] += copies * count
                    for phase, sites in phases.items():
                        hits = sites[key, context]
                        if category:
                            by_phase[phase][category] += hits
                        if companion:
                            by_phase[phase][companion] += hits
                        by_phase[phase]["b entry copies"] += copies * hits
                    writer.writerow([module, fn, f"{pc:x}", op, f"{context[0]:x}" if context else "",
                                     count, window, category, companion, intrinsic])
            move_counts = sum(opcodes[op] for op in MOVES)
            if sum(results[category] for category in "abcde") != move_counts:
                raise ValueError(f"Incomplete move classification for {case}")
            if results["window ambiguous"]:
                raise ValueError(f"Unresolved call-window attribution for {case}")
            outcome[name] = dict(results)
            outcome[name + "_classes"] = histograms
            if case in POLICY_ENTRIES:
                outcome[name + "_phases"] = by_phase
        reports[case] = outcome

    (directory / "report.json").write_text(json.dumps(reports, indent=2) + "\n")
    with (directory / "opcode-mix.csv").open("w") as file:
        writer = csv.writer(file)
        writer.writerow(["opcode", *CASES])
        for op in sorted(set().union(*(summary["opcodes"].keys() for summary in reports.values()))):
            writer.writerow([op, *(reports[case]["opcodes"].get(op, 0) for case in CASES)])
    for case, values in reports.items():
        print(case, values["dispatches"], values["strict"], values["caller_preserved"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    report(parser.parse_args().directory)
