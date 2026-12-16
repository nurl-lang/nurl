// (AGORA-1187) A match on a number against integer literals, then `_`:
// the model does not track the number, so its arms nest in a chain of
// choices (`.ite .any`), each literal's in order, the default the last.

$ `stdlib/core/vec.nu`
// each arm hands back a number
@ tone i n → i {
    ?? n {
        0 → ^ 262 1 → ^ 294 -1 → ^ 247
        _ → ^ 440
    }
}

// arms that change a Vec, one leaving the loop early
@ tally ( Vec i ) v i k → i {
    : ~ i s 0
    : ~ i j 0
    ~ < j k {
        ?? % j 3 {
            0 → { ( vec_push [i] v j ) }
            1 → { = s + s 1 }
            _ → { ? > j 7 { ^ s } {} }
        }
        = j + j 1
    }
    ^ s
}

@ main → i {
    : ~ ( Vec i ) v ( vec_new [i] )
    ( nurl_println_int ( tone 1 ) )
    ( nurl_println_int ( tally v 10 ) )
    ( nurl_println_int ( vec_len [i] v ) )
    ^ 0
}
