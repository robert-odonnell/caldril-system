"""Compare two caldril-compile toolchains on one release VM: number text. See note 34, section 16."""
import argparse
from pathlib import Path
import resource
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

# Inputs come from one exact generator (Park-Miller's product stays below 2^53), so both
# toolchains and every run format and parse the same values.
PRELUDE = """let seed = 7;
function next(): number {
  seed = (seed * 48271) % 2147483647;
  return seed;
}
"""

# Each member with an ordinary input and a long one: (setup, expression, iterations).
# "short" is money-like values and literals; "long" is full significands, many digits and
# exponents. The checksum reads the text's bytes, which costs the same on both sides.
MEMBERS = {
    "toFixed": {
        "short": ("", "(next() % 10000000 / 100).toFixed(2)", 6000),
        "long": ("", "((next() + next() / 2147483648) / 4096).toFixed(20)", 6000),
    },
    "toPrecision": {
        "short": ("", "(next() % 10000000 / 100).toPrecision(6)", 6000),
        "long": ("", "((next() + next() / 2147483648) * 1048576).toPrecision(30)", 12000),
    },
    "parseFloat": {
        "short": ("const texts: string[] = [];\nfor (let k = 0; k < 64; k++) texts.push(\"\" + next() % 10000000 / 100);\n",
                  "parseFloat(texts[i % 64])", 60000),
        "long": ("const texts: string[] = [];\nfor (let k = 0; k < 64; k++) texts.push(\"  -\" + (next() + next() / 2147483648) + \"e-\" + next() % 40 + \"px\");\n",
                 "parseFloat(texts[i % 64])", 30000),
    },
    "Number": {
        "short": ("const texts: string[] = [];\nfor (let k = 0; k < 64; k++) texts.push(\"\" + next() % 10000000 / 100);\n",
                  "Number(texts[i % 64])", 60000),
        "long": ("const texts: string[] = [];\nfor (let k = 0; k < 64; k++) texts.push(\" \" + (next() + next() / 2147483648) + \"e+\" + next() % 40 + \"\\n\");\n",
                 "Number(texts[i % 64])", 30000),
    },
}


def program(member, kind, iterations=None):
    setup, expression, count = MEMBERS[member][kind]
    text = member in ("toFixed", "toPrecision")
    step = "const t = " + expression + ";\n  sum = (sum * 31 + t.byte_length() + t.byte_at(t.byte_length() - 1)) % 1000003;" if text \
        else "sum = (sum * 31 + " + expression + ") % 1000003;"
    return f"""{PRELUDE}{setup}let sum = 0;
for (let i = 0; i < {iterations or count}; i++) {{
  {step}
}}
console.log(sum);
"""


def user_seconds():
    return resource.getrusage(resource.RUSAGE_CHILDREN).ru_utime


def compile_to(compiler, source, module):
    subprocess.run([compiler, "compile", "--level", "4", "--lang", "typescript", source, "-o", module],
                   cwd=compiler.parent, check=True)
    return module


def instructions(args, directory, compiler, member, kind):
    """VM instructions of one more loop iteration: the trace of two iterations less one's."""
    counts = []
    for iterations in (1, 2):
        source = directory / "trace.ts"
        source.write_text(program(member, kind, iterations), encoding="utf-8")
        module = compile_to(compiler, source, directory / "trace.rmod")
        output = subprocess.run([args.trace, module, "--module-path", compiler.parent / "std", "--allow", "console"],
                                capture_output=True, text=True, check=True)
        counts.append(sum(1 for line in (output.stdout + output.stderr).splitlines() if " pc=0x" in line))
    return counts[1] - counts[0]


def benchmark(args, directory, member, kind):
    source = directory / "bench.ts"
    source.write_text(program(member, kind), encoding="utf-8")
    commands = []
    for index, compiler in enumerate((args.before, args.after)):
        module = compile_to(compiler, source, directory / f"{index}.rmod")
        commands.append([args.vm, module, "--module-path", compiler.parent / "std", "--allow", "console"])
    samples = [[], []]
    outputs = [None, None]
    for repetition in range(args.runs + 1):
        for index in ((0, 1) if repetition % 2 == 0 else (1, 0)):
            start = user_seconds()
            outputs[index] = subprocess.check_output(commands[index])
            elapsed = user_seconds() - start
            if repetition > 0:
                samples[index].append(elapsed)
        # The old helpers are the oracle: both toolchains print the same checksum.
        if outputs[0] != outputs[1]:
            raise ValueError(f"{member} {kind}: before printed {outputs[0]!r}, after {outputs[1]!r}")
    before, after = map(median, samples)
    traced = ""
    if args.trace:
        traced = " %d -> %d" % tuple(instructions(args, directory, compiler, member, kind) for compiler in (args.before, args.after))
    print(f"{member:11} {kind:5} {before:.4f} {after:.4f} {(after / before - 1) * 100:+.1f}% "
          f"{outputs[0].decode().strip()}{traced}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for tool in ("before", "after", "vm"):
        parser.add_argument(tool, type=lambda path: Path(path).resolve())
    parser.add_argument("--trace", type=lambda path: Path(path).resolve(),
                        help="the trace tool, to also count the VM instructions of one loop iteration")
    parser.add_argument("--runs", type=int, default=7)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    with TemporaryDirectory() as work:
        print("member      input before_s after_s change checksum [instructions before -> after]", flush=True)
        for member, kinds in MEMBERS.items():
            for kind in kinds:
                benchmark(args, Path(work), member, kind)
