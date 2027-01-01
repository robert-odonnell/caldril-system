// w12 shape. A callback passed to an async function writes the caller's binding. Expect "axy".
async function work(log: (s: string) => void): Promise<void> { log("x"); log("y"); }
async function run(): Promise<string> {
  let s = "a";
  await work(t => { s = s + t; });
  return s;
}
console.log(await run());

export {};
