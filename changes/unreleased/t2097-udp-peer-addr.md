### Changed

- **`udp_peer_addr` returns a `String` of the caller's own** (AGORA-2097), where
  it lent the socket's text. Write `( string_data ( udp_peer_addr sk ) )` where an
  `s` is wanted.

### Fixed

- **A use after free in checked code** (AGORA-2097): the text `udp_peer_addr`
  lent was freed by the next datagram the socket received.
