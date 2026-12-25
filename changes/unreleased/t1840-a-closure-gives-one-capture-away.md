### Fixed

- **`nurl-cert` accepts a closure that gives one of its captures away and keeps the others** (AGORA-1840), the shape of a server that spawns a handler for each connection: `( spawn \ → v { ( serve conn id ) } )`. The program was refused, though it is safe.
