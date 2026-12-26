### Fixed

- **CI compiles every module of every package by itself** (AGORA-1908), as `nurlpkg publish` does before it uploads one: `tools/check_package_entries.py --modules`. Seven packages of v0.106.0's tree could not be published, for an import that only the program's main file had. riscv-emulator's modules have theirs now.
