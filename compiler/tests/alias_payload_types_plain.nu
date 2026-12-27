// alias_payload_types_plain: the program of alias_payload_types.nu with a plain import: it prints the same.
// The word after a variant's name is its payload where it names a type; taken for a
// variant, `String` was renamed in the module, "unknown type 'g__String'". A global is
// renamed whatever its type is. AGORA-1779.

$ `compiler/tests/alias_payload_types_mod.nu`

@ main → i {
    ( nurl_println_int + ( num_val ( num 3 ) ) ( num_val ( num -2 ) ) )
    : ~ i k 0
    ~ < k 6 {
        ( nurl_println_int ( js_len ( js k ) ) )
        = k + k 1
    }
    : Js j @ Js { JS ( string_from `xy` ) }
    ( nurl_println_int ( js_len j ) )
    : Num n @ Num { NI step }
    ( nurl_println_int ( num_val n ) )
    ( nurl_println_int ( greet ) )
    ( nurl_println title )
    : ( Pair Pt i ) pr @ ( Pair Pt i ) { @ Pt { 1 2 } 8 }
    ( nurl_println_int + . . pr first y . pr second )
    ^ 0
}
