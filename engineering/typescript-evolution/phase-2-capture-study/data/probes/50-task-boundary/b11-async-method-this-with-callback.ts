// B11: an async method of an object that holds a callback writes its own fields and calls the callback.
class Job {
  done: number = 0;
  name: string = "j";
  report: (s: string) => void;
  constructor(report: (s: string) => void) { this.report = report; }
  async step(k: number): Promise<number> { this.done += k; this.name = this.name + `${k}`; this.report(this.name); return this.done; }
}
async function run(): Promise<string> {
  let log = "";
  const job = new Job(s => { log = log + s + ";"; });
  const a = await job.step(1);
  const b = await job.step(2);
  return `${log} ${job.done} ${job.name} ${a} ${b}`;
}
console.log(await run());

export {};
