### Security

- **A value handed to `rc_new`, `rc_set`, `rc_replace`, `arc_new` or `shared_new` can no longer be read after the container released it** (AGORA-1096). These functions keep their argument in memory the library manages by hand (the counted block). The checker read that as keeping a view: the caller's binding stayed its own, so

  ```
  : M x @ M { ( string_from `…` ) }
  : ( Rc M ) r ( rc_new [M] x )
  ( rc_set [M] r @ M { … } )              // drops x's value
  ( nurl_println ( string_data . x name ) ) // read freed memory, accepted
  ```

  was a heap-use-after-free in safe code. A standard-library generic that keeps an argument of a bare type parameter (`@ rc_new [A] A x`) of an owning type in hand-managed memory now takes it over: the name is moved, as by a `sink`. A parameter of a concrete type that a library function keeps by hand (a relay client, a connection in a server's table) stays a view the caller owns and closes.

### Fixed

- **`rc_set` and `rc_replace` no longer leak their argument when they panic before storing it** (AGORA-1094). Called on a checked-out Rc under `recover`, they panic before the store; neither the caller nor the function owned the value on that path. The function now owns it from the call on, so the panic releases it.

### Changed

- **Breaking: a read after handing a value to one of those functions is refused**, as after any move: of the value itself, and of a view or a lent closure taken from it before. (A binding that is, or may be, a lend is handed a copy, as before.) Hand over a copy (`string_clone`, `vec_clone`, `mem_dup`) to keep using the original. In-repo code needed no change; two probes that called a closure lent out of a Vec after the Vec was moved into an Rc now expect the refusal.
