// returned_literal_of_an_option_that_owns_nothing_beside_a_string_runs_clean: a function hands back a literal of two of its names, one an option (or a result) of a raw string, a slice, a struct of views or a number, the other a String
// The option owns nothing, and that no one owned it was read as "another owns it": the literal was a lend as a whole, copied for the caller, and the String it was copied from was released by nobody (AGORA-2227)
// by a name, a name changed since, a field, an arm of a join, inside an option, and where a panic comes before the literal
// map: §7.6 | A2 | runs-clean | - | AGORA-2227: nobody lends a value of a type that owns nothing
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`

: V { s a i b }
: Q { ? s o String text }
: R { ! s i o String text }
: L { ? ( Slice u ) o String text }
: W { ? V o String text }
: N { ? i o String text }

@ mks i n → String {
    : ~ String s ( string_new )
    ( string_push_int s n )
    ( string_push_str s ` a text of its own, long enough` )
    ^ s
}

@ none i n → Q { : String t ( mks n ) : ?s o @ ?s { F } ^ @ Q { o t } }

@ of_text i n → Q { : String t ( mks n ) : ?s o @ ?s { T ( string_data t ) } ^ @ Q { o t } }

@ made_there i n → Q { : ?s o @ ?s { T `lit` } ^ @ Q { o ( mks n ) } }

@ changed i n → Q { : String t ( mks n ) : ~ ? s o @ ?s { F } ? > n 1 { = o @ ?s { T `lit` } } {} ^ @ Q { o t } }

@ of_a_field i n → Q { : Q q ( none n ) : String t ( mks n ) ^ @ Q { . q o t } }

@ in_an_option i n → ?Q { : String t ( mks n ) : ?s o @ ?s { F } ^ @ ?Q { T @ Q { o t } } }

@ in_an_arm i n → Q { : String t ( mks n ) : ?s o @ ?s { F } ? > n 1 { ^ @ Q { o t } } { ^ @ Q { @ ?s { T `x` } t } } }

@ after_a_division i n i by → Q { : ?s o @ ?s { F } : String t ( mks n ) : i d / n by ^ @ Q { o ? > d 0 t t } }

@ a_result i n → R { : String t ( mks n ) : !s i o @ !s i { F 3 } ^ @ R { o t } }

@ a_slice i n → L { : String t ( mks n ) : ?( Slice u ) o @ ?( Slice u ) { T ( slice_of_str `abc` ) } ^ @ L { o t } }

@ a_struct i n → W { : String t ( mks n ) : ?V o @ ?V { T @ V { `l` 2 } } ^ @ W { o t } }

@ a_number i n → N { : String t ( mks n ) : ?i o @ ?i { T n } : ?i p @ ?i { F } ^ @ N { ? > n 1 o p t } }

@ show String s → v { ( nurl_println_int ( string_len s ) ) }

@ main → i {
    : ~ i k 0
    ~ < k 3 {
        : Q a ( none k ) ( show . a text )
        : Q b ( of_text k ) ( show . b text )
        : Q c ( made_there k ) ( show . c text )
        : Q d ( changed k ) ( show . d text )
        : Q e ( of_a_field k ) ( show . e text )
        ?? ( in_an_option k ) { T q → { ( show . q text ) } F → {} }
        : Q g ( in_an_arm k ) ( show . g text )
        : R h ( a_result k ) ( show . h text )
        : L j ( a_slice k ) ( show . j text )
        : W l ( a_struct k ) ( show . l text )
        : N m ( a_number k ) ( show . m text )
        : !v PanicInfo r ( recover \ → v { : Q q ( after_a_division 5 k ) ( show . q text ) } )
        = k + k 1
    }
    ^ 0
}
