// A name of the program's is no block and no value of the generated code
// (`entry`, `r1`, `arm_2`) and no symbol of the C library (`environ`), and a
// binding that holds a closure hides a function of the runtime (AGORA-1552).
$ `stdlib/core/string.nu`

: i malloc 4

: ~ i environ 5

@ blocks i entry i r1 i arm_2 i next_3 i match_end_1 i then_7 → i {
    : i z ?? entry { 1 → arm_2 2 → next_3 _ → r1 }
    ? == z arm_2 { ^ + then_7 match_end_1 } { ^ z }
}

@ places inout i entry inout i r3 → v { = entry + entry r3 = r3 * r3 2 }

@ main__closure_0 i a → i { ^ * a 1000 }

@ main → i {
    ( nurl_println_int ( blocks 1 2 3 4 5 6 ) )
    ( nurl_println_int ( blocks 7 2 3 4 5 6 ) )
    : ~ i a 3
    : ~ i b 2
    ( places a b )
    ( nurl_println_int + * a 10 b )
    = environ + environ malloc
    ( nurl_println_int environ )
    : ( @ i s ) nurl_str_len \ s r2 → i { ^ 77 }
    : ( @ i i ) strlen \ i entry → i { ^ + entry 1 }
    ( nurl_println_int + ( nurl_str_len `abc` ) ( strlen 1 ) )
    : ( @ i i ) k \ i q → i { ^ + q a }
    ( nurl_println_int + ( k 1 ) ( main__closure_0 1 ) )
    : String t ( string_from `text` )
    ( nurl_println_int ( string_len t ) )
    ^ 0
}
