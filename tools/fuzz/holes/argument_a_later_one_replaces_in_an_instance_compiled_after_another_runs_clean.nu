// argument_a_later_one_replaces_in_an_instance_compiled_after_another_runs_clean: AGORA-1932 — `( eat x ( put x 5 ) )` in a generic function, its instance compiled after another's. The compiler remembered that nothing in a stretch of the first instance's text can leave or replace, and told the texts apart by the address of their lexers, which the second one's had again: `x` was read before `put` released what it held.
// map: §7.6 | A2 | runs-clean | - | AGORA-1932: a name is read when the call runs, in every instance of a generic
$ `stdlib/core/string.nu`

@ st i n → String { ^ ( string_from ? == n 1 `a text long enough for the heap` `another text that is long enough` ) }

@ eat sink String a i m → i { ^ + ( string_len a ) m }

@ put inout String a i m → i { = a ( st m ) ^ m }

@ look String a i b i c String d → i { ^ + ( string_len a ) b }

@ quiet [A] A z → i {
    : String p ( st 1 )
    ^ ( look p 1 2 p )
}

@ late [A] A z → i {
    : ~ String x ( st 1 )
    ^ ( eat x ( put x 5 ) )
}

@ main → i {
    ( nurl_println_int ( quiet [i] 1 ) )
    ( nurl_println_int ( late [i] 1 ) )
    ( nurl_println_int ( quiet [b] T ) )
    ( nurl_println_int ( late [b] T ) )
    ^ 0
}
