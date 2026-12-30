### Fixed

- **nurl-cert 0.32.0 proves programs that call a closure more than once where
  each call gives a captured binding a new value** (AGORA-2038): it refused
  them, `: ( @ v ) f \ → v { = out ( txt ) }` followed by `( f ) ( f )`.
