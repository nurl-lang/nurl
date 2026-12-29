// test-recovery.ts — unit tests for the container-proxy recovery policy.
// Run with: npm run test:recovery  (Node 24 executes .ts natively)
//
// Covers the exact messages the platform gave for the production outages, and
// the deploy-stamp policy.

import { test } from "node:test";
import assert from "node:assert/strict";
import { failureAction, stampAction } from "./src/recovery.ts";

// The literal string the user observed at https://play.nurl-lang.org/.
const PROD_WEDGE =
  "Error proxying request to container: The container is not listening in the TCP address 10.0.0.1:8000";

// The literal string observed fleet-wide during the v0.37.0 image rollout —
// the DO proxied to an instance that no longer existed.
const PROD_NOT_RUNNING =
  "Error proxying request to container: The container is not running, consider calling start()";

test("failureAction: a wedged or vanished instance is recycled", () => {
  assert.equal(failureAction(PROD_WEDGE), "recycle");
  assert.equal(failureAction(PROD_NOT_RUNNING), "recycle");
  assert.equal(failureAction("THE CONTAINER IS NOT LISTENING ..."), "recycle");
});

test("failureAction: an instance that restarts is only asked again", () => {
  assert.equal(failureAction("Container suddenly disconnected, try again"), "retry");
  assert.equal(failureAction("Network connection lost."), "retry");
  assert.equal(failureAction("Failed to start container: boom"), "retry");
});

test("failureAction: an unknown failure gets a fresh instance", () => {
  assert.equal(failureAction("something new"), "recycle");
});

test("stampAction: known differing stamp always recycles; match never", () => {
  assert.equal(stampAction("abc", "def", undefined), "recycle");
  assert.equal(stampAction("abc", "def", "abc"), "recycle");
  assert.equal(stampAction("abc", "abc", undefined), "skip");
  assert.equal(stampAction(undefined, "def", undefined), "skip");
  assert.equal(stampAction("", "def", undefined), "skip");
});

test("stampAction: missing stamp recycles once per deploy id", () => {
  assert.equal(stampAction("abc", undefined, undefined), "recycle");
  assert.equal(stampAction("abc", "", undefined), "recycle");
  assert.equal(stampAction("abc", undefined, "abc"), "skip");
  assert.equal(stampAction("abc", undefined, "old-deploy"), "recycle");
});
