// alias_payload_types: a module of enums with payloads and of globals of any type, under an alias.
// The word after a variant's name is its payload where it names a type; taken for a
// variant, `String` was renamed in the module, "unknown type 'g__String'". A global is
// renamed whatever its type is. AGORA-1779.

$ `compiler/tests/alias_payload_types_mod.nu` g

@ main → i {
    ( nurl_println_int + ( g::num_val ( g::num 3 ) ) ( g::num_val ( g::num -2 ) ) )
    : ~ i k 0
    ~ < k 6 {
        ( nurl_println_int ( g::js_len ( g::js k ) ) )
        = k + k 1
    }
    : g::Js j @ g::Js { g::JS ( string_from `xy` ) }
    ( nurl_println_int ( g::js_len j ) )
    : g::Num n @ g::Num { g::NI g::step }
    ( nurl_println_int ( g::num_val n ) )
    ( nurl_println_int ( g::greet ) )
    ( nurl_println g::title )
    : ( g::Pair g::Pt i ) pr @ ( g::Pair g::Pt i ) { @ g::Pt { 1 2 } 8 }
    ( nurl_println_int + . . pr first y . pr second )
    ^ 0
}
