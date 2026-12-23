### Fixed

- **The QUIC deadline test holds on a slow machine** (AGORA-1584). It sent
  some clients' datagrams again after all 400 were made. Where that took
  longer than the idle timeout, the server had let them go and took them for
  new ones, so `macos-tests` failed on main.
