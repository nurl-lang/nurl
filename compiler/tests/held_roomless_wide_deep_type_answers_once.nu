// held_roomless_wide_deep_type_answers_once.nu — whether a type has room
// for a handle is answered once per named type (AGORA-1364, CodeRabbit on
// github#3066). Each level holds eight Vecs of the level below, and an
// enum level holds them in its variants. Walking every path re-walked a
// level eight times per level above it: 8^10 walks for the top type, 55 s
// to compile, where the kept answers take milliseconds. A value of the top
// type popped off a parser-like state that also holds a view asks the
// question; it holds nothing of the view.
$ `stdlib/core/slice.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: L0 { String s i n }
: L1 { ( Vec L0 ) a ( Vec L0 ) b ( Vec L0 ) c ( Vec L0 ) d ( Vec L0 ) e ( Vec L0 ) f ( Vec L0 ) g ( Vec L0 ) h }
: L2 { ( Vec L1 ) a ( Vec L1 ) b ( Vec L1 ) c ( Vec L1 ) d ( Vec L1 ) e ( Vec L1 ) f ( Vec L1 ) g ( Vec L1 ) h }
: L3 { ( Vec L2 ) a ( Vec L2 ) b ( Vec L2 ) c ( Vec L2 ) d ( Vec L2 ) e ( Vec L2 ) f ( Vec L2 ) g ( Vec L2 ) h }
: | L4 { VA ( Vec L3 ) VB ( Vec L3 ) VC ( Vec L3 ) VD ( Vec L3 ) VE ( Vec L3 ) VF ( Vec L3 ) VG ( Vec L3 ) VH ( Vec L3 ) }
: L5 { ( Vec L4 ) a ( Vec L4 ) b ( Vec L4 ) c ( Vec L4 ) d ( Vec L4 ) e ( Vec L4 ) f ( Vec L4 ) g ( Vec L4 ) h }
: L6 { ( Vec L5 ) a ( Vec L5 ) b ( Vec L5 ) c ( Vec L5 ) d ( Vec L5 ) e ( Vec L5 ) f ( Vec L5 ) g ( Vec L5 ) h }
: L7 { ( Vec L6 ) a ( Vec L6 ) b ( Vec L6 ) c ( Vec L6 ) d ( Vec L6 ) e ( Vec L6 ) f ( Vec L6 ) g ( Vec L6 ) h }
: L8 { ( Vec L7 ) a ( Vec L7 ) b ( Vec L7 ) c ( Vec L7 ) d ( Vec L7 ) e ( Vec L7 ) f ( Vec L7 ) g ( Vec L7 ) h }

: L9 { ( Vec L8 ) a ( Vec L8 ) b ( Vec L8 ) c ( Vec L8 ) d ( Vec L8 ) e ( Vec L8 ) f ( Vec L8 ) g ( Vec L8 ) h }
: L10 { ( Vec L9 ) a ( Vec L9 ) b ( Vec L9 ) c ( Vec L9 ) d ( Vec L9 ) e ( Vec L9 ) f ( Vec L9 ) g ( Vec L9 ) h }

: P { ( Slice u ) src i pos ( Vec L10 ) stack }

@ top inout P p → ?L10 {
    = . p pos + . p pos 1
    ^ ( vec_pop [L10] . p stack )
}

@ parse ( Slice u ) text → i {
    : ~ P p @ P { text 0 ( vec_new [L10] ) }
    ?? ( top p ) { T t → { ^ 1 } F → { ^ 0 } }
}

@ main → i {
    : String s ( string_from `abc` )
    ( nurl_println_int ( parse ( slice_of_str ( string_data s ) ) ) )
    ^ 0
}
