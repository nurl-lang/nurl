### Fixed

- A mistyped or undeclared type name in a type argument (`( Vec Strnig )`,
  `( vec_new [Strnig] )`) and in a literal (`@ Strnig { … }`) is an error:
  it was accepted, and the module was refused by LLVM or meant nothing. The
  same for a function's name (`: R { string_from o }`) and for a generic's bare
  name (`( Box Vec )`) (AGORA-2022).
- An error at a text of several lines is reported on the line the text starts
  on (AGORA-2022).
