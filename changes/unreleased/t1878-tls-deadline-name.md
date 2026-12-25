### Fixed

- **A wait on Windows has timed out only when its time has passed** (AGORA-1878). Windows counts a wait in ticks of up to 15.6 ms and can end it early by most of one. A TLS handshake under a deadline (`tcp_connect_tls_timeout`) then now and then failed with `NetTlsHandshake` where `NetTimeout` was right, and `cond_wait_ms` could give up up to 8 ms too soon. Both wait for what is left now.
