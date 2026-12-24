### Security

- **A peer cannot make the network code do more work than it sent, or fill its memory** (AGORA-1421, AGORA-1420). What a stranger can put in a table is limited, and found by a keyed hash instead of a scan:
  - QUIC server: a turn of the loop costs what the connections it touches cost, not what the open ones do (a heap by deadline); a loop has at most 65,536 connections; a flood of datagrams no longer holds up the timers.
  - QUIC: received ranges, acknowledged ranges and the peer's connection IDs are each handled in one pass over what is there; queued answers to a peer that acknowledges nothing are limited.
  - HTTP/3 and MQTT: frames and packets are read by position, not taken off the buffer's front one by one.
  - SWIM (`std/swim.nu`, `net/membership.nu`): a datagram that ends early is refused, where it added up to 65,535 members with an empty name; a table holds 8,192 members; gossip tells of every member, where it told of the first few only.
  - Relay and rendezvous servers: limits on connections, groups, records and waiting frames; a relay forgets a peer when its connection ends, where it kept every one it had seen.
  - `http_multipart`: a boundary over 70 bytes is refused (RFC 2046), and the search for it is linear.
  - `resolver`: `resolve_registry` stops after 1,000,000 tries (`ResolveTooHard`); an index could make it run for ever.
  - `mcp_session`: at most 1,024 subscriptions and 4,096 waiting messages a session; a refused subscription is answered with an error.

### Added

- **`stdlib/std/hash_keyed.nu`**: `hash_untrusted`, `hash_untrusted_int`, `hash_untrusted_bytes` for map keys that somebody else chose: SipHash-1-3 under a key of the process, so nobody can pick keys that collide.

### Changed

- **Breaking: `pkmsg_decode` and `rz_record_decode` give an option** (AGORA-1421): `?PkMsg` and `?PeerRecord`, none for bytes that are no whole message or record. Unwrap with `?? … { T m → … F → … }`.
- **Breaking: `ResolveErr` has a new variant, `ResolveTooHard`** (AGORA-1421). A `??` that names every variant is refused without it. Migration: add the variant, or a `_ → …`.

### Fixed

- **A QUIC peer that rotates its connection IDs keeps its connection** (AGORA-1421). Asked to retire the ID it sent to, an endpoint went on using it.
- **A long HTTP/3 download does not slow down as it goes** (AGORA-1421). The client logged each packet that only acknowledges, for as long as the download took, and looked through the log at every turn.
- **A form field's quoted parameter may hold a `;`** (AGORA-1420): `filename="report;final.pdf"` was read as `report`.
