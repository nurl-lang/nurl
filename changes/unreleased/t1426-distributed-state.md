### Changed

- **An `OrSet` keeps no tombstones** (AGORA-1426). It holds the tags of the
  elements it has and the highest one it has seen of each replica, so its state is
  as large as the set and not as its history. `orset_adds` and `orset_tombs` are
  gone: `orset_tags` with `orset_seen` is the state, and `orset_elems` lists the
  elements. A replica that lost its state must merge a peer's before it adds, or
  take a new id.
- **The bytes that `dist/replicator.nu` sends have changed** (AGORA-1426): counts
  are 32 bits, and a set travels without tombstones. Nodes of an older version
  and of this one do not read each other's counters and sets. Counts were 16 bits,
  and a state with more than 65 535 entries was cut without a word.
- **`pncounter_decode`, `lww_decode` and `orset_decode` answer an option**
  (AGORA-1426), none for bytes that are cut short, overlong or out of order, which
  were read as zeros. `pncounter_merge_bytes` and `orset_merge_bytes` answer
  whether they merged. `pncounter_inc_ids` and its three siblings are
  `pncounter_incs` and `pncounter_decs`.
- **`ring_owners` gives the pubkeys of the owners** (AGORA-1426), where it gave raw
  pointers into the ring; `ring_owner`, which gave one, is gone. Use
  `ring_owner_pk`, `ring_is_owner` or `ring_owner_count`. A member added
  twice is placed anew, where it had its points twice.

### Added

- **`btree_key_from`** (`stdlib/std/btree.nu`): the smallest key not below a given
  one, where a walk over a range of keys starts (AGORA-1426).

### Fixed

- **Two replicas with the same `OrSet` send the same bytes** (AGORA-1426). The tags
  went out in the order they were learned, so `crdt_in_sync` told replicas apart
  that agreed, and they sent each other their sets for ever.
- **`lww_merge` gives both sides the same winner** where one replica wrote twice at
  one time (AGORA-1426): the larger value wins. Each side kept its own.

### Performance

- **Distributed state costs what it holds, not its square** (AGORA-1426). An
  element added to an `OrSet` and removed 2 000 times took 18 741 M instructions
  and takes 1.7 M; two sets of 2 000 merge in 1.5 M, where it was 84 M. Counters, the
  hash ring, replica identities, leases, job results and a transport's peers are
  looked up by hash or in order: at 2 000 entries each is built 6 to 22 times faster
  than it was, and in proportion to their number.
- **A secure datagram costs the same however many peers its node knows**
  (AGORA-1426). Each one sent and each one received looked through all of them:
  with 4 000 peers 232 000 instructions a message, 24 000 now, and 24 000
  instead of 28 000 with one.
