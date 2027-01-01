interface Thunk { run: () => string }
const ts: Thunk[] = [];
for (let i = 0; i < 6; i++) {
  ts.push({ run: () => `${i}` });
  if (i % 2 === 0) { i++; continue; }
}
let out = "";
for (const t of ts) out += t.run() + ",";
console.log(out);
