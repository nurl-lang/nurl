// enum_around_a_borrowed_parameter_with_no_copy: `^ @ E { V a }`, a a parameter the caller keeps, of a type with no copy: refused
// main 490c1de6a: accepted; the storage that the enum makes for its payload leaked, as the caller took the whole for lent.
// map: §7.6 | A2 | rejected | - | AGORA-1720: an enum's own storage around a value that is another's
$ `stdlib/core/string.nu`

: H { i n String t }
: | E { V H W i }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }
@ f H a → E { ^ @ E { V a } }
@ use E z → i { ^ ?? z { V q → . q n W m → 0 } }
@ main → i { : H p ( mk 1 ) : E z ( f p ) ^ - ( use z ) 1 }
