// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `keep` reads the field; the store gives the field a new value and `keep` the
// old one. Handed on, `keep` takes that along and leaves the new value where it
// is, for a value that no pointer tells apart too.
// map: §7.6 | A2 | runs-clean | - | a field is emptied for a reader handed on only where it still holds the reader's value (AGORA-1488)
$ `stdlib/core/string.nu`

: ~ i made 0
: ~ i ended 0
: ~ i twice 0
: ~ i seen 0

: N { i n }

% Drop N { @ drop sink N x → v {
        : i bit << 1 . x n
        ? != 0 & seen bit { = twice + twice 1 } {}
        = seen | seen bit
        = ended + ended 1
    } }

: H { ? N a ! N String b N c }

@ mk → N { = made + made 1 ^ @ N { made } }

@ eat_a sink ? N x → i { ^ ?? x { T y → . y n F → 0 } }

@ eat_b sink ! N String x → i { ^ ?? x { T y → . y n F e → 0 } }

@ eat_c sink N x → i { ^ . x n }

@ replaced → i {
    : ~ H h @ H { @ ?N { T ( mk ) } @ !N String { T ( mk ) } ( mk ) }
    : ?N a . h a
    : !N String b . h b
    : N c . h c
    = . h a @ ?N { T ( mk ) }
    = . h b @ !N String { T ( mk ) }
    = . h c ( mk )
    ^ + + ( eat_a a ) ( eat_b b ) ( eat_c c )
}

@ main → i {
    ? != ( replaced ) 6 { ( nurl_eprintln `probe check failed: 6 expected` ) } {}
    ? | != made ended != twice 0 { ( nurl_eprintln ( nurl_str_cat `probe check failed: made 6, ended ` ( nurl_str_int ended ) ) ) } {}
    ^ 0
}
