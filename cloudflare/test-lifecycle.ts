// test-lifecycle.ts — the container's lifecycle over a container that is made
// up here. Run with: npm run test:lifecycle  (Node 24 executes .ts natively)

import { test } from "node:test";
import assert from "node:assert/strict";
import { Lifecycle, MAX_RECOVERIES, READY_MS, type ContainerApi } from "./src/lifecycle.ts";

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

  start(options: { image: string; enableInternet: boolean }): void {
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
  let t = 0;
  const life = new Lifecycle(c, {}, { now: () => t, sleep: async (ms) => void (t += ms) });
  return { c, life, make: () => new Request("http://play/build") };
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
