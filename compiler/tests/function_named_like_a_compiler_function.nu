// A program's function may have the name of one of the compiler's own
// (AGORA-1436). The compiler keeps a list of its functions that hand back a
// fresh string. It applied the list by name to every program, so the result
// of a program's own `parse_type` was freed by its caller: a literal, or a
// string another binding still owned.

$ `stdlib/core/string.nu`

// Called before it is defined, and after.
@ early → v { ( nurl_print ( parse_type `an int` ) ) ( nurl_print `\n` ) }

// Hands back a literal.
@ parse_type s t → s { ^ `a literal` }

// Hands back its own parameter.
@ load_var s t → s { ^ t }

// Hands back either a fresh string or its parameter.
@ mangle_type s t → s { ^ ? > ( nurl_str_len t ) 4 ( nurl_str_cat t `, and more` ) t }

// Hands back a fresh string on every path.
@ encode_str s t → s { ^ ( nurl_str_cat `<` ( nurl_str_cat t `>` ) ) }

// A file-private one.
@ __word_union s a s b → s { ^ b }

// Hands back the text of a String it is lent.
@ llvm_type String t → s { ^ ( string_data t ) }

@ main → i {
    ( early )
    : s own ( nurl_str_cat `owned ` `by main` )
    : ~ i n 0
    ~ < n 3 {
        : s a ( parse_type own )
        : s b ( load_var own )
        : s c ( mangle_type own )
        : s d ( mangle_type `abc` )
        : s e ( encode_str own )
        : s f ( __word_union a own )
        ( nurl_print a ) ( nurl_print ` | ` )
        ( nurl_print b ) ( nurl_print ` | ` )
        ( nurl_print c ) ( nurl_print ` | ` )
        ( nurl_print d ) ( nurl_print ` | ` )
        ( nurl_print e ) ( nurl_print ` | ` )
        ( nurl_print f ) ( nurl_print `\n` )
        = n + n 1
    }
    : ~ s last ( load_var own )
    = last ( parse_type last )
    = last ( load_var own )
    ( nurl_print last ) ( nurl_print `\n` )
    : String text ( string_from `a String's own text` )
    ( nurl_print ( llvm_type text ) ) ( nurl_print `\n` )
    ( nurl_print ( string_data text ) ) ( nurl_print `\n` )
    ^ 0
}
