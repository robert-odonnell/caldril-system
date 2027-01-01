// T3: a task that is never awaited writes the variable.
async function work(log: (n: number) => void): Promise<number> { log(5); return 0; }
async function run(): Promise<string> {
  let total = 0;
  work(n => { total += n; });
  return `${total}`;
}
console.log(await run());

export {};
