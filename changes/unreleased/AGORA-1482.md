### Changed

- **A join that lends a place the value it holds copies nothing** (AGORA-1482).
  `= x ? c x ( mk )` and `= . w f ? c ( mk ) . w f` copied the whole value on
  every run that kept it, so a loop with such a line took time by the square of
  its size.
