### Fixed

- **Use after free in safe code: a name read after the owner it borrows from was given a new value** (AGORA-1838). `= v ( id a )  : String z v  = a ( mk )` and then z was accepted, as if z had been handed the old value; so was a lend through a call inside a call, the payload of an option a call lent, and a lend out of an owner that moved on another path. They are refused, with the line that ended the borrow.
- `= x ? c a b` goes on reading what it picked after `a` is given a new value, as `: String x ? c a b` does; it was refused (AGORA-1838).
- Use after free: an enum's payload that a join selected, `?? ( mke ) { V a → ( f @ B { ? c a ( mk ) } ) … }`, was taken out of the enum and released with what the join was given to, though the arm read it after. The join lends it, as it does any name bound outside it (AGORA-1838).
- Use after free: a function that returned `@ ?String { T ( pick c ? c b u ) }`, b and u second names of its parameters, told no caller that it lends them, and a temporary handed in was released under the result (AGORA-1838).
