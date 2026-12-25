// join_of_owners_given_on_and_stored_leaves_its_owner_the_value_runs_clean: `: W a ? c l l  = y a`, then `y` in a literal, and a struct's `: Q a ? c e e` in one: every arm hands over an owner's value for certain, so the name was taken for its owner, and the literal released what `l` and `e` still had.
// Closed (AGORA-1835): the name's flag says whose the value is, also where every arm owns it (__jpb_attach).
// In the merge of bundle A and bundle B: heap-use-after-free (ASan).
// map: §7.6 | A2 | runs-clean | - | a name that only borrows gives nothing away when it is stored
$ `stdlib/core/string.nu`

: W { String s }

: B { W w i k }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text that is on the heap ` ( nurl_str_int n ) ) ) }

@ given_on b c → i {
    : W l @ W { ( text 5 ) }
    : ~ W y @ W { ( text 9 ) }
    : W a ? c l l
    = y a
    : ?W w @ ?W { T y }
    ^ ?? w { T x → ( string_len . x s ) F → 0 }
}

@ stored b c → i {
    : W e @ W { ( text 1 ) }
    : ~ i k 0
    ? T {
        : W a ? c e e
        : B r @ B { a 1 }
        = k ( string_len . . r w s )
    } {}
    ^ + k ( string_len . e s )
}

@ main → i { ( nurl_println_int ( given_on T ) ) ( nurl_println_int ( stored F ) ) ^ 0 }
