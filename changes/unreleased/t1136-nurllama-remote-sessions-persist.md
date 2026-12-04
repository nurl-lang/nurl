### Added

- **nurllama: ncode's /remote sessions outlive a server restart** (AGORA-1136).
  nurllama 0.31.0 writes every remote session's state, events and
  unacknowledged messages through to its history database and loads them
  back before it listens, so after an update, `nurllama stop` and `start`
  or a crash, ncode and the browser carry on with the same session and no
  new link. It is best effort: the reply being streamed is not kept, and a
  write that fails is logged while the request still succeeds. `POST /remote/:id/reopen` lets a resumed agent take up its
  session again after a clean exit closed it.
