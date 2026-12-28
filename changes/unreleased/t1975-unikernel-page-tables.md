### Fixed

- **A unikernel guest that frees more than 128 MiB of large blocks over its life no longer stops with "out of page tables — more coroutine stacks than the boot-time pool was sized for"** (AGORA-1975). Freeing a block asked for its pages to be writable, which they were, and that alone split each 2 MiB page and took a table from the pool kept for the coroutines' guard pages. A page that already is what is asked for is left whole, on x86-64, AArch64 and RISC-V.
