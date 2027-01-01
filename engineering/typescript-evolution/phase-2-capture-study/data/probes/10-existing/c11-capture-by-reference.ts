// Captured variables are shared by reference between closures and the enclosing scope.
let x = 1;
const read = (): number => x;
const write = (v: number): void => { x = v; };
x = 2;
const a = read();
write(7);
function outer(): [() => void, () => number] { let n = 0; return [() => { n++; }, () => n]; }
const [inc, get] = outer();
inc(); inc();
console.log(`${a} ${x} ${read()} ${get()}`);
