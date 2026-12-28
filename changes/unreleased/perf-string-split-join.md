### Performance

- **`string_split`, `string_join`, `string_concat` and `string_replace` read
  their text once.** A split at one byte finds the separators of 64 bytes at a
  time and makes the pieces from them. The others make their answer at its size
  and copy each part straight into it. A push that finds room is a few
  instructions where it is written.
