$ `stdlib/core/string.nu`

: K { String a String b }

: H { i n K k }

@ text i n → String { ^ ( string_from ( nurl_str_cat `a text of its own, long enough ` ( nurl_str_int n ) ) ) }

@ eat sink K x → i { ^ ( string_len . x b ) }

@ main → i {
    : ~ H h @ H { 1 @ K { ( text 1 ) ( text 2 ) } }
    : ~ K keep . h k
    = . keep a ( text 3 )
    ^ ? > ( eat keep ) 0 0 1
}
