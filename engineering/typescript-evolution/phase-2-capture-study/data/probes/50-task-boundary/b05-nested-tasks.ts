// B05: a callback passed through two async calls; the inner task writes the outermost caller's variables.
async function inner(log: (s: string) => void): Promise<number> { log("i1"); log("i2"); return 2; }
async function outer(log: (s: string) => void): Promise<number> { log("o1"); const n = await inner(log); log("o2"); return n + 1; }
async function run(): Promise<string> {
  let s = "";
  let n = 0;
  const r = await outer(t => { s = s + t + ";"; n += 1; });
  return `${s} ${n} ${r}`;
}
console.log(await run());

export {};
