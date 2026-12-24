### Added

- **`nurl_stack_left`, a runtime function: the bytes left on the stack the caller runs on** (AGORA-1654). It answers for the main thread, any other thread and a fiber, and 0 where the host cannot say. A program that runs generated code on its own stack (`packages/nwasm`) measures recursion against it.
