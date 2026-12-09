// sink_parameter_named_in_a_borrowed_literal_used_after_runs_clean: a `sink` parameter named whole in a literal a callee only borrows, then grown and read
// A literal that is a statement's temporary takes the bindings it names only where it is taken itself (stored, handed over, handed back): codegen moves an owned local and a `sink` parameter alike there and nowhere else. The ownership engine let only a local stay its own when the literal was merely borrowed, and moved a `sink` parameter in at once, refusing every later use of it (AGORA-869).
// main c37ef6a, the default build: refused ("'a' is used after it was moved: at line … it was moved into field 1 of the literal"); --walk-decides: accepted, clean.
// map: §2.1 | A2 | runs-clean | - | AGORA-869: a sink parameter named in a literal a callee borrows, used after the call
$ `stdlib/core/vec.nu`

: Holder { ( Vec i ) v i k }

@ peek Holder h → i { ^ + ( vec_len [i] . h v ) . h k }

@ take_and_use sink ( Vec i ) a → i {
    : i r ( peek @ Holder { a 1 } )
    ( vec_push [i] a 6 )
    ^ + r ( vec_len [i] a )
}

@ main → i {
    : ( Vec i ) b ( vec_new [i] )
    ( vec_push [i] b 9 )
    ^ - ( take_and_use b ) 4
}
