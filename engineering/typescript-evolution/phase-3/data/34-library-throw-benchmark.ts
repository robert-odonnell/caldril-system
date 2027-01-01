function exercise(i: number, replacement: string): string {
  switch (i % 12) {
    case 0: return "a".repeat(-1);
    case 1: return "a".padStart(Infinity);
    case 2: return "a".padEnd(Infinity);
    case 3: return "a".replace("a", replacement);
    case 4: return "a".replaceAll("a", replacement);
    case 5: return String.fromCodePoint(-1);
    case 6: return (1).toFixed(-1);
    case 7: return (1).toExponential(-1);
    case 8: return (1).toPrecision(0);
    case 9: return (1).toString(1);
    case 10: return String(parseInt("20000000000001", 16));
    default: return String(Math.imul(1.5, 0));
  }
}
let sum = 0;
for (let i = 0; i < 12000; i++) {
  try { sum += exercise(i, "$&").length; }
  catch (e) { if (e instanceof Error) sum += e.message.length; }
}
console.log(sum);
