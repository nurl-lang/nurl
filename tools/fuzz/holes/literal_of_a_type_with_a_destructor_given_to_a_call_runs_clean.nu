// literal_of_a_type_with_a_destructor_given_to_a_call_runs_clean: a literal whose type, or a part of it, has a destructor, written where a call takes it, handed back, bound or read
// The destructor ran twice, or never: the literal and its parts were each other's owners
// map: §7.6 | A2 | runs-clean | - | AGORA-2274: a literal of a type with a destructor owns what it is given, a name's value too
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// Each value is known by its number, and the literal by what it has: one bit each.
: ~ i g_gone 0
: ~ i g_twice 0
: ~ i g_bad 0

@ over i b → v { ? | == b 0 != 0 & g_gone b { = g_twice + g_twice 1 } {} = g_gone | g_gone b }

@ settle s name i made → v {
    ? | != g_twice 0 != g_gone made { ( nurl_eprintln ( nurl_str_cat `released twice, or never: ` name ) ) = g_bad 1 } {}
    = g_gone 0
    = g_twice 0
}

: H { i n }
: HS { i n String s }
: B { H f }
: B2 { H f H g }
: BI { H f i z }
: BB { B b }
: BS { HS f }
: OH { ? H o i z }
: | EH { Eh H Eb B En }
: EO { EH e i z }
: U { i n B b }

% Drop H { @ drop H h → v { ( over << 1 . h n ) } }

% Drop HS { @ drop HS h → v { ( over << 1 . h n ) } }

: UH { H h i n }
: BUH { UH u }
: BB2 { B2 b }

% Drop UH { @ drop UH h → v { ( over << 1 . h n ) } }

% Drop U { @ drop U h → v { ( over << 1 . h n ) } }

@ mk i n → H { ^ @ H { n } }

@ see [A] A x → i { ^ 1 }

@ id [A] A x → A { ^ x }

