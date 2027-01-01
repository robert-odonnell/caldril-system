// L02: an async function returns (inside an object) a closure over its own binding; the task has finished
// when it is used.
class Counter {
  next: () => number;
  constructor(next: () => number) { this.next = next; }
}
async function makeCounter(): Promise<Counter> {
  let n = 0;
  return new Counter(() => { n = n + 1; return n; });
}
async function run(): Promise<string> {
  const c = await makeCounter();
  const a = c.next();
  const b = c.next();
  return `${a} ${b}`;
}
console.log(await run());

export {};
