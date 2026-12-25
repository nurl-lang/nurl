// An enum makes storage of its own for a struct payload: a value with no copy
// that the caller of this function keeps cannot stand in it (AGORA-1720).
$ `stdlib/core/string.nu`

: H { i n String t }
: | E { V H W i }

% Drop H { @ drop H h → v { ( nurl_println_int . h n ) } }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }
@ f H a → E { ^ @ E { V a } }
@ use E z → i { ^ ?? z { V q → . q n W m → 0 } }
@ main → i { : H p ( mk 1 ) : E z ( f p ) ^ - ( use z ) 1 }
