// The BPE merge against its definition: of all neighbouring pairs a rule joins,
// the one of the lowest rank is joined first, the leftmost of equal ones, until
// none is left. The reference below does that word for word, on texts, by
// looking every pair up again after each join; the engine has to give the same
// ids. Then a run of letters no split cuts, too long for anything that goes over
// the word again for every join.

$ `stdlib/core/string.nu`
$ `src/tokenizer.nu`

@ push ( Vec String ) v s text → v { ( vec_push [String] v ( string_from text ) ) }

// Rank of the rule "a b", or -1. (The last of two equal rules counts.)
@ rank ( Vec String ) merges String a String b2 → i {
    : String key ( string_clone a )
    ( string_push_char key 32 )
    ( string_append key b2 )
    : ~ i k ( vec_len [String] merges )
    ~ > k 0 {
        = k - k 1
        ? ( string_eq ( vec_at [String] merges k ) key ) { ^ k } {}
    }
    ^ -1
}

// What one word becomes, as texts.
@ joined ( Vec String ) merges String word i wide → ( Vec String ) {
    : ( Vec String ) parts ( vec_new [String] )
    : ~ i p 0
    ~ < p ( string_len word ) {
        : i w ? & == wide 1 >= ( string_get word p ) 128 ? >= ( string_get word p ) 224 3 2 1
        ( vec_push [String] parts ( string_substr word p w ) )
        = p + p w
    }
    ~ T {
        : ~ i best -1
        : ~ i at -1
        : ~ i k 0
        ~ < + k 1 ( vec_len [String] parts ) {
            : i r ( rank merges ( vec_at [String] parts k ) ( vec_at [String] parts + k 1 ) )
            ? & >= r 0 | < best 0 < r best { = best r = at k } {}
            = k + k 1
        }
        ? < at 0 { ^ parts } {}
        : String both ( string_clone ( vec_at [String] parts at ) )
        ( string_append both ( vec_at [String] parts + at 1 ) )
        ( vec_put [String] parts at both )
        : ?String _gone ( vec_remove [String] parts + at 1 )
    }
    ^ parts
}

// The reference's ids: a text that is no piece is `unk` once, or for gemma4 its
// bytes' pieces, of which this vocabulary has only <0x63>.
@ ids_of ( Vec String ) pieces ( Vec String ) parts b gemma i unk → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    ~ part parts {
        : ~ i id -1
        : ~ i k 0
        ~ < k ( vec_len [String] pieces ) {
            ? ( string_eq ( vec_at [String] pieces k ) part ) { = id k } {}
            = k + k 1
        }
        ? >= id 0 { ( vec_push [i] out id ) } {
            ? ! gemma { ( vec_push [i] out unk ) } {
                : ~ i q 0
                ~ < q ( string_len part ) {
                    ? == ( string_get part q ) 99 { ( vec_push [i] out - ( vec_len [String] pieces ) 1 ) } {}
                    = q + q 1
                }
            }
        }
    }
    ^ out
}

// Rules with equal results by two ways, one whose result is no piece ("cb") and
// goes on to one that is ("cba"), one with a part that is no piece, one twice,
// and two that are rules for nothing.
@ rules → ( Vec String ) {
    : ( Vec String ) m ( vec_new [String] )
    ( push m `a b` ) ( push m `ab ab` ) ( push m `b a` ) ( push m `c b` ) ( push m `cb a` )
    ( push m `abab a` ) ( push m `d d` ) ( push m `dd d` ) ( push m `d dd` ) ( push m `a a` )
    ( push m `b a` ) ( push m `abab abab` ) ( push m `ca c` ) ( push m `nothing` ) ( push m `a b c` )
    ^ m
}

@ vocabulary → ( Vec String ) {
    : ( Vec String ) p ( vec_new [String] )
    ( push p `<unk>` ) ( push p `a` ) ( push p `b` ) ( push p `d` ) ( push p `ab` ) ( push p `abab` )
    ( push p `ba` ) ( push p `cba` ) ( push p `ababa` ) ( push p `dd` ) ( push p `ddd` ) ( push p `aa` )
    ( push p `abababab` ) ( push p `ab` ) ( push p `<0x63>` )
    ^ p
}

@ same ( Vec i ) x ( Vec i ) y → b { ^ ( vec_eq [i] x y \ i a i b2 → b { ^ == a b2 } ) }

@ build i pre → Tok {
    : TokSpec spec @ TokSpec { TOK_BPE pre -1 -1 0 F F F }
    ^ ?? ( tok_build spec ( vocabulary ) ( vec_new [f] ) ( vec_new [i] ) ( rules ) ) {
        T t → t
        F e → { ( nurl_panic ( string_data e ) ) ( tok_empty ) }
    }
}

// Every word of up to `most` letters out of a, b, c and d.
@ words Tok t i most b gemma → i {
    : ( Vec String ) merges ( rules )
    : ( Vec String ) pieces ( vocabulary )
    : ~ i wrong 0
    : ~ i n 1
    ~ <= n most {
        : ~ i code 0
        ~ < code << 1 * 2 n {
            : String word ( string_new )
            : ~ i k 0
            ~ < k n { ( string_push_char word + 97 & >> code * 2 k 3 ) = k + k 1 }
            : ( Vec i ) want ( ids_of pieces ( joined merges word 1 ) gemma 0 )
            ? ( same ( tok_encode t ( string_data word ) F ) want ) {} { = wrong + wrong 1 }
            = code + code 1
        }
        = n + n 1
    }
    ^ wrong
}

@ main → i {
    ( nurl_print `byte-level: ` ) ( nurl_print_int ( words ( build PRE_QWEN2 ) 7 F ) ) ( nurl_print ` wrong\n` )
    ( nurl_print `gemma4: ` ) ( nurl_print_int ( words ( build PRE_GEMMA4 ) 7 T ) ) ( nurl_print ` wrong\n` )
    // 400,000 letters in one word: abababab, 50,000 times
    : String long ( string_new )
    : ~ i k 0
    ~ < k 200000 { ( string_push_str long `ab` ) = k + k 1 }
    : ( Vec i ) ids ( tok_encode ( build PRE_QWEN2 ) ( string_data long ) F )
    ( nurl_print `a long word: ` ) ( nurl_print_int ( vec_len [i] ids ) ) ( nurl_print ` ids, the last ` ) ( nurl_println_int ( vec_at [i] ids - ( vec_len [i] ids ) 1 ) )
    ^ 0
}
