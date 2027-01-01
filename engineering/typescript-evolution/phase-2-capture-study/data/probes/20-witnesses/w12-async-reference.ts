async function work(log: (s: string) => void): Promise<void> { log("x"); log("y"); }
async function run(): Promise<string> {
  let s = "a";
  await work(t => { s = s + t; });
  return s;
}
run().then(v => console.log(v));
