"""Assemble the hand-edited v6 listings, using the issued RMOD's exact type slots."""

import argparse
import json
from pathlib import Path


def rewrite(function, registers, locals_, changes, aliases=None):
    """The edit numbers are physical registers; a negative descriptor selects an old local."""
    instructions = {f"{row['pc']:x}": row for row in function["instructions"]}
    changes = {line[0].lstrip("0") or "0": line[1] if len(line) == 2 else ""
               for text in changes.strip().splitlines() if (line := text.split(maxsplit=1))}
    assert changes.keys() <= instructions.keys(), changes.keys() - instructions.keys()
    if aliases is not None:
        # Unlisted instructions retain their operation. Rename only register operands.
        for pc, row in instructions.items():
            if pc in changes:
                continue
            ops = [aliases.get(value, value) if role == "Register" else value
                   for role, value in zip(row["roles"], row["operands"])]
            if ops != row["operands"]:
                changes[pc] = " ".join([row["op"], *map(str, ops)])
    return {"Registers": registers, "Locals": locals_, "Instructions": changes}


def scopes(functions):
    return {
        # r7 holds the scopes array, r8 the loop counter; scratch r9 has the
        # same f64 descriptor. The checked native argument conversion stays.
        "check": rewrite(functions["check"],
                         [0, 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 16], [], """
0000 I32_CONST 3 0
000e BOOL_CONST 2 1
0017
001c
002b
003b
0040
0060
0065 I32_CONST 3 1
0073 BOOL_CONST 2 1
007c
0081
0090
0105 STRING_CONST 1 6
010c
0122 I32_CONST 2 0
012e
0151 I32_TO_F64 9 4
0156
0166 F64_ADD 8 8 9
016d
0194 STRING_CONST 1 7
019b
01b1
""", dict(zip(range(5, 17), [4, 5, 6, 7, 8, 9, 10, 11, 12, 11, 8, 13]))),

        # The first three scalar locals are the incoming ABI arguments. Load
        # each once. r5 holds the loop index, r6 the length, r7 the f64 scratch.
        "Array.includes<string[]>": rewrite(functions["Array.includes<string[]>"],
            [0, 1, 2, 3, 4, 7, 6, 8, 5, 9, 10, 11], [0, 1, 2], """
0000 LD_LOCAL 4 0 | LD_LOCAL 11 1 | LD_LOCAL 5 2
0019
001e
0023
0028 F64_NE 9 5 5
0036 I64_CONST 5 0
0041
004b
0050 MOV 1 5
005a MOV 5 0
005f
0064
0069
006e I64_CONST 7 0
0079 F64_LT 9 5 7
0087
008c
0091 F64_ADD 5 6 5
0098
00a2
00a7 I64_CONST 7 0
00b2 F64_LT 9 5 7
00c0 I64_CONST 5 0
00cb
00d5
00da
00df F64_LT 9 5 6
00ed
00f2
00f7 F64_TO_I32 8 5
00fc I32_TO_F64 7 8
0101 F64_EQ 9 7 5
012a
012f
0134
0153
0158 I64_CONST 7 4607182418800017408
0163 F64_ADD 5 5 7
016a
""", {5: 8}),
    }


