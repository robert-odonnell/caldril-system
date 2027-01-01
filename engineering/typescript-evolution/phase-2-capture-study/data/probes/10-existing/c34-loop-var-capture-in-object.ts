// `var` in a for loop: one binding shared by every closure, so all see the final value.
interface Thunk { run: () => string }
const ts: Thunk[] = [];
for (var i = 0; i < 3; i++) ts.push({ run: () => `v${i}` });
let out = "";
for (const t of ts) out += t.run();
console.log(out);
