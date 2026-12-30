### Fixed

- **The payload of an `inout` option that is given away is released once** (AGORA-2148). `?? o { T p → { ( eat p )  = o ( mk ) } F → {} }`, `o` an `inout` option or result of a value that cannot be copied: the `=` released the payload that `eat` had released already, a use after free where it held a `String`. The payload leaves the option empty now, by whatever name it goes. Literals that take such a payload by a `: ~` name, which were refused, are accepted.
