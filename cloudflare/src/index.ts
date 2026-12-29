import { DurableObject } from "cloudflare:workers";
import { IDLE_MS, Lifecycle } from "./lifecycle.ts";
import { stampAction } from "./recovery.ts";
import {
  ARTIFACT_CONTENT_TYPE,
  artifactResponseHeaders,
  downloadKey,
  extractArtifactTokens,
  shouldScanForArtifacts,
} from "./artifacts.ts";

// How often (at most) to compare the running image's build stamp against
// the deployed one. A live instance under steady public traffic never
// idles long enough to recycle onto a new image on its own — this check
// makes deploys reach it deterministically, converging even when the
// image rollout finishes minutes after `wrangler deploy` (a premature
// recycle lands back on the old image, and the next check fires again).
const STAMP_CHECK_MS = 5 * 60_000;

export class PlaygroundContainer extends DurableObject<Env> {
  private readonly life: Lifecycle;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    const container = ctx.container;
    if (!container) throw new Error("no container is configured for PlaygroundContainer");
    this.life = new Lifecycle(
      container,
      { NURL_API_URL: env.NURL_API_URL },
      { now: () => Date.now(), sleep: (ms) => scheduler.wait(ms) },
    );
    // A restarted object (after a deploy, say) finds its container running,
    // but without the timeout it had set.
    if (container.running) {
      void ctx.blockConcurrencyWhile(async () => {
        try {
          await container.setInactivityTimeout(IDLE_MS);
        } catch (e) {
          console.error("[nurl-container] setInactivityTimeout failed:", e);
        }
      });
    }
  }

  // A proxy that heals itself: ./recovery says from what.
  override async fetch(request: Request): Promise<Response> {
    // The container tunnel speaks plain HTTP (it is already secured by the
    // platform), and the runtime REJECTS container connections described as
    // https: "Connecting to a container using HTTPS is not currently
    // supported".
    const httpUrl = request.url.replace(/^https:/, "http:");

    // Standard reverse-proxy contract: tell the origin what scheme the
    // CLIENT used, since the tunnel itself is always plain http. nurlapi
    // reads this when it builds absolute URLs (OAuth issuer/endpoints,
    // mcp.json snippets) so they say https://, not the tunnel's http://.
    const fwdHeaders = new Headers(request.headers);
    fwdHeaders.set("X-Forwarded-Proto", new URL(request.url).protocol.replace(":", ""));

    // WebSocket upgrades (the /pptws voice relay) can't be buffered or
    // replayed — proxy them straight through with no retry. Upgrades are
    // always GET, so a headers-only rebuild loses nothing.
    if ((request.headers.get("Upgrade") ?? "").toLowerCase() === "websocket") {
      return this.life.fetch(new Request(httpUrl, { headers: fwdHeaders }));
    }

    // Buffer the body once so the request can be replayed after a recycle.
    // Compile requests (POST /build*) carry the user's source and must
    // survive a retry; their bodies are small.
    const hasBody = request.method !== "GET" && request.method !== "HEAD";
    const bodyBuf = hasBody ? await request.arrayBuffer() : undefined;
    // redirect: "manual" — a reverse proxy must pass upstream redirects
    // THROUGH to the client, never follow them itself. The default
    // ("follow") made the container-port fetcher chase /authorize's 302
    // Location (https://claude.ai/…) through the container binding, and
    // the runtime rejects https on that path — which broke the whole
    // OAuth connect flow while every non-redirecting route worked.
    const replay = (): Request =>
      new Request(httpUrl, {
        method: request.method,
        headers: fwdHeaders,
        body: bodyBuf,
        redirect: "manual",
      });

    // Deploy-stamp adoption: /health reports the image's baked build_id;
    // when it differs from the Worker's NURL_DEPLOY_ID, this instance is
    // running a pre-deploy image — recycle it (throttled) so the request
    // is served by the new one.
    if (this.env.NURL_DEPLOY_ID) {
      const last = (await this.ctx.storage.get<number>("stampCheckAt")) ?? 0;
      if (Date.now() - last > STAMP_CHECK_MS) {
        await this.ctx.storage.put("stampCheckAt", Date.now());
        try {
          const h = await this.life.fetch(new Request("http://container/health"));
          const j = (await h.json()) as { build_id?: string };
          const recycledFor = await this.ctx.storage.get<string>("stampRecycledFor");
          if (stampAction(this.env.NURL_DEPLOY_ID, j.build_id, recycledFor) === "recycle") {
            await this.ctx.storage.put("stampRecycledFor", this.env.NURL_DEPLOY_ID);
            await this.life.recycle(
              `image build ${j.build_id || "?"} != deploy ${this.env.NURL_DEPLOY_ID}`,
            );
          }
        } catch {
          // Probe failure = the normal request path will deal with it.
        }
      }
    }

    return this.life.fetchRecovering(replay);
  }
}

