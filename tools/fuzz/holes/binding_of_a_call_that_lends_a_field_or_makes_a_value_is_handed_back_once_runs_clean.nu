// Copyright (c) 2026 The NURL Project Developers
// SPDX-License-Identifier: MIT OR Apache-2.0
// `pick` lends its parameter's field on one path and makes a value on the
// other. A binding of its result handed back was copied, and the copy
// released once more by the binding on the runs that had made it.
// map: §7.6 | A3 | runs-clean | - | a value of its own leaves with the return
$ `stdlib/core/string.nu`

: H { String f i n }

@ mk → String { ^ ( string_from `a text of its own, long enough` ) }

@ pick H h b c → String { ^ ? c . h f ( mk ) }

@ p b c → String {
    : H b @ H { ( mk ) 1 }
    : String w ( pick b c )
    ^ w
}

@ main → i {
    ? != + ( string_len ( p T ) ) ( string_len ( p F ) ) 60 { ( nurl_eprintln `probe check failed: the value handed back is another` ) } {}
    ^ 0
}
