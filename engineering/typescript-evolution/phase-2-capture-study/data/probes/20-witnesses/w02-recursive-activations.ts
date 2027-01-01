interface Step { bump: () => void; read: () => number }
function build(depth: number, into: Step[]): void {
  let mine = depth * 100;
  into.push({ bump: () => { mine += 1; }, read: () => mine });
  if (depth > 0) build(depth - 1, into);
  mine += 5;
}
const steps: Step[] = [];
build(2, steps);
steps[0].bump(); steps[0].bump(); steps[2].bump();
let out = "";
for (const s of steps) out += `${s.read()} `;
console.log(out);
