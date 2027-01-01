// `let` in a for loop: closures stored in objects each see their own iteration's value.
interface Thunk { run: () => string }
const ts: Thunk[] = [];
for (let i = 0; i < 3; i++) ts.push({ run: () => `v${i}` });
let out = "";
for (const t of ts) out += t.run();
console.log(out);
