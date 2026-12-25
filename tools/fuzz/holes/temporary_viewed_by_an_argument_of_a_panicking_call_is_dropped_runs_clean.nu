// temporary_viewed_by_an_argument_of_a_panicking_call_is_dropped_runs_clean:
// AGORA-1867: `( boom ( string_data ( mk k ) ) )`: the String made for
// `string_data` lives until `boom` is done, as the text views it.
// Closed: the call that takes it over journals it, as the call that made it
// did for its own run (mem_journal_deferred).
// main 6ba8faeee: LeakSanitizer reported the String of each panicking call.
// map: §7.2 | A2 | runs-clean | - | a temporary an argument views, the outer callee panics: journaled for the inner call only — leak
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/panic.nu`

@ mk i k → String { ^ ( string_from ( nurl_str_cat `a text long enough for the heap ` ( nurl_str_int k ) ) ) }

@ nums i k → ( Vec i ) { : ( Vec i ) v ( vec_new [i] ) ( vec_push [i] v k ) ^ v }

@ boom s a → i { ? > ( nurl_str_len a ) 3 { ( panic `no` ) } {} ^ 1 }

@ made s a → String { ? > ( nurl_str_len a ) 3 { ( panic `no` ) } {} ^ ( string_from a ) }

@ two s a i k → i { ^ + k ( nurl_str_len a ) }

@ late i k → i { ? > k 0 { ( panic `later` ) } {} ^ k }

@ sum ( Slice i ) x → i { ? > ( slice_len [i] x ) 0 { ( panic `no` ) } {} ^ 0 }

@ pick b c s a s b2 → s { ^ ? c a b2 }

% Say { @ say Self x s t → i }

: Dog { i n }

% Say Dog { @ say Dog x s t → i { ? > ( nurl_str_len t ) 3 { ( panic `woof` ) } {} ^ . x n } }

@ run ( @ i ) f → v {
    : !v PanicInfo r ( recover \ → v { ( nurl_println_int ( f ) ) } )
    ( nurl_println ?? r { T _ → `ran` F _ → `caught` } )
}

@ main → i {
    ( run \ → i { ^ ( boom ( string_data ( mk 1 ) ) ) } )
    ( run \ → i { ^ ( string_len ( made ( string_data ( mk 2 ) ) ) ) } )
    ( run \ → i { ^ ( two ( string_data ( mk 3 ) ) ( late 1 ) ) } )
    ( run \ → i { ^ ( sum ( slice_from_vec [i] ( nums 4 ) ) ) } )
    ( run \ → i { ^ ( boom ( pick T ( string_data ( mk 5 ) ) ( string_data ( mk 6 ) ) ) ) } )
    ( run \ → i { ^ ( say @ Dog { 7 } ( string_data ( mk 7 ) ) ) } )
    ( run \ → i { : ( @ i s ) g \ s t → i { ^ ( boom t ) } ^ ( g ( string_data ( mk 8 ) ) ) } )
    ( run \ → i { ^ ( boom ( nurl_str_cat ( string_data ( mk 9 ) ) `, and more` ) ) } )
    // …and where no panic comes, dropped once
    ( run \ → i { ^ ( two ( string_data ( mk 10 ) ) ( late 0 ) ) } )
    ^ 0
}
