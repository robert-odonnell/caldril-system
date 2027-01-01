// Closures created in the condition and step of a per-iteration loop whose variable the body writes.
interface Thunk { run: () => number }
function run(): string {
  const fs: Thunk[] = [];
  const keep = (t: Thunk): boolean => { fs.push(t); return true; };
  for (let i: number = 0; i < 6 && keep({ run: () => i }); i += fs.push({ run: () => i * 100 }) > 0 ? 1 : 1) {
    i += 1;
  }
  let out = "";
  for (const f of fs) out += `${f.run()},`;
  return out;
}
console.log(run());
