### Performance

- **A program without TLS holds no TLS** (AGORA-1441). `std/net.nu` reads and
  writes connections of which some may be TLS ones, so every program with a TCP
  connection in it was compiled with the ciphers, the handshake's half and their
  variants for each processor. A TLS connection brings them with it now
  (`TlsSide` in `std/tls.nu`), and a listener with certificates the server's
  handshake. An HTTP server without certificates takes 3,130 M instructions to
  compile where it took 6,747 M, and its binary is 302 KB where it was 942 KB; a
  TCP client, 551 M for 1,592 M and 37 KB for 160.
- **An impl of the library is compiled where its type is used** (AGORA-1441), as
  a type's drop and copy have been, and a trait where its name is. Importing
  `std/net.nu` and using nothing of it takes 470 M instructions, not 1,527 M.

- **A program's private name reaches no other file's** (AGORA-1441). A function
  `__fail` of the program had the library's functions of that name, and all that
  they call, compiled beside it. nurldb takes 5,837 M instructions to compile,
  not 9,522 M: it was the ciphers again, through a name.

### Fixed

- **A `( dyn Trait v )` after a call that lends its result** (AGORA-1441) is a
  value of its own again: `( take ( lent b ) ( dyn Shape v ) )`, with a `sink`
  parameter, was refused with "a borrowed '%Shape' would have to be copied here".
- **A `TcpConn` made of a server's `TlsConn`** (`tcp_conn_from_tls`) writes under
  the server's keys. It wrote under the client's, which its peer could not read.