@ eat [A] sink A x → i { ^ 1 }
// Lu/see
@ c1 i q → v { : H l ( mk 5 ) ( see [U] @ U { 7 @ B { l } } ) }
// Lu/id
@ c2 i q → v { : H l ( mk 5 ) ( id [U] @ U { 7 @ B { l } } ) }
// Lu/idsee
@ c3 i q → v { : H l ( mk 5 ) ( see [U] ( id [U] @ U { 7 @ B { l } } ) ) }
// Lu/eat
@ c4 i q → v { : H l ( mk 5 ) ( eat [U] @ U { 7 @ B { l } } ) }
// Lu/bind
@ c5 i q → v { : H l ( mk 5 ) { : U y @ U { 7 @ B { l } } } }
// Lu/bindid
@ c6 i q → v { : H l ( mk 5 ) { : U y ( id [U] @ U { 7 @ B { l } } ) } }
// Lu2/see
@ c7 i q → v { : H l ( mk 5 ) ( see [UH] @ UH { l 9 } ) }
// Lu2/id
@ c8 i q → v { : H l ( mk 5 ) ( id [UH] @ UH { l 9 } ) }
// Lu2/idsee
@ c9 i q → v { : H l ( mk 5 ) ( see [UH] ( id [UH] @ UH { l 9 } ) ) }
// Lu2/eat
@ c10 i q → v { : H l ( mk 5 ) ( eat [UH] @ UH { l 9 } ) }
// Lu2/bind
@ c11 i q → v { : H l ( mk 5 ) { : UH y @ UH { l 9 } } }
// Lu2/bindid
@ c12 i q → v { : H l ( mk 5 ) { : UH y ( id [UH] @ UH { l 9 } ) } }
// Lbu/see
@ c13 i q → v { : H l ( mk 5 ) ( see [BUH] @ BUH { @ UH { l 9 } } ) }
// Lbu/id
@ c14 i q → v { : H l ( mk 5 ) ( id [BUH] @ BUH { @ UH { l 9 } } ) }
// Lbu/idsee
@ c15 i q → v { : H l ( mk 5 ) ( see [BUH] ( id [BUH] @ BUH { @ UH { l 9 } } ) ) }
// Lbu/eat
@ c16 i q → v { : H l ( mk 5 ) ( eat [BUH] @ BUH { @ UH { l 9 } } ) }
// Lbu/bind
@ c17 i q → v { : H l ( mk 5 ) { : BUH y @ BUH { @ UH { l 9 } } } }
// Lbu/bindid
@ c18 i q → v { : H l ( mk 5 ) { : BUH y ( id [BUH] @ BUH { @ UH { l 9 } } ) } }
// Lbl/see
@ c19 i q → v { : H l ( mk 5 ) ( see [B] @ B { l } ) }
// Lbl/id
@ c20 i q → v { : H l ( mk 5 ) ( id [B] @ B { l } ) }
// Lbl/idsee
@ c21 i q → v { : H l ( mk 5 ) ( see [B] ( id [B] @ B { l } ) ) }
// Lbl/eat
@ c22 i q → v { : H l ( mk 5 ) ( eat [B] @ B { l } ) }
// Lbl/bind
@ c23 i q → v { : H l ( mk 5 ) { : B y @ B { l } } }
// Lbl/bindid
@ c24 i q → v { : H l ( mk 5 ) { : B y ( id [B] @ B { l } ) } }
// Lbbl/see
@ c25 i q → v { : H l ( mk 5 ) ( see [BB] @ BB { @ B { l } } ) }
// Lbbl/id
@ c26 i q → v { : H l ( mk 5 ) ( id [BB] @ BB { @ B { l } } ) }
// Lbbl/idsee
@ c27 i q → v { : H l ( mk 5 ) ( see [BB] ( id [BB] @ BB { @ B { l } } ) ) }
// Lbbl/eat
@ c28 i q → v { : H l ( mk 5 ) ( eat [BB] @ BB { @ B { l } } ) }
// Lbbl/bind
@ c29 i q → v { : H l ( mk 5 ) { : BB y @ BB { @ B { l } } } }
// Lbbl/bindid
@ c30 i q → v { : H l ( mk 5 ) { : BB y ( id [BB] @ BB { @ B { l } } ) } }
// Lb2l/see
@ c31 i q → v { : H l ( mk 5 ) ( see [B2] @ B2 { l @ H { 6 } } ) }
// Lb2l/id
@ c32 i q → v { : H l ( mk 5 ) ( id [B2] @ B2 { l @ H { 6 } } ) }
// Lb2l/idsee
@ c33 i q → v { : H l ( mk 5 ) ( see [B2] ( id [B2] @ B2 { l @ H { 6 } } ) ) }
// Lb2l/eat
@ c34 i q → v { : H l ( mk 5 ) ( eat [B2] @ B2 { l @ H { 6 } } ) }
// Lb2l/bind
@ c35 i q → v { : H l ( mk 5 ) { : B2 y @ B2 { l @ H { 6 } } } }
// Lb2l/bindid
@ c36 i q → v { : H l ( mk 5 ) { : B2 y ( id [B2] @ B2 { l @ H { 6 } } ) } }
// Lb2r/see
@ c37 i q → v { : H l ( mk 5 ) ( see [B2] @ B2 { @ H { 6 } l } ) }
// Lb2r/id
@ c38 i q → v { : H l ( mk 5 ) ( id [B2] @ B2 { @ H { 6 } l } ) }
// Lb2r/idsee
@ c39 i q → v { : H l ( mk 5 ) ( see [B2] ( id [B2] @ B2 { @ H { 6 } l } ) ) }
// Lb2r/eat
@ c40 i q → v { : H l ( mk 5 ) ( eat [B2] @ B2 { @ H { 6 } l } ) }
// Lb2r/bind
@ c41 i q → v { : H l ( mk 5 ) { : B2 y @ B2 { @ H { 6 } l } } }
// Lb2r/bindid
@ c42 i q → v { : H l ( mk 5 ) { : B2 y ( id [B2] @ B2 { @ H { 6 } l } ) } }
// Lbb2/see
@ c43 i q → v { : H l ( mk 5 ) ( see [BB2] @ BB2 { @ B2 { @ H { 6 } l } } ) }
// Lbb2/id
@ c44 i q → v { : H l ( mk 5 ) ( id [BB2] @ BB2 { @ B2 { @ H { 6 } l } } ) }
// Lbb2/idsee
@ c45 i q → v { : H l ( mk 5 ) ( see [BB2] ( id [BB2] @ BB2 { @ B2 { @ H { 6 } l } } ) ) }
// Lbb2/eat
@ c46 i q → v { : H l ( mk 5 ) ( eat [BB2] @ BB2 { @ B2 { @ H { 6 } l } } ) }
// Lbb2/bind
@ c47 i q → v { : H l ( mk 5 ) { : BB2 y @ BB2 { @ B2 { @ H { 6 } l } } } }
// Lbb2/bindid
@ c48 i q → v { : H l ( mk 5 ) { : BB2 y ( id [BB2] @ BB2 { @ B2 { @ H { 6 } l } } ) } }
// H/see
@ c49 i q → v { ( see [H] @ H { 5 } ) }
// H/id
@ c50 i q → v { ( id [H] @ H { 5 } ) }
// H/idsee
@ c51 i q → v { ( see [H] ( id [H] @ H { 5 } ) ) }
// H/eat
@ c52 i q → v { ( eat [H] @ H { 5 } ) }
// H/bind
@ c53 i q → v { { : H y @ H { 5 } } }
// H/bindid
@ c54 i q → v { { : H y ( id [H] @ H { 5 } ) } }
// B/see
@ c55 i q → v { ( see [B] @ B { @ H { 5 } } ) }
// B/id
@ c56 i q → v { ( id [B] @ B { @ H { 5 } } ) }
// B/idsee
@ c57 i q → v { ( see [B] ( id [B] @ B { @ H { 5 } } ) ) }
// B/eat
@ c58 i q → v { ( eat [B] @ B { @ H { 5 } } ) }
// B/bind
@ c59 i q → v { { : B y @ B { @ H { 5 } } } }
// B/bindid
@ c60 i q → v { { : B y ( id [B] @ B { @ H { 5 } } ) } }
// Bcall/see
@ c61 i q → v { ( see [B] @ B { ( mk 5 ) } ) }
// Bcall/id
@ c62 i q → v { ( id [B] @ B { ( mk 5 ) } ) }
// Bcall/idsee
@ c63 i q → v { ( see [B] ( id [B] @ B { ( mk 5 ) } ) ) }
// Bcall/eat
@ c64 i q → v { ( eat [B] @ B { ( mk 5 ) } ) }
// Bcall/bind
@ c65 i q → v { { : B y @ B { ( mk 5 ) } } }
// Bcall/bindid
@ c66 i q → v { { : B y ( id [B] @ B { ( mk 5 ) } ) } }
// B2/see
@ c67 i q → v { ( see [B2] @ B2 { @ H { 5 } @ H { 6 } } ) }
// B2/id
@ c68 i q → v { ( id [B2] @ B2 { @ H { 5 } @ H { 6 } } ) }
// B2/idsee
@ c69 i q → v { ( see [B2] ( id [B2] @ B2 { @ H { 5 } @ H { 6 } } ) ) }
// B2/eat
@ c70 i q → v { ( eat [B2] @ B2 { @ H { 5 } @ H { 6 } } ) }
// B2/bind
@ c71 i q → v { { : B2 y @ B2 { @ H { 5 } @ H { 6 } } } }
// B2/bindid
@ c72 i q → v { { : B2 y ( id [B2] @ B2 { @ H { 5 } @ H { 6 } } ) } }
// B2m/see
@ c73 i q → v { ( see [B2] @ B2 { @ H { 5 } ( mk 6 ) } ) }
// B2m/id
@ c74 i q → v { ( id [B2] @ B2 { @ H { 5 } ( mk 6 ) } ) }
// B2m/idsee
@ c75 i q → v { ( see [B2] ( id [B2] @ B2 { @ H { 5 } ( mk 6 ) } ) ) }
// B2m/eat
@ c76 i q → v { ( eat [B2] @ B2 { @ H { 5 } ( mk 6 ) } ) }
// B2m/bind
@ c77 i q → v { { : B2 y @ B2 { @ H { 5 } ( mk 6 ) } } }
// B2m/bindid
@ c78 i q → v { { : B2 y ( id [B2] @ B2 { @ H { 5 } ( mk 6 ) } ) } }
// B2r/see
@ c79 i q → v { ( see [B2] @ B2 { ( mk 5 ) @ H { 6 } } ) }
// B2r/id
@ c80 i q → v { ( id [B2] @ B2 { ( mk 5 ) @ H { 6 } } ) }
// B2r/idsee
@ c81 i q → v { ( see [B2] ( id [B2] @ B2 { ( mk 5 ) @ H { 6 } } ) ) }
// B2r/eat
@ c82 i q → v { ( eat [B2] @ B2 { ( mk 5 ) @ H { 6 } } ) }
// B2r/bind
@ c83 i q → v { { : B2 y @ B2 { ( mk 5 ) @ H { 6 } } } }
// B2r/bindid
@ c84 i q → v { { : B2 y ( id [B2] @ B2 { ( mk 5 ) @ H { 6 } } ) } }
// BI/see
@ c85 i q → v { ( see [BI] @ BI { @ H { 5 } 3 } ) }
// BI/id
@ c86 i q → v { ( id [BI] @ BI { @ H { 5 } 3 } ) }
// BI/idsee
@ c87 i q → v { ( see [BI] ( id [BI] @ BI { @ H { 5 } 3 } ) ) }
// BI/eat
@ c88 i q → v { ( eat [BI] @ BI { @ H { 5 } 3 } ) }
// BI/bind
@ c89 i q → v { { : BI y @ BI { @ H { 5 } 3 } } }
// BI/bindid
@ c90 i q → v { { : BI y ( id [BI] @ BI { @ H { 5 } 3 } ) } }
// BB/see
@ c91 i q → v { ( see [BB] @ BB { @ B { @ H { 5 } } } ) }
// BB/id
@ c92 i q → v { ( id [BB] @ BB { @ B { @ H { 5 } } } ) }
// BB/idsee
@ c93 i q → v { ( see [BB] ( id [BB] @ BB { @ B { @ H { 5 } } } ) ) }
// BB/eat
@ c94 i q → v { ( eat [BB] @ BB { @ B { @ H { 5 } } } ) }
// BB/bind
@ c95 i q → v { { : BB y @ BB { @ B { @ H { 5 } } } } }
// BB/bindid
@ c96 i q → v { { : BB y ( id [BB] @ BB { @ B { @ H { 5 } } } ) } }
// BBc/see
@ c97 i q → v { ( see [BB] @ BB { @ B { ( mk 5 ) } } ) }
// BBc/id
@ c98 i q → v { ( id [BB] @ BB { @ B { ( mk 5 ) } } ) }
// BBc/idsee
@ c99 i q → v { ( see [BB] ( id [BB] @ BB { @ B { ( mk 5 ) } } ) ) }
// BBc/eat
@ c100 i q → v { ( eat [BB] @ BB { @ B { ( mk 5 ) } } ) }
// BBc/bind
@ c101 i q → v { { : BB y @ BB { @ B { ( mk 5 ) } } } }
// BBc/bindid
@ c102 i q → v { { : BB y ( id [BB] @ BB { @ B { ( mk 5 ) } } ) } }
// BS/see
@ c103 i q → v { ( see [BS] @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } ) }
// BS/id
@ c104 i q → v { ( id [BS] @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } ) }
// BS/idsee
@ c105 i q → v { ( see [BS] ( id [BS] @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } ) ) }
// BS/eat
@ c106 i q → v { ( eat [BS] @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } ) }
// BS/bind
@ c107 i q → v { { : BS y @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } } }
// BS/bindid
@ c108 i q → v { { : BS y ( id [BS] @ BS { @ HS { 5 ( string_from `a text that is long enough` ) } } ) } }
// O/see
@ c109 i q → v { ( see [? H] @ ?H { T @ H { 5 } } ) }
// O/id
@ c110 i q → v { ( id [? H] @ ?H { T @ H { 5 } } ) }
// O/idsee
@ c111 i q → v { ( see [? H] ( id [? H] @ ?H { T @ H { 5 } } ) ) }
// O/eat
@ c112 i q → v { ( eat [? H] @ ?H { T @ H { 5 } } ) }
// O/bind
@ c113 i q → v { { : ?H y @ ?H { T @ H { 5 } } } }
// O/bindid
@ c114 i q → v { { : ?H y ( id [? H] @ ?H { T @ H { 5 } } ) } }
// OB/see
@ c115 i q → v { ( see [? B] @ ?B { T @ B { @ H { 5 } } } ) }
// OB/id
@ c116 i q → v { ( id [? B] @ ?B { T @ B { @ H { 5 } } } ) }
// OB/idsee
@ c117 i q → v { ( see [? B] ( id [? B] @ ?B { T @ B { @ H { 5 } } } ) ) }
// OB/eat
@ c118 i q → v { ( eat [? B] @ ?B { T @ B { @ H { 5 } } } ) }
// OB/bind
@ c119 i q → v { { : ?B y @ ?B { T @ B { @ H { 5 } } } } }
// OB/bindid
@ c120 i q → v { { : ?B y ( id [? B] @ ?B { T @ B { @ H { 5 } } } ) } }
// OH/see
@ c121 i q → v { ( see [OH] @ OH { @ ?H { T @ H { 5 } } 3 } ) }
// OH/id
@ c122 i q → v { ( id [OH] @ OH { @ ?H { T @ H { 5 } } 3 } ) }
// OH/idsee
@ c123 i q → v { ( see [OH] ( id [OH] @ OH { @ ?H { T @ H { 5 } } 3 } ) ) }
// OH/eat
@ c124 i q → v { ( eat [OH] @ OH { @ ?H { T @ H { 5 } } 3 } ) }
// OH/bind
@ c125 i q → v { { : OH y @ OH { @ ?H { T @ H { 5 } } 3 } } }
// OH/bindid
@ c126 i q → v { { : OH y ( id [OH] @ OH { @ ?H { T @ H { 5 } } 3 } ) } }
// EH/see
@ c127 i q → v { ( see [EH] @ EH { Eh @ H { 5 } } ) }
// EH/id
@ c128 i q → v { ( id [EH] @ EH { Eh @ H { 5 } } ) }
// EH/idsee
@ c129 i q → v { ( see [EH] ( id [EH] @ EH { Eh @ H { 5 } } ) ) }
// EH/eat
@ c130 i q → v { ( eat [EH] @ EH { Eh @ H { 5 } } ) }
// EH/bind
@ c131 i q → v { { : EH y @ EH { Eh @ H { 5 } } } }
// EH/bindid
@ c132 i q → v { { : EH y ( id [EH] @ EH { Eh @ H { 5 } } ) } }
// EB/see
@ c133 i q → v { ( see [EH] @ EH { Eb @ B { @ H { 5 } } } ) }
// EB/id
@ c134 i q → v { ( id [EH] @ EH { Eb @ B { @ H { 5 } } } ) }
// EB/idsee
@ c135 i q → v { ( see [EH] ( id [EH] @ EH { Eb @ B { @ H { 5 } } } ) ) }
// EB/eat
@ c136 i q → v { ( eat [EH] @ EH { Eb @ B { @ H { 5 } } } ) }
// EB/bind
@ c137 i q → v { { : EH y @ EH { Eb @ B { @ H { 5 } } } } }
// EB/bindid
@ c138 i q → v { { : EH y ( id [EH] @ EH { Eb @ B { @ H { 5 } } } ) } }
// EO/see
@ c139 i q → v { ( see [EO] @ EO { @ EH { Eh @ H { 5 } } 3 } ) }
// EO/id
@ c140 i q → v { ( id [EO] @ EO { @ EH { Eh @ H { 5 } } 3 } ) }
// EO/idsee
@ c141 i q → v { ( see [EO] ( id [EO] @ EO { @ EH { Eh @ H { 5 } } 3 } ) ) }
// EO/eat
@ c142 i q → v { ( eat [EO] @ EO { @ EH { Eh @ H { 5 } } 3 } ) }
// EO/bind
@ c143 i q → v { { : EO y @ EO { @ EH { Eh @ H { 5 } } 3 } } }
// EO/bindid
@ c144 i q → v { { : EO y ( id [EO] @ EO { @ EH { Eh @ H { 5 } } 3 } ) } }
// U/see
@ c145 i q → v { ( see [U] @ U { 7 @ B { @ H { 5 } } } ) }
// U/id
@ c146 i q → v { ( id [U] @ U { 7 @ B { @ H { 5 } } } ) }
// U/idsee
@ c147 i q → v { ( see [U] ( id [U] @ U { 7 @ B { @ H { 5 } } } ) ) }
// U/eat
@ c148 i q → v { ( eat [U] @ U { 7 @ B { @ H { 5 } } } ) }
// U/bind
@ c149 i q → v { { : U y @ U { 7 @ B { @ H { 5 } } } } }
// U/bindid
@ c150 i q → v { { : U y ( id [U] @ U { 7 @ B { @ H { 5 } } } ) } }
// blk/see
@ c151 i q → v { ( see [B] @ B { { : i e 5 @ H { e } } } ) }
// blk/id
@ c152 i q → v { ( id [B] @ B { { : i e 5 @ H { e } } } ) }
// blk/idsee
@ c153 i q → v { ( see [B] ( id [B] @ B { { : i e 5 @ H { e } } } ) ) }
// blk/eat
@ c154 i q → v { ( eat [B] @ B { { : i e 5 @ H { e } } } ) }
// blk/bind
@ c155 i q → v { { : B y @ B { { : i e 5 @ H { e } } } } }
// blk/bindid
@ c156 i q → v { { : B y ( id [B] @ B { { : i e 5 @ H { e } } } ) } }
// join/see
@ c157 i q → v { ( see [B] @ B { ? > q 0 @ H { 5 } @ H { 6 } } ) }
// join/id
@ c158 i q → v { ( id [B] @ B { ? > q 0 @ H { 5 } @ H { 6 } } ) }
// join/idsee
@ c159 i q → v { ( see [B] ( id [B] @ B { ? > q 0 @ H { 5 } @ H { 6 } } ) ) }
// join/eat
@ c160 i q → v { ( eat [B] @ B { ? > q 0 @ H { 5 } @ H { 6 } } ) }
// join/bind
@ c161 i q → v { { : B y @ B { ? > q 0 @ H { 5 } @ H { 6 } } } }
// join/bindid
@ c162 i q → v { { : B y ( id [B] @ B { ? > q 0 @ H { 5 } @ H { 6 } } ) } }
// mt/see
@ c163 i q → v { ( see [B] @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } ) }
// mt/id
@ c164 i q → v { ( id [B] @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } ) }
// mt/idsee
@ c165 i q → v { ( see [B] ( id [B] @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } ) ) }
// mt/eat
@ c166 i q → v { ( eat [B] @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } ) }
// mt/bind
@ c167 i q → v { { : B y @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } } }
// mt/bindid
@ c168 i q → v { { : B y ( id [B] @ B { ?? @ ?i { T q } { T k → @ H { 5 } F → @ H { 6 } } } ) } }
// R/bind
@ c169 i q → v { { : !B i y @ !B i { T @ B { @ H { 5 } } } } }
// V/see
@ c170 i q → v { ( see [( Vec H )] { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } ) }
// V/id
@ c171 i q → v { ( id [( Vec H )] { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } ) }
// V/idsee
@ c172 i q → v { ( see [( Vec H )] ( id [( Vec H )] { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } ) ) }
// V/eat
@ c173 i q → v { ( eat [( Vec H )] { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } ) }
// V/bind
@ c174 i q → v { { : ( Vec H ) y { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } } }
// V/bindid
@ c175 i q → v { { : ( Vec H ) y ( id [( Vec H )] { : ~ ( Vec H ) v ( vec_new [H] ) ( vec_push [H] v @ H { 5 } ) v } ) } }

