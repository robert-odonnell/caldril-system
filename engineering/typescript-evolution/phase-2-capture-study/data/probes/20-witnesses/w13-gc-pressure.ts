class Node1 { v: number; constructor(v: number) { this.v = v; } }
function run(): string {
  let cur = new Node1(0);
  let total = 0;
  const step = (i: number): void => { cur = new Node1(cur.v + i); total += 1; };
  for (const i of [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) {
    for (const j of [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) {
      for (const k of [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) {
        for (const m of [1, 2, 3, 4, 5]) step(1);
      }
    }
  }
  return `${cur.v} ${total}`;
}
console.log(run());
