$ `stdlib/core/string.nu`

: Boxed { String item }

@ binding → i {
    : ~ String item ( string_new )
    : String result { = item ( string_new ) }
    ^ ( string_len result )
}

@ field → i {
    : ~ Boxed box @ Boxed { ( string_new ) }
    : String result { = . box item ( string_new ) }
    ^ ( string_len result )
}

@ element i index → i {
    : ~ [String items [String | ( string_new )]
    : String result { = . items index ( string_new ) }
    ^ ( string_len result )
}

@ branch b c → i {
    : ~ i x 1
    : i result ? c { = x 2 } { = x 3 }
    ^ result
}

@ matched ? i opt → i {
    : ~ i x 1
    : i result ?? opt { T n → { = x n } F → { = x 3 } }
    ^ result
}

@ matched_mixed ? i opt → i {
    : ~ i x 1
    : i result ?? opt { T n → { = x n } F → 3 }
    ^ result
}

: | Choice { Store Small Wide }

@ matched_widths Choice choice → i {
    : ~ i x 1
    : i result ?? choice { Small → # u 2 Wide → 3 Store → { = x 4 } }
    ^ result
}

@ main → i { ^ 0 }
