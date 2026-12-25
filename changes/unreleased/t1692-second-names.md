### Changed

- **A closure that gives a parameter away makes its function take it over**
  (AGORA-1826). `@ go String x → i { : ( @ i ) k \ → i { ^ ( eat x ) }  ^ ( k ) }`
  takes `x` as the same call in its own body does. The caller's binding is moved,
  and `x` may not be read after the closure is made. Where the caller still needs
  the value, hand it a copy: `( go ( string_from ( string_data x ) ) )`.
- **A result may not view a `sink` parameter in a field either** (AGORA-1826).
  `@ go sink String x → V { ^ @ V { ( string_data x ) 1 } }` is refused, as
  `^ ( string_data x )` was: the function releases `x` on its way out. Return a
  `String`, or take `x` without `sink` and the result borrows from it. A closure
  over such a parameter is returned where it is written, `^ \ → i { … x … }`, and
  not through a name.
- **A `: ~` name for one lent parameter or another, of a type with no copy, is not
  put into a literal that is handed back** (AGORA-1783): `: ~ E y ? c x z  ^ @ H { y }`
  is refused, as it is with `: E y` and with the join in the literal. Write the literal
  in each arm: `^ ? c @ H { x } @ H { z }`.

### Fixed

- **A second name and its owner released one value twice, or one read what the
  other had released, in safe code**:
  - a cursor over a struct given a part of its own and then handed on,
    `: ~ K k . h k  = . k a new  ( eat k )` (AGORA-1692);
  - a `: ~` name of a join over a parameter, `: ~ E y ? c x z  ( eat y )`, and one
    handed back or given another value where a different path had given the
    parameter away (AGORA-1783, AGORA-1784);
  - a `: ~` name given back the value it has, through a join or a name of one:
    `: ~ E v a  : E e ? c a b  = v e` released the value and then kept it, for a
    type with no copy (AGORA-1783);
  - a borrow that had ended, when a later value was given the same address: it
    became that value's owner (AGORA-1670);
  - a parameter a closure gives to a `sink` (AGORA-1826);
  - an enum whose payload has a destructor and no copy, given away by a closure
    that captured it (AGORA-1826). A struct was right, an enum was released by the
    closure and by its binding.
- **What an `unsafe` function does to its parameter through a closure is known to
  its callers** (AGORA-1810). A view held across a call that grew the value was
  accepted, and read freed memory.
