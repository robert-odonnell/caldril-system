// as a2 with a scalar. A callback run inside an async callee writes the caller's number. Expect "3 2".
async function work(log: (n: number) => void): Promise<number> { log(1); log(2); return 2; }
async function run(): Promise<string> {
  let total = 0;
  const calls = await work(n => { total += n; });
  return `${total} ${calls}`;
}
console.log(await run());

export {};
