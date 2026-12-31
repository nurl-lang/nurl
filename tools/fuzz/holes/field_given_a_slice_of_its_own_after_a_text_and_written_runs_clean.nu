// field_given_a_slice_of_its_own_after_a_text_and_written_runs_clean: AGORA-2155 — a field that held a text and is given a slice of a Vec is written.
// map: §2.13 | A2 | runs-clean | - | AGORA-2155: what views a text is read-only wherever it is kept
$ `stdlib/core/slice.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: Held { ( Slice u ) text i pos }
: Deep { Held h i k }
: | En { Has ( Slice u ) HasH Held No }
: ~ i g_k 0

@ put ( Slice u ) x → v { ( slice_put [u] x 0 # u 65 ) }

@ puth Held h → v { ( slice_put [u] . h text 0 # u 65 ) }

@ puti inout Held h → v { ( slice_put [u] . h text 0 # u 65 ) }

@ adv inout Held h → v { = . h pos + . h pos 1 }

@ rd Held h → i { ^ + . h pos # i ( slice_at [u] . h text 0 ) }

@ mkh s t → Held { ^ @ Held { ( slice_of_str t ) 0 } }

@ mkw ( Slice u ) t → Held { ^ @ Held { t 0 } }

@ opt ( Slice u ) t → ?( Slice u ) { ^ @ ?( Slice u ) { T t } }

: | Bx { Bh Held Bn }

@ lk → Held { ^ @ Held { ( slice_of_str `made` ) 0 } }

@ lks → ( Slice u ) { : s q `made` ^ ( slice_of_str q ) }

@ sto inout Held h s t → v { = . h text ( slice_of_str t ) }

@ stol inout Held h → v { = . h text ( slice_of_str `kept` ) }

@ hof ( @ v ( Slice u ) ) f → v { ( f ( slice_of_str `hand` ) ) }

@ hofh ( @ v Held ) f → v { ( f @ Held { ( slice_of_str `hand` ) 0 } ) }

@ hofp ( @ v ( Slice u ) ) f ( Slice u ) x → v { ( f x ) }

@ pushs inout ( Vec ( Slice u ) ) w → v { ( vec_push [( Slice u )] w ( slice_of_str `kept` ) ) }

@ rec Held h i n → v { ? > n 0 { ( rec h - n 1 ) } { ( slice_put [u] . h text 0 # u 65 ) } }

@ ret Held h → ( Slice u ) { ^ . h text }

@ cp Held h → Held { : ~ Held r h = . r pos 1 ^ r }

@ main → i {
    : ( Vec u ) vv ( vec_new [u] ) ( vec_push [u] vv # u 1 ) ( vec_push [u] vv # u 2 )
    : s tx `abcd`
    : ~ Held h @ Held { ( slice_of_str `abc` ) 0 } = . h text ( slice_from_vec [u] vv ) ( slice_put [u] . h text 0 # u 65 )
    ^ 0
}
