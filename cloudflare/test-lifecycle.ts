// test-lifecycle.ts — the container's lifecycle over a container that is made
// up here. Run with: npm run test:lifecycle  (Node 24 executes .ts natively)

import { test } from "node:test";
import assert from "node:assert/strict";
import { FOUND_MS, Lifecycle, MAX_RECOVERIES, READY_MS, type ContainerApi } from "./src/lifecycle.ts";

const WEDGE = "The container is not listening in the TCP address 10.0.0.1:8000";

class Fake implements ContainerApi {
  running = false;
  images = { playground: "registry/playground@sha256:1" };
  starts = 0;
  destroys = 0;
  timeouts = 0;
  health = 0;
  bootProbes = 0; // probes refused after each start
  dies = 0; // starts that stop again at once
  answer: (path: string) => Response = () => new Response("ok");
  private left = 0;

  labels: Record<string, string> = {};
  async inspect() {
    return this.running ? { labels: this.labels } : null;
  }
  start(options: { image: string; enableInternet: boolean; labels: Record<string, string> }): void {
    this.labels = options.labels;
    if (this.running) throw new Error("already running");
    assert.equal(options.image, this.images.playground);
    assert.equal(options.enableInternet, true);
    this.starts++;
    this.left = this.bootProbes;
    this.running = this.starts > this.dies;
  }
  async monitor(): Promise<void> {
    throw new Error("exit code 7");
  }
  async destroy(): Promise<void> {
    this.destroys++;
    this.running = false;
  }
  async setInactivityTimeout(): Promise<void> {
    this.timeouts++;
  }
  getTcpPort(port: number) {
    assert.equal(port, 8000);
    return {
      fetch: async (request: Request): Promise<Response> => {
        if (!this.running) throw new Error("The container is not running, consider calling start()");
        const path = new URL(request.url).pathname;
        if (path === "/health") {
          this.health++;
          if (this.left-- > 0) throw new Error(WEDGE);
          return new Response("{}");
        }
        return this.answer(path);
      },
    };
  }
}

function setup(change: Partial<Fake> = {}) {
  const c = Object.assign(new Fake(), change);
  let t = 1_000_000;
  const clock = { now: () => t, sleep: async (ms: number) => void (t += ms) };
  const life = new Lifecycle(c, {}, clock);
  return {
    c,
    life,
    make: () => new Request("http://play/build"),
    now: () => t,
    restarted: () => new Lifecycle(c, {}, clock), // the object again, over the same container
  };
}

test("a cold start waits for the port, and is not repeated", async () => {
  const { c, life, make } = setup({ bootProbes: 3 });
  assert.equal(await (await life.fetchRecovering(make)).text(), "ok");
  assert.equal(await (await life.fetchRecovering(make)).text(), "ok");
  assert.deepEqual([c.starts, c.health, c.destroys], [1, 4, 0]);
  assert.ok(c.timeouts > 0);
});

test("requests that arrive together share one start", async () => {
  const { c, life, make } = setup({ bootProbes: 2 });
  await Promise.all([1, 2, 3, 4].map(() => life.fetchRecovering(make)));
  assert.deepEqual([c.starts, c.health], [1, 3]);
});

test("a container found running is probed once, not started", async () => {
  const { c, life, make } = setup({ running: true });
  await life.fetchRecovering(make);
  await life.fetchRecovering(make);
  assert.deepEqual([c.starts, c.health], [0, 1]);
});

test("a wedged instance is replaced and the request replayed", async () => {
  const { c, life, make } = setup();
  let bad = 1;
  c.answer = () => {
    if (bad-- > 0) throw new Error(WEDGE);
    return new Response("built");
  };
  assert.equal(await (await life.fetchRecovering(make)).text(), "built");
  assert.deepEqual([c.starts, c.destroys], [2, 1]);
});

test("a lost connection is asked again, without a teardown", async () => {
  const { c, life, make } = setup();
  let bad = 1;
  c.answer = () => {
    if (bad-- > 0) throw new Error("Network connection lost.");
    return new Response("built");
  };
  assert.equal((await life.fetchRecovering(make)).status, 200);
  assert.deepEqual([c.starts, c.destroys], [1, 0]);
});

test("nurlapi's own 500 is an answer, whatever it says", async () => {
  const { c, life, make } = setup();
  c.answer = () => new Response(WEDGE, { status: 500 });
  assert.equal((await life.fetchRecovering(make)).status, 500);
  assert.deepEqual([c.starts, c.destroys], [1, 0]);
});

test("recovery ends: 502 with the reason", async () => {
  const { c, life, make } = setup();
  c.answer = () => {
    throw new Error(WEDGE);
  };
  const res = await life.fetchRecovering(make);
  assert.equal(res.status, 502);
  assert.match(await res.text(), /not listening/);
  assert.equal(c.destroys, MAX_RECOVERIES);
});

