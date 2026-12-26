// name_of_what_a_call_lent_after_its_owner_changed_runs_clean: a name of what a call lent, given away, stored or read after the owner was given another value, on every run or on some.
// Guard for AGORA-1892: the name held the old value, and nothing told who releases it: `: B x @ B { k 1 }` leaked it, and a second name given to a sink where the `=` ran on some runs only read freed memory.
// map: §7.6 | A2 | runs-clean | - | a name of what a call lent owns the old value once its owner is given another, on the runs where it was: moved, stored, copied and read, each value is released once
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: B { String t i n }

@ id String p → String { ^ p }

@ mk i n → String { : ~ String s ( string_from `a string long enough for the heap ` ) ( string_push_int s n ) ^ s }

@ mo i n → ?String { ^ @ ?String { T ( mk n ) } }

@ eat sink String x → i { ^ ( string_len x ) }

@ rd ? String x → i { ^ ?? x { T t → ( string_len t ) F → 0 } }

@ eato sink ? String x → i { ^ ( rd x ) }

@ f_a8 String a ? String o b c → i { : ~ ? String v ( mo 3 ) = v o : ?String z v : ( Vec ? String ) k ( vec_new [? String] ) ( vec_push [? String] k z ) ^ + ( vec_len [? String] k ) ( rd o ) }

@ g_a8 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_a8 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b1 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : B x @ B { k 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_b1 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b1 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b2 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ^ + ( eat j ) ( string_len s ) }

@ g_b2 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b2 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b3 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) ^ + ( eat k ) ( string_len s ) }

@ g_b3 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b3 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b4 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) ^ + ( string_len k ) ( string_len s ) }

@ g_b4 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b4 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b5 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : String j k ^ + ( eat j ) ( string_len s ) }

@ g_b5 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b5 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b6 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} ^ + ( eat k ) ( string_len s ) }

@ g_b6 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b6 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b7 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : B x @ B { k 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_b7 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b7 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_b9 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k s = s ( mk 22 ) : B x @ B { k 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_b9 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_b9 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_c1 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v k ) ^ + ( vec_len [String] v ) ( string_len s ) }

@ g_c1 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_c1 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_c2 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : ~ String z ( mk 4 ) = z k ^ + ( string_len z ) ( string_len s ) }

@ g_c2 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_c2 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_c3 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ^ + ( string_len j ) ( string_len s ) }

@ g_c3 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_c3 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_c4 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : ?String x @ ?String { T k } ^ + ( rd x ) ( string_len s ) }

@ g_c4 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_c4 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d1 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) : String j k ^ + ( eat j ) ( string_len s ) }

@ g_d1 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d1 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d3 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ^ ( eat j ) }

@ g_d3 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d3 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d5 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k : ( Vec String ) v ( vec_new [String] ) ( vec_push [String] v j ) ^ + ( vec_len [String] v ) ( string_len s ) }

@ g_d5 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d5 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d6 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k : B x @ B { j 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_d6 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d6 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d7 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ( string_push_int s 5 ) ^ + ( string_len j ) ( string_len s ) }

@ g_d7 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d7 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d8 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) : B x @ B { k 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_d8 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d8 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_d9 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : ?String x @ ?String { T k } ^ + ( rd x ) ( string_len s ) }

@ g_d9 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_d9 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_e1 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) ^ + ( string_len . @ B { k 1 } t ) ( string_len s ) }

@ g_e1 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_e1 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_e2 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : String j k ^ + ( eat { j } ) ( string_len s ) }

@ g_e2 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_e2 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_e3 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) ? c { = s ( mk 22 ) } {} : ~ String j ( mk 3 ) = j k ^ + ( eat j ) ( string_len s ) }

@ g_e3 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_e3 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_e4 String a ? String o b c → i { : ~ String s ( mk 1 ) : String k ( id s ) = s ( mk 22 ) : B x @ B { ( id k ) 1 } ^ + ( string_len . x t ) ( string_len s ) }

@ g_e4 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_e4 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ f_e6 String a ? String o b c → i { : ~ ? String s ( mo 1 ) : ?String k s = s ( mo 22 ) ^ + ( eato k ) ( rd s ) }

@ g_e6 b c → i { : String a ( mk 1 ) : ?String o ( mo 2 ) : i r ( f_e6 a o c ) ^ + r + ( string_len a ) ( rd o ) }

@ main → i {
    ( nurl_println_int + ( g_a8 T ) ( g_a8 F ) )
    ( nurl_println_int + ( g_b1 T ) ( g_b1 F ) )
    ( nurl_println_int + ( g_b2 T ) ( g_b2 F ) )
    ( nurl_println_int + ( g_b3 T ) ( g_b3 F ) )
    ( nurl_println_int + ( g_b4 T ) ( g_b4 F ) )
    ( nurl_println_int + ( g_b5 T ) ( g_b5 F ) )
    ( nurl_println_int + ( g_b6 T ) ( g_b6 F ) )
    ( nurl_println_int + ( g_b7 T ) ( g_b7 F ) )
    ( nurl_println_int + ( g_b9 T ) ( g_b9 F ) )
    ( nurl_println_int + ( g_c1 T ) ( g_c1 F ) )
    ( nurl_println_int + ( g_c2 T ) ( g_c2 F ) )
    ( nurl_println_int + ( g_c3 T ) ( g_c3 F ) )
    ( nurl_println_int + ( g_c4 T ) ( g_c4 F ) )
    ( nurl_println_int + ( g_d1 T ) ( g_d1 F ) )
    ( nurl_println_int + ( g_d3 T ) ( g_d3 F ) )
    ( nurl_println_int + ( g_d5 T ) ( g_d5 F ) )
    ( nurl_println_int + ( g_d6 T ) ( g_d6 F ) )
    ( nurl_println_int + ( g_d7 T ) ( g_d7 F ) )
    ( nurl_println_int + ( g_d8 T ) ( g_d8 F ) )
    ( nurl_println_int + ( g_d9 T ) ( g_d9 F ) )
    ( nurl_println_int + ( g_e1 T ) ( g_e1 F ) )
    ( nurl_println_int + ( g_e2 T ) ( g_e2 F ) )
    ( nurl_println_int + ( g_e3 T ) ( g_e3 F ) )
    ( nurl_println_int + ( g_e4 T ) ( g_e4 F ) )
    ( nurl_println_int + ( g_e6 T ) ( g_e6 F ) )
    ^ 0
}
