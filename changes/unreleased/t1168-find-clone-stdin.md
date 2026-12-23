### Fixed

- **`examples/find_clone.nu` ends at the end of standard input**
  (AGORA-1168). With no PATH it looped forever: it waited for a null line,
  and `nurl_read_line` answers an empty one.