test("a container that stops while it starts is started again", async () => {
  const { c, life, make } = setup({ dies: 2 });
  assert.equal((await life.fetchRecovering(make)).status, 200);
  assert.equal(c.starts, 3);
});

test("one that never comes up is given up on, with why it stopped", async () => {
  const { life } = setup({ dies: Infinity });
  await assert.rejects(life.fetch(new Request("http://play/")), (e: Error) => {
    assert.match(e.message, new RegExp(`in ${READY_MS / 1000} s: exit code 7`));
    return true;
  });
});

test("a recycled instance is started anew by the next request", async () => {
  const { c, life, make } = setup();
  await life.fetchRecovering(make);
  await Promise.all([life.recycle("new image"), life.recycle("new image")]);
  assert.deepEqual([c.destroys, c.running], [1, false]);
  await life.fetchRecovering(make);
  assert.equal(c.starts, 2);
});

test("a failure of an instance already replaced leaves the new one alone", async () => {
  const { c, life, make } = setup();
  await life.fetchRecovering(make);
  let fail = (_: Error): void => {};
  const slow = new Promise<Response>((_, reject) => (fail = reject));
  let calls = 0;
  c.answer = (() => (calls++ === 0 ? slow : new Response("new"))) as typeof c.answer;
  const old = life.fetchRecovering(make);
  await new Promise((r) => setTimeout(r));
  await life.recycle("new image");
  assert.equal(await (await life.fetchRecovering(make)).text(), "new");
  fail(new Error(WEDGE));
  assert.equal(await (await old).text(), "new");
  assert.deepEqual([c.starts, c.destroys], [2, 1]);
});

test("a wedge found by the probe is recycled without the time a boot gets", async () => {
  // The connection is lost, and from then on nothing listens.
  const { c, life, make, now } = setup();
  const t0 = now();
  await life.fetchRecovering(make);
  const port = c.getTcpPort.bind(c);
  let lost = false;
  c.getTcpPort = (n) => ({
    fetch: async (r) => {
      if (c.starts > 1) return port(n).fetch(r);
      if (lost) throw new Error(WEDGE);
      lost = true;
      throw new Error("Network connection lost.");
    },
  });
  assert.equal((await life.fetchRecovering(make)).status, 200);
  assert.deepEqual([c.starts, c.destroys], [2, 1]);
  assert.ok(now() - t0 <= FOUND_MS + 1000, `${now() - t0} ms`);
});

test("one that starts but never listens is recycled after a boot's time, once for all", async () => {
  const { c, life, make, now } = setup();
  const t0 = now();
  const start = c.start.bind(c);
  c.start = (o) => {
    c.bootProbes = c.starts === 0 ? Infinity : 0;
    start(o);
  };
  const all = await Promise.all([1, 2, 3].map(() => life.fetchRecovering(make)));
  assert.deepEqual(all.map((r) => r.status), [200, 200, 200]);
  assert.deepEqual([c.starts, c.destroys], [2, 1]);
  assert.ok(now() - t0 < READY_MS + 5000, `${now() - t0} ms`);
});

test("an object that restarts lets a boot finish", async () => {
  const { c, make, now, restarted } = setup();
  // Thirty seconds of the boot are left.
  c.running = true;
  c.labels = { started: String(now() - 5_000) };
  const open = now() + 30_000;
  const port = c.getTcpPort.bind(c);
  c.getTcpPort = (n) => ({
    fetch: async (r) => {
      if (now() < open) throw new Error(WEDGE);
      return port(n).fetch(r);
    },
  });
  assert.equal((await restarted().fetchRecovering(make)).status, 200);
  assert.deepEqual([c.starts, c.destroys], [0, 0]);
});

test("an old container that does not listen is replaced soon by an object that restarts", async () => {
  const { c, make, now, restarted } = setup();
  const t0 = now();
  c.running = true;
  c.labels = { started: String(now() - READY_MS * 10) };
  const port = c.getTcpPort.bind(c);
  c.getTcpPort = (n) => ({
    fetch: async (r) => {
      if (c.starts === 0) throw new Error(WEDGE);
      return port(n).fetch(r);
    },
  });
  assert.equal((await restarted().fetchRecovering(make)).status, 200);
  assert.deepEqual([c.starts, c.destroys], [1, 1]);
  assert.ok(now() - t0 <= FOUND_MS + 1000, `${now() - t0} ms`);
});

test("instances replaced under a request do not use up its recoveries", async () => {
  const { c, life, make } = setup();
  await life.fetchRecovering(make);
  let left = MAX_RECOVERIES + 1;
  c.answer = (() => {
    if (left-- <= 0) return new Response("ok");
    // Another request has the instance replaced before this one fails.
    return life
      .recycle("another request")
      .then(() => life.fetch(new Request("http://play/health")))
      .then(() => Promise.reject(new Error(WEDGE)));
  }) as unknown as typeof c.answer;
  assert.equal((await life.fetchRecovering(make)).status, 200);
});
