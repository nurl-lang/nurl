### Changed

- **Assignment has no result** (#2705, AGORA-1203). A block or conditional arm ending in a store can no longer lend the stored value. Code that used that result must read the target after storing: for example, replace `{ = x expr }` in a value position with `{ = x expr x }`. That read follows the usual ownership rules. Assignments used as statements need no change.

<!-- coderabbit-ai-generated:v1 -->
