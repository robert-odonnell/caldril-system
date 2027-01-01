// B04: one callback writes two of the caller's variables (a number and a string); a second closure reads both.
async function work(log: (n: number) => void): Promise<number> { log(1); log(2); return 2; }
async function run(): Promise<string> {
  let count = 0;
  let trace = "";
  const show = (): string => `${count}:${trace}`;
  await work(n => { count += n; trace = trace + `<${n}>`; });
  return show();
}
console.log(await run());

export {};
