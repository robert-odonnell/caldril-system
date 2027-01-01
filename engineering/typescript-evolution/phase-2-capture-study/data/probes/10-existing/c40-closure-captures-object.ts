// A closure that captured an object sees later mutations of that object.
class Cell { n = 1; }
const cell = new Cell();
const read = (): number => cell.n;
const bump = (): void => { cell.n += 1; };
cell.n = 10;
bump();
console.log(`${read()} ${cell.n}`);
