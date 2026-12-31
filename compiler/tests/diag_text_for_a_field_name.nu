// diag_text_for_a_field_name.nu — a text with a line break where a field's name
// belongs: the message stays on one line.
: Rec { s name i n }

@ main → i {
    : ~ Rec r @ Rec { `a` 1 }
    = . r `first
second` `b`
    ^ 0
}
