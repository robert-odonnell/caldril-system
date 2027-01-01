// A module-scope let shared by a named function, a lambda and the top level.
let total = 0;
function add(n: number): void { total += n; }
const twice = (): void => { total *= 2; };
add(3); twice(); total += 1; add(1);
console.log(`${total}`);
