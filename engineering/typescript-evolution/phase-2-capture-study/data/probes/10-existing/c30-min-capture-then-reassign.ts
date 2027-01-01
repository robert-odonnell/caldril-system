// Minimised from c11: a closure sees a later assignment to the variable it captured.
let x = 1;
const read = (): number => x;
x = 2;
console.log(`${read()}`);
