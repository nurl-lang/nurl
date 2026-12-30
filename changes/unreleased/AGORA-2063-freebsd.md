### Performance

- **FreeBSD: `nurl.sh` compiles a program in one pass** (AGORA-2063), as on Linux (AGORA-2032): to machine code once, linked with the runtime's machine code, where clang is 17 or later. `NURL_LTO=thin` goes the way it went before.
