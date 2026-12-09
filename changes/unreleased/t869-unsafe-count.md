### Changed

- **The branch's `unsafe` total is below main's: 3810 against 3820 across every `.nu` file in the repository, and 2938 against 2948 `unsafe` functions.** The total must not grow. The work for AGORA-1151, AGORA-1153 and formal B24 added six `unsafe` functions, all in test programs. Each one exercises the raw boundary under test, and each now carries a comment saying why it is raw:
  - `tools/fuzz/holes/raw_field_handed_over_by_a_null_store_read_after_the_struct_runs_clean.nu`: three;
  - `tools/fuzz/holes/raw_struct_pointer_into_its_own_vec_viewed_after_the_struct_was_taken.nu`: two;
  - `compiler/tests/mlkem_byte_encode_bad_d.nu`: one, which reaches `__byte_encode` through `vec_data`.

  Sixteen `unsafe` markers in compiler tests guarded nothing and are gone. Each file was checked with the marker dropped, gave the same diagnostics, and still passes its golden output: `async_mn`, `chacha20poly1305_wycheproof`, `http3_client_server`, `json_packed_containers` (2), `quic_client_server` (3), `quic_frame_codec` (2), `quic_tls_server`, `quic_tp_codec` (2), `rsa16_kernel_agree`, `send_check_fiber_migration` and `tls_record_inplace`. Their `main`s and helpers call only safe library functions. A comment in nurlc.nu that said "unsafe code" for raw code now says "raw code". Nothing in the stdlib, packages or examples changed.
