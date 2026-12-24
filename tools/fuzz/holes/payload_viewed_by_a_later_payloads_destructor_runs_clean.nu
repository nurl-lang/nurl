// payload_viewed_by_a_later_payloads_destructor_runs_clean: the same for the payloads of one variant of an enum (AGORA-1535).
// map: §2.14 | A2 | runs-clean | - | …of a variant's payloads
$ `stdlib/core/string.nu`

: Tk { s v i n }

% Drop Tk { @ drop Tk t → v { ( nurl_println_int ( nurl_str_len . t v ) ) } }

: | E { A String Tk B }

@ mk → E { : String b ( string_from `a text long enough for the heap` ) : Tk t @ Tk { ( string_data b ) 1 } ^ @ E { A b t } }

@ main → i { : E e ( mk ) ^ 0 }
