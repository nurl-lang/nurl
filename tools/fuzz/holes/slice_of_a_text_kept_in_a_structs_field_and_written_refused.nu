// slice_of_a_text_kept_in_a_structs_field_and_written_refused: AGORA-2155 — `: Held h @ Held { ( slice_of_str `abc` ) 0 }  ( slice_put [u] . h text 0 # u 65 )`: a write to memory that cannot be written.
// map: §2.13 | A2 | rejected | - | AGORA-2155: what views a text is read-only wherever it is kept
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

@ main → i {
    : ( Vec u ) vv ( vec_new [u] ) ( vec_push [u] vv # u 1 ) ( vec_push [u] vv # u 2 )
    : s tx `abcd`
    : Held h @ Held { ( slice_of_str `abc` ) 0 } ( slice_put [u] . h text 0 # u 65 )
    ^ 0
}
