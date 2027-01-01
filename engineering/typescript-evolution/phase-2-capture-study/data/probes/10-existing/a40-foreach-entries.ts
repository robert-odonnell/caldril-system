// forEach with an index and for...of over entries().
const ws = ["a", "b", "c"];
let out = "";
ws.forEach((w, i) => { out += `${i}${w}`; });
for (const [i, w] of ws.entries()) out += `${w}${i}`;
console.log(out);
