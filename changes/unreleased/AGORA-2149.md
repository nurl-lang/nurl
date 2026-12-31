### Fixed

- **The payload of an option that an enum keeps stays with the enum** (AGORA-2149). `: | OE { Has ?X No }`, X a type that cannot be copied: `?? o { Has q → ?? q { T a → { : ~ X b a  ( vec_push [X] v b ) } F → {} } No → {} }` was accepted, and X's destructor ran twice, once for the Vec and once for the enum. So did a result's payload, one that an `=` gave to a name, and an enum of the function's own. Refused now, as a payload that sits in the enum itself always was. Read it where it is, or let the enum hold a handle that has a copy (an `Rc`).
