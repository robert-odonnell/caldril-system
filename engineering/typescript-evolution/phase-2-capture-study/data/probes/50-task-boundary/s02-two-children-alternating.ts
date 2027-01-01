// S02: two children add to one counter in turn, each suspending between its two additions.
async function tick(): Promise<number> { return 1; }
async function work(tag: number, add: (n: number) => void): Promise<number> {
  add(tag); await tick(); await tick(); add(tag); await tick(); add(tag); return 0;
}
async function run(): Promise<string> {
  let sum = 0;
  const add = (n: number): void => { sum += n; };
  const a = work(1, add);
  const b = work(100, add);
  await a; await b;
  return `${sum}`;
}
console.log(await run());

export {};
