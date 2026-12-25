// temporary_not_handed_back_beside_a_view_in_the_result_runs_clean: `^ ( asked ( open word ) )`, asked handing its argument back or an error: a type with an `s` in it kept the caller from releasing the argument on the runs that did not hand it back. The same with the `s` in the result's error side, and for a String.
// The callee's summary says whether a result of its own views the argument.
// map: §7.6 | A2 | runs-clean | - | AGORA-1695
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: Held { String name s word }

@ ms → String { ^ ( string_from `a name with some length to it` ) }

@ open s word → Held { ^ @ Held { ( ms ) word } }

@ asked Held h b c → !Held i { ? c { ^ @ !Held i { F 1 } } {} ^ @ !Held i { T h } }

@ worded String h b c s w → !String s { ? c { ^ @ !String s { F w } } {} ^ @ !String s { T h } }

@ other Held h b c s w → ?Held { ? c { ^ @ ?Held { T ( open w ) } } {} ^ @ ?Held { T h } }

@ outer s word b c → !Held i { ^ ( asked ( open word ) c ) }

@ one b c → v {
    ?? ( outer `w` c ) { T h → { ( nurl_println ( string_data . h name ) ) } F e → { ( nurl_println_int e ) } }
    ?? ( worded ( ms ) c `no` ) { T h → { ( nurl_println ( string_data h ) ) } F e → { ( nurl_println e ) } }
    ?? ( other ( open `a` ) c `b` ) { T h → { ( nurl_println . h word ) } F → {} }
    ?? ( other @ Held { ( ms ) `c` } c `d` ) { T h → { ( nurl_println . h word ) } F → {} }
}

@ main → i { ( one T ) ( one F ) ^ 0 }
