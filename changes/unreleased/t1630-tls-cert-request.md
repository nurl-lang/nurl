### Fixed

- **The TLS client connects to a server that asks for a client certificate** (AGORA-1630). A CertificateRequest was ignored, so the server ended the handshake with `unexpected_message`: no TLS connection to a PostgreSQL with `ssl_ca_file` set, or to a PgBouncer with client TLS on. The client now answers with an empty Certificate message, in TLS 1.3 and TLS 1.2, and the server decides whether to go on without one. A second CertificateRequest, or one whose context runs past its message, ends the handshake with the alert RFC 8446 names.
