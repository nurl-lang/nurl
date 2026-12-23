// result_field_is_left_with_the_side_that_can_be_empty_runs_clean: a result field that cannot be copied, one side a struct of an option, a Vec or a result, handed to a `sink`
// The field is left with that side empty, field by field, so the struct's end runs no destructor for it. It was left all zeros, which are the error side: X's destructor ran on a value nobody made.
// map: §7.6 | A2 | runs-clean | - | AGORA-1499: a side that is a struct was taken for one that has no empty value
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: D { i n String t }

: X { i n String t }

@ dropped s what i n → v {
    ? == n 0 { ( nurl_eprintln `probe check failed: a destructor ran on zeros` ) } {}
    ( nurl_print what )
    ( nurl_println_int n )
}

% Drop D { @ drop D d → v { ( dropped `D ` . d n ) } }

% Drop X { @ drop X x → v { ( dropped `X ` . x n ) } }

@ txt → String { ^ ( string_from `a value long enough for the heap` ) }

: Opt { i k ? D o }

: Many { i k ( Vec D ) v }

: Res { i k ! i D r }

@ many i n → Many {
    : ( Vec D ) v ( vec_new [D] )
    ( vec_push [D] v @ D { n ( txt ) } )
    ^ @ Many { n v }
}

: W { ! Opt X a ! Many X b ! Res X c ! X Res d }

@ mk i n → W {
    ^ @ W {
        @ !Opt X { T @ Opt { n @ ?D { T @ D { n ( txt ) } } } }
        @ !Many X { T ( many + n 1 ) }
        @ !Res X { F @ X { + n 2 ( txt ) } }
        @ !X Res { F @ Res { n @ !i D { F @ D { + n 3 ( txt ) } } } }
    }
}

@ eata sink ! Opt X a → v {}

@ eatb sink ! Many X b → v {}

@ eatc sink ! Res X c → v {}

@ eatd sink ! X Res d → v {}

@ main → i {
    : W w ( mk 1 )
    ( eata . w a )
    ( eatb . w b )
    ( eatc . w c )
    ( eatd . w d )
    ( nurl_println `the struct ends` )
    ^ 0
}
