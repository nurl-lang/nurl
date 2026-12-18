### Added

- **nurl-cert 0.11.0 certifies a slice of an enum whose variants carry only numbers** (AGORA-1343, for AGORA-1187). A2 takes such an enum for a number, so `[Op` is a slice of numbers to the certifier: a literal is an owned buffer, and a parameter read by length and index is a view. Before, such a program was unsupported. C.Elab mirrors the rule.
