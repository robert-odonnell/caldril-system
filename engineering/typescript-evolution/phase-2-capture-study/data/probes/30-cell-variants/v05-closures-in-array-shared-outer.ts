// w15 with the closures held in objects: each iteration's closure writes one outer binding.
interface Thunk { run: () => number }
function run(): string {
  let sum = 0;
  const fs: Thunk[] = [];
  for (const k of [1, 2, 3]) fs.push({ run: () => { sum += k; return sum; } });
  let last = 0;
  for (const f of fs) last = f.run();
  for (const f of fs) last = f.run();
  return `${sum} ${last}`;
}
console.log(run());
