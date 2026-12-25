// diag_type_mistake_patterns.nu — a pattern of another type than what is
// matched, and a literal outside the values of its type (AGORA-1379).

$ `stdlib/core/string.nu`

: | Shape { Dot Side u Name s Off b Mid f }

// Globals: a literal of another type, or outside the declared one.
: u byte 300
: i32 wide 5000000000
: f half 3
: f sixteen 0x10
: f32 huge 1.0e39

// A literal the matched type, or a payload's, cannot hold.
@ match_a_byte u b → i { ^ ?? b { 300 → 1 _ → 0 } }

// (A number does not start with a 0 that counts for nothing.)
@ match_a_padded_byte u b → i { ^ ?? b { 0000000000001 → 1 _ → 0 } }

@ match_a_payload Shape e → i { ^ ?? e { Side 300 → 1 _ → 0 } }
// A literal after a variant whose payload is no integer.
@ match_a_name Shape e → i { ^ ?? e { Name 3 → 1 _ → 0 } }

@ match_a_flag Shape e → i { ^ ?? e { Off 1 → 1 _ → 0 } }

@ match_no_flag Shape e → i { ^ ?? e { Off 0 → 1 _ → 0 } }

@ match_a_float Shape e → i { ^ ?? e { Mid 1 → 1 _ → 0 } }

@ match_a_string ? String o → i { ^ ?? o { T 3 → 1 _ → 0 } }
// An integer pattern over what is no integer.
@ match_a_text s t → i { ^ ?? t { 3 → 1 _ → 0 } }

@ match_a_fraction f x → i { ^ ?? x { 3 → 1 _ → 0 } }

@ match_a_shape Shape e → i { ^ ?? e { 3 → 1 _ → 0 } }
// A name over an integer: no variant, and a variant.
@ match_a_misspelling i n → i { ^ ?? n { Sde → 1 _ → 0 } }

@ match_a_variant i n → i { ^ ?? n { Side → 1 _ → 0 } }

@ match_a_text_by_variant s t → i { ^ ?? t { Side → 1 _ → 0 } }

@ main → i { ^ 0 }
