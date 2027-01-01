// the callee's callback reads a reference the caller reassigned, and the caller
// writes a reference created by the callee's result. Expect "bc 2".
async function work(read: () => string): Promise<string> { return read() + "c"; }
async function run(): Promise<string> {
  let s = "a";
  let n = 0;
  const read = (): string => { n += 1; return s; };
  s = "b";
  const r = await work(read);
  s = r;
  read();
  return `${s} ${n}`;
}
console.log(await run());

export {};
