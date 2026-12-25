// discarded_values_released.nu — a value nobody takes is released where it is
// left, whatever block or arm it is left in: a raw string a function made, one
// it made on this run only, a String, a slice, an option, and a value whose
// destructor says so. `live` is the heap after minus before, three runs of
// each place with the condition both ways: 0, or something was not released
// (or released twice, which ends the program).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

& `libc` @ nurl_alloc_count → i

& `libc` @ nurl_free_count → i

// (FFI allocation counters: the measurement, no safe source.)
unsafe @ live → i { ^ - ( nurl_alloc_count ) ( nurl_free_count ) }

@ raw s x → s { ^ ( nurl_str_cat x ` made here, long enough for the heap` ) }

@ some i k s x → s { ? > k 0 { ^ ( nurl_str_cat x ` made here, long enough for the heap` ) } {} ^ x }

@ text s x → String { ^ ( string_from x ) }

@ nums i n → [i { ^ [i | n n n n] }

@ maybe i n → ?String { ? > n 3 { ^ @ ?String { T ( string_from `an option of a String on the heap` ) } } {} ^ @ ?String { F } }

: D { String t }

% Drop D { @ drop sink D d → v { ( nurl_print `d` ) } }

@ made i n → D { ^ @ D { ( string_from `a value with a destructor` ) } }

@ of_raw b c ? i o → v {
    ( at_raw_0 c o )
    ( at_raw_1 c o )
    ( at_raw_2 c o )
    ( at_raw_3 c o )
    ( at_raw_4 c o )
    ( at_raw_5 c o )
    ( at_raw_6 c o )
    ( at_raw_7 c o )
    ( at_raw_8 c o )
    ( at_raw_9 c o )
    ( at_raw_10 c o )
    ( at_raw_11 c o )
    ( at_raw_12 c o )
}

// statement
@ at_raw_0 b c ? i o → v { ( raw `a` ) ( nurl_print `` ) }

// block
@ at_raw_1 b c ? i o → v { { ( raw `a` ) } }

// blocks
@ at_raw_2 b c ? i o → v { { { ( raw `a` ) } } ( nurl_print `` ) }

// then
@ at_raw_3 b c ? i o → v { ? c { ( raw `a` ) } {} }

// else
@ at_raw_4 b c ? i o → v { ? c {} { ( raw `a` ) } }

// beside
@ at_raw_5 b c ? i o → v { ? c { ( raw `a` ) } { ( nurl_print `` ) } }

// both
@ at_raw_6 b c ? i o → v { ? c { ( raw `a` ) } { ( raw `a` ) } ( nurl_print `` ) }

// inner
@ at_raw_7 b c ? i o → v { ? c { ? ! c {} { ( raw `a` ) } } { { ( raw `a` ) } } }

// match
@ at_raw_8 b c ? i o → v { ?? o { T z → ( raw `a` ) F → { ( nurl_print `` ) } } }

// match block
@ at_raw_9 b c ? i o → v { ?? o { T z → { { ( raw `a` ) } } F → { ( raw `a` ) } } }

// loop
@ at_raw_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( raw `a` ) } { ( nurl_print `` ) } } }

// closure
@ at_raw_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( raw `a` ) } { ( nurl_print `` ) } ( raw `a` ) } ( h ) }

// bare arms
@ at_raw_12 b c ? i o → v { ? c ( raw `a` ) ( nurl_print `` ) }

@ of_some b c ? i o → v {
    ( at_some_0 c o )
    ( at_some_1 c o )
    ( at_some_2 c o )
    ( at_some_3 c o )
    ( at_some_4 c o )
    ( at_some_5 c o )
    ( at_some_6 c o )
    ( at_some_7 c o )
    ( at_some_8 c o )
    ( at_some_9 c o )
    ( at_some_10 c o )
    ( at_some_11 c o )
    ( at_some_12 c o )
}

// statement
@ at_some_0 b c ? i o → v { ( some 1 `a` ) ( nurl_print `` ) }

// block
@ at_some_1 b c ? i o → v { { ( some 1 `a` ) } }

// blocks
@ at_some_2 b c ? i o → v { { { ( some 1 `a` ) } } ( nurl_print `` ) }

// then
@ at_some_3 b c ? i o → v { ? c { ( some 1 `a` ) } {} }

// else
@ at_some_4 b c ? i o → v { ? c {} { ( some 1 `a` ) } }

// beside
@ at_some_5 b c ? i o → v { ? c { ( some 1 `a` ) } { ( nurl_print `` ) } }

// both
@ at_some_6 b c ? i o → v { ? c { ( some 1 `a` ) } { ( some 1 `a` ) } ( nurl_print `` ) }

