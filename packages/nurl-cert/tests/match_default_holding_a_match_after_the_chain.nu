// A data enum's match whose default holds a match of its own and runs for
// several variants (AGORA-1346): `pick`'s default, a match on an option,
// runs where `Rect`'s guarded arm fails and for `Label` and `Pt`. The
// certifier walks it once, after the chain of the variants' arms, in a
// block every variant whose arms may all fail leaves to it, so a function
// ending in such a match keeps its result on every path. `steps` has the
// same match inside a loop, its arms ending in `break` and `continue`,
// which leave the match's blocks as well as the loop's: every function
// proved. `Sh` owns a String in one variant, so its match is a test of
// the tag down a chain (an enum of numbers alone is a choice among its
// arms, which needs no default after it).
$ `stdlib/core/string.nu`

: | Sh {
    Label String
    Rect i
    Pt
}

: | Msg {
    Text i
    Code i
    Quit
}

@ pick Sh s ? i o → i {
    ?? s {
        Rect n ? > n 10 → { ^ 100 }
        _ → {
            ?? o {
                T v → { ^ v }
                F → { ^ 0 }
            }
        }
    }
}

@ steps Sh s Msg g i n → i {
    : ~ i t 0
    : ~ i k 0
    ~ < k n {
        = k + k 1
        ?? s {
            Rect m ? > m 10 → { break }
            _ → {
                ?? g {
                    Code c → {
                        = t + t c
                        continue
                    }
                    _ → { = t + t 1 }
                }
            }
        }
        = t + t 2
    }
    ^ t
}

@ main → i {
    : ~ i t 0
    = t + t ( pick @ Sh { Rect 11 } @ ?i { T 5 } )
    = t + t ( pick @ Sh { Rect 3 } @ ?i { T 5 } )
    = t + t ( pick @ Sh { Pt } @ ?i { F } )
    = t + t ( steps @ Sh { Pt } @ Msg { Code 4 } 3 )
    = t + t ( steps @ Sh { Pt } @ Msg { Quit } 3 )
    = t + t ( steps @ Sh { Rect 20 } @ Msg { Quit } 3 )
    : Sh l @ Sh { Label ( string_from `x` ) }
    = t + t ( pick l @ ?i { T 7 } )
    ( nurl_println_int t )
    ^ 0
}