// The class of the container application that came before (scheduling policy
// `default`). Nothing routes to it and wrangler.jsonc no longer configures it;
// the class has to stay until a `deleted_classes` migration removes it, which
// is after the old application itself was deleted.
export class NurlContainer extends DurableObject<Env> {}

// Copy a set of build artifacts from the container's disk into R2. Runs in
// waitUntil, racing the instance's idle recycle — which it wins by minutes.
// Failures are logged and swallowed: mirroring is a durability upgrade, never
// a reason to fail the build that produced the artifacts.
async function mirrorArtifacts(
  tokens: string[],
  container: { fetch(request: Request): Promise<Response> },
  env: Env,
  origin: string,
): Promise<void> {
  await Promise.all(
    tokens.map(async (token) => {
      try {
        if (await env.NURL_ARTIFACTS.head(token)) return;
        const res = await container.fetch(new Request(`${origin}/download/${token}`));
        if (res.status !== 200) return;
        await env.NURL_ARTIFACTS.put(token, await res.arrayBuffer(), {
          httpMetadata: { contentType: ARTIFACT_CONTENT_TYPE },
        });
      } catch (e) {
        console.error(`[nurl-artifacts] mirroring ${token} failed:`, e);
      }
    }),
  );
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    // Singleton: one container instance serves all requests, so at most one
    // runs. The class above makes it heal itself, so a wedge recovers within
    // a request instead of becoming a sticky outage.
    const container = env.NURL_CONTAINER.getByName("playground");
    const url = new URL(request.url);

    // Artifact downloads are served R2-first: the container's build dirs die
    // with the instance (idle sleep, deploy adoption, wedge recovery), but a
    // mirrored artifact keeps its URL alive across generations — and an R2
    // hit doesn't wake a sleeping container at all. A miss falls through to
    // the container (covers the build→mirror completion window) and mirrors
    // what it finds, so even artifacts whose build-time mirror was missed
    // become durable on first download.
    const key = request.method === "GET" ? downloadKey(url.pathname) : null;
    if (key) {
      const stored = await env.NURL_ARTIFACTS.get(key);
      if (stored) {
        // Artifacts are opaque bytes. Older objects were mirrored with
        // whatever Content-Type the container sent (a `.html` artifact
        // was text/html), so the download contract is forced on read too.
        const meta = new Headers();
        stored.writeHttpMetadata(meta);
        return new Response(stored.body, { status: 200, headers: artifactResponseHeaders(meta) });
      }
      const res = await container.fetch(request);
      if (res.status !== 200) return res;
      const body = await res.arrayBuffer();
      ctx.waitUntil(
        env.NURL_ARTIFACTS.put(key, body, {
          httpMetadata: { contentType: ARTIFACT_CONTENT_TYPE },
        }),
      );
      // Same contract for a container that predates the fix.
      return new Response(body, {
        status: res.status,
        headers: artifactResponseHeaders(res.headers),
      });
    }

    const res = await container.fetch(request);

    // Build responses (REST /build* and MCP tool calls alike) name the
    // artifacts they produced by /download/ URL. Mirror them to R2 now,
    // off the response path, before a recycle can take the disk with them.
    if (shouldScanForArtifacts(request.method, url.pathname) && res.status === 200) {
      const copy = res.clone();
      ctx.waitUntil(
        (async () => {
          const tokens = extractArtifactTokens(await copy.text());
          if (tokens.length > 0) await mirrorArtifacts(tokens, container, env, url.origin);
        })(),
      );
    }
    return res;
  },
} satisfies ExportedHandler<Env>;
