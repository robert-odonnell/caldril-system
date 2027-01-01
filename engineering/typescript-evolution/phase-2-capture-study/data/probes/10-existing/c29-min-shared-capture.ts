// Minimised from c11: two closures over one variable share it.
function outer(): [() => void, () => number] { let n = 0; return [() => { n++; }, () => n]; }
const [inc, get] = outer();
inc();
inc();
console.log(`${get()}`);
