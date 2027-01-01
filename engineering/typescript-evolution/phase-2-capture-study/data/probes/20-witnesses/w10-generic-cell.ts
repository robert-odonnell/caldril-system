function holder<T>(init: T): [(v: T) => void, () => T] {
  let cur = init;
  return [(v: T): void => { cur = v; }, (): T => cur];
}
const [setN, getN] = holder<number>(1);
const [setS, getS] = holder<string>("a");
setN(2.5); setS("z");
console.log(`${getN()} ${getS()}`);
