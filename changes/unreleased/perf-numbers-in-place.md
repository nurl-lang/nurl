### Performance

- **A number is written where it goes.** `string_push_int` and
  `string_push_float` write their digits into the buffer itself, not into a
  string of their own that is copied and released. `string_to_int` reads numbers
  of up to 18 digits without an overflow test for each digit, and `fmt` starts
  with room for its answer.
