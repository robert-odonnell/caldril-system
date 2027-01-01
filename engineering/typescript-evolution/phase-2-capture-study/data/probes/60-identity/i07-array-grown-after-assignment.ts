// I07: the child assigns an array it built, then grows it without suspending.
async function child(publish: (xs: number[]) => void): Promise<number> {
  const xs: number[] = [1];
  publish(xs);
  xs.push(2); xs.push(3);
  return 0;
}
async function run(): Promise<string> {
  let got: number[] = [];
  await child(xs => { got = xs; });
  return `${got.length} ${got[2]}`;
}
console.log(await run());

export {};
