// B06: the closure reaches the async callee inside an object; the callee calls it through the object.
class Sink { label: string; emit: (s: string) => void; constructor(label: string, emit: (s: string) => void) { this.label = label; this.emit = emit; } }
async function work(sink: Sink): Promise<number> { sink.emit(sink.label + "1"); sink.emit(sink.label + "2"); return 2; }
async function run(): Promise<string> {
  let out = "";
  const sink = new Sink("k", s => { out = out + s; });
  const n = await work(sink);
  sink.emit("!");
  return `${out} ${n}`;
}
console.log(await run());

export {};
