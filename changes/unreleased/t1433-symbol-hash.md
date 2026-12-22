### Performance

- **Compile time no longer grows with the square of the number of types that own something** (AGORA-1433). The symbol tables' hash read three windows of 8 bytes of a key, the first, the middle and the last. The names the compiler makes for a list of types are longer than that and differ only between the windows, so thousands of them had one hash, and each lookup walked them all. The hash now covers every byte of a key. Self-compile takes 0.6 % fewer instructions.
