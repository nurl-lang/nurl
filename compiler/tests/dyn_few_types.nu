// dyn_few_types.nu — a method of a `%Trait` object in a program that is
// compiled whole (AGORA-2132): the call compares the object's vtable with the
// few there are and calls the method by name. The answers are those of a call
// through the vtable, for one type, for four, for five (which goes through it),
// for a supertrait's method, for one with no result, for a text and a String
// that the caller owns, and for objects that a function hands on.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

% Named [T] { @ label T self → String }

% Shape [T] : Named {
    @ area T self i scale → i
    @ grow inout T self i by → v
}

% Lone [T] { @ only T self s with → s }

% Many [T] { @ which T self → i }

: Sq { i side }
: Rect { i w i h }
: Text { String t }
: Unit { i x }

% Named Sq { @ label Sq self → String { ^ ( string_from `sq` ) } }

% Named Rect { @ label Rect self → String { ^ ( string_from `rect` ) } }

% Named Text { @ label Text self → String { ^ ( string_clone . self t ) } }

% Named Unit { @ label Unit self → String { ^ ( string_from `unit` ) } }

% Shape Sq { @ area Sq self i scale → i { ^ * scale * . self side . self side } @ grow inout Sq self i by → v { = . self side + . self side by } }

% Shape Rect { @ area Rect self i scale → i { ^ * scale * . self w . self h } @ grow inout Rect self i by → v { = . self w + . self w by } }

% Shape Text { @ area Text self i scale → i { ^ * scale ( string_len . self t ) } @ grow inout Text self i by → v { ( string_push_str . self t `+` ) } }

% Shape Unit { @ area Unit self i scale → i { ^ scale } @ grow inout Unit self i by → v {} }

% Lone Text { @ only Text self s with → s { ^ ( nurl_str_cat ( string_data . self t ) with ) } }

// (An impl of which no object is made is none of the few.)
% Lone Sq { @ only Sq self s with → s { ^ ( nurl_str_cat `never` with ) } }

: A { i v } : B { i v } : C { i v } : D { i v } : E { i v }

% Many A { @ which A self → i { ^ + 10 . self v } }

% Many B { @ which B self → i { ^ + 20 . self v } }

% Many C { @ which C self → i { ^ + 30 . self v } }

% Many D { @ which D self → i { ^ + 40 . self v } }

% Many E { @ which E self → i { ^ + 50 . self v } }

@ shape i k → %Shape {
    ? == k 0 { ^ ( dyn Shape @ Sq { 3 } ) } {}
    ? == k 1 { ^ ( dyn Shape @ Rect { 2 5 } ) } {}
    ? == k 2 { ^ ( dyn Shape @ Text { ( string_from `four` ) } ) } {}
    ^ ( dyn Shape @ Unit { 0 } )
}

@ show %Shape sh i k → v {
    : String l ( label sh )
    ( nurl_print ( string_data l ) )
    ( nurl_print ` ` )
    ( nurl_println_int ( area sh k ) )
}

@ main → i {
    : ( Vec % Shape ) all ( vec_new [% Shape] )
    : ~ i k 0
    ~ < k 8 { ( vec_push [% Shape] all ( shape % k 4 ) ) = k + k 1 }
    = k 0
    ~ < k 8 { ( show ( vec_at [% Shape] all k ) + k 1 ) = k + k 1 }
    = k 0
    ~ < k 4 {
        : ~ % Shape one ( shape k )
        ( grow one 4 )
        ( show one 1 )
        = k + k 1
    }
    : %Lone l ( dyn Lone @ Text { ( string_from `only ` ) } )
    : s said ( only l `one` )
    ( nurl_print said )
    ( nurl_print `\n` )
    : ( Vec % Many ) m ( vec_new [% Many] )
    ( vec_push [% Many] m ( dyn Many @ A { 1 } ) )
    ( vec_push [% Many] m ( dyn Many @ B { 2 } ) )
    ( vec_push [% Many] m ( dyn Many @ C { 3 } ) )
    ( vec_push [% Many] m ( dyn Many @ D { 4 } ) )
    ( vec_push [% Many] m ( dyn Many @ E { 5 } ) )
    = k 0
    ~ < k 5 { ( nurl_print_int ( which ( vec_at [% Many] m k ) ) ) ( nurl_print ` ` ) = k + k 1 }
    ( nurl_print `\n` )
    ^ 0
}
