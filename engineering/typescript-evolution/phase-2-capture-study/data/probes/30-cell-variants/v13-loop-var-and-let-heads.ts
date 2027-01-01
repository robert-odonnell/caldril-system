// var and let loop heads, closures created in the body, variable written in the body.
interface Thunk { run: () => number }
function run(): string {
  const fs: Thunk[] = [];
  for (var i: number = 0; i < 3; i++) fs.push({ run: () => i });
  for (let j: number = 0; j < 6; j++) { fs.push({ run: () => j }); j++; }
  for (let k: number = 0; k < 2; k++) { fs.push({ run: () => { k += 10; return k; } }); }
  let out = "";
  for (const f of fs) out += `${f.run()},`;
  for (const f of fs) out += `${f.run()},`;
  return out;
}
console.log(run());
