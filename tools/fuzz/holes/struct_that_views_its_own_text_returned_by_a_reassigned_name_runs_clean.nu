// struct_that_views_its_own_text_returned_by_a_reassigned_name_runs_clean: `=
// v a  ^ @ B { v 1 }` hands over the value of the binding that owns it, as `^
// v` does. A copy was made wherever v's own flag said "lent", and the copy
// viewed the text of the original, released on the way out (AGORA-1844).
// map: §2.2, §7.6 | A2 | runs-clean | - | the value goes, and what it views of itself with it
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: SV { String t s v }
: B { SV f i k }

@ mk i n → SV { : String t ( string_from ? == n 1 `some text on the heap, long` `another text on the heap, longer` ) : s v ( string_data t ) ^ @ SV { t v } }

@ f → B { : ~ SV o ( mk 1 ) : SV q ( mk 2 ) : ~ SV a o = a q : ~ SV v o = v a ^ @ B { v 1 } }

@ main → i {
    : B z ( f )
    ? == 0 ( nurl_str_eq . . z f v `another text on the heap, longer` ) { ( nurl_eprintln `probe check failed: the view reads another text` ) } {}
    ^ 0
}
