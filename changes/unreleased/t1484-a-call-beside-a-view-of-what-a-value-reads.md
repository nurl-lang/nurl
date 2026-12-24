### Security

- **A call is refused when it changes what another argument views, also
  where the changed argument is owned on some runs only** (AGORA-1484).
  After `: ~ String k y  ? c { = k ( mk ) } {}`, the call
  `( grow k ( string_data y ) )` moved `y`'s buffer where `c` does not
  hold, and `grow` read freed memory. Hand `grow` a copy of the text,
  `( grow k ( string_data ( mem_dup y ) ) )`, or make `k` a copy of its own,
  `: ~ String k ( mem_dup y )`.
