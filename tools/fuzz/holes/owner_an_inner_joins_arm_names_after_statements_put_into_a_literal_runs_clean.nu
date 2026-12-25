// owner_an_inner_joins_arm_names_after_statements_put_into_a_literal_runs_clean:
// a join at the end of an arm that is a block lost which owner it selected: `? c
// { = z 1 ? e a b } ( mkh 3 )` in a literal left the value with its owner as
// well (AGORA-1518).
// map: §2.2, §7.6 | A2 | runs-clean | - | …from a join that ends a block that is an arm
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

: G { H f i n }

@ g b c b e → i { : ~ i z 0 : H a ( mkh 1 ) : H b ( mkh 2 ) : G g @ G { ? c { = z 1 ? e a b } ( mkh 3 ) 1 } ^ + z . . g f n }

@ f b c → i { ^ + ( g c T ) ( g c F ) }

@ main → i {
    ( nurl_println_int ( f > ( nurl_argc ) 0 ) )
    ( nurl_println_int ( f < ( nurl_argc ) 0 ) )
    ^ 0
}
