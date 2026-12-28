### Performance

- **A short `String` is one allocation, not two.** Its bytes (up to 487) lie in
  the block of its handle, as `string_from_bytes_packed`'s already did, and a
  copy of a String or of a Vec of small elements is made the same way. A String
  made to be added to (`string_new`, `string_from`) starts with room for 31
  bytes. (`string_with_cap` keeps a buffer beside the handle.) Up to half the
  allocations and 16 to 32 % fewer instructions on programs that work with text.
