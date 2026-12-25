### Fixed

- **A TLS handshake that runs out of time says so on Windows** (AGORA-1878). `tcp_connect_tls_timeout` and the other handshakes under a deadline now and then failed with `NetTlsHandshake` where `NetTimeout` was right: Windows can end a socket's wait a little before the time it was given, and the failure was then not taken for the deadline's. A read that wakes early waits for what is left.
