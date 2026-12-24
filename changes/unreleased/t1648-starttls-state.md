### Fixed

- **`tcp_starttls` keeps the TLS state in the connection it upgrades**
  (AGORA-1648). It was kept in one table for the whole process, which
  threads changed without a lock: programs that upgraded connections on
  several threads at the same time (a psql pool over TLS, SMTP STARTTLS)
  could crash, hang, or use another connection's TLS state. The table is
  gone.
