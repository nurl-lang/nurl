### Performance

- **nurlc: the symbol table's hash reads short and split windows by whole loads** (AGORA-869). A key's window of fewer than 8 bytes, and one that crosses from a name into its suffix (`<fn>__arity` looked up as `fn` + `__arity`), was put together a byte at a time. It is now at most two overlapping loads of a fixed width from each string, each inside that string. The hash values are bit-identical, and so is the emitted IR. The self-compile takes 0.21 G fewer instructions (26.93 G → 26.72 G under callgrind).
