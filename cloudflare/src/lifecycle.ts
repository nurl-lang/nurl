// lifecycle.ts — start, wait for, proxy to and recycle the playground's
// container, over the Durable Object container API (`ctx.container`).
//
// The API is handed in, so test-lifecycle.ts runs this under plain Node.
// index.ts owns the Durable Object; ./recovery owns the decisions.

import { failureAction } from "./recovery.ts";

// What this module uses of `ctx.container`.
export interface ContainerApi {
  readonly running: boolean;
  readonly images: Record<string, string>;
  start(options: {
    image: string;
    instance: "standard-1";
    enableInternet: boolean;
    env: Record<string, string>;
    labels: Record<string, string>;
  }): void;
  inspect(): Promise<{ labels: Record<string, string> } | null>;
  monitor(): Promise<void>;
  destroy(): Promise<void>;
  getTcpPort(port: number): { fetch(request: Request): Promise<Response> };
  setInactivityTimeout(ms: number): Promise<void>;
}

export interface Clock {
  now(): number;
  sleep(ms: number): Promise<void>;
}

export const PORT = 8000;
// How long the container outlives the last request.
export const IDLE_MS = 10 * 60_000;
// From start() to the first answer: the image is pulled, the VM boots, and
// nurlapi binds its port.
export const READY_MS = 90_000;
// The same for a container that has answered, or has had that time: its port is
// open, or it is stuck.
export const FOUND_MS = 10_000;
const PROBE_MS = 1_000;
const PAUSE_MS = 250;
// How many times one request recycles or retries before it gives up.
export const MAX_RECOVERIES = 2;
// How many times it moves on to an instance that took the place of the one asked.
const MAX_MOVES = 4;

const text = (e: unknown): string => (e instanceof Error ? e.message : String(e));

export class Lifecycle {
  private readonly container: ContainerApi;
  private readonly env: Record<string, string>;
  private readonly clock: Clock;
  // The port has answered since the container was last started or found.
  private ready = false;
  // Counts the instances: what failed on one says nothing of the next.
  private generation = 0;
  private answered = -1; // the last generation whose port did
  private starting: Promise<void> | undefined;
  private recycling: Promise<void> | undefined;

  constructor(container: ContainerApi, env: Record<string, string>, clock: Clock) {
    this.container = container;
    this.env = env;
    this.clock = clock;
  }

  // One attempt: the container is up and its port answers, then the request
  // goes through. What nurlapi answers comes back whatever its status; what
  // the platform could not deliver throws.
  async fetch(request: Request): Promise<Response> {
    await this.ensureReady();
    return this.container.getTcpPort(PORT).fetch(request);
  }

  // `make` builds the request anew for each attempt.
  async fetchRecovering(make: () => Request): Promise<Response> {
    for (let recoveries = 0, moves = 0; ; ) {
      let generation: number | undefined; // the instance that was asked
      try {
        await this.ensureReady();
        generation = this.generation;
        return await this.container.getTcpPort(PORT).fetch(make());
      } catch (e) {
        const reason = text(e);
        const replaced = generation !== undefined && generation !== this.generation;
        if (replaced ? moves++ >= MAX_MOVES : recoveries++ >= MAX_RECOVERIES) {
          return new Response(`container unavailable after recovery: ${reason}\n`, { status: 502 });
        }
        if (replaced) continue;
        this.ready = false;
        if (failureAction(reason) === "recycle") await this.recycle(reason);
      }
    }
  }

  // Requests that arrive together share one start.
  private ensureReady(): Promise<void> {
    if (this.ready && this.container.running) return Promise.resolve();
    this.starting ??= this.startAndWait().finally(() => {
      this.starting = undefined;
    });
    return this.starting;
  }

  // How long to wait for the port. A container this object did not see answer
  // may still boot: the object restarts with each deploy, the container does
  // not. Its label says since when it runs.
  private async budget(): Promise<number> {
    if (!this.container.running) return READY_MS;
    if (this.answered === this.generation) return FOUND_MS;
    try {
      const started = Number((await this.container.inspect())?.labels.started);
      if (started > 0) return Math.max(FOUND_MS, Math.min(READY_MS, started + READY_MS - this.clock.now()));
    } catch (e) {
      console.error("[nurl-container] inspect() failed:", e);
    }
    return FOUND_MS;
  }

  private async startAndWait(): Promise<void> {
    await this.recycling;
    this.ready = false;
    let budget = await this.budget();
    let deadline = this.clock.now() + budget;
    let last = "it was not started";
    let started = false;
    while (this.clock.now() < deadline) {
      try {
        if (!this.container.running) {
          // Stopped again before it answered: monitor() has the reason.
          if (started) {
            started = false;
            await this.container.monitor();
            throw new Error("it exited before it answered");
          }
          this.generation++;
          // (once: a container that keeps stopping gets no more time by it)
          if (budget < READY_MS) {
            budget = READY_MS;
            deadline = this.clock.now() + budget;
          }
          this.container.start({
            image: this.container.images.playground,
            instance: "standard-1",
            enableInternet: true,
            env: this.env,
            labels: { started: String(this.clock.now()) },
          });
          started = true;
        }
        await this.container.setInactivityTimeout(IDLE_MS);
        const res = await this.container
          .getTcpPort(PORT)
          .fetch(new Request("http://container/health", { signal: AbortSignal.timeout(PROBE_MS) }));
        // Any answer will do: the port is open.
        await res.body?.cancel();
        this.ready = true;
        this.answered = this.generation;
        return;
      } catch (e) {
        last = text(e);
        await this.clock.sleep(PAUSE_MS);
      }
    }
    throw new Error(`the container did not answer on port ${PORT} in ${Math.round(budget / 1000)} s: ${last}`);
  }

  // Stop the container, so that the next request starts a fresh one. Never
  // throws. Requests that fail together share one teardown.
  recycle(reason: string): Promise<void> {
    this.ready = false;
    this.recycling ??= (async () => {
      console.warn(`[nurl-container] recycling instance: ${reason}`);
      try {
        if (this.container.running) await this.container.destroy();
      } catch (e) {
        console.error("[nurl-container] destroy() during recycle failed:", e);
      }
    })().finally(() => {
      this.recycling = undefined;
    });
    return this.recycling;
  }
}
