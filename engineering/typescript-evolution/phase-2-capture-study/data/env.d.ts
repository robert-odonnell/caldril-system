// Minimal console declaration so probes type-check with --lib esnext only (no DOM globals to mask mistakes).
declare const console: { log(...data: unknown[]): void };
