// field_of_a_call_s_result_kept_when_a_destructor_panics: AGORA-1475: a field read out of a call's result (`. ( mk ) f`), and another field's destructor panics
// The fields after that one are dropped on the unwind, and the field just read too: nothing owned it yet. Prints, for each, how many values are left (LeakSanitizer sees the texts).
$ `stdlib/core/string.nu`
$ `stdlib/std/panic.nu`

: ~ i g_left 0

: P { i n }

% Drop P { @ drop P h → v { = g_left - g_left 1 ? == . h n 1 { ( panic `boom` ) } {} } }

@ mkp i n → P { = g_left + g_left 1 ^ @ P { n } }

: H { i n String t }

% Drop H { @ drop H h → v { = g_left - g_left 1 } }

@ mkh i n → H { = g_left + g_left 1 ^ @ H { n ( string_from `some text on the heap` ) } }

: B { P a H f P c String s P d H e }

@ mk i a i c i d → B { ^ @ B { ( mkp a ) ( mkh 2 ) ( mkp c ) ( string_from `another text on the heap` ) ( mkp d ) ( mkh 3 ) } }

@ field i a i c i d → v { : H x . ( mk a c d ) f ( nurl_println_int . x n ) }

@ text i a i c i d → v { : String x . ( mk a c d ) s ( nurl_println_int ( string_len x ) ) }

@ run i a i c i d → v {
    : !v PanicInfo f ( recover \ → v { ( field a c d ) } )
    ( nurl_print `field: left ` ) ( nurl_println_int g_left ) = g_left 0
    : !v PanicInfo t ( recover \ → v { ( text a c d ) } )
    ( nurl_print `text: left ` ) ( nurl_println_int g_left ) = g_left 0
}

@ main → i { ( run 0 0 0 ) ( run 1 0 0 ) ( run 0 1 0 ) ( run 0 0 1 ) ^ 0 }
