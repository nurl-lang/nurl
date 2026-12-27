// parameter_handed_on_by_a_second_name: the value of an `inout` parameter bound
// to a name of its own and handed to a `sink` through that. The caller's place is
// emptied by `__nurl_zero_if`, and the value is this function's from there
// (AGORA-1868; tools/ncore/tv/selftest.sh).
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_println `drop` ) } }

@ make i n → ?H { ^ @ ?H { T @ H { n ( string_from `a text long enough for the heap` ) } } }

@ eats sink ? H x → i { ^ ?? x { T q → . q n F → 0 } }

@ hands_on b c inout ? H a → i { ? c { : ?H z a ( eats z ) } {} ^ 0 }

@ main → i { : ~ ? H p ( make 1 ) ^ ( hands_on T p ) }