@ main → i {
    ( c1 1 ) ( settle `Lu/see` 160 )
    ( c2 1 ) ( settle `Lu/id` 160 )
    ( c3 1 ) ( settle `Lu/idsee` 160 )
    ( c4 1 ) ( settle `Lu/eat` 160 )
    ( c5 1 ) ( settle `Lu/bind` 160 )
    ( c6 1 ) ( settle `Lu/bindid` 160 )
    ( c7 1 ) ( settle `Lu2/see` 544 )
    ( c8 1 ) ( settle `Lu2/id` 544 )
    ( c9 1 ) ( settle `Lu2/idsee` 544 )
    ( c10 1 ) ( settle `Lu2/eat` 544 )
    ( c11 1 ) ( settle `Lu2/bind` 544 )
    ( c12 1 ) ( settle `Lu2/bindid` 544 )
    ( c13 1 ) ( settle `Lbu/see` 544 )
    ( c14 1 ) ( settle `Lbu/id` 544 )
    ( c15 1 ) ( settle `Lbu/idsee` 544 )
    ( c16 1 ) ( settle `Lbu/eat` 544 )
    ( c17 1 ) ( settle `Lbu/bind` 544 )
    ( c18 1 ) ( settle `Lbu/bindid` 544 )
    ( c19 1 ) ( settle `Lbl/see` 32 )
    ( c20 1 ) ( settle `Lbl/id` 32 )
    ( c21 1 ) ( settle `Lbl/idsee` 32 )
    ( c22 1 ) ( settle `Lbl/eat` 32 )
    ( c23 1 ) ( settle `Lbl/bind` 32 )
    ( c24 1 ) ( settle `Lbl/bindid` 32 )
    ( c25 1 ) ( settle `Lbbl/see` 32 )
    ( c26 1 ) ( settle `Lbbl/id` 32 )
    ( c27 1 ) ( settle `Lbbl/idsee` 32 )
    ( c28 1 ) ( settle `Lbbl/eat` 32 )
    ( c29 1 ) ( settle `Lbbl/bind` 32 )
    ( c30 1 ) ( settle `Lbbl/bindid` 32 )
    ( c31 1 ) ( settle `Lb2l/see` 96 )
    ( c32 1 ) ( settle `Lb2l/id` 96 )
    ( c33 1 ) ( settle `Lb2l/idsee` 96 )
    ( c34 1 ) ( settle `Lb2l/eat` 96 )
    ( c35 1 ) ( settle `Lb2l/bind` 96 )
    ( c36 1 ) ( settle `Lb2l/bindid` 96 )
    ( c37 1 ) ( settle `Lb2r/see` 96 )
    ( c38 1 ) ( settle `Lb2r/id` 96 )
    ( c39 1 ) ( settle `Lb2r/idsee` 96 )
    ( c40 1 ) ( settle `Lb2r/eat` 96 )
    ( c41 1 ) ( settle `Lb2r/bind` 96 )
    ( c42 1 ) ( settle `Lb2r/bindid` 96 )
    ( c43 1 ) ( settle `Lbb2/see` 96 )
    ( c44 1 ) ( settle `Lbb2/id` 96 )
    ( c45 1 ) ( settle `Lbb2/idsee` 96 )
    ( c46 1 ) ( settle `Lbb2/eat` 96 )
    ( c47 1 ) ( settle `Lbb2/bind` 96 )
    ( c48 1 ) ( settle `Lbb2/bindid` 96 )
    ( c49 1 ) ( settle `H/see` 32 )
    ( c50 1 ) ( settle `H/id` 32 )
    ( c51 1 ) ( settle `H/idsee` 32 )
    ( c52 1 ) ( settle `H/eat` 32 )
    ( c53 1 ) ( settle `H/bind` 32 )
    ( c54 1 ) ( settle `H/bindid` 32 )
    ( c55 1 ) ( settle `B/see` 32 )
    ( c56 1 ) ( settle `B/id` 32 )
    ( c57 1 ) ( settle `B/idsee` 32 )
    ( c58 1 ) ( settle `B/eat` 32 )
    ( c59 1 ) ( settle `B/bind` 32 )
    ( c60 1 ) ( settle `B/bindid` 32 )
    ( c61 1 ) ( settle `Bcall/see` 32 )
    ( c62 1 ) ( settle `Bcall/id` 32 )
    ( c63 1 ) ( settle `Bcall/idsee` 32 )
    ( c64 1 ) ( settle `Bcall/eat` 32 )
    ( c65 1 ) ( settle `Bcall/bind` 32 )
    ( c66 1 ) ( settle `Bcall/bindid` 32 )
    ( c67 1 ) ( settle `B2/see` 96 )
    ( c68 1 ) ( settle `B2/id` 96 )
    ( c69 1 ) ( settle `B2/idsee` 96 )
    ( c70 1 ) ( settle `B2/eat` 96 )
    ( c71 1 ) ( settle `B2/bind` 96 )
    ( c72 1 ) ( settle `B2/bindid` 96 )
    ( c73 1 ) ( settle `B2m/see` 96 )
    ( c74 1 ) ( settle `B2m/id` 96 )
    ( c75 1 ) ( settle `B2m/idsee` 96 )
    ( c76 1 ) ( settle `B2m/eat` 96 )
    ( c77 1 ) ( settle `B2m/bind` 96 )
    ( c78 1 ) ( settle `B2m/bindid` 96 )
    ( c79 1 ) ( settle `B2r/see` 96 )
    ( c80 1 ) ( settle `B2r/id` 96 )
    ( c81 1 ) ( settle `B2r/idsee` 96 )
    ( c82 1 ) ( settle `B2r/eat` 96 )
    ( c83 1 ) ( settle `B2r/bind` 96 )
    ( c84 1 ) ( settle `B2r/bindid` 96 )
    ( c85 1 ) ( settle `BI/see` 32 )
    ( c86 1 ) ( settle `BI/id` 32 )
    ( c87 1 ) ( settle `BI/idsee` 32 )
    ( c88 1 ) ( settle `BI/eat` 32 )
    ( c89 1 ) ( settle `BI/bind` 32 )
    ( c90 1 ) ( settle `BI/bindid` 32 )
    ( c91 1 ) ( settle `BB/see` 32 )
    ( c92 1 ) ( settle `BB/id` 32 )
    ( c93 1 ) ( settle `BB/idsee` 32 )
    ( c94 1 ) ( settle `BB/eat` 32 )
    ( c95 1 ) ( settle `BB/bind` 32 )
    ( c96 1 ) ( settle `BB/bindid` 32 )
    ( c97 1 ) ( settle `BBc/see` 32 )
    ( c98 1 ) ( settle `BBc/id` 32 )
    ( c99 1 ) ( settle `BBc/idsee` 32 )
    ( c100 1 ) ( settle `BBc/eat` 32 )
    ( c101 1 ) ( settle `BBc/bind` 32 )
    ( c102 1 ) ( settle `BBc/bindid` 32 )
    ( c103 1 ) ( settle `BS/see` 32 )
    ( c104 1 ) ( settle `BS/id` 32 )
    ( c105 1 ) ( settle `BS/idsee` 32 )
    ( c106 1 ) ( settle `BS/eat` 32 )
    ( c107 1 ) ( settle `BS/bind` 32 )
    ( c108 1 ) ( settle `BS/bindid` 32 )
    ( c109 1 ) ( settle `O/see` 32 )
    ( c110 1 ) ( settle `O/id` 32 )
    ( c111 1 ) ( settle `O/idsee` 32 )
    ( c112 1 ) ( settle `O/eat` 32 )
    ( c113 1 ) ( settle `O/bind` 32 )
    ( c114 1 ) ( settle `O/bindid` 32 )
    ( c115 1 ) ( settle `OB/see` 32 )
    ( c116 1 ) ( settle `OB/id` 32 )
    ( c117 1 ) ( settle `OB/idsee` 32 )
    ( c118 1 ) ( settle `OB/eat` 32 )
    ( c119 1 ) ( settle `OB/bind` 32 )
    ( c120 1 ) ( settle `OB/bindid` 32 )
    ( c121 1 ) ( settle `OH/see` 32 )
    ( c122 1 ) ( settle `OH/id` 32 )
    ( c123 1 ) ( settle `OH/idsee` 32 )
    ( c124 1 ) ( settle `OH/eat` 32 )
    ( c125 1 ) ( settle `OH/bind` 32 )
    ( c126 1 ) ( settle `OH/bindid` 32 )
    ( c127 1 ) ( settle `EH/see` 32 )
    ( c128 1 ) ( settle `EH/id` 32 )
    ( c129 1 ) ( settle `EH/idsee` 32 )
    ( c130 1 ) ( settle `EH/eat` 32 )
    ( c131 1 ) ( settle `EH/bind` 32 )
    ( c132 1 ) ( settle `EH/bindid` 32 )
    ( c133 1 ) ( settle `EB/see` 32 )
    ( c134 1 ) ( settle `EB/id` 32 )
    ( c135 1 ) ( settle `EB/idsee` 32 )
    ( c136 1 ) ( settle `EB/eat` 32 )
    ( c137 1 ) ( settle `EB/bind` 32 )
    ( c138 1 ) ( settle `EB/bindid` 32 )
    ( c139 1 ) ( settle `EO/see` 32 )
    ( c140 1 ) ( settle `EO/id` 32 )
    ( c141 1 ) ( settle `EO/idsee` 32 )
    ( c142 1 ) ( settle `EO/eat` 32 )
    ( c143 1 ) ( settle `EO/bind` 32 )
    ( c144 1 ) ( settle `EO/bindid` 32 )
    ( c145 1 ) ( settle `U/see` 160 )
    ( c146 1 ) ( settle `U/id` 160 )
    ( c147 1 ) ( settle `U/idsee` 160 )
    ( c148 1 ) ( settle `U/eat` 160 )
    ( c149 1 ) ( settle `U/bind` 160 )
    ( c150 1 ) ( settle `U/bindid` 160 )
    ( c151 1 ) ( settle `blk/see` 32 )
    ( c152 1 ) ( settle `blk/id` 32 )
    ( c153 1 ) ( settle `blk/idsee` 32 )
    ( c154 1 ) ( settle `blk/eat` 32 )
    ( c155 1 ) ( settle `blk/bind` 32 )
    ( c156 1 ) ( settle `blk/bindid` 32 )
    ( c157 1 ) ( settle `join/see` 32 )
    ( c158 1 ) ( settle `join/id` 32 )
    ( c159 1 ) ( settle `join/idsee` 32 )
    ( c160 1 ) ( settle `join/eat` 32 )
    ( c161 1 ) ( settle `join/bind` 32 )
    ( c162 1 ) ( settle `join/bindid` 32 )
    ( c163 1 ) ( settle `mt/see` 32 )
    ( c164 1 ) ( settle `mt/id` 32 )
    ( c165 1 ) ( settle `mt/idsee` 32 )
    ( c166 1 ) ( settle `mt/eat` 32 )
    ( c167 1 ) ( settle `mt/bind` 32 )
    ( c168 1 ) ( settle `mt/bindid` 32 )
    ( c169 1 ) ( settle `R/bind` 32 )
    ( c170 1 ) ( settle `V/see` 32 )
    ( c171 1 ) ( settle `V/id` 32 )
    ( c172 1 ) ( settle `V/idsee` 32 )
    ( c173 1 ) ( settle `V/eat` 32 )
    ( c174 1 ) ( settle `V/bind` 32 )
    ( c175 1 ) ( settle `V/bindid` 32 )
    ? != g_bad 0 { ( nurl_eprintln `probe check failed: a value was released twice, or never` ) ^ 1 } {}
    ^ 0
}
