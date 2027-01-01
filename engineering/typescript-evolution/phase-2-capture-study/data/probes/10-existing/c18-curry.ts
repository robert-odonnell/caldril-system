// Functions returning functions, and functions as arguments.
function adder(a: number): (b: number) => (c: number) => number { return b => c => a + b + c; }
function applyN(f: (n: number) => number, times: number, start: number): number { let v = start; for (let i = 0; i < times; i++) v = f(v); return v; }
const add5 = adder(2)(3);
console.log(`${add5(10)} ${applyN(add5, 3, 0)} ${applyN(n => n * 2, 4, 1)}`);
