// result_with_two_destructors_assigned_out_of_an_inner_struct: `= out . h f` moves an option or a
// result out of a struct an inner block releases. A result whose value and
// error both have a destructor and no copy leaves nothing behind that drops
// nothing, so it cannot leave: `h` would run one on a value nobody made.
// map: §2.2 | A3 | rejected | - | a field with no empty value outlives its struct by no assignment
$ `stdlib/core/string.nu`

: Conn { i n }
: Fault { i n }

% Drop Conn { @ drop Conn r → v { ( nurl_println_int . r n ) } }

% Drop Fault { @ drop Fault r → v { ( nurl_println_int . r n ) } }

: Held { ! Conn Fault f i k }

@ held i n → ?Held { ^ @ ?Held { T @ Held { @ !Conn Fault { T @ Conn { n } } 1 } } }

@ main → i {
    : ~ ! Conn Fault out @ !Conn Fault { T @ Conn { 1 } }
    : ?Held o ( held 2 )
    ?? o { T h → { = out . h f } F → {} }
    ^ 0
}
