// for...of: closures stored in objects each keep their own element.
interface Thunk { run: () => string }
const ts: Thunk[] = [];
for (const s of ["a", "b", "c"]) ts.push({ run: () => s + s });
let out = "";
for (const t of ts) out += t.run();
console.log(out);
