// payload_kept_past_the_block_of_its_enum: `= out b`, `b` a payload of an enum bound in a block (a loop's body, a `?` arm) that ends before `out` does, left `out` with what the enum's drop released.
// `out` gets a copy, and the enum keeps its payload.
// map: §7.6 | A2 | runs-clean | - | AGORA-1471: a payload given to a binding that outlives the enum it is part of
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`

: | Pair { None Two String String }

@ txt → String { ^ ( string_from `a text long enough for a block of its own` ) }

@ last i n → i {
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k n {
        : Pair p @ Pair { Two ( txt ) ( txt ) }
        ?? p { None → {} Two a b → { = out b } }
        = k + k 1
    }
    ^ ( string_len out )
}

@ main → i { ( nurl_println_int ( last 3 ) ) ( nurl_println_int ( last 0 ) ) ^ 0 }
