# Distributed computing stack

The standard library has a stack for distributed computation over a
**churning, NAT'd, mobile** peer set: laptops and phones
with no public IP and no open inbound ports, roaming between wifi and cellular.
It lives in `stdlib/net/*`, `stdlib/dist/*` and `stdlib/std/lifeguard.nu`,
over the socket layer described in [`NETWORKING.md`](NETWORKING.md) and the
fiber runtime in [`ASYNC.md`](ASYNC.md). It runs in userspace over UDP and
TCP and needs no OS tunnel.

The design follows three invariants:

1. **A peer is a static public key, not an address.** Endpoints move; identity
   does not. Every layer above the wire addresses peers by their X25519 public
   key, and the transport keeps the `pubkey → endpoint` mapping current as
   peers roam.
2. **Direct when possible, relayed when not.** A
   pair starts on a relay and moves to a direct encrypted path (hole-punched
   UDP) where the NAT allows one. The layers above send the same way on
   both.
3. **State is eventually consistent — gossip + CRDTs, never consensus.** No
   Raft, no Paxos. A mesh that re-partitions every time a phone changes cells
   cannot afford a quorum protocol; convergence comes from
   commutative/idempotent merges instead.

---

## The stack at a glance

```mermaid
flowchart TB
    subgraph compute["Computation"]
        job["dist/job.nu: submit, the owner executes, result"]
        lease["dist/lease.nu: fencing tokens for tasks with side effects"]
        identity["dist/identity.nu: replica ids from public keys"]
    end
    subgraph data["Data"]
        ring["dist/ring.nu: consistent-hash key ownership"]
        crdt["dist/crdt.nu: PN-Counter, LWW-Register, OR-Set"]
        replicator["dist/replicator.nu: CRDT codecs, scoped gossip"]
    end
    subgraph members["Membership"]
        membership["net/membership.nu: SWIM table keyed by public key"]
        fd["net/failuredetector.nu: ping, ping-req, suspect"]
        heartbeat["dist/heartbeat.nu: liveness on an OS thread"]
        lifeguard["std/lifeguard.nu: local health, scaled suspicion"]
    end
    transport["net/transport.nu: send to a public key, broadcast to a group"]
    subgraph reach["Reaching a peer"]
        rendezvous["net/rendezvous.nu: public key to endpoints and relay"]
        nat["net/nat.nu: candidates, NAT type, hole punch"]
        stun["net/stun.nu: RFC 8489 Binding"]
    end
    relay["net/relay.nu: forwarder with group multicast (TCP)"]
    subgraph secure["Direct path (UDP)"]
        securedgram["net/securedgram.nu: encrypted UDP, roaming"]
        session["net/session.nu: AEAD, replay window"]
        noise["net/noise.nu: Noise_IKpsk2 handshake"]
    end
    compute --> data --> transport
    members --> transport
    transport --> relay
    transport --> securedgram
    reach -. endpoints .-> transport
    nat --> stun
    securedgram --> session
    securedgram --> noise
```

`dist/sim.nu`, a deterministic message bus with faults, runs these layers in
tests.

---

## Secure datagrams

### `net/noise.nu` — handshake

A `Noise_IKpsk2_25519_ChaChaPoly_SHA256` handshake over `ext/crypto.nu`
(X25519 / SHA-256 / HKDF / ChaCha20-Poly1305). The **IK** pattern means the
initiator already knows the responder's static key (it came from rendezvous),
so the session opens in one round trip; the **psk2** mesh pre-shared key gates
who may even attempt to join. `noise_split` derives the two directional
transport keys.

`noise_init` · `noise_write_msg1` / `noise_read_msg1` · `noise_write_msg2` /
`noise_read_msg2` · `noise_split` → `NoiseKeys{send, recv}`.

### `net/session.nu` — transport AEAD

Wraps the Noise transport keys in a record layer: a counter nonce per
direction plus a **sliding 64-bit replay window** that accepts re-ordered
datagrams (UDP reorders freely) while rejecting replays, duplicates, and
too-old packets.

`session_new` · `session_seal` → `Sealed{counter, ct}` · `session_open` →
`?(Vec u)`.

### `net/securedgram.nu` — pubkey-addressed encrypted UDP, with roaming

