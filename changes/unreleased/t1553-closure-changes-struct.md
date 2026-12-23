### Fixed

- **certify: a struct or an enum a closure's code changes in place is taken `inout`** (AGORA-1553). The translator (`__cu_mode`) and C.Elab (`cuMode`) gave `inout` only to a changed `Vec`, where a function's parameter has taken it for a struct and an enum too since AGORA-1434.
  - `examples/ws_deflate_echo.nu` is accepted; it was refused.
  - A program that reads a view of such a struct after the call is refused, as `nurlc` refuses it. It could be accepted conditionally, on an assumption about the closure's code that does not hold.