// inner
@ at_some_7 b c ? i o → v { ? c { ? ! c {} { ( some 1 `a` ) } } { { ( some 1 `a` ) } } }

// match
@ at_some_8 b c ? i o → v { ?? o { T z → ( some 1 `a` ) F → { ( nurl_print `` ) } } }

// match block
@ at_some_9 b c ? i o → v { ?? o { T z → { { ( some 1 `a` ) } } F → { ( some 1 `a` ) } } }

// loop
@ at_some_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( some 1 `a` ) } { ( nurl_print `` ) } } }

// closure
@ at_some_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( some 1 `a` ) } { ( nurl_print `` ) } ( some 1 `a` ) } ( h ) }

// bare arms
@ at_some_12 b c ? i o → v { ? c ( some 1 `a` ) ( nurl_print `` ) }

@ of_lent b c ? i o → v {
    ( at_lent_0 c o )
    ( at_lent_1 c o )
    ( at_lent_2 c o )
    ( at_lent_3 c o )
    ( at_lent_4 c o )
    ( at_lent_5 c o )
    ( at_lent_6 c o )
    ( at_lent_7 c o )
    ( at_lent_8 c o )
    ( at_lent_9 c o )
    ( at_lent_10 c o )
    ( at_lent_11 c o )
    ( at_lent_12 c o )
}

// statement
@ at_lent_0 b c ? i o → v { ( some 0 `a` ) ( nurl_print `` ) }

// block
@ at_lent_1 b c ? i o → v { { ( some 0 `a` ) } }

// blocks
@ at_lent_2 b c ? i o → v { { { ( some 0 `a` ) } } ( nurl_print `` ) }

// then
@ at_lent_3 b c ? i o → v { ? c { ( some 0 `a` ) } {} }

// else
@ at_lent_4 b c ? i o → v { ? c {} { ( some 0 `a` ) } }

// beside
@ at_lent_5 b c ? i o → v { ? c { ( some 0 `a` ) } { ( nurl_print `` ) } }

// both
@ at_lent_6 b c ? i o → v { ? c { ( some 0 `a` ) } { ( some 0 `a` ) } ( nurl_print `` ) }

// inner
@ at_lent_7 b c ? i o → v { ? c { ? ! c {} { ( some 0 `a` ) } } { { ( some 0 `a` ) } } }

// match
@ at_lent_8 b c ? i o → v { ?? o { T z → ( some 0 `a` ) F → { ( nurl_print `` ) } } }

// match block
@ at_lent_9 b c ? i o → v { ?? o { T z → { { ( some 0 `a` ) } } F → { ( some 0 `a` ) } } }

// loop
@ at_lent_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( some 0 `a` ) } { ( nurl_print `` ) } } }

// closure
@ at_lent_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( some 0 `a` ) } { ( nurl_print `` ) } ( some 0 `a` ) } ( h ) }

// bare arms
@ at_lent_12 b c ? i o → v { ? c ( some 0 `a` ) ( nurl_print `` ) }

@ of_text b c ? i o → v {
    ( at_text_0 c o )
    ( at_text_1 c o )
    ( at_text_2 c o )
    ( at_text_3 c o )
    ( at_text_4 c o )
    ( at_text_5 c o )
    ( at_text_6 c o )
    ( at_text_7 c o )
    ( at_text_8 c o )
    ( at_text_9 c o )
    ( at_text_10 c o )
    ( at_text_11 c o )
    ( at_text_12 c o )
}

// statement
@ at_text_0 b c ? i o → v { ( text `a String on the heap, long enough` ) ( nurl_print `` ) }

// block
@ at_text_1 b c ? i o → v { { ( text `a String on the heap, long enough` ) } }

// blocks
@ at_text_2 b c ? i o → v { { { ( text `a String on the heap, long enough` ) } } ( nurl_print `` ) }

// then
@ at_text_3 b c ? i o → v { ? c { ( text `a String on the heap, long enough` ) } {} }

// else
@ at_text_4 b c ? i o → v { ? c {} { ( text `a String on the heap, long enough` ) } }

// beside
@ at_text_5 b c ? i o → v { ? c { ( text `a String on the heap, long enough` ) } { ( nurl_print `` ) } }

// both
@ at_text_6 b c ? i o → v { ? c { ( text `a String on the heap, long enough` ) } { ( text `a String on the heap, long enough` ) } ( nurl_print `` ) }

// inner
@ at_text_7 b c ? i o → v { ? c { ? ! c {} { ( text `a String on the heap, long enough` ) } } { { ( text `a String on the heap, long enough` ) } } }

// match
@ at_text_8 b c ? i o → v { ?? o { T z → ( text `a String on the heap, long enough` ) F → { ( nurl_print `` ) } } }

