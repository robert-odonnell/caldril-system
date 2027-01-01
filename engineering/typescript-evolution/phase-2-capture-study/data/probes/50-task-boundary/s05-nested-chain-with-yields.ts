// S05: a grandchild writes the outermost variable around its own awaits; child and parent read it at each level.
async function tick(): Promise<number> { return 1; }
async function inner(add: (n: number) => void): Promise<number> { add(1); await tick(); add(10); return 0; }
async function outer(add: (n: number) => void, read: () => number): Promise<number> {
  add(100); await inner(add); const seen = read(); add(1000); return seen;
}
async function run(): Promise<string> {
  let total = 0;
  const seen = await outer(n => { total += n; }, () => total);
  return `${seen} ${total}`;
}
console.log(await run());

export {};
