// struct_whose_owner_is_an_option_of_an_option_is_released: a local struct whose only owned
// field is a `? ?String` is released with its block.
// map: §7.6 | A2 | runs-clean | - | AGORA-1476: it was released by no one

$ `stdlib/core/string.nu`

: H { ?? String f i n }

@ one i i → i { : H h @ H { @ ?? String { T @ ?String { T ( string_from `a text of its own, long enough` ) } } i } ^ . h n }

@ main → i { ( nurl_println_int ( one 1 ) ) ^ 0 }
