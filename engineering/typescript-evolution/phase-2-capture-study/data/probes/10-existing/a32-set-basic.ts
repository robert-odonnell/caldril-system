// Set: uniqueness, insertion order, delete.
const s = new Set<number>([3, 1, 3, 2, 1]);
s.add(10);
s.delete(1);
let order = "";
s.forEach(v => { order += `${v},`; });
let viaOf = "";
for (const v of s) viaOf += `${v}`;
console.log(`${order} ${viaOf} ${s.size} ${s.has(2)} ${s.has(1)}`);
