interface Thunk { run: () => string }
const ts: Thunk[] = [];
for (const k of [0, 1, 2]) {
  let acc = k * 10;
  ts.push({ run: () => { acc += 1; return `${acc}`; } });
  acc += 5;
}
let out = "";
for (const t of ts) out += t.run() + ",";
for (const t of ts) out += t.run() + ",";
console.log(out);
