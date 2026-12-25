// payload_of_a_temporary_an_arm_names_for_a_mutable_binding_is_only_lent_runs_clean: `?? ( mke 1 ) { V a → { : ~ H z ? c a ( mk 2 )  = z ( mk 3 )  … a … } }`, H with no copy: the arm handed a over to z, whose next value released it, and a was read after. A `: ~` name only borrows what an arm names.
// map: §2.2, §7.6 | A2 | runs-clean | - | AGORA-1871
$ `stdlib/core/string.nu`

: H { i n String t }

% Drop H { @ drop H h → v { ( nurl_print ( nurl_str_int . h n ) ) } }

: | EN { V H W i }

@ mk i n → H { ^ @ H { n ( string_from `a text long enough for the heap` ) } }

@ mke i n → EN { ^ @ EN { V ( mk n ) } }

@ us H x → i { ^ ( string_len . x t ) }

@ f b c → i {
    : ~ i r 0
    ?? ( mke 1 ) { V a → { : ~ H z ? c { a } { ( mk 2 ) } = z ( mk 6 ) = r + r ( us a ) } W a → {} }
    ?? ( mke 3 ) { V a → { : ~ H z ? c a ( mk 4 ) = z ( mk 5 ) = r + r ( us a ) } W a → {} }
    ^ r
}

@ main → i { : i n + ( f T ) ( f F ) ? != n 124 { ( nurl_eprintln `probe check failed: a length is wrong` ) } {} ^ 0 }
