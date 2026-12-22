### Security

- **A value owned on some runs only goes on reaching what it reads on the
  others** (AGORA-1477). After `: ~ String k y  ? c { = k ( mk ) } {}
  : String keep k`, a push through `keep` moves `y`'s buffer where `c`
  does not hold, and a view of `y` read freed memory. It is refused now,
  as the same push through `k` was. The same for `keep` bound
  through a join or a value block, and after a store that hands a join's
  binding a field's old value.
