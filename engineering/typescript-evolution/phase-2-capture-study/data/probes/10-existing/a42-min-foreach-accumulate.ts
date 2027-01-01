// Minimised from a32 and a40: a forEach callback accumulating into an outer variable.
const ws = ["a", "b", "c"];
let out = "";
ws.forEach(w => { out += w; });
console.log(out);