def grid(functions):
    name = "Set.has<Constructed1>"
    return {
        # r5 key, r6 hash, r7 probe, r8 chain entry, r9 found index,
        # r10 number scratch, r11 receiver, r12 buckets, r13 stored hashes,
        # r14 occupied flags, r15 branch condition. Keep the boxed-key
        # nullable-to-nonnull move at 0296 as evidence of the checked branch.
        name: rewrite(functions[name],
            [0, 1, 2, 5, 6, 4, 7, 12, 4, 4, 4, 8, 9, 9, 10, 11, 14, 15, 16, 18],
            [0, 1], """
0000 LD_LOCAL 11 0 | LD_LOCAL 5 1
0011 MOV 2 5
0020 I32_TO_F64 6 4
0025
002a
002f LD_FIELD 12 11 4
0036
003b
0040 LD_FIELD 13 11 1
0047
004c
0051 LD_FIELD 14 11 3
0058
005d I64_CONST 9 -4616189618054758400
0068
006d
0072
0077 MOV 1 12
0086 I32_TO_F64 10 4
008b MOV 1 6
0090 MOV 2 10
009a MOV 7 0
009f
00a4
00a9 I64_CONST 10 0
00b4 F64_LT 15 7 10
00c2
00c7
00cc MOV 1 12
00db I32_TO_F64 10 4
00e0 F64_ADD 7 7 10
00e7
00fc
0101
0106 F64_TO_I32 4 7
010b I32_TO_F64 10 4
0110 F64_EQ 15 10 7
0125 MOV 1 12
0134 MOV 8 0
0139
013e
0143 I64_CONST 10 0
014e F64_EQ 15 8 10
0166
016b I64_CONST 10 4607182418800017408
0176 F64_SUB 8 8 10
017d
0182
0187
018c F64_TO_I32 4 8
0191 I32_TO_F64 10 4
0196 F64_EQ 15 10 8
01ba MOV 15 0
01bf
01cb
01d0
01d5 F64_TO_I32 4 8
01da I32_TO_F64 10 4
01df F64_EQ 15 10 8
01f4 MOV 1 13
0203 MOV 10 0
0208
020d F64_EQ 15 10 6
0214
0220
0225 LD_FIELD 16 11 0
022c
0231 F64_TO_I32 4 8
0236 I32_TO_F64 10 4
023b F64_EQ 15 10 8
0279 STRING_CONST 1 61
0280
029b LD_FIELD_WIDE 10 19 0
02a2
02a7
02ac
02b1 F64_EQ 15 10 5
02b8
02c4
02c9
02ce F64_NE 15 10 10
02d5
02e1
02e6
02eb F64_NE 15 5 5
02f2
02f7
0303
0308 MOV 9 8
031c
0321 I64_CONST 10 4607182418800017408
032c F64_ADD 7 7 10
0333
0338
033d
0342 MOV 1 12
0351 I32_TO_F64 10 4
0356 F64_EQ 15 7 10
0364 I64_CONST 7 0
036f
037e
0383 I64_CONST 10 0
038e F64_GE 15 9 10
""", {5: 3, 6: 4, 8: 11, 10: 14, 11: 15, 13: 15, 14: 16, 15: 17, 16: 18, 18: 19}),
        # In the neighbour iteration, r12/r13/r16 hold i/dx/dy. Two f64
        # scratch cells replace the three scalar locals. Keep the reference
        # locals, including the result array and the current candidate.
        "neighbours": rewrite(functions["neighbours"],
            [*range(23), 12, 12], [0, 1, 2, 3, 4, 5, 7, 10], """
07bb
07c0
07d9 I32_TO_F64 23 5
07de F64_LT 7 12 23
07f1
07fb I32_TO_F64 23 5
0800 F64_EQ 7 23 12
0829 ST_LOCAL 6 11
082e LD_LOCAL 11 6
0849 MOV 13 0
084e
0853 LD_LOCAL 11 6
086e MOV 16 0
0873
0899 MOV 23 0
089e
08a3 F64_ADD 24 23 13
08aa ST_FIELD64 14 0 24
08c6 MOV 23 0
08cb
08d0 F64_ADD 24 23 16
08d7 ST_FIELD64 14 2 24
08e3 ST_LOCAL 7 17
08ed LD_LOCAL 17 7
0927
092c I64_CONST 23 0
0937 F64_NE 19 13 23
093e
094a
094f I64_CONST 23 0
095a F64_NE 19 16 23
0961
0993 MOV 23 0
0998
099d F64_ADD 24 23 13
09a4 ST_FIELD64 20 0 24
09c0 MOV 23 0
09c5 ST_FIELD64 20 2 23
0a22 MOV 23 0
0a27 ST_FIELD64 20 0 23
0a43 MOV 23 0
0a48
0a4d F64_ADD 24 23 16
0a54 ST_FIELD64 20 2 24
0a75 MOV 21 0
0a7a BOOL_NOT 19 21
0a7f
0aca LD_LOCAL 17 7
0b03 I32_TO_F64 23 5
0b08
0b0d I64_CONST 23 4607182418800017408
0b18 F64_ADD 12 12 23
0b1f
"""),
    }


parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("case", choices=["scopes", "grid"])
parser.add_argument("dump", type=Path)
arguments = parser.parse_args()
dump = json.loads(arguments.dump.read_text())
functions = {f["name"]: f for f in dump["functions"]}
print(json.dumps({"scopes": scopes, "grid": grid}[arguments.case](functions), indent=2))
