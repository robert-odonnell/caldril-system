"""Count annotated v7 edits on the exercised path, against original PCs.

The edits below apply after assemble.py. CALL variants show target, argument
base, arity, destination. ARR_* operands are independent typed registers.
Register names are symbolic for v7 so the selected adjacent groups can be
laid out together. Neither the annotations nor the projected counts run a VM.
"""
import argparse
from collections import Counter
import json
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from count import trace_counts


V7 = {
    "check": """
0000 I32_CONST t2 0
0007 CONST_TID t0 <patched string[]>
000e BOOL_CONST t1 1
0012
0021 CALL_INTRINSIC ArrayNew t0 3 r7
0026
0045 CALL_IMPORT i5 - 0 r4
0048
0065 I32_CONST t2 1
006c CONST_TID t0 <patched string[]>
0073 BOOL_CONST t1 1
0077
0086 CALL_INTRINSIC ArrayNew t0 3 r10
008b
00ad STRING_CONST prefix 5
00b4
00b9 CALL_INTRINSIC SourceNumberToString r8 1 formatted
00be
00c3
00c8 CALL_INTRINSIC StringConcat prefix 2 formatted
00cd
00d2 CALL_INTRINSIC TrapSetMessage formatted 1 -
00d7 I32_CONST r4 20
00de CALL_INTRINSIC TrapRaise r4 1 -
00e3
00e8 CALL_IMPORT i6 r4 1 r11
00eb
0105 STRING_CONST formatted 6
0111 CALL_INTRINSIC TrapSetMessage formatted 1 -
0116 I32_CONST r4 9
011d CALL_INTRINSIC TrapRaise r4 1 -
0122 I32_CONST r4 0
0129
0133
0138 ARR_SET_I32 r10 r4 r11
013d
0142
0147 CALL_INTRINSIC ArrayAppend r7 2 r4
014c
0177 CALL_IMPORT i7 - 0 r11
017a
0194 STRING_CONST formatted 7
01a0 CALL_INTRINSIC TrapSetMessage formatted 1 -
01a5 I32_CONST r4 9
01ac CALL_INTRINSIC TrapRaise r4 1 -
01b6
01bb
01c0 CALL f0 r11 2 r13
01c3
""",
    "Array.includes<string[]>": """
0005
000a ARR_LEN_F64 r6 r4
000f
0014
0050
0055 CALL_INTRINSIC F64Trunc r5 1 r5
005a
00f7
00fc
0101
0108
010f
0116
011b
0120 ARR_GET_CHECKED_F64 r10 r4 r5
0125
""",
    "Set.has<Constructed1>": """
000c
0011
0016 CALL_INTRINSIC HashBuiltin r3 2 r4
001b
0077
007c ARR_LEN_F64 r10 r12
0081
0086
008b
0090
0095 F64_REM r7 r6 r10
009a
00cc
00d1 ARR_LEN_F64 r10 r12
00d6
00db
0106
010b
0110
0117
011e
0125
012a
012f ARR_GET_CHECKED_F64 r8 r12 r7
0134
018c
0191
0196
019d
01a4
01ab
01b0
01b5 ARR_GET_CHECKED_F64 r15 r14 r8
01ba
01d5
01da
01df
01e6
01ed
01f4
01f9
01fe ARR_GET_CHECKED_F64 r10 r13 r8
0203
0231
0236
023b
0242
0249
0250
0255
025a ARR_GET_CHECKED_F64 r17 r16 r8
025f
0279 STRING_CONST message 61
0285 CALL_INTRINSIC TrapSetMessage message 1 -
028a I32_CONST r4 9
0291 CALL_INTRINSIC TrapRaise r4 1 -
0342
0347 ARR_LEN_F64 r10 r12
034c
0351
""",
    "neighbours": """
07ca
07cf ARR_LEN_F64 r23 r9
07d4
07d9
07f6
07fb
0800
0807
080e
0815
081a
081f ARR_GET_CHECKED_F64 r11 r9 r12
0824
083a
083f
0844 ARR_GET_I32 r13 r11 r5
0849
085f
0864
0869 ARR_GET_I32 r16 r11 r5
086e
0889
088e CALL_IFACE raw-slot-0 r15 1 r23
0899
08b6
08bb CALL_IFACE raw-slot-2 r15 1 r23
08c6
08f7
08fc
0901 CALL_VIRT slot-4 r18 2 r7
090c
0983
0988 CALL_IFACE raw-slot-0 r15 1 r23
0993
09b0
09b5 CALL_IFACE raw-slot-2 r15 1 r23
09c0
09d1
09d6
09db CALL_VIRT slot-4 r18 2 r7
09e6
0a12
0a17 CALL_IFACE raw-slot-0 r15 1 r23
0a22
0a33
0a38 CALL_IFACE raw-slot-2 r15 1 r23
0a43
0a60
0a65
0a6a CALL_VIRT slot-4 r18 2 r21
0a75
0a9f I32_CONST t2 1
0aa6 CONST_TID t0 <patched object[]>
0aad BOOL_CONST t1 1
0ab1
0ab6
0abb
0ac0 CALL_INTRINSIC ArrayNew t0 3 r22
0ac5
0adb
0ae0
0ae5
0aea ARR_SET_I32 r22 r5 r15
0aef
0af4
0af9 CALL_INTRINSIC ArrayAppend r8 2 r5
0afe
""",
}


def edits(text):
    rows = {}
    for text in text.strip().splitlines():
        pc, *replacement = text.split(maxsplit=1)
        rows[int(pc, 16)] = replacement[0] if replacement else ""
    return rows


def count(text):
    return len(text.split("|")) if text else 0


def analyze(directory, case, group, module_file):
    image = json.loads((directory / f"{module_file}.json").read_text())
    hand = json.loads((directory / "hand" / f"{group}-edits.json").read_text())
    profile = trace_counts(directory / f"{case}.trace")
    replay = trace_counts(directory / "hand" / f"{case}.trace")
    listing = []
    savings = 0
    for fn in image["functions"]:
        module = fn["origin"]
        name = fn["name"]
        if name not in hand:
            continue
        patch = hand[name]
        c_d = edits(V7[name])
        listing.append(f"## {name}")
        listing.append("old PC  trace hits  instructions after v6 changes and v7 overlay")
        before = after = proposed = 0
        for inst in fn["instructions"]:
            pc, op = inst["pc"], inst["op"]
            original = " ".join([op, *map(str, inst["operands"])])
            v6 = patch["Instructions"].get(f"{pc:x}", original)
            v7 = c_d.pop(pc, v6)
            hits = profile[module, name, pc, op]
            before += hits
            after += count(v6) * hits
            proposed += count(v7) * hits
            if v7:
                listing.append(f"{pc:06x}  {hits:10d}  {v7}")
        assert not c_d, c_d
        observed = sum(hits for (mod, fun, pc, op), hits in replay.items()
                       if mod == module and fun == name)
        assert after == observed, (name, after, observed)
        savings += after - proposed
        print(f"{case} {name} baseline={before} v6={after} v7_projected={proposed}")
    baseline = sum(profile.values())
    measured = sum(replay.values())
    print(f"{case} full request baseline={baseline} v6={measured} v7_projected={measured - savings}")
    (directory / "hand" / f"{case}-v7.txt").write_text("\n".join(listing) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path)
    args = parser.parse_args()
    for case in ("3", "30"):
        analyze(args.directory, case, "scopes", "ScopePolicy")
    analyze(args.directory, "grid-astar", "grid", "grid-astar")
