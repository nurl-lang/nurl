### Changed

- **`nurlc` is a little faster**: 0.1–0.6 % fewer instructions on a large program, 5–6 % on a small one that imports much of the standard library. The scan for the end of a body, the lowering of a type and the reading of a module for tiered calls each do in one pass what took several.
