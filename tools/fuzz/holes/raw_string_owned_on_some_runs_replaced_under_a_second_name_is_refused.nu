// raw_string_owned_on_some_runs_replaced_under_a_second_name_is_refused: `: ~ s t ( mix x )  : s u t  = t ( mk )  ( use u )`, mix's result its argument on some runs and a new string on others
// Closed (AGORA-1757): t owns its string on the runs mix made it, so its new value ends what views it, as where t owns on every run.
// main 1d04febad: AddressSanitizer: heap-use-after-free.
// map: §2.10 | A2 | rejected | - | AGORA-1757: an owner on some runs given a new value
$ `stdlib/core/string.nu`

@ mix s x i k → s { ? > k 0 { ^ x } {} ^ ( nurl_str_cat x ` and a long string on the heap` ) }

@ go s x i k → i {
    : ~ s t ( mix x k )
    : s u t
    = t ( nurl_str_cat x ` a new one` )
    ^ + ( nurl_str_len u ) ( nurl_str_len t )
}

@ main → i { ( nurl_println_int ( go `a` 0 ) ) ^ 0 }
