### Added

- **Unicode normalization: `std/uninorm.nu`** (AGORA-1691). `utf8_nfc`, `utf8_nfd`, `utf8_nfkc` and `utf8_nfkd` give a text in one of the four forms, or nothing when its bytes are not UTF-8; `uninorm_cps` does it over code points. Unicode 15.0.0. The tables are read in place, so a program that imports the module does nothing for them at its start.
