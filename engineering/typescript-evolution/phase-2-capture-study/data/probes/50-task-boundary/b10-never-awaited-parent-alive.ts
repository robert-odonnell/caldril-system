// B10: a task that is never awaited writes the variable; the parent stays alive (awaits other work) and reads it.
async function tick(): Promise<number> { return 1; }
async function work(log: (n: number) => void): Promise<number> { log(5); return 0; }
async function run(): Promise<string> {
  let total = 0;
  work(n => { total += n; });
  await tick(); await tick(); await tick();
  return `${total}`;
}
console.log(await run());

export {};
