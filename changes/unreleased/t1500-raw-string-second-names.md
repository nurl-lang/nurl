### Fixed

- **A raw string under a second name is released once** (AGORA-1500). ``: s k
  ( mix x )  ^ ? c `1` k``, where `mix` hands back its argument on some runs and
  a new string on others, leaked the new string; `: s o ( mk x )  : s r o  ^ ? c
  `1` r` handed back a string it had released, and so did ``^ { : s t ( mix x )
  … `lit` }`` for the literal; `{ : s t ( mix x )  = r t }` left an outer `r`
  with a string that ended with the block. A function now tells the string it
  hands back by its buffer and releases the others, and an outer binding keeps
  a copy. Of 7,700 generated programs, 1,700 leaked or read freed memory.
