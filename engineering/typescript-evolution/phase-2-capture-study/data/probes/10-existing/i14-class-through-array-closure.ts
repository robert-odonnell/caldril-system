// A class instance reached through an array, a copy of the array and a closure.
class Cell { n = 1; }
const o = new Cell();
const arr: Cell[] = [o, o];
arr[0].n = 5;
const copy = arr.slice();
copy[1].n += 1;
const inc = (): void => { o.n += 100; };
inc();
console.log(`${o.n} ${arr[1].n} ${arr[0] === arr[1]} ${copy[0] === o}`);
