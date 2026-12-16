### Added

- **nurl-cert translates a closure kept in a cell, and a library function that keeps one** (AGORA-1293).
  - **A closure in a cell.** A closure type in a cell's payload (`Shared T`, A3.5's `.cell`) is a closure of class `send`, `.fn [σ] .send`. Its environment holds no view and nothing by name, so `Ty.ok (.cell …)` admits it. Before, a router's `Shared RouteImpl` was "a payload a cell may not hold".
  - **A library function that keeps closures.** A standard-library function whose body calls no closure, neither itself nor through a function it calls (`__clo_callers`), keeps or hands on the closures it is given (`__cell_scan`). One that hands a closure on to a function that runs it (`heap_free_with` to `vec_each`) does not qualify. Its closure parameters are of class `send`, and so is every closure value a call hands it, traced back to its literal.
    - The literal is packed at that class. The verified checker checks `Cross.Fits` where it is made, so a handler that captures a binding by name, or holds a view, is refused.
    - Such a function's stub is no longer counted as "a library function handed a closure". A library function whose body calls a closure (`vec_each`) is still left out.
  - **A closure may capture a library handle's share** (`cell …`: a `TcpConn`, a `PNCounter`), by name or moved into its environment, as it may capture a number or a String. Effect: ws_echo and ws_deflate_echo are accepted.
  - **A temporary closure literal handed to a `sink` parameter is a move**, which is what nurlc does (no `nurl_closure_clone`).
  - **A number is read, not taken over.** A parameter the flags or the walk mark `sink`, but whose type is a number (a scalar enum such as `RestartPolicy`), is read (`.inp`): in the translator (`__mode`) and in C.Elab (`modeOf`). A call of such a library function used to fail the checker.
  - C.Elab does not mirror the closure rules yet, so the term is the translator's (the ledger row).
  - No language change and no migration.
