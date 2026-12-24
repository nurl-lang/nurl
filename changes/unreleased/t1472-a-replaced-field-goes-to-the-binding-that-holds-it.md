### Security

- **Replacing a field no longer frees the value under a binding that
  holds it** (AGORA-1472). `: ?String old . b f` followed by `= . b f new`
  left `old` pointing at freed memory, for options, results and enums of
  closures; so did `: String old ? c . b f y` and a binding of a call that
  lends the field, for every type that owns something. The binding now
  takes the old value over, as a String read out of the field by name did.
- A binding of a call that lends on one path and makes a value on another
  (`: String w ( pick b c )`), handed back by name, was released twice on
  the runs that had made the value.
- Two values that share an `Arc` or another library handle were taken for one:
  `: Item keep ? c . h a . h b  = . h b new`, `Item` a struct of an `Arc` and
  a String, ended the wrong one, and `keep` read freed memory.
- The same for the payload of an option inside an option:
  `?? o { T q → { = o new … q … } … }` of a `??String o` compared `q` by
  the outer option's layout, or freed the old value under it.

### Changed

- **Of several bindings of one field, the first that may hold its value takes
  it over** (AGORA-1472). `: ~ String a ? p ( mk ) . b h  : ~ String z . b h
  = . b h new`: `z` reads `a` from there on, so a use of `z` after `a` is
  given another value, or `z` handed to a `sink`, is refused. Migration: give
  `z` a copy, `( mem_dup . b h )`.
