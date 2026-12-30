### Fixed

- **A parameter that cannot be copied, given to a `: ~` name by `=`, is released once** (AGORA-2049). `: ~ H b ( mk )  = b a  ( eat a )` released `a` twice: use after free in safe code. So did an option or a result over such a value. The name borrows the parameter now, as one declared with it does.
- **A changeable name of a value whose type has a `% Drop` and owns no memory gives it away once** (AGORA-2049). `: ~ N b a  : N z ? c b o  ( eat z )` ran the destructor twice, and through a second name it ran it not at all. The same of an enum on the runs its variant owns no memory.

### Changed

- **A `: ~` name that an `=` may have given a parameter that cannot be copied is not kept in a literal** (AGORA-2049). `: ~ H b ( mk )  ? c { = b a } {}  : B2 w @ B2 { b ( mk ) }` compiled; it is refused, as it already was for a name that began as a parameter. Make the literal in each arm, with the value named there.
