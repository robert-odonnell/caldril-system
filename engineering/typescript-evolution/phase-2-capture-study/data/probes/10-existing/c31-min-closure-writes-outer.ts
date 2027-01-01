// Minimised from c26: a write made inside a closure is visible to the enclosing function.
function run(): number { let seen = 0; const add = (v: number): void => { seen += v; }; add(5); add(6); return seen; }
console.log(`${run()}`);
