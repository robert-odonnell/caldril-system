// Register implementations in a library so each isolate can construct its own.
export interface Carrier {
  name(): string;
  latencyMs(): number;
  priceCents(kg: number, km: number): number;
}

export const Carriers: Provision<Carrier> = Symbol("couriers");

export class Bike implements Carrier {
  name(): string { return "Bike"; }
  latencyMs(): number { return 300; }
  priceCents(kg: number, km: number): number {
    if (kg > 5) throw new Error("Bike can carry at most 5 kg.");
    if (km > 25) throw new Error("Bike covers trips up to 25 km.");
    return 400 + 35 * km;
  }
}

export class Van implements Carrier {
  name(): string { return "Van"; }
  latencyMs(): number { return 150; }
  priceCents(kg: number, km: number): number {
    return 800 + 20 * km + 50 * kg;
  }
}

export class Freight implements Carrier {
  name(): string { return "Freight"; }
  latencyMs(): number { return 450; }
  priceCents(kg: number, km: number): number {
    return 1400 + 10 * km + 15 * kg;
  }
}

provide(Carriers, Bike);
provide(Carriers, Van);
provide(Carriers, Freight);
