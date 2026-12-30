### Performance

- **An edit of a large program is built in a quarter of the time** (AGORA-2124). `nurl.sh` builds a program of 400 KB of IR and more in parts and keeps the object of each; but every part declared the functions of all others, numbered its texts over the whole program and had a line for what was left out, so an edit anywhere changed them all. A part says what its own code names and nothing else, and the program's own file is a part by itself, with the instances of generics that it asks for. On four cores, with another text in `main`: `examples/http_basic.nu` 6.1 s before and 1.5 now, `packages/nurl-cert` 43 s and 9. With a function added that nothing calls: 7.0 s and 1.4, 40 and 9. The first build takes what it took, and the program is as fast (42 rows of `bench/additional`: 0.998 of the time).
- `nurlc --split` reads which function names which once, where it read every function again for each part: 4 % fewer instructions for a program in four parts, and the parts are a third smaller.

### Fixed

- **`nurl.sh` could link a program from another program's object** (AGORA-2124). The key of an object in its cache had 32 bits: of 91,000 programs that differ in one text, two had the same, and the second one built printed the first one's text. The key is a SHA-256 of the program, the flags and the toolchain. Objects kept under the old keys are not used again.