It ties the handshake and session onto a single UDP socket.
Peers are addressed by their **static public key**; the `host:port` endpoint is
mutable. An index in each datagram names the session it belongs to. The
roaming rule: every *authenticated* inbound datagram updates the peer's
endpoint to the packet's source address. So a wifi↔cellular switch continues
from the next packet instead of forcing a reconnect.

A message is split into chunks of 1152 bytes and may be at most 256 KiB; a
larger one is refused with `NetWrite`. Nothing is retransmitted, so one lost
chunk loses its message. The pre-shared key is one per node, the same for
every peer.

`securedgram_open` · `securedgram_add_peer` · `securedgram_connect` ·
`securedgram_send` · `securedgram_recv` → `?RecvData{peer_pubkey, data}` ·
`securedgram_rebind` · `securedgram_local_addr` · `securedgram_close`.

---

## NAT traversal

### `net/stun.nu` — RFC 8489 Binding

A minimal STUN client. Send a Binding request on the **same** UDP socket the
transport uses; the server echoes back the public `host:port` it observed —
your *server-reflexive* candidate.

`stun_build_request` · `stun_parse` → `?StunAddr{host, port, family}` ·
`stun_query`.

### `net/nat.nu` — candidates, NAT-type probe, hole punch

Three things a peer needs before it can reach another:

- **Candidate gathering** — `nat_gather` returns the host candidate (the
  routable local IP, discovered via a throwaway *connected* UDP socket so
  `getsockname` reports it — no `getifaddrs`, fully portable) plus the
  server-reflexive candidate from STUN. IPv4-mapped IPv6 is normalized to
  plain IPv4 so it isn't mistaken for a real v6 path.
- **NAT-type probe** — `nat_probe` queries two STUN servers on the same
  socket. Equal reflexive endpoints ⇒ `nat_type_independent` (cone, punchable);
  differing ⇒ `nat_type_symmetric` (CGNAT — `nat_punchable` is false, so the
  caller skips the punch and goes straight to a relay).
- **UDP hole punch** — `nat_hole_punch` runs a simultaneous-open exchange of
  tokened PING/PONG datagrams (`nat_punch_build` / `nat_punch_parse`; magic
  `"NURP"` + an out-of-band token so the packets are unspoofable and the
  transport can demux them from session data).

### `net/relay.nu` — DERP-style dumb forwarder

When a direct path is impossible, peers reach each other through a relay. The
relay forwards payloads addressed by destination pubkey and does not look into
them. **It does not encrypt them either**: whoever runs the relay, or sees its
TCP traffic, reads a payload the application did not encrypt. Registering a
pubkey takes no proof that the peer holds its secret key. NAT'd peers **dial
out** over a long-lived TCP connection (a peer that can't accept inbound can
still hold a connection open) and register their pubkey.

Frames: `REGISTER` · `FORWARD(dest_pk, payload)` → `DELIVER(src_pk, payload)` ·
`KEEPALIVE`, plus **group multicast** — `GJOIN` / `GLEAVE` / `GSEND`. A `GSEND`
fans one opaque payload out to every other member of a group: **one uplink, N
downlinks**, the bandwidth shape mobile broadcast and group audio need.

