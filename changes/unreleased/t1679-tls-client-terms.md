### Added

- **A TLS client on terms of its own** (AGORA-1679, AGORA-1655). `tcp_starttls_with` takes a `TlsClient`: roots from a PEM bundle in place of the system's (`tls_roots_pem`), the chain checked without the host name, a certificate and key for a server that asks for one (EC P-256, RSA, ML-DSA; TLS 1.3 and 1.2), the ALPN protocols to offer. `tcp_tls_peer_cert` gives the server's certificate, for channel binding. The identity type and its signing moved from `std/tls_server.nu` to the new `std/tls_ident.nu`.

### Security

- **What a trusted root may sign is read off the root itself.** `std/tls_verify.nu` did not look at the key usage or the path length of a root that signed the chain, and took those of the certificate the server presented in its name. A root that may not sign certificates, or that allows no CA below it, now anchors nothing that it may not sign, in the system's store as well.
