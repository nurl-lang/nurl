// recovery.ts — pure recovery policy for the container proxy.
//
// Free of any `cloudflare:workers` import, so it is unit-tested under plain
// Node. lifecycle.ts owns the I/O; this module owns the decisions.
//
// Background: the nurlapi process can be alive but no longer listening on its
// port (a heavy compile burst, a soft deadlock). The platform then reports the
// container as running and fails each request to it, for ever: nothing but a
// teardown helps. The message of the failure tells that from an instance that
// is only restarting. An answer of nurlapi's own, a 500 too, is no failure here.

// Substrings (matched case-insensitively) in the message of a failed fetch.
//   wedged    — the DO's picture of the instance is wrong, so the instance
//               must be torn down before a retry can help:
//               * "The container is not listening in the TCP address …" —
//                 alive but the server stopped accepting; the DO never
//                 re-checks the port on its own.
//               * "The container is not running, consider calling start()" —
//                 the DO proxied to an instance that no longer exists (seen
//                 fleet-wide during the v0.37.0 image rollout, surfaced to
//                 users as a 500 because this policy didn't know the string).
//                 destroy() clears the stale state; the retry cold-starts.
//   transient — instance is mid-restart; a plain retry suffices.
export const WEDGE_MARKERS: readonly string[] = [
  "is not listening",
  "not listening in the tcp address",
  "is not running",
  "consider calling start",
];
export const TRANSIENT_MARKERS: readonly string[] = [
  "network connection lost",
  "suddenly disconnected",
  "failed to start container",
];

export type RecoveryAction = "retry" | "recycle";

// What to do before the next attempt, after the platform failed one.
//   recycle — tear the instance down, so that the retry starts a fresh one
//   retry   — the instance is restarting already; just ask again
// A failure this module does not know is worth a fresh instance.
export function failureAction(message: string): RecoveryAction {
  const m = message.toLowerCase();
  if (WEDGE_MARKERS.some((w) => m.includes(w))) return "recycle";
  if (TRANSIENT_MARKERS.some((t) => m.includes(t))) return "retry";
  return "recycle";
}

// Deploy-stamp policy. With no NURL_DEPLOY_ID (self-hosted, local dev)
// nothing ever recycles. With one set:
//   * a KNOWN, differing build stamp recycles every time — converges to
//     a match once the image rollout has completed;
//   * a MISSING stamp (image predates stamping, or was built without
//     the arg) recycles at most ONCE per deploy id (`recycledFor` is
//     what the DO remembers) — bootstraps the first stamped deploy onto
//     a live unstamped instance without risking a permanent recycle
//     loop against a misconfigured image.
export function stampAction(
  deployId: string | undefined | null,
  buildId: string | undefined | null,
  recycledFor: string | undefined | null,
): "recycle" | "skip" {
  if (!deployId) return "skip";
  if (buildId) return buildId !== deployId ? "recycle" : "skip";
  return recycledFor === deployId ? "skip" : "recycle";
}