Whoever can reach the port can register, so the relay has limits: 16,384
connections, 16 under one key, 256 groups for one connection, 16 MiB for one
frame, addressing included (a larger one ends its sender's connection), and
64 MiB of frames waiting for a peer that does not read, past which its frames
are dropped.
A peer leaves nothing behind when its connection ends. Of two connections under
one key the first gets the frames, and the second takes over when it goes.

Server: `relay_server_start` · `relay_server_run` · `relay_server_stop` ·
`relay_server_port` · `relay_server_clients` · `relay_server_groups`.
Client: `relay_dial`
· `relay_register` · `relay_send` · `relay_recv` → `?RelayMsg{src, payload}` ·
`relay_group_join` / `relay_group_leave` / `relay_broadcast` ·
`relay_keepalive` · `relay_close`.

---

## Rendezvous (signaling)

`net/rendezvous.nu` is a directory: peers are
addressed by pubkey, but to open a direct path a peer must learn *where another
currently is*. A peer **registers** `pubkey → {candidate endpoints, chosen
relay}`; any peer **looks** another up by pubkey. This is **control plane only**
— the offer/answer of endpoints, never application data or media.

The directory holds 16,384 records and forgets the one registered or looked up
longest ago. A record has at most 64 endpoints; one that ends early or holds
more ends the connection.

Server: `rz_server_start` · `rz_server_run` · `rz_server_stop` ·
`rz_server_port` · `rz_server_records`. Client:
`rz_client_connect` · `peer_record_new` / `peer_record_add_endpoint` ·
`rz_register_self` · `rz_lookup_peer` → `?PeerRecord` · `rz_client_close`.

The looked-up endpoints feed `transport_try_direct`; the relay field names
the relay to reach the peer through otherwise.

---

## The transport

Everything above `net/transport.nu` addresses peers by
public key and calls three functions, with no knowledge of NAT, relays,
endpoints, or roaming:

```text
transport_send(t, peer_pubkey, payload)        unicast
transport_broadcast(t, group_id, payload)      broadcast to a group
transport_recv(t, max) → ?TransportMsg{src, payload}
```

The payload is arbitrary bytes. Underneath, each peer is reached over one of
two legs: **direct** (`securedgram`, encrypted) or **relay** (`relay`, not
encrypted). Every message may travel over the relay, so an application that
does not trust the relay encrypts its payloads itself.

**The path.** A peer starts on the relay. `transport_try_direct(t, pubkey,
host, port)` starts the encrypted handshake with an endpoint, such as one from
rendezvous. The first direct message received from a peer added with
`transport_add_peer` moves sends to it onto the direct leg; a payload over
256 KiB still goes over the relay. The transport does not move a peer back to
the relay when its direct path goes silent. `transport_tick` is the pure rule
for that (demote after `idle_limit` silent ticks); it works on a `PeerPath` of
the caller's own. Broadcasts always go over the relay; without one they return
`NetOther`.

The transport does not gather candidates, probe the NAT or punch holes. The
functions of `net/nat.nu` do that on a `UdpSocket` the program opens, and a
`SecureNode` does not give out its own.

`transport_open` (and `transport_open_relay`) takes its legs over: the
`RelayClient` handed to it is the transport's from then on, and the
transport's drop closes it.

```text
transport_open · transport_add_peer · transport_try_direct
transport_send · transport_broadcast · transport_group_join / _leave
transport_recv
```

---

## Membership and failure detection

### `std/lifeguard.nu` — false-positive suppression

The SWIM **Lifeguard** extensions, the part that makes membership survive flaky
mobile links where a slow or roaming node *looks* dead:

- **Local Health Multiplier** — a node measures **its own** health (a probe
  with no ack penalizes it, a success rewards it). Probe intervals *and*
  suspicion timeouts scale by `(1 + LHM)`, so a node on a bad link backs off
  and stops accusing everyone else. `local_health_new` · `lh_award` /
  `lh_penalize` · `lh_scale`.
- **Confirmation-scaled suspicion** — a suspected member gets a long timeout to
  refute; each independent confirmation shortens it toward a floor:
  `timeout(c) = max − (max−min)·log(c+1)/log(k+1)`. Lone suspicions wait
  (a blip); corroborated ones converge fast (a real failure). `suspicion_new` ·
  `suspicion_confirm` · `suspicion_timeout_ns` · `suspicion_expired`.

### `net/membership.nu` — pubkey-keyed SWIM

A SWIM membership table keyed by **public key** (`std/swim.nu` is the one
keyed by `host:port`), with Lifeguard. The state
machine is pure and **time-injected** — every time-dependent function takes
`now_ns` — so it is fully deterministic and offline-testable.

`PkMember{pubkey, state, incarnation, …}`; `pktable_apply` merges a gossiped
fact with SWIM precedence (higher incarnation wins; at equal incarnation a
worse state wins; dead is sticky; self facts ignored). `pktable_suspect` /
`pktable_confirm_suspect` / `pktable_sweep` apply the Lifeguard-scaled
deadline.
`pktable_pick_probe` / `pktable_pick_relays` / `pktable_gossip` drive the
detector, and `pkmsg_encode` / `pkmsg_decode` carry gossip over the transport
(`pkmsg_decode` → `?PkMsg`: bytes that end early are no message). The table
holds 8,192 members; a new one takes the place of a dead one then, and is not
taken where none is dead.

### `net/failuredetector.nu` — the probe loop

Turns the table into a live detector. A pure, time-injected step machine:
`fd_tick(now)` returns the next action and `fd_on_ack` / `fd_on_gossip` /
`fd_sweep` feed events in.

```text
every period          → PING a member (direct)
no ack by direct_to   → escalate to indirect PING-REQ via k relays
no ack by total_to    → suspect (Lifeguard timeout → dead)
a direct ack          → member stays/returns alive (a late ack across a
                        wifi↔cellular roam recovers it instead of declaring
                        it dead)
```

If A can't reach B directly, members C and D that A asks to probe B may still
reach it over another path, so a roaming member stays alive.
[`examples/membership.nu`](../examples/membership.nu) joins the detector to
the transport.

### Liveness under load — self-refutation + heartbeat

Lifeguard protects the *accuser*; two more mechanisms protect the busy
*accused*, so a node doing real work (or roaming) isn't wrongly evicted.

- **Self-refutation** (`net/membership.nu`) — when a node sees gossip claiming
  *it* is suspect/dead, it bumps its own incarnation past the accuser's
  (`pktable_refute`); the Alive fact its next heartbeat carries then strictly
  outranks the stale Suspect/Dead and reinstates it everywhere.
  `pktable_apply_gossip` routes self-facts to refutation.
- **`dist/heartbeat.nu`** — the *"I am alive"* signal runs on a **dedicated OS
  thread**, not a fiber. NURL fibers are cooperative, so a compute handler in a
  tight loop would starve a fiber-based detector; but the runtime is M:N, so the
  OS preempts threads and the heartbeat fires on its timer **even when every
  worker fiber is pinned at 100% CPU**. It gossips the node's Alive self-fact
  (at its current incarnation, so it also carries any refutation) over its own
  relay connection. `heartbeat_start(table, relay, group, interval)` /
  `heartbeat_stop`. The thread never touches the table, which stays the
  data plane's (it is `% NotSend`): it holds the node's liveness
  (`pktable_liveness` — a copy of the self pubkey and the table's
  incarnation `Atomic`), so a refute is in the next heartbeat with no lock,
  and the relay connection is handed over to it (`sink`).

---

## Distributed data

### `dist/ring.nu` — consistent-hash key ownership

Maps keys to the live member that **owns** them, for sharding work and state
across the cluster. Each member sits at `vnodes` points on a 64-bit ring
(virtual nodes → even load and smooth rebalancing); a key is owned by the next
member clockwise, and `ring_owners(key, n)` returns the n distinct members
clockwise (the replica set). Removing a member re-homes **only its keys** — the
consistent-hashing property. FNV-1a/64 hashing, sorted points, binary-search
lookup.

`ring_new` · `ring_add_member` / `ring_remove_member` · `ring_owner_pk` ·
`ring_owners` · `ring_is_owner` · `ring_owner_count` · `ring_point_count`.

### `dist/crdt.nu` — convergent replicated types

State-based CRDTs whose `merge` is commutative, associative, and idempotent, so
replicas converge by exchanging state — no coordination, no consensus.

- **PNCounter** — per-replica inc/dec G-counters; `merge` = element-wise max;
  value = Σinc − Σdec.
- **LwwReg** — last-writer-wins register; higher timestamp wins, ties broken
  deterministically by replica id.
- **OrSet** — observed-remove set of integers; each add carries a unique
  `(replica, seq)` tag, and the state holds the tags that keep an element
  present, plus the highest `seq` seen of each replica. A tag that a state has
  seen and does not hold was removed, so a removal leaves no tombstone and the
  state is as large as the set, not as its history. A merge keeps a tag the
  other side has not seen yet → **a concurrent add wins over a remove**. A
  peer's state is taken at its word: one that claims to have seen a tag and does
  not hold it has removed it. So exchange sets only with nodes that may also
  remove from them. A replica that lost its state takes a new id: under the old
  one it would give out a tag again that others have seen, and no peer need know
  the last one.

Replicas are integer ids, supplied by `dist/identity` (below).

### `dist/identity.nu` — stable replica identity

CRDT replica ids carry two distinct requirements, met by two functions:

- **Globally consistent** — a CRDT merge aligns replica slots **by id**, so
  every node must name a given pubkey the *same* way with no coordination, or
  two replicas collide into one slot and the value silently corrupts.
  `identity_stable_id(pubkey)` derives the id purely from the pubkey (FNV-1a/64),
  identical on every node. **This is what feeds `dist/crdt` / `dist/replicator`.**
- **Locally never-reused** — a registry (`identity_of`) maps a pubkey to a
  monotonic local slot id (first sight → next id; leave→rejoin → same id; a new
  pubkey never inherits a retired, tombstoned id), used for local bookkeeping,
  liveness, and dense local tables — *not* across nodes.

`identity_stable_id` / `identity_new` / `identity_of` / `identity_pubkey` /
`identity_retire` / `identity_is_live`.

### `dist/replicator.nu` — CRDT gossip wiring, scoped to the ring

Turns a CRDT into something that travels: `*_encode` serializes it to an opaque
byte payload that rides `transport_send` / `transport_broadcast`, and
`*_merge_bytes` decodes a received payload and merges it into the local replica.
Because the op is a CRDT merge, repeated anti-entropy exchanges converge.
Equal states have equal encodings. A payload that is cut short, overlong or out
of order is refused: `*_decode` answers None and `*_merge_bytes` changes
nothing. `pncounter_encode` / `pncounter_decode` / `pncounter_merge_bytes`, and the
same for `lww_` and `orset_`.

Broadcasting to the whole group costs O(N) per delta, so a program can scope
its gossip to the ring: keep a key's state on its replica set only and send a
delta to `ring_owners(key, R)`. `is_replica` and `replica_fanout` answer the
routing questions. `crdt_digest` / `crdt_in_sync` compare two encoded states,
so that replicas in sync skip the transfer.

---

## Distributed computation

On top of shared state runs work: submitted, owned, executed and returned. It
adds one invariant: **a key is owned by exactly one node per epoch; a task
executes at-least-once; its effect is idempotent or leased.**

### `dist/job.nu` — distributed work dispatch

Submit a task keyed by `k`; the key's owner on the ring executes it via a registered closure
handler; the result returns to the submitter over the transport and is recorded
by `task_id`, so duplicate delivery is harmless. A node that receives a SUBMIT
for a key it **no longer owns** (the ring changed) **forwards** it to the
current owner. `job_submit` sends once and gives every call a new task id; a
retry of the same task sends `job_build_submit` with the first id again.

`job_node_new` · `job_register(node, kind, handler)` ·
`job_submit(node, kind, key, payload)` → task id · `job_pump(node, max)`
handles what has arrived · `job_has(node, task_id)` → is the result there ·
`job_await(node, task_id)` → `?( Vec u )`, the result if it is there; it does
not wait. A handler is a `( @ ( Vec u ) ( Vec u ) )` closure, bytes to bytes.

`job_await` hands the result over, and the node keeps nothing of the task
after that: a program that reads a result more than once keeps it. A result
does not go with time. A program that will not ask for one says so
(`job_forget(node, task_id)`), whether the result is there or still to come.
A result for a task the node did not submit, or no longer waits for, is
dropped.

[`examples/distributed_map.nu`](../examples/distributed_map.nu) shards a
word-count across workers by key and aggregates the result.

**Capability domains.** `job_set_ring(kind, ring)` scopes a task kind to its own
routing ring — so submit, ownership, and re-homing for that kind all resolve
against a *subset* of nodes rather than the main ring. A node that advertises a
capability (e.g. a GPU) goes into a second, capability-only ring; a task
kind bound to it can never be owned by — or forwarded to — a node that lacks the
capability. Every node must scope a kind identically, or forwarding would cross
domains.

### `dist/lease.nu` — fencing for side-effecting tasks

During membership convergence two nodes can briefly both believe they own a
key. CRDT state is safe (merges commute); an external side effect run twice is
not. The standard fencing-token discipline, at the resource: a **monotonic
epoch** per key (bumped on ring change) that a stale owner can't beat
(`lease_admit` refuses a lower epoch), plus an **idempotency key** (the
`task_id`) that dedups a re-delivery. Fence + idempotency = at-most-once across a
split-ownership window *in either ordering*, at a resource that keeps one lease
table. Handlers with no side effect need none of it. `lease_new` /
`lease_admit(table, key, epoch, idem)` / `lease_token`.

### `dist/sim.nu` — the simulation harness

The layers above are pure state machines that take the time as an argument, so
a test can run them in a simulated world: a **virtual clock** the test
advances, an in-process **message bus** carrying the real encoded messages, and
seeded faults: per-message drop, latency and jitter (which reorder),
partition and heal. One seed gives one run.

`sim_net_new` / `sim_send` / `sim_due` / `sim_partition` / `sim_heal` /
`sim_heal_all` / `sim_dropped`. The same bus carries whole TCP/IP stacks in
`std/net_sim.nu` ([SIMULATION.md](SIMULATION.md)). Five tests in
`compiler/tests/` use it:

- `sim_membership.nu` — a death fact reaches every node over a lossy bus that
  reorders; a partition isolates a node and a heal brings it the fact.
- `sim_job.nu` — a task completes under message loss (retry and idempotent
  execution) and after a partition heals.
- `sim_lease.nu` — a task with a side effect fires at most once across a
  split-ownership window, in both orderings and concurrently under loss.
- `sim_cpupin.nu` — a node pinned at full CPU that heartbeats and refutes is
  not evicted, while a silent dead one is.
- `sim_crdt.nu` — replicas that derive their ids independently converge after
  loss, partition and heal.

---

## Putting it together

The end-to-end path for "node A updates shared state that node B should see":

1. **Discover.** A and B register with rendezvous; A looks B up and gets its
   endpoints and relay (`net/rendezvous`).
2. **Connect.** Both dial the relay and can send at once. `transport_try_direct`
   to one of B's endpoints starts the Noise handshake; the first direct message
   from B moves A's sends to encrypted UDP (`net/transport`).
3. **Membership.** Both run SWIM over the transport; failure detection with
   Lifeguard keeps the live set (`net/membership`, `net/failuredetector`).
4. **Ownership.** The ring, built from the live members, says which node owns a
   key and which hold its replicas (`dist/ring`).
5. **State.** The owner changes a CRDT, encodes it and sends it to the replica
   set; each replica merges what it receives (`dist/crdt`, `dist/replicator`).

### A working example

In [`examples/replicated_counter.nu`](../examples/replicated_counter.nu) each
node increments its own replica slot five times, broadcasts its encoded
`PNCounter` to the group over the transport, and merges every counter it
receives. Two counters started together both print 10, the sum of everyone's
increments.

```sh
./nurl.sh examples/relay.nu relay
./nurl.sh examples/replicated_counter.nu counter
./relay 127.0.0.1 47700 &
./counter 127.0.0.1 47700 0 & ./counter 127.0.0.1 47700 1
```

Other runnable demos: [`stun.nu`](../examples/stun.nu) (public endpoint
discovery), [`nat.nu`](../examples/nat.nu) (candidate gathering + NAT-type
probe), [`relay.nu`](../examples/relay.nu) (a relay daemon),
[`rendezvous.nu`](../examples/rendezvous.nu) (a signaling server),
[`transport.nu`](../examples/transport.nu) (the seam in use),
[`membership.nu`](../examples/membership.nu) (a SWIM node over the overlay).

[`pttvoice/`](../pttvoice/) is a push-to-talk voice app on this stack: it
captures the microphone, Opus-encodes it, and sends to one peer or to a
whole group.

---

## Limits

- The transport stays on a direct path that has gone silent; the program has to
  notice (see [The transport](#the-transport)).
- Payloads over the relay are not encrypted, and the relay does not check who
  registers a key.
- One pre-shared key serves a whole node; there is none per peer.
- The simulator has no model of a NAT or of a relay, so no simulation covers
  the transport's change of path.
- A handler that loops without yielding holds its worker. The heartbeat has a
  thread of its own for that reason.
- The ring gives every member the virtual nodes the caller asks for; it does not
  damp a member that comes and goes.
