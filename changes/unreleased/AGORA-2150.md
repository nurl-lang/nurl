### Fixed

- **`nurlc --emit-core` stopped with an internal error on a program that hands a sealed field to a function compiled later** (AGORA-2150), so `nurl-cert` had no answer for it. Whether the callee changes the field is asked of the ownership engine, which does not run there; it is made ready for the question now, and gives a compile's answer.
