### Performance

- **The compiler keeps less while it compiles.** Every slot of the raw
  provenance graph had its name copied and kept until the end of the
  compile, though only the `NURL_RPG_TRACE` dump reads those names. They
  are now kept only when that trace is on. The per-call-site argmust
  marks (`amn##` keys) are folded into the `argtransfer##` entry that is
  already there. When the IR writer folds the `@.__nurl_argmust.N`
  constants (DCE, split, ASan), a false one is no longer printed only to
  be dropped. Self-compile peak heap is 197.9 MB, down from 198.1 MB on
  main, with output IR the same size as main's.
