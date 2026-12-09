# Changelog

All notable changes to `nproxy` are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] — unreleased

Requires NURL 0.100.0 (`sys_fd_limit_raise`, and `tcp_read_into` giving back an empty buffer's memory while it waits).

### Added

- The first release: a post-quantum web server and reverse proxy.
  - TLS 1.3 with the X25519MLKEM768 hybrid key exchange, and an ML-DSA
    certificate beside a classical one, each client shown the one it
    verifies. SNI picks a virtual server's certificate.
  - Reverse proxying to upstream groups: round robin or least
    connections, keep-alive pools, passive health checks, retries on a
    reused connection that failed before any reply. Bodies stream in
    every framing. Hop-by-hop fields, including those named in
    `Connection:`, are dropped. `X-Forwarded-*` and `X-Real-IP` are added.
  - Static files by sendfile, with `ETag`, `Last-Modified` and `304`s,
    index files, directory redirects and hidden dotfiles. Locations use
    `root` or `alias`.
  - Fixed answers and redirects.
  - Strict HTTP/1.1 parsing that refuses the request-smuggling shapes.
    Pipelining is supported.
  - An access log in the combined format, and a graceful stop on SIGTERM
    or SIGINT.
  - `--gen-cert NAME` writes a self-signed ECDSA + ML-DSA pair.
