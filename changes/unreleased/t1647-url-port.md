### Fixed

- **`url_parse` refuses an authority with anything but a port after the
  host** (AGORA-1647). `http://h:+80/` and `http://h:abc/` parsed as a URL
  with no port and `http://h:60x/` as port 60, so a client connected to a
  port nobody wrote. They are not URLs now; nor is one whose `[` has no
  `]`, or with bytes between `]` and the port. `http://h:/` keeps its empty
  port.
