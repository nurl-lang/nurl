// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `q` reads the option inside `o`, a type of its own. A new value of `o`
// frees the old one under `q`.
// map: §2.10, §7.6 | A2 | runs-clean | - | a replaced value goes to the payload binding that holds it, told by that binding's own type
$ `stdlib/core/string.nu`

@ mk i k → ?String { ^ @ ?String { T ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int k ) ) ) } }

@ f b c → i {
    : ~ ?? String o @ ?? String { T ( mk 1 ) }
    : ~ i n 0
    ?? o {
        T q → {
            ? c { = o @ ?? String { T ( mk 22 ) } } { = o @ ?? String { F } }
            = n ?? q { T s → ( string_len s ) F → 0 }
        }
        F → {}
    }
    ^ n
}

@ main → i {
    ? != + ( f T ) ( f F ) 64 { ( nurl_eprintln `probe check failed: the inner option does not hold what it held` ) } {}
    ^ 0
}
