// A counter: private mutable state in a closure.
function makeCounter(start: number): () => number { let n = start; return () => { n += 1; return n; }; }
const a = makeCounter(0);
const b = makeCounter(10);
a(); a();
console.log(`${a()} ${b()} ${a()}`);
