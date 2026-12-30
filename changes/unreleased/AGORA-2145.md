### Fixed

- **A build with AddressSanitizer wrote into the memory of a thread that was gone** (AGORA-2145): a fiber that came back on another worker's thread noted the bounds of its stack at the thread-local address of the first, which the compiler had found before the switch. Where the runtime had been stopped in between, the program ended in a fault. A build without the sanitizer has none of this code.
