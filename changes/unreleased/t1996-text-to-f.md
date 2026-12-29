### Performance

- **Text to `f` is 5 to 35 times faster** (AGORA-1996). On one core of a
  Sapphire Rapids Xeon: 111,000 coordinates 7.0 → 1.4 ms, 500,000 decimals of
  19 to 39 digits 366 → 10 ms. A plain decimal is read sixteen digits at a
  time and rounded by one multiply; the exact arithmetic is asked only where
  that does not settle the last bit. `float_parse`, `slice_parse_float`, JSON
  and CSV go through it. Every answer is still the nearest double.

### Added

- `float_parse_slice(text)`: `float_parse` of a view, with no copy and no
  search for its end.
