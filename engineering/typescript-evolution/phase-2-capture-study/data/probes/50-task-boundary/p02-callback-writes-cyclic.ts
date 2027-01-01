// P02: a callback inside an async callee assigns a cyclic structure with a shared node to the caller's variable.
class Node { name: string = ""; next: Node | null = null; peer: Node | null = null; }
async function work(build: (n: string) => void): Promise<void> { build("p"); build("q"); }
async function run(): Promise<string> {
  let ring: Node | null = null;
  await work(n => {
    const a = new Node(); a.name = `${n}a`;
    const b = new Node(); b.name = `${n}b`;
    const c = new Node(); c.name = `${n}c`;
    a.next = b; b.next = c; c.next = a;
    a.peer = c; b.peer = c;
    ring = a;
  });
  const a = ((): Node | null => ring)();
  if (a === null) return "none";
  const b = a.next!;
  const c = b.next!;
  return `${a.name}${b.name}${c.name} ${c.next === a} ${a.peer === c} ${b.peer === a.peer}`;
}
console.log(await run());

export {};
