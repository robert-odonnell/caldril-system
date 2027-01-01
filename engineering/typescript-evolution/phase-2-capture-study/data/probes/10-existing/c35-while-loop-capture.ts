// A `let` declared in a while body is fresh each turn; the counter outside is shared.
interface Thunk { run: () => string }
const ts: Thunk[] = [];
let k = 0;
while (k < 3) { const mine = k * 2; ts.push({ run: () => `${mine}/${k}` }); k++; }
let out = "";
for (const t of ts) out += t.run() + " ";
console.log(out);
