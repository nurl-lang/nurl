### Performance

- **Byte scans take eight bytes a step where there is no 16-byte vector**
  (AGORA-1723). `slice_index_unquoted` is written with 128-bit vectors; a wasm
  module built without simd128 has none, and LLVM took them apart lane by
  lane, 245 instructions for sixteen bytes. It reads a word at a time there
  now. `nurl_scan_byte3` does the same on every target without SSE2 (it read
  one byte at a time, on AArch64 as well), and so does `nurl_count_byte` on
  wasm. Results, and which bytes are read, stay as they were. Instructions of
  the wasm modules: `csv_table_pipeline` 0.70, `json_parse` 0.76.
