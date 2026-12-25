### Fixed

- **An `Rc` with a second named handle is released when it gets a new value**
  (AGORA-1885). `: ~ ( Rc String ) v a  = v ( mem_dup a )  = a ( mk )` leaked the
  block: the store gave a's count to v, which had its own.
- **`= z { ( mem_dup a ) }` no longer leaks the copy** (AGORA-1885), for any
  type.
