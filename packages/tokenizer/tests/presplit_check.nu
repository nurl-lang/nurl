// tests/presplit_check.nu — the byte-level BPE pre-split of each line of a
// file, seven lines out per line in: the pre-tokens joined by `|`, by
// qwen2's split, llama3's (digits in threes), qwen35's (marks in the
// word class), Mistral's two (tekken: a digit at a time, and in threes
// from the right), GPT-4o's and GPT-2's. tests/presplit_test.sh holds it against the
// same regexes run by Python's `regex` module.
//   presplit_check <lines.txt>
$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/core/slice.nu`
$ `src/tokenizer.nu`

@ split String out ( Slice u ) d_v i ls i le b marks i maxdig → v {
    : ~ i p ls
    ~ < p le {
        : i k ( __tk_pretoken_len_qwen2 d_v p le marks maxdig )
        ? > p ls { ( string_push_str out `|` ) } {}
        ( string_push_window out d_v p k )
        = p + p k
    }
}

@ split_tekken String out ( Slice u ) d_v i ls i le b num3 b gpt4o → v {
    : ~ i p ls
    : ~ i digits 0
    ~ < p le {
        : i k ( __tk_pretoken_len_tekken d_v p le num3 gpt4o digits )
        ? > p ls { ( string_push_str out `|` ) } {}
        ( string_push_window out d_v p k )
        = p + p k
    }
}

@ split_gpt2 String out ( Slice u ) d_v i ls i le → v {
    : ~ i p ls
    ~ < p le {
        : i k ( __tk_pretoken_len d_v p le )
        ? > p ls { ( string_push_str out `|` ) } {}
        ( string_push_window out d_v p k )
        = p + p k
    }
}

@ main → i {
    : ( Vec String ) av ( env_args_list )
    ? >= ( vec_len [String] av ) 2 {} { ( nurl_print `usage: presplit_check <lines.txt>\n` ) ^ 2 }
    : String fp ?? ( vec_get [String] av 1 ) { T x → x F → ( string_new ) }
    ?? ( read_file ( string_data fp ) ) {
        T text → {
            : ( Slice u ) d_v ( slice_of_str ( string_data text ) )
            : i n ( string_len text )
            : ~ i p 0
            : ~ i ls 0
            ~ <= p n {
                ? | == p n == ( slice_byte d_v p ) 10 {
                    ? > p ls {
                        : String a ( string_new )
                        ( split a d_v ls p F 1 )
                        ( nurl_println ( string_data a ) )
                        : String b ( string_new )
                        ( split b d_v ls p F 3 )
                        ( nurl_println ( string_data b ) )
                        : String c ( string_new )
                        ( split c d_v ls p T 1 )
                        ( nurl_println ( string_data c ) )
                        : String d ( string_new )
                        ( split_tekken d d_v ls p F F )
                        ( nurl_println ( string_data d ) )
                        : String e ( string_new )
                        ( split_tekken e d_v ls p T F )
                        ( nurl_println ( string_data e ) )
                        : String h ( string_new )
                        ( split_tekken h d_v ls p F T )
                        ( nurl_println ( string_data h ) )
                        : String g ( string_new )
                        ( split_gpt2 g d_v ls p )
                        ( nurl_println ( string_data g ) )
                    } {}
                    = ls + p 1
                } {}
                = p + p 1
            }
        }
        F _ → { ( nurl_eprintln `presplit_check: cannot read the file` ) ^ 2 }
    }
    ^ 0
}
