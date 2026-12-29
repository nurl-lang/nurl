### Fixed

- An attribute whose key is a text of the program costs 15 to 20 instructions
  less: its hash is worked out by the compiler again, not at every call
  (`stdlib/std/otel_attrs.nu`, AGORA-2034).
