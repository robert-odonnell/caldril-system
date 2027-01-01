// w10 without the tuple: a shared binding whose type is a type parameter.
interface Box<T> { set: (v: T) => void; get: () => T; }
function holder<T>(init: T): Box<T> {
  let cur = init;
  return { set: (v: T): void => { cur = v; }, get: (): T => cur };
}
const n = holder<number>(1);
const s = holder<string>("a");
n.set(2.5); s.set("z");
console.log(`${n.get()} ${s.get()}`);