// match block
@ at_text_9 b c ? i o → v { ?? o { T z → { { ( text `a String on the heap, long enough` ) } } F → { ( text `a String on the heap, long enough` ) } } }

// loop
@ at_text_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( text `a String on the heap, long enough` ) } { ( nurl_print `` ) } } }

// closure
@ at_text_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( text `a String on the heap, long enough` ) } { ( nurl_print `` ) } ( text `a String on the heap, long enough` ) } ( h ) }

// bare arms
@ at_text_12 b c ? i o → v { ? c ( text `a String on the heap, long enough` ) ( nurl_print `` ) }

@ of_nums b c ? i o → v {
    ( at_nums_0 c o )
    ( at_nums_1 c o )
    ( at_nums_2 c o )
    ( at_nums_3 c o )
    ( at_nums_4 c o )
    ( at_nums_5 c o )
    ( at_nums_6 c o )
    ( at_nums_7 c o )
    ( at_nums_8 c o )
    ( at_nums_9 c o )
    ( at_nums_10 c o )
    ( at_nums_11 c o )
    ( at_nums_12 c o )
}

// statement
@ at_nums_0 b c ? i o → v { ( nums 7 ) ( nurl_print `` ) }

// block
@ at_nums_1 b c ? i o → v { { ( nums 7 ) } }

// blocks
@ at_nums_2 b c ? i o → v { { { ( nums 7 ) } } ( nurl_print `` ) }

// then
@ at_nums_3 b c ? i o → v { ? c { ( nums 7 ) } {} }

// else
@ at_nums_4 b c ? i o → v { ? c {} { ( nums 7 ) } }

// beside
@ at_nums_5 b c ? i o → v { ? c { ( nums 7 ) } { ( nurl_print `` ) } }

// both
@ at_nums_6 b c ? i o → v { ? c { ( nums 7 ) } { ( nums 7 ) } ( nurl_print `` ) }

// inner
@ at_nums_7 b c ? i o → v { ? c { ? ! c {} { ( nums 7 ) } } { { ( nums 7 ) } } }

// match
@ at_nums_8 b c ? i o → v { ?? o { T z → ( nums 7 ) F → { ( nurl_print `` ) } } }

// match block
@ at_nums_9 b c ? i o → v { ?? o { T z → { { ( nums 7 ) } } F → { ( nums 7 ) } } }

// loop
@ at_nums_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( nums 7 ) } { ( nurl_print `` ) } } }

// closure
@ at_nums_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( nums 7 ) } { ( nurl_print `` ) } ( nums 7 ) } ( h ) }

// bare arms
@ at_nums_12 b c ? i o → v { ? c ( nums 7 ) ( nurl_print `` ) }

@ of_maybe b c ? i o → v {
    ( at_maybe_0 c o )
    ( at_maybe_1 c o )
    ( at_maybe_2 c o )
    ( at_maybe_3 c o )
    ( at_maybe_4 c o )
    ( at_maybe_5 c o )
    ( at_maybe_6 c o )
    ( at_maybe_7 c o )
    ( at_maybe_8 c o )
    ( at_maybe_9 c o )
    ( at_maybe_10 c o )
    ( at_maybe_11 c o )
    ( at_maybe_12 c o )
}

// statement
@ at_maybe_0 b c ? i o → v { ( maybe 7 ) ( nurl_print `` ) }

// block
@ at_maybe_1 b c ? i o → v { { ( maybe 7 ) } }

// blocks
@ at_maybe_2 b c ? i o → v { { { ( maybe 7 ) } } ( nurl_print `` ) }

// then
@ at_maybe_3 b c ? i o → v { ? c { ( maybe 7 ) } {} }

// else
@ at_maybe_4 b c ? i o → v { ? c {} { ( maybe 7 ) } }

// beside
@ at_maybe_5 b c ? i o → v { ? c { ( maybe 7 ) } { ( nurl_print `` ) } }

// both
@ at_maybe_6 b c ? i o → v { ? c { ( maybe 7 ) } { ( maybe 7 ) } ( nurl_print `` ) }

// inner
@ at_maybe_7 b c ? i o → v { ? c { ? ! c {} { ( maybe 7 ) } } { { ( maybe 7 ) } } }

// match
@ at_maybe_8 b c ? i o → v { ?? o { T z → ( maybe 7 ) F → { ( nurl_print `` ) } } }

// match block
@ at_maybe_9 b c ? i o → v { ?? o { T z → { { ( maybe 7 ) } } F → { ( maybe 7 ) } } }

// loop
@ at_maybe_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( maybe 7 ) } { ( nurl_print `` ) } } }

// closure
@ at_maybe_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( maybe 7 ) } { ( nurl_print `` ) } ( maybe 7 ) } ( h ) }

