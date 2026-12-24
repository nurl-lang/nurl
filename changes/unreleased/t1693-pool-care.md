### Added

- **A pool that looks after what lies in it** (AGORA-1693). `pool_new_tended` takes a probe, run on a resource that was idle for longer than `PoolCare.probe_ms` before it is lent again, and a greatest age, `PoolCare.age_ms`. `pool_drain` closes a pool and waits for the lent resources to come back. Pools made with `pool_new` are as before.
