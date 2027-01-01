### Security

- **Safe code could read and write out of bounds with the vector loads and
  stores** (AGORA-2236): `( nurl_v256_st ( string_data x ) v )` compiled outside
  `unsafe` code and wrote 32 bytes wherever the text lay. `nurl_v128_ld`, `_ldn`,
  `_st`, `_stn`, `nurl_v256_ld`, `_st`, `nurl_v512_ld` and `_st` are raw memory
  now, which only an `unsafe` function may touch, as `nurl_memcpy` is. Use
  `slice_v128`, `slice_put_v128` and their like, which check their range.
- **A store of a word or a vector is a change** (AGORA-2236). `slice_put_u32_le`,
  `slice_put_u64_le`, `slice_put_v128` and `slice_put_v256` with their variants
  were taken for readers, so safe code could write into a string literal (a crash
  at `-O0`, a lost write at `-O2`) and into what an `Arc` shares with other
  threads. Both are refused, as they are for `slice_put`.
