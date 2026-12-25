// what_a_call_lends_out_of_a_parameter_put_into_a_field: `= . g f ( same p )`,
// `same` handing its argument back: the field owned the caller's value, and both
// released it. The same in a literal was refused (beside AGORA-1518).
// map: §7.6 | A2 | rejected | - | a lend with no copy given to an owner, by a field store
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ same H h → H { ^ h }

@ f H p → i { : ~ G g @ G { ( mkh 9 ) 1 } = . g f ( same p ) ^ . . g f n }

@ main → i { : H p ( mkh 1 ) ( nurl_println_int ( f p ) ) ^ - . p n 1 }
