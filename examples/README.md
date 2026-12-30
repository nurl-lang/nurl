# NURL Examples

NURL programs that demonstrate the language and the stdlib. The emulators
and the firmware have directories of their own:
[`c64/`](c64/README.md), [`gameboy/`](gameboy/README.md) and
[`esp32/`](esp32/README.md). [`film/`](film/README.md) is the project's film:
its pictures, its music and its narrator, as programs.

## Building Examples

```bash
# Build the compiler first (if not already built)
./build.sh

# Compile an example and run it
./nurl.sh examples/fizzbuzz.nu && ./examples/fizzbuzz

# Or compile manually
./build/nurlc examples/fizzbuzz.nu > /tmp/fizzbuzz.ll
clang -O2 /tmp/fizzbuzz.ll stdlib/runtime.native.o -lm -lpthread -o /tmp/fizzbuzz
/tmp/fizzbuzz
```

## Catalogue

Each example is tagged for where it can run:

- **playground** — runs on the public WASM playground at
  [play.nurl-lang.org](https://play.nurl-lang.org), and locally unless the
  row names audio.
- **canvas** — runs on the playground, and locally in a window (macOS: with SDL2).
- **local** — runs only on a local build. The row gives the reason.

### CLI tools — file I/O, argv, no network

| File | What it does | Tag |
|---|---|---|
| [`find_clone.nu`](find_clone.nu) | grep-style search across files / directories with literal, list-of-alternatives (`--list a,b,c`), or regex (`--regex PAT`) modes. Recurses into directories, skips dotfiles, reads stdin when no PATH is given. Exit 0 on any match, 1 on no match. | playground |
| [`find.nu`](find.nu) | Searches files under a directory (`-p PATH`) for one or more terms and prints every matching line. Works the same on Linux and Windows. | playground |
| [`wordcount.nu`](wordcount.nu) | `wc`-style line / word / char counter. Demonstrates file I/O, struct, and `nurl_argv_*`. | playground |
| [`csv_demo.nu`](csv_demo.nu) | Round-trips a CSV file through `stdlib/ext/csv.nu` (RFC 4180 quoting). Reads `test_data.csv` from the current directory. | playground |
| [`uuidgen.nu`](uuidgen.nu) | Emits a UUID v4 string via `stdlib/ext/uuid.nu`. | playground |
| [`selfsigned_cert.nu`](selfsigned_cert.nu) | Mints a self-signed HTTPS certificate in pure NURL (`std/x509_gen.nu`): P-256 keypair, X.509 v3 DER, RFC 6979 ECDSA self-signature, PEM out — no OpenSSL. Re-parses its own output with the stdlib X.509 parser and verifies the signature. `openssl verify` and `curl --cacert` accept the result. | playground |
| [`time_basic.nu`](time_basic.nu) | The `stdlib/std/time.nu` surface: `now_ms`, `sleep_ms`, monotonic and wall clocks. | playground |

### Algorithms & control flow

| File | What it does | Tag |
|---|---|---|
| [`fizzbuzz.nu`](fizzbuzz.nu) | Classic FizzBuzz. Loops, conditionals, mutable vars. | playground |
| [`collatz.nu`](collatz.nu) | Collatz (3n+1) sequence length for a given start. | playground |
| [`primes.nu`](primes.nu) | The primes below 60 by trial division against the primes found so far: a growing `Vec`, `break`. | playground |
| [`gcd.nu`](gcd.nu) | Euclid's algorithm: gcd, lcm, and Euler's totient counted with them. Functions calling functions. | playground |
| [`digits.nu`](digits.nu) | Numbers by their decimal digits: reversed, summed, and which are palindromes. | playground |
| [`points.nu`](points.nu) | Points on a grid: a struct read by field, an option returned and matched, a search. | playground |
| [`recursion.nu`](recursion.nu) | Functions that call themselves: factorial, a digit sum, powers by squaring, Euclid's step count. | playground |
| [`greetings.nu`](greetings.nu) | Text built from pieces: literals joined, measured and printed. | playground |
| [`calculator.nu`](calculator.nu) | Recursive-descent expression evaluator with an AST. Demonstrates enums, pattern match, Option, `\` try-propagate, heap allocation. | playground |
| [`dict_coder.nu`](dict_coder.nu) | Tiny dictionary-based text compressor + decompressor. Demonstrates `Vec[String]`, byte-level I/O. | playground |
| [`enigma.nu`](enigma.nu) | A minimal Enigma-machine evaluator: pattern matching, multiple `Vec`s, bit-twiddling. | playground |
| [`rule30.nu`](rule30.nu) | Wolfram's Rule 30 elementary CA — single seed → aperiodic pattern. | playground |
| [`math_basic.nu`](math_basic.nu) | `stdlib/std/float.nu` + `stdlib/std/int.nu` (libm wrappers: sqrt / sin / cos / log / exp / pow / floor / ceil / round). | playground |
| [`primordial.nu`](primordial.nu) | Primordial-soup particle chemistry — five elementary particle types, bitmask compounds, conserved momentum. Pure-text output (the canvas version below is `primordial_canvas.nu`). | playground |

### Data formats

| File | What it does | Tag |
|---|---|---|
| [`json_basic.nu`](json_basic.nu) | Tour of `stdlib/ext/json.nu`: parse, stringify, accessors, path traversal. | playground |
| [`msgpack_demo.nu`](msgpack_demo.nu) | Round-trips a user struct through MessagePack via `stdlib/ext/msgpack.nu`. | playground |
| [`serde_demo.nu`](serde_demo.nu) | Round-trips a user struct through JSON via the `stdlib/ext/serde.nu` `Serialize` trait + a hand-written `from_json` helper. The recommended shape for "make my struct serialisable". | playground |

### Language showcase

| File | What it does | Tag |
|---|---|---|
| [`showcase.nu`](showcase.nu) | Compact tour: arithmetic, control flow, structs, enums, closures, slices. A quick check of a fresh build. | playground |
| [`slice_test.nu`](slice_test.nu) | Slice literals + foreach borrow semantics + struct field access. | playground |
| [`test_05_closures_and_capture.nu`](test_05_closures_and_capture.nu) | Closure capture semantics (snapshot vs by-pointer) and the closure-as-value calling convention. | playground |
| [`test_06_torture_chamber.nu`](test_06_torture_chamber.nu) | AST construction, type inference and memory layout. Exits with its result, 21. | playground |
| [`chaotic-showcase.nu`](chaotic-showcase.nu) | A stress test: dense Vec3 float prefix-arithmetic, a recursive symbolic-differentiation ADT, and higher-order parser combinators (closures returning closures). | playground |
| [`chaotic-aggressor.nu`](chaotic-aggressor.nu) | A grammar and compiler stress test: a concatenative stack VM combining generics + monomorphisation, trait dispatch, a multi-payload `??` (or-pattern + guard + 2-payload bind), a slice-of-closures jump table, closures-returning-closures, dense prefix Horner arithmetic, const folding and LIFO `defer`. | playground |

### HTTP & RPC

| File | What it does | Tag |
|---|---|---|
| [`http_basic.nu`](http_basic.nu) | `stdlib/ext/http.nu` GET + POST against httpbin.org. Gated on `NURL_HTTP_TESTS=1`. | local (network) |
| [`jsonrequest.nu`](jsonrequest.nu) | HTTP GET → parse JSON response → print fields. | local (network) |
| [`static_server.nu`](static_server.nu) | Static-file server: HTTP/1.1 keep-alive, router (`/`, `/*path`, `/api/health`, `/metrics`), Prometheus metrics, access log, `..`-rejection, graceful shutdown on Ctrl+C / SIGTERM. | local (server listener) |
| [`async_http_server.nu`](async_http_server.nu) | Same handler contract as `static_server.nu` but runs the request handlers on the M:N fiber runtime. | local (server listener) |
| [`h2_client.nu`](h2_client.nu) | HTTP/2 client over TLS (ALPN `h2`): two requests multiplexed on one connection. | local (network) |
| [`h2c_server.nu`](h2c_server.nu) | Cleartext HTTP/2 server (prior knowledge) that answers every request; a target for `h2spec`. | local (server listener) |
| [`h3_server.nu`](h3_server.nu) | One `HttpApp` that serves HTTP/1.1, HTTP/2 and HTTP/3 on one port. | local (server listener) |
| [`tls_server.nu`](tls_server.nu) | HTTPS server on `std/tls_server`; needs a certificate and key. | local (server listener) |
| [`ws_echo.nu`](ws_echo.nu) | WebSocket echo server. | local (server listener) |
| [`ws_deflate_echo.nu`](ws_deflate_echo.nu) | The same with permessage-deflate. | local (server listener) |
| [`ws_client.nu`](ws_client.nu) | WebSocket client (`ws://`, `wss://`); pairs with `ws_echo.nu`. | local (network) |
| [`smtp_send.nu`](smtp_send.nu) | Submits a mail over STARTTLS; configured through `SMTP_*` variables. | local (network) |
| [`jira_manager.nu`](jira_manager.nu) | A Jira CLI over the REST API: projects, issues, comments, JQL. | local (API key + network) |
| [`mcp_echo_server.nu`](mcp_echo_server.nu) | Minimal MCP server over stdio — one `echo` tool. Wire it into an MCP-aware client (Claude Desktop, Claude Code, etc.) and the tool is callable. | local (stdio + MCP client) |
| [`mcp_echo_server_http.nu`](mcp_echo_server_http.nu) | Same business logic as `mcp_echo_server.nu`, but exposed over HTTP transport. | local (server listener) |

### Distributed stack (NAT traversal, overlay, SWIM, CRDTs)

The pubkey-addressed overlay for distributed computing over NAT'd / mobile
peers. Full design: [`docs/DISTRIBUTED.md`](../docs/DISTRIBUTED.md).

| File | What it does | Tag |
|---|---|---|
| [`stun.nu`](stun.nu) | Discover this host's public (server-reflexive) UDP endpoint via a STUN server (`stdlib/net/stun.nu`, RFC 8489). | local (network) |
| [`nat.nu`](nat.nu) | Gather connection candidates (host + reflexive) and probe the NAT mapping type (cone → punchable vs symmetric → relay) against two public STUN servers. | local (network) |
| [`relay.nu`](relay.nu) | A deployable DERP-style relay daemon: forwards opaque datagrams by destination pubkey and fans group multicasts out — does not look into them, and does not encrypt them. | local (server listener) |
| [`rendezvous.nu`](rendezvous.nu) | A signaling server: peers register `pubkey → candidate endpoints + relay`, others look them up by pubkey. Control plane only. | local (server listener) |
| [`transport.nu`](transport.nu) | The transport seam in use — open a pubkey-addressed transport over a relay, join a group, broadcast, receive. | local (needs a relay) |
| [`membership.nu`](membership.nu) | A SWIM membership node over the overlay: the failure detector drives the pubkey member table, probes/acks/gossip ride the transport. | local (needs a relay) |
| [`replicated_counter.nu`](replicated_counter.nu) | A PNCounter replicated across the group by CRDT gossip — each node increments its replica, broadcasts its encoded counter, merges what it receives, all converge. | local (needs a relay) |
| [`securedgram.nu`](securedgram.nu) | Two nodes in one process exchange encrypted datagrams addressed by public key, while one moves to a new port. | local (network) |
| [`swim.nu`](swim.nu) | SWIM membership over UDP: `swim <port> [seed_port]`. | local (network) |
| [`cluster_rpc.nu`](cluster_rpc.nu) | Fan-out and fan-in over the `stdlib/ext/cluster.nu` RPC. | local (network) |
| [`cluster_trace.nu`](cluster_trace.nu) | One trace id carried across two programs. | local (network) |
| [`dchannel.nu`](dchannel.nu) | A bounded channel whose producer and consumer are different processes. | local (network) |
| [`distributed_map.nu`](distributed_map.nu) | A word count sharded over workers by consistent hashing. | local (needs a relay) |

### Fibers

| File | What it does | Tag |
|---|---|---|
| [`supervisor.nu`](supervisor.nu) | Two fibers under a one-for-one supervisor, which restarts the one that panics. | local (fibers) |
| [`supervisor_strategy.nu`](supervisor_strategy.nu) | The one-for-all strategy: one crash restarts the group. | local (fibers) |

### Databases

The PostgreSQL client is the [`psql` package](../packages/psql/README.md).

### LLM / Anthropic API

| File | What it does | Tag |
|---|---|---|
| [`claude_chat.nu`](claude_chat.nu) | Minimal Anthropic Messages-API CLI: reads `ANTHROPIC_API_KEY`, sends prompt from argv or stdin, streams the response. | local (API key + network) |
| [`claude_agent.nu`](claude_agent.nu) | Tool-using Claude agent loop with two registered tools. Demonstrates the full tool-use cycle: model emits `tool_use` → executor runs tool → result fed back → model continues. | local (API key + network) |

### Canvas / graphics

These open a window through `stdlib/ext/canvas.nu` (`stdlib/canvas.c`
natively: Windows' own, X11, or SDL2 where the toolchain was built with
it). The
framebuffer `canvas_open` hands back is an ordinary `( Vec i )` the
program writes with `vec_put`, and the examples keep their own buffers in
Vecs too: none of them is `unsafe`. The microphone
(`stdlib/ext/audio.nu`) and the audio output (`stdlib/ext/audio_out.nu`)
are provided only by the WebAssembly playground, where all of these run.

| File | What it does | Tag |
|---|---|---|
| [`pixels_demo.nu`](pixels_demo.nu) | Minimal canvas animation: a plasma-like sinusoidal colour field, sweeping across a WxH pixel window. | canvas |
| [`starfield.nu`](starfield.nu) | 3D warp-speed starfield with motion blur. | canvas |
| [`doomfire.nu`](doomfire.nu) | Classic Doom fire effect. | canvas |
| [`gameoflife.nu`](gameoflife.nu) | Conway's Life — classic two-colour, big and clear. | canvas |
| [`sand.nu`](sand.nu) | Interactive falling-sand simulation. Click-and-drag to drop sand. | canvas |
| [`primordial_canvas.nu`](primordial_canvas.nu) | Same rules as `primordial.nu` (above, in *Algorithms*) but rendered live on the pixel canvas. | canvas |
| [`audio_sparkles.nu`](audio_sparkles.nu) | Microphone-driven pixel fireworks — peak detection on input audio triggers visual sparkles. | playground (microphone) |
| [`audio_sparcles2.nu`](audio_sparcles2.nu) | Variant of `audio_sparkles.nu` with tuned colour ramp + persistence. | playground (microphone) |
| [`audio_tone.nu`](audio_tone.nu) | A square-wave melody pushed to Web Audio, with an oscilloscope on the canvas. | playground (audio) |

## Language features at a glance

| Feature | First appearance |
|---------|-----|
| Functions (`@`) | `fizzbuzz.nu` |
| Conditionals (`?`) | `fizzbuzz.nu` |
| While loops (`~`) | `fizzbuzz.nu` |
| Mutable bindings (`: ~ T`) | `fizzbuzz.nu` |
| Structs (`: Name {}`) | `wordcount.nu` |
| Enums (`: \| Name {}`) | `calculator.nu` |
| Pattern match (`??`) | `calculator.nu` |
| Option type (`?T`) | `calculator.nu` |
| Result + try-propagate (`!T E` + `\`) | `calculator.nu` |
| Heap allocation + recursive enums (`( Box T )`) | `calculator.nu` |
| File I/O | `wordcount.nu` |
| CLI args | `wordcount.nu` |
| Slice literal + foreach borrow | `slice_test.nu` |
| Closures + capture | `test_05_closures_and_capture.nu` |
| Generics | `find_clone.nu` (Vec[String] / regex) |
| HTTP client | `jsonrequest.nu` |
| HTTP server | `static_server.nu` |
| MCP server | `mcp_echo_server.nu` |
| Async / fibers | `async_http_server.nu` |
| Anthropic SDK | `claude_chat.nu` |
| Regex | `find_clone.nu` |
| canvas | `pixels_demo.nu` |

## Running examples on the playground

Paste the source into the editor at
[play.nurl-lang.org](https://play.nurl-lang.org), or pick a bundled example,
and click *Run*: the server compiles it and the browser runs it.

A "local" example needs something the browser sandbox does not give it:
outbound network, a listening socket, fibers or an API key.
