// second_name_of_an_enums_payload_handed_back_runs_clean: `?? ( mke ) { V a → { : ~ String v a  = v a  : String z v  ^ z } … }`: v took the payload over and z from v; z was released as well as handed back
// main 9af433835: use after free for every type but a slice.
// map: §7.6 | A2 | runs-clean | - | AGORA-1512: a payload that a name took over leaves that name too when it is returned
$ `stdlib/core/string.nu`

: | E { V String W i }
: | S { X [i Y i }

@ mk i n → String { ^ ( string_from `a text long enough for the heap` ) }
@ mke i n → E { ^ @ E { V ( mk n ) } }
@ mks i n → S { ^ @ S { X [i | n 2 3] } }
@ f → String { ?? ( mke 1 ) { V a → { : ~ String v a = v a : String z v ^ z } W n → { ^ ( mk 4 ) } } }
@ g → [i { ?? ( mks 1 ) { X a → { : ~ [i v a = v a : [i z v ^ z } Y n → { ^ [i | 4] } } }
@ h → String { ?? ( mke 1 ) { V a → { : ~ String v a ^ v } W n → { ^ ( mk 4 ) } } }
@ check b ok s what → v { ? ! ok { ( nurl_eprintln ( nurl_str_cat `probe check failed: ` what ) ) } {} }

@ main → i {
    : [i x ( g )
    ( check == + + ( string_len ( f ) ) ( string_len ( h ) ) . x length 65 `the values read` )
    ^ 0
}
