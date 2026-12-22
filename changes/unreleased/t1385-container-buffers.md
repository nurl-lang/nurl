### Added

- **`nurl_block_free`, a second release for `unsafe` code** (AGORA-1385): it
  frees a block as `nurl_free` does and tells the optimiser that the block's
  contents end with it. What was written last and never read may then be left
  out, so memory that held a secret is still released with `nurl_free`, after
  its wipe. `RawBlock` releases its memory this way.

### Fixed

- **A new `Cell` holds zeros** (AGORA-1385). `cell_new` handed out memory as
  the allocator returned it, and safe code could read what an earlier owner
  had left there. `unsafe` code that writes every byte first can still take a
  `raw_block`.

- **`nurl-cert tv` checks a call of a function named like a runtime function**
  (AGORA-1385). One that keeps a literal name (`--keep`) beginning like
  `nurl_free`, `nurl_vctl_` or `nurl_journal_` was taken to start no panic,
  and its caller validated without the preparation for one.

- **A function named `nurl_free__count` is the program's own** (AGORA-1385).
  The compiler cut a callee's name at `__` before it looked it up among the
  functions that handle raw memory, so safe code could not call a function
  whose name went on from one of theirs, and a call from `unsafe` code ended
  the views of what it was handed. The name is cut only where it is an
  instance of a generic.

### Removed

- The runtime function `nurl_oom` (AGORA-1385). It was `RawBlock`'s own; the
  allocator reports that it is out of memory and stops the program itself.

### Performance

- **Small maps and sets are made, filled and dropped in less than half the
  time, a channel in 86 % of it** (AGORA-1385). A container's buffers come
  from the runtime's cache of small blocks, as a String's and a Vec's do, a
  buffer grown from nothing too, and an empty HashMap or Set allocates its
  control record only, not two or three placeholder blocks beside it. The
  cleanup after a panic therefore keeps these buffers until it ends, as it
  does every other: what a destructor allocates meanwhile comes on top of
  them.
- **Every small allocation and release costs a few instructions less**
  (AGORA-1385): the compiler itself runs 1 % fewer. The compiler also tells
  LLVM what `nurl_alloc`, `nurl_zalloc` and `nurl_realloc` return, fresh memory
  of the size asked for, and a block that is cleared right away is asked for
  cleared.
- **Programs are smaller** (AGORA-1385). On Linux and the BSDs the linker
  leaves out the runtime functions a program never reaches
  (`--gc-sections`): a program that prints a number is 8 kB, not 12.
