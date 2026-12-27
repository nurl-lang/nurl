// binding_spelling_compiler_table_key_runs_clean: local bindings named `__user_drops__`, `__owned_strings__`, `n__ptr`, and `__mtmp0` must not overwrite compiler metadata or skip destructors.
// Closed: the lexer marks identifiers that spell any compiler symbol-table key with a trailing `.` so user names never collide with compiler metadata in `syms`.
// map: §1 | A1 | runs-clean | - | binding spelling a compiler table key (`__user_drops__`, `n__ptr`) runs destructors and compiles cleanly
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: ~ i g_dropped 0

: Bomb { String s i id }

% Drop Bomb {
    @ drop Bomb self → v {
        = g_dropped + g_dropped . self id
    }
}

@ f i n → i {
    : i n__ptr 5
    : i __mtmp0 7
    ^ + + n n__ptr __mtmp0
}

@ main → i {
    {
        : Bomb b @ Bomb { ( string_from `a long enough heap string for bomb` ) 10 }
        : String st ( string_from `a long enough heap string for owned_strings` )
        : i __user_drops__ 1
        : i __owned_strings__ 2
        : i r + + ( f 3 ) __user_drops__ __owned_strings__
        ? != r 18 { ( nurl_eprintln `probe check failed: wrong arithmetic result` ) ^ 1 } {}
        ? != ( string_len st ) 43 { ( nurl_eprintln `probe check failed: wrong string len` ) ^ 1 } {}
    }
    ? != g_dropped 10 { ( nurl_eprintln `probe check failed: Bomb destructor did not run` ) ^ 1 } {}
    ^ 0
}
