### Fixed

- **A String that a method lends out of a trait object was read after the object had
  gone** (AGORA-2198), where the object was made in the argument of the call or
  handed back by a call there: `: String v ( nm ( dyn Show ( mk ) ) )`. It is copied
  first now, as with any other temporary. An object that a function hands back as it
  got it, `( see ( same ( dyn Show v ) ) )`, is released: it was no one's.
- `^ ( nm o )`, `o` a trait object, hands on whose the result is where one type's
  method lends it and another's makes it (AGORA-2198). It said that it was lent, and
  what had been made leaked.
- **A result that cannot be copied, lent out of an object that goes with the call, is
  refused** (AGORA-2198): `: Conn c ( conn ( dyn Pool ( mk ) ) )`, where one type's
  method hands back a field. It is what a plain function's temporary gets. Give the
  object a name first.
- A function that puts a number of its parameter away (`( vec_push v . p n )`) no
  longer counts as one that keeps the parameter: a temporary handed to it leaked.
