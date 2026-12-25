$ `stdlib/core/string.nu`

: SV { String t s v }

@ mk i n → SV { : String t ( string_from `a text long enough for the heap` ) : s v ( string_data t ) ^ @ SV { t v } }

@ pass SV a → SV { : SV z a ^ z }

@ len SV x → i { ^ ( nurl_str_len . x v ) }

@ g → i { : SV q ( pass ( mk 1 ) ) ^ ( len q ) }

@ main → i { ^ ? == ( g ) 31 0 1 }
