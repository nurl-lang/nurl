// lend_binding_given_its_own_value_on_some_runs_then_given_on_keeps_the_callers_argument_runs_clean: `: ~ String s ( pick_s a )  ? e { = s ( mk ) } {}  ? d { = r s } {}  ^ @ ?String { T r }`, pick_s lending its parameter whole
// Closed: a `: ~` binding that held a whole lend of the caller's value and is given a value of its own by `=` holds its own on some runs and the caller's on the others, by its flag: the function takes none of its arguments over.
// main 76c8b88ae: accepted; the run reads freed memory - ws took a over on entry (the engine read s as a lend still, kept by the literal) and released the caller's String on every run.
// map: §2.8 | A2 | runs-clean | - | AGORA-1241: `: ~ String s ( pick_s a )  ? e { = s ( mk ) } {}  ? d { = r s } {}  ^ @ ?String { T r }`
$ `stdlib/core/string.nu`

@ pick_s String a → String { ^ a }

@ ws String a i e i d → ?String {
    : ~ String r ( string_from `made in ws, long enough for the heap, r` )
    : ~ String s ( pick_s a )
    ? == e 1 { = s ( string_from `fresh s in ws, long enough for the heap!!` ) } {}
    ? == d 1 { = r s } {}
    ^ @ ?String { T r }
}

@ main → i {
    : String a ( string_from `the caller's a, long enough for the heap, kept` )
    : ~ i n 0
    : ~ i k 0
    ~ < k 4 {
        : ?String o ( ws a % k 2 / k 2 )
        ?? o {
            T v → { = n + n ( string_len v ) }
            F → {}
        }
        = k + k 1
    }
    ? != ( string_len a ) 46 { ^ 1 } {}
    ^ 0
}