// bare arms
@ at_maybe_12 b c ? i o → v { ? c ( maybe 7 ) ( nurl_print `` ) }

@ of_made b c ? i o → v {
    ( at_made_0 c o )
    ( at_made_1 c o )
    ( at_made_2 c o )
    ( at_made_3 c o )
    ( at_made_4 c o )
    ( at_made_5 c o )
    ( at_made_6 c o )
    ( at_made_7 c o )
    ( at_made_8 c o )
    ( at_made_9 c o )
    ( at_made_10 c o )
    ( at_made_11 c o )
    ( at_made_12 c o )
}

// statement
@ at_made_0 b c ? i o → v { ( made 7 ) ( nurl_print `` ) }

// block
@ at_made_1 b c ? i o → v { { ( made 7 ) } }

// blocks
@ at_made_2 b c ? i o → v { { { ( made 7 ) } } ( nurl_print `` ) }

// then
@ at_made_3 b c ? i o → v { ? c { ( made 7 ) } {} }

// else
@ at_made_4 b c ? i o → v { ? c {} { ( made 7 ) } }

// beside
@ at_made_5 b c ? i o → v { ? c { ( made 7 ) } { ( nurl_print `` ) } }

// both
@ at_made_6 b c ? i o → v { ? c { ( made 7 ) } { ( made 7 ) } ( nurl_print `` ) }

// inner
@ at_made_7 b c ? i o → v { ? c { ? ! c {} { ( made 7 ) } } { { ( made 7 ) } } }

// match
@ at_made_8 b c ? i o → v { ?? o { T z → ( made 7 ) F → { ( nurl_print `` ) } } }

// match block
@ at_made_9 b c ? i o → v { ?? o { T z → { { ( made 7 ) } } F → { ( made 7 ) } } }

// loop
@ at_made_10 b c ? i o → v { : ~ i k 0 ~ < k 2 { = k + k 1 ? == k 1 { ( made 7 ) } { ( nurl_print `` ) } } }

// closure
@ at_made_11 b c ? i o → v { : ( @ v ) h \ → v { ? c { ( made 7 ) } { ( nurl_print `` ) } ( made 7 ) } ( h ) }

// bare arms
@ at_made_12 b c ? i o → v { ? c ( made 7 ) ( nurl_print `` ) }

@ runs s label ( @ v b ? i ) f → v {
    ( f T @ ?i { T 4 } )
    : i before ( live )
    : ~ i k 0
    ~ < k 3 { ( f T @ ?i { T 4 } ) ( f F @ ?i { F } ) = k + k 1 }
    : i after ( live )
    ( nurl_print label ) ( nurl_print ` live: ` ) ( nurl_println_int - after before )
}

// The other way round: the value that a function falls off with, out of a
// block inside an arm. It is the caller's, and what the block bound to make it
// is not released under it.
@ falls b c ? i o → String {
    ? c {
        ? > ?? o { T z → z F → 0 } 3 { { : String a ( text `bound in a block of an arm` ) a } } { { ( text `made in a block of an arm` ) } }
    } {
        { { : String a ( text `bound deeper` ) : String b2 a b2 } }
    }
}

@ falls_match b c ? i o → String {
    ?? o {
        T z → { ? c { { : String a ( text `bound in a matched arm` ) a } } { ( text `made in a matched arm` ) } }
        F → { { ( text `made in the other arm` ) } }
    }
}

@ taken b c ? i o → v {
    : String a ( falls c o )
    : String m ( falls_match c o )
    ( nurl_print ? > + ( string_len a ) ( string_len m ) 20 `.` `?` )
}

@ main → i {
    ( runs `raw` \ b c ? i o → v { ( of_raw c o ) } )
    ( runs `some` \ b c ? i o → v { ( of_some c o ) } )
    ( runs `lent` \ b c ? i o → v { ( of_lent c o ) } )
    ( runs `text` \ b c ? i o → v { ( of_text c o ) } )
    ( runs `nums` \ b c ? i o → v { ( of_nums c o ) } )
    ( runs `maybe` \ b c ? i o → v { ( of_maybe c o ) } )
    ( runs `made` \ b c ? i o → v { ( of_made c o ) } )
    ( runs `taken` \ b c ? i o → v { ( taken c o ) } )
    ( nurl_println ( string_data ( falls T @ ?i { T 4 } ) ) )
    ( nurl_println ( string_data ( falls T @ ?i { F } ) ) )
    ( nurl_println ( string_data ( falls F @ ?i { F } ) ) )
    ( nurl_println ( string_data ( falls_match T @ ?i { T 4 } ) ) )
    ( nurl_println ( string_data ( falls_match F @ ?i { T 4 } ) ) )
    ( nurl_println ( string_data ( falls_match F @ ?i { F } ) ) )
    ^ 0
}
