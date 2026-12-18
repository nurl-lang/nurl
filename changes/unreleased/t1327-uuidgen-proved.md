### Changed

- **A standard-library function calling a file-private helper defined later in its file is safe code too** (AGORA-1327, after AGORA-1332).
  - **Before.** `__priv_helper_safe` read a helper's answer off its compilation or its lazily stored source. A helper below its caller in the file was neither yet, so the caller was taken for raw: `uuid_parse` calling `__uuid_hex_to_int`.
  - **Now.** The signature scan keeps each trusted file's file-private function source where it steps over the body, so the answer no longer depends on order. When the helper itself is compiled, it reuses that answer instead of scanning again.
  - Compile time is flat: jira_manager and h3_server are within 0.03 % of the instructions before.
- **`uuid_parse` reads the text through a slice view** (`slice_of_str`, `slice_byte`) instead of `nurl_str_at` on a raw pointer, as `nurl_str_at`'s own comment recommends. It is safe code now, and 25 % faster over 2,000,000 parses (84–95 ms against 111–168 ms).

### Added

- **nurl-cert 0.11.0 certifies uuidgen with no function assumed** (AGORA-1327, for AGORA-1187): M.safe, M.leak and N.cap proved. `string_get` is a proved library row (`B.string_get_refines`). `rand_hex_str` is an assumed one over the C runtime's CSPRNG. It and the clock's row (`nurl_realtime_ns`, which `uuid_v7` reads through `now_ms`) are the summaries the M claims still trust.
