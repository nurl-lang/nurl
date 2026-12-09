### Changed

- **Faster compiles of library-heavy programs.** The engine read two of codegen's answer lists (`viewflags`, `retownflags`) by copying the rest of the list for every word it read. On a program with a few hundred such calls, that copied the whole list about 3,600 times. It now reads them with a cursor, as it already read the others. This saves about 25 M instructions on a stdlib-heavy compile. It pays for the engine's check of safe library bodies (AGORA-1114): across 11 stdlib-heavy examples the total is now 0.1% below main, and the self-compile is 1.0% below.
