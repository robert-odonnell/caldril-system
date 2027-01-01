"""Compare two caldril-compile toolchains on one release VM. See note 34, section 14."""
import argparse
import json
from pathlib import Path
import resource
from statistics import median
import subprocess
from tempfile import TemporaryDirectory


def program(member, wide):
    word = "Größe café naïve façade" if wide else "Quick brown fox jumps"
    text = (word + " ") * 16 + "!"
    space = "\u00a0\u3000" if wide else " \t"
    subject = space + text + space if member == "trim" else text
    short = "hé☕" if wide else "hat"
    fill = "ß☕" if wide else "ab"
    expression, count = {
        "indexOf": ('s.indexOf("!", i % 24)', 48000),
        "slice": ('s.slice(i % 24, i % 24 + 40).length', 32000),
        "split": ('s.split(" ").length', 1000),
        "replaceAll": ('s.replaceAll(" ", "--").length', 1600),
        "padStart": ('s.padStart(40 + i % 8, fill).length', 12000),
        "trim": ('s.trim().length', 24000),
    }[member]
    if member == "padStart":
        subject = short
    return f"""const s = {json.dumps(subject, ensure_ascii=False)};
const fill = {json.dumps(fill, ensure_ascii=False)};
let sum = 0;
for (let i = 0; i < {count}; i++) {{
  sum += {expression};
}}
console.log(sum);
"""


def user_seconds():
    return resource.getrusage(resource.RUSAGE_CHILDREN).ru_utime


def benchmark(args, directory, member, wide):
    source = directory / "bench.ts"
    source.write_text(program(member, wide), encoding="utf-8")
    # Both inputs use only BMP characters, so Node and Caldril count the same positions.
    expected = subprocess.check_output(["node", "--experimental-strip-types", source])
    commands = []
    for index, compiler in enumerate((args.before, args.after)):
        module = directory / f"{index}.rmod"
        subprocess.run([compiler, "compile", "--level", "4", "--lang", "typescript", source, "-o", module],
                       cwd=compiler.parent, check=True)
        commands.append([args.vm, module, "--module-path", compiler.parent / "std",
                         "--allow", "console"])
    samples = [[], []]
    for repetition in range(args.runs + 1):
        for index in ((0, 1) if repetition % 2 == 0 else (1, 0)):
            start = user_seconds()
            actual = subprocess.check_output(commands[index])
            elapsed = user_seconds() - start
            if actual != expected:
                raise ValueError(f"{member}: expected {expected!r}, got {actual!r}")
            if repetition > 0:
                samples[index].append(elapsed)
    before, after = map(median, samples)
    print(f"{member:10} {'wide' if wide else 'ASCII':5} {before:.4f} {after:.4f} "
          f"{(after / before - 1) * 100:+.1f}% {expected.decode().strip()}", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for tool in ("before", "after", "vm"):
        parser.add_argument(tool, type=lambda path: Path(path).resolve())
    parser.add_argument("--runs", type=int, default=7)
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("--runs must be positive")
    with TemporaryDirectory() as work:
        print("member     input before_s after_s change checksum", flush=True)
        for member in ("indexOf", "slice", "split", "replaceAll", "padStart", "trim"):
            for wide in (False, True):
                benchmark(args, Path(work), member, wide)
