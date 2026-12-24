// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// The arm that names `a` takes it out of `l`, so the caller owns what it gets;
// the value the arm did not select ends here.
// map: §2.2 | A2 | runs-clean | - | an arm of a returned join selects the payload of a local option, of a type with no copy (AGORA-1748)
$ `stdlib/core/string.nu`

: ~ i ended 0

: N { i n String t }

% Drop N { @ drop sink N x → v { = ended + * ended 10 . x n } }

@ mk i n → N { ^ @ N { n ( string_from `a text of its own, long enough` ) } }

@ some i n → ?N { ^ @ ?N { T ( mk n ) } }

@ want i got i n s what → v {
    ? != got n { ( nurl_eprintln ( nurl_str_cat4 `probe check failed: ` what ` gave ` ( nurl_str_int got ) ) ) } {}
}

@ or_local b c → N {
    : N y ( mk 1 )
    : ?N l ( some 2 )
    ?? l { T a → { ^ ? c a y } F → {} }
    ^ ( mk 3 )
}

@ or_payload b c → N {
    : ?N l ( some 4 )
    : ?N m ( some 5 )
    ?? l { T a → { ?? m { T b → { ^ ? c a b } F → {} } } F → {} }
    ^ ( mk 6 )
}

@ main → i {
    { : N r ( or_local T ) ( want . r n 2 `the payload` ) ( want ended 1 `the local's end` ) }
    ( want ended 12 `the payload's end` )
    = ended 0
    { : N r ( or_local F ) ( want . r n 1 `the local` ) ( want ended 2 `the option's end` ) }
    = ended 0
    { : N r ( or_payload T ) ( want . r n 4 `the first` ) ( want ended 5 `the second's end` ) }
    = ended 0
    { : N r ( or_payload F ) ( want . r n 5 `the second` ) ( want ended 4 `the first's end` ) }
    ^ 0
}
