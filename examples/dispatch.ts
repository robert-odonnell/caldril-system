// Build the Carriers library first. See "Dispatch" in README.md.
import { Carriers, type Carrier } from "Carriers/carriers.ts";
import { nowMs } from "caldril:clock";
import { prompt } from "caldril:console";

// Constructor injection lets the desk switch policies without changing the workers.
interface Pricing {
  name(): string;
  surchargeCents(carrier: string): number;
}

class Standard implements Pricing {
  name(): string { return "standard"; }
  surchargeCents(carrier: string): number { return 0; }
}

class Peak implements Pricing {
  name(): string { return "peak"; }
  surchargeCents(carrier: string): number {
    if (carrier === "Bike") return 600;
    if (carrier === "Van") return 200;
    return 0;
  }
}

function money(cents: number): string {
  return "$" + Math.floor(cents / 100) + "." + String(cents % 100).padStart(2, "0");
}

// The child gets a provider identity, never an object from the parent's heap.
// Its only grant is the clock. The parent handles pricing and console output.
async function worker(moduleName: string, digest: string, type: string, kg: number, km: number): Promise<string> {
  const key = ProviderKey.fromText(moduleName, digest, type);
  const carrier = providers(Carriers).get(key).create();
  const surcharge = Number(request(carrier.name()));
  // Simulate the latency of a courier API without making a network call.
  await new Promise<void>(done => { setTimeout(done, carrier.latencyMs()); });
  return String(carrier.priceCents(kg, km) + surcharge);
}

interface Quote {
  name: string;
  cents: number;
}

class DispatchDesk {
  constructor(private readonly pricing: Pricing) {}

  private async ask(provider: Provider<Carrier>, kg: number, km: number, start: number): Promise<Quote | undefined> {
    const key = provider.key();
    const moduleName = key.moduleName();
    const digest = key.digest();
    const type = key.typeName();
    const name = provider.create().name();
    function log(event: string): void {
      const time = String(nowMs() - start).padStart(5);
      console.log("  " + time + " ms   " + name.padEnd(10) + event);
    }
    log("fiber started");
    // Yield so all requests are queued before a fiber waits for its isolate.
    await Promise.resolve();
    try {
      const reply = runIsolated(() => worker(moduleName, digest, type, kg, km), {
        grants: ["clock"],
        onRequest: carrier => {
          if (carrier !== name) throw new Error("Unexpected courier");
          const fee = this.pricing.surchargeCents(carrier);
          log("isolate requested surcharge  ->  " + money(fee));
          return String(fee);
        }
      });
      const cents = Number(reply);
      if (!Number.isSafeInteger(cents) || cents < 0) throw new Error("Invalid quote");
      log("returned " + money(cents));
      return { name, cents };
    } catch (error) {
      // Join every worker, including a courier that cannot take this parcel.
      log("declined  /  " + (error instanceof Error ? error.message : "worker failed"));
      return undefined;
    }
  }

  async quote(kg: number, km: number): Promise<void> {
    console.log("\n  " + kg + " kg  /  " + km + " km  /  " + this.pricing.name() + " pricing");
    const start = nowMs();
    const jobs: Promise<Quote | undefined>[] = [];
    for (const provider of providers(Carriers)) jobs.push(this.ask(provider, kg, km, start));
    const results = await Promise.all(jobs);
    const quotes: Quote[] = [];
    for (const quote of results) {
      if (quote !== undefined) quotes.push(quote);
    }
    quotes.sort((a, b) => a.cents - b.cents);
    console.log("\n  " + quotes.length + "/" + jobs.length + " couriers quoted in " + (nowMs() - start) + " ms");
    const best = quotes.at(0);
    if (best === undefined) {
      console.log("  No courier available.");
      return;
    }
    console.log("  Best offer  " + best.name + "  " + money(best.cents));
  }
}

function showProviders(): void {
  console.log("  COURIER   SIMULATED WAIT   REGISTERED TYPE");
  for (const provider of providers(Carriers)) {
    const carrier = provider.create();
    const key = provider.key();
    console.log("  " + carrier.name().padEnd(10) + (carrier.latencyMs() + " ms").padEnd(17) +
      key.moduleName() + "/" + key.typeName());
  }
}

function help(): void {
  console.log("  quote KG KM    Compare a parcel, e.g. quote 3 12");
  console.log("  standard       Use base prices");
  console.log("  peak           Add $6 for Bike and $2 for Van");
  console.log("  demo           Compare policies and try an oversized parcel");
  console.log("  providers      Show linked courier implementations");
  console.log("  help | quit    Show commands or exit");
}

async function demo(): Promise<void> {
  const standard = new DispatchDesk(new Standard());
  const peak = new DispatchDesk(new Peak());
  console.log("  1 / Compare three couriers. Their waits overlap.");
  await standard.quote(3, 12);
  console.log("\n  2 / Same parcel, different pricing policy.");
  await peak.quote(3, 12);
  console.log("\n  3 / Bike rejects 8 kg. The other isolates can still quote.");
  await standard.quote(8, 12);
}

async function main(): Promise<void> {
  let pricing: Pricing = new Standard();
  console.log("DISPATCH  /  Caldril level 4 courier quotes\n");
  showProviders();
  console.log("\n  Try demo, quote 3 12, peak, providers, help or quit.");
  while (true) {
    const line = prompt("\ndispatch [" + pricing.name() + "]> ");
    if (line === undefined) break;
    const words = line.trim().toLowerCase().split(" ").filter(word => word !== "");
    if (words.length === 0) continue;
    const command = words[0];
    if (command === "quote" && words.length === 3) {
      const kg = Number(words[1]);
      const km = Number(words[2]);
      if (!Number.isInteger(kg) || !Number.isInteger(km) || kg < 1 || km < 1 || kg > 1000 || km > 1000) {
        console.log("  Enter whole numbers from 1 to 1000 for both kg and km.");
        continue;
      }
      await new DispatchDesk(pricing).quote(kg, km);
    } else if (words.length !== 1) help();
    else if (command === "quit" || command === "exit") break;
    else if (command === "demo") await demo();
    else if (command === "providers") showProviders();
    else if (command === "standard") pricing = new Standard();
    else if (command === "peak") pricing = new Peak();
    else help();
  }
}

await main();
