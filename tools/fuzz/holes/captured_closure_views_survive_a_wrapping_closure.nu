// captured_closure_views_survive_a_wrapping_closure: as h684 over a ( Vec String ), which has a Clone: adopting the
// outer closure copied in nothing a captured closure views.
// v0.80.0: HOLE (heap-use-after-free). Refused from agora #161 on, as a captured
// closure's own captures were not copied in.
// They are (AGORA-1220): what the outer closure is stored with owns them all the way
// down, and the program is right (AGORA-1989).
// map: §2.11 | A2 | runs-clean | h685 | AGORA-1989: as h684 over a ( Vec String ): adopting copies in what a captured closure views, too
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { String s i n }

% Drop D { @ drop D d → v { ( nurl_println `drop` ) } }

@ mkd i n → D { ^ @ D { ( string_from `a string long enough to own a heap buffer here` ) n } }

: H { ( @ i ) cb i pad }

@ make → H {
    : ( Vec String ) v ( vec_new [String] )
    ( vec_push [String] v ( string_from `a string long enough to own a heap buffer here` ) )
    : ( @ i ) f \ → i { ^ ( vec_len [String] v ) }
    ^ @ H { \ → i { ^ ( f ) } 0 }
}

@ main → i { : H h ( make ) : ( @ i ) c . h cb ( nurl_println_int ( c ) ) ^ 0 }
