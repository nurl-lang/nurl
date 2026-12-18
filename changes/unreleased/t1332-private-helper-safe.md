### Changed

- **A standard-library function that calls a safe private helper is safe code** (AGORA-1332, for AGORA-1187).
  - **Before.** Any call to a file-private `__helper` made the caller's body raw (`__lib_body_raw`), because the call's spelling is not yet the name it resolves to. The safe-code rules also refused it, as a library internal. So such a function was trusted, not checked, and nurl-cert could only assume it. Of the 8,490 standard-library functions the examples reach, 5,833 were raw.
  - **Now.** A call to a helper whose own body is safe code is a safe call (`__priv_helper_safe`): no raw memory in its body, and neither `unsafe` nor declared raw. The answer is read off the helper's own compilation, or once off its stored source for one compiled lazily. An unknown helper, a generic instance, or one whose answer is being read is still raw.
  - The caller's body is then checked as safe code, as its helper's is. `uuid_format` and `uuid_v7` (over `__uuid_push_hex`) have fn flags 0, and 5,425 of 8,493 reached functions are raw (408 fewer).
  - Generated code is unchanged, up to register numbering. Compile time over the 71 examples went from 25.75 s to 25.55 s, and peak memory is flat (self-compile +0.25 %, tls_server −4.5 %).
  - Checked as safe code, two library bodies needed a change:
    - `stdlib/std/quic_conn.nu` moves its received ranges into one of three fields under three exclusive tests; they are now an else-chain the checker can see.
    - protobuf's reader functions give their `inout` reader a new value whole, which needed AGORA-1340.
  - **Test.** `core_ir.sh`: uuidgen's `uuid_format` and `uuid_v7` are safe code.
