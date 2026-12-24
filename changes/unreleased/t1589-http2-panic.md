### Security

- **A panic in an HTTP/2 handler no longer damages memory** (AGORA-1589,
  `__serve_h2` in `stdlib/ext/http_server.nu`). The connection released the
  fallback response of a request whose handler panicked a second time when it
  ended. Whoever serves HTTP/2 with handlers that can panic should upgrade.
