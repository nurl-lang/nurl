### Fixed

- **A second handle of an `Rc` made with `mem_dup` or `rc_clone` keeps its own
  count** (AGORA-1885). Given to a `: ~` name of the first, `: ~ ( Rc String ) v a
  = v ( mem_dup a )`, it was taken for the first one: `= a ( mk )` and `^ v`
  leaked the block.
- **`= z { ( mem_dup a ) }` no longer leaks the copy** (AGORA-1885), for any
  type.
