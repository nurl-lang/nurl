### Performance

- **Short texts are compared in place.** `string_eq` and `slice_bytes_eq` answer
  for up to 16 bytes with two loads of each side and no call to the C library,
  and `nurl_str_eq` looks at the first byte before it asks `strcmp`.
