// A match whose default holds a match of its own and runs for several
// variants (AGORA-1339): it runs once, after the chain, where a flag the
// chain sets says so, so the defaults inside it are walked once, not once
// per place. A closure built inside a guarded arm has guards of its own:
// each builder's guards are its own (nurlc's core_fn_begin).

: | Dir {
    N
    E
    S
    W
}

@ inner Dir d → i {
    ?? d {
        N → { ^ 1 }
        _ → { ^ 2 }
    }
}

@ outer Dir d Dir e i k → i {
    ?? d {
        N → { ^ 10 }
        _ → {
            : ~ i r 0
            ?? e {
                E → { = r 3 }
                _ → { = r ( inner e ) }
            }
            ^ + r k
        }
    }
}

@ pick Dir d i k → i {
    ?? d {
        N ? > k 0 → {
            : ( @ i Dir i ) f \ Dir q i x → i {
                ?? q {
                    E ? > x 1 → { ^ x }
                    _ → { ^ 0 }
                }
            }
            ^ ( f @ Dir { E } k )
        }
        _ → { ^ 0 }
    }
}

@ main → i {
    : i a ( outer @ Dir { S } @ Dir { W } 4 )
    : i b ( pick @ Dir { N } 2 )
    ( nurl_println_int + a b )
    ^ 0
}
