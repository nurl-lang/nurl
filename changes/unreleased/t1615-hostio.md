### Added

- **`stdlib/std/hostio.nu`: sockets and files by number** (AGORA-1615), for a server that is to have a certificate. UDP in batches with replies only, a TCP listener and its connections, files to read, poll, signals, running as another user, a random number. Every call is safe for every argument: a socket is a number the runtime checks. `nurl --certify` covers a program over it whole and names each call it uses as one assumption; nothing in the module opens a connection.
- **Capability class `proc.user`** (AGORA-1615): a program that can change the user it runs as says so in its certificate.
