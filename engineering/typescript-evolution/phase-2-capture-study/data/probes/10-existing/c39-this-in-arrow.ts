// `this` inside an arrow in a method is the instance, read when the arrow runs.
class Scaler {
  k: number;
  constructor(k: number) { this.k = k; }
  later(): () => number { return () => this.k; }
  scale(x: number): number { return x * this.k; }
}
const s = new Scaler(3);
const k = s.later();
const viaArrow = (x: number): number => s.scale(x);
s.k = 4;
console.log(`${k()} ${viaArrow(5)}`);
