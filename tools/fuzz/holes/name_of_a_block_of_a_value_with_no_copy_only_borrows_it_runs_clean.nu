// name_of_a_block_of_a_value_with_no_copy_only_borrows_it_runs_clean: `: H z
// { a }` in an inner scope, a read after it; and over an `inout` parameter,
// whose value is its caller's: z released both (AGORA-1889).
// map: §2.4 | A2 | runs-clean | - | a name of a block borrows, whatever the type
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

: H { i n String t }

% Drop H { @ drop sink H h → v { ( nurl_print `drop ` ) ( nurl_println_int . h n ) } }

@ mkh i n → H { ^ @ H { n ( string_from `some text on the heap, long` ) } }

@ ush H h → i { ^ + . h n ( string_len . h t ) }

@ inner → i { : H a ( mkh 1 ) : ~ i r 0 : ~ i k 0 ~ < k 2 { = k + k 1 : H z { a } = r + r ( ush z ) } ? > r 0 { : H z { { a } } = r + r ( ush z ) } {} ^ + r ( ush a ) }

@ lent inout H a → i { : H z { a } : ~ H y { a } ^ + ( ush z ) ( ush y ) }

@ main → i { ( nurl_println_int ( inner ) ) : ~ H h ( mkh 2 ) ( nurl_println_int ( lent h ) ) ( nurl_println_int ( ush h ) ) ^ 0 }
