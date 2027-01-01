// P01: a callback inside an async callee assigns an array of class instances it built to the caller's variable.
class Item { id: number = 0; tag: string = ""; }
async function work(put: (k: number) => void): Promise<void> { put(1); put(2); put(3); }
async function run(): Promise<string> {
  let items: Item[] = [];
  let last: Item | null = null;
  await work(k => {
    const made: Item[] = [];
    for (const old of items) made.push(old);
    const it = new Item(); it.id = k; it.tag = `t${k}`;
    made.push(it);
    items = made;
    last = it;
  });
  let out = "";
  for (const it of items) out += `${it.id}${it.tag};`;
  const l = ((): Item | null => last)();
  return `${out} ${items.length} ${l === null ? "none" : l.tag}`;
}
console.log(await run());

export {};
