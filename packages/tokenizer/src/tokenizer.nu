// packages/tokenizer/src/tokenizer.nu — the tokenizer engine.
//
// This is nurllama's tokenizer, lifted out of it: SentencePiece bigram merging
// for llama-family vocabularies, byte-level BPE for gpt2-family ones, inline
// special-token parsing, and decoding — the parts that have nothing to do with
// where the vocabulary came from.
//
// It is deliberately loader-agnostic. `tok_build` takes the PARTS — pieces,
// scores, token types, merges, and the handful of flags — so a vocabulary can
// arrive from a GGUF's metadata (nurllama), from Hugging Face's vocab.json +
// merges.txt (whisper, see src/hf.nu), or from anywhere else, without this file
// gaining a dependency on any container format.
//
//   ( tok_build spec pieces scores types merges ) → !Tok String   (takes the four vectors)
//   ( tok_encode t text add_special )             → ( Vec i )
//   ( tok_decode t ids )                          → ( Vec u )
//   ( tok_piece t id )                            → ( Vec u )
//   ( tok_piece_str t id )                        → s        piece text (borrowed)
//   ( tok_id_of t text )                          → i        the piece's id (-1: none)
//   ( tok_free t )                                → v        early release (optional)
//
// A Tok is a handle: every copy is the same tokenizer, and the last owner
// releases it. Nothing here is released by hand.
//
// The engine's behaviour is pinned by nurllama's existing parity tests, which
// compare it token-for-token against independent python SentencePiece and BPE
// implementations on real models — the extraction is faithful iff those still
// pass.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/hashmap.nu`
$ `stdlib/std/utf8.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/unicat.nu`

: i TT_NORMAL 1
: i TT_UNKNOWN 2
: i TT_CONTROL 3
: i TT_USER 4
: i TT_UNUSED 5
: i TT_BYTE 6

: i TOK_SPM 0
: i TOK_BPE 1

// BPE pre-tokenizer variants (tokenizer.ggml.pre)
: i PRE_DEFAULT 0
: i PRE_QWEN2 1
// qwen35 (Qwen3.5, Qwen3.8): qwen2's split with combining marks (\p{M}) in
// the word class — rules 2 and 4 read `[\p{L}\p{M}]` where qwen2 reads `\p{L}`.
: i PRE_QWEN35 2
// llama3's (llama.cpp `llama-bpe`), which GLM-4.x / GLM-5.x share (`glm4`,
// `glm5`): qwen2's split with digits grouped up to three at a time — rule
// 3 reads `\p{N}{1,3}` where qwen2 reads `\p{N}` — and the BPE's
// `ignore_merges`: a pre-token that is a whole vocabulary piece is that
// piece, whatever the merges would have made of it.
: i PRE_LLAMA3 3
// gemma4's (llama.cpp `gemma4`): SentencePiece-shaped BPE. Every space is ▁
// (no prefix), the text splits only into runs of newlines and runs of
// anything else, and merges join raw UTF-8 characters — no byte remap; a
// symbol no piece covers falls back to `<0xNN>` byte pieces, and a run of
// newlines that is a piece is that piece. Decoded as SentencePiece is.
: i PRE_GEMMA4 4
// qwen4's: qwen35's split, and the BPE's `ignore_merges` as llama3's —
// a pre-token that is a whole piece is that piece (its tokenizer.json
// says so where Qwen3.5's does not: `anjutnya` is one id, not three).
: i PRE_QWEN4 5
// Mistral's (llama.cpp `tekken`): words split where the case turns from
// lower to upper as well (`camelCase` is two), no contractions, one digit a
// pre-token, a `/` among the newlines that end a punctuation run; and the
// BPE's `ignore_merges`.
: i PRE_TEKKEN 6
// … `tekken-num3`: digits in groups of three from the right (`1234567` is
// 1, 234, 567).
: i PRE_TEKKEN3 7

: TokImpl {
    i mode
    ( Vec String ) pieces
    ( Vec f ) scores
    ( Vec i ) ttype
    ( HashMap String i ) lookup  // its own copy of every piece
    ( HashMap String i ) ranks
    ( Vec String ) rankkeys
    ( Vec String ) byte_enc
    ( Vec i ) byte_id
    i pre
    i bos
    i eos
    i unk
    b add_bos
    b add_eos
    b add_space_prefix
    // Inline special tokens (CONTROL / USER_DEFINED pieces such as
    // `<start_of_turn>` or `<|im_start|>`). A chat template puts these in the
    // TEXT, and they must come out as their own single id — tokenised as
    // ordinary text they shred into a dozen pieces and the model answers a
    // different question than the one asked. `sp_first` is a 256-entry table
    // of the bytes any special piece can start with, so ordinary text pays
    // one array lookup per byte rather than a scan of the whole list.
    ( Vec i ) sp_ids
    ( Vec i ) sp_first
}

// A Tok is a handle on its state in an Arc (stdlib/std/arc.nu):
// every copy is the same tokenizer, and the last owner releases it.
: Tok { ( Arc TokImpl ) a }

@ Tok_share Tok h → Tok { ^ @ Tok { ( arc_clone [TokImpl] . h a ) } }

@ Tok_drop sink Tok h → v {}

// A tokenizer with no vocabulary: what an engine record holds before its
// model's tokenizer is loaded (it encodes nothing and decodes nothing).
@ tok_empty → Tok { ^ @ Tok { ( arc_new [TokImpl] @ TokImpl { 0 ( vec_new [String] ) ( vec_new [f] ) ( vec_new [i] ) ( map_new [String i] ) ( map_new [String i] ) ( vec_new [String] ) ( vec_new [String] ) ( vec_new [i] ) 0 0 0 0 F F F ( vec_new [i] ) ( vec_new [i] ) } ) } }

// ── string-keyed map helpers (yoloe/bpe.nu idiom) ───────────────────
@ __tk_set ( HashMap String i ) m s key i val → v {
    : ?i _old ( map_set [String i] m ( string_from key ) val \ String x → i { ^ ( hash_string ( string_data x ) ) }
    \ String a String b → b { ^ ( eq_string ( string_data a ) ( string_data b ) ) } )
}

// Looked up by a borrowed key: nothing allocated.
@ __tk_get ( HashMap String i ) m s key → ?i {
    ^ ( map_get_with [String i s] m key \ s x → i { ^ ( hash_string x ) } \ String a s b → b { ^ ( eq_string ( string_data a ) b ) } )
}

@ _tk_geti ( Vec i ) v i k i def → i {
    ?? ( vec_get [i] v k ) { T x → { ^ x } F → { ^ def } }
}

@ __tk_getf ( Vec f ) v i k → f {
    ?? ( vec_get [f] v k ) { T x → { ^ x } F → { ^ 0.0 } }
}

// Borrowed data pointer of piece #k ("" when out of range).
@ _tk_piece_data TokImpl t i k → s {
    ?? ( vec_get [String] . t pieces k ) { T p → { ^ ( string_data p ) } F → { ^ `` } }
}

// ── GPT-2 byte→unicode remap ────────────────────────────────────────
// Bytes that are "printable" keep their codepoint ('!'..'~', 0xA1..0xAC,
// 0xAE..0xFF); every other byte b gets 256+n with n counting the
// non-printable bytes in ascending byte order. Exactly gpt2's
// bytes_to_unicode().
@ __tk_byte_keeps_cp i b2 → b {
    ? & >= b2 33 <= b2 126 { ^ T } {}
    ? & >= b2 161 <= b2 172 { ^ T } {}
    ^ & >= b2 174 <= b2 255
}

@ _tk_build_byte_enc → ( Vec String ) {
    : ( Vec String ) enc ( vec_new [String] )
    : ~ i n 0
    : ~ i b2 0
    ~ < b2 256 {
        ? ( __tk_byte_keeps_cp b2 ) {
            ( vec_push [String] enc ( utf8_encode_cp b2 ) )
        } {
            ( vec_push [String] enc ( utf8_encode_cp + 256 n ) )
            = n + n 1
        }
        = b2 + b2 1
    }
    ^ enc
}

// ── construction ────────────────────────────────────────────────────

@ __tk_err s msg → !Tok String {
    ^ @ !Tok String { F ( string_from msg ) }
}

// Parse "<0xNN>" → byte value, -1 when the piece is not that shape.
@ __tk_parse_byte_piece s p → i {
    ? != ( nurl_str_len p ) 6 { ^ -1 } {}
    ? | == ( nurl_str_starts p `<0x` ) 0 != ( nurl_str_get p 5 ) 62 { ^ -1 } {}
    : i h1 ( hex_val ( nurl_str_get p 3 ) )
    : i h2 ( hex_val ( nurl_str_get p 4 ) )
    ? | < h1 0 < h2 0 { ^ -1 } {}
    ^ | << h1 4 h2
}

// Build a tokenizer from an open GGUF model. Copies the vocabulary —
// the Gguf may be closed afterwards.

// Everything a vocabulary needs to say about itself, whatever file it came in.
: TokSpec {
    i mode  // TOK_SPM | TOK_BPE
    i pre  // PRE_DEFAULT | PRE_QWEN2 | PRE_QWEN35 | PRE_LLAMA3 | PRE_GEMMA4 | PRE_QWEN4 | PRE_TEKKEN | PRE_TEKKEN3
    i bos
    i eos
    i unk
    b add_bos
    b add_eos
    b add_space_prefix
}

// Build a tokenizer from its PARTS. Takes the four vectors — they become the
// Tok's.
//
//   pieces  the vocabulary, in id order
//   scores  SPM merge scores (empty for BPE)
//   types   token types (TT_NORMAL/CONTROL/USER/BYTE/…); empty = all NORMAL
//   merges  BPE merge rules, "A B", in rank order (empty for SPM)
@ tok_build TokSpec spec sink ( Vec String ) pieces sink ( Vec f ) scores sink ( Vec i ) types sink ( Vec String ) merges → !Tok String {
    : i nvocab ( vec_len [String] pieces )
    ? == nvocab 0 {
        ^ ( __tk_err `tokenizer: empty vocabulary` )
    } {}
    : i mode . spec mode
    ? & != mode TOK_SPM != mode TOK_BPE {
        ^ ( __tk_err `tokenizer: unknown tokenizer mode` )
    } {}
    // A BPE vocabulary WITHOUT merges is a legitimate thing: a decode-and-
    // specials vocabulary. tok_decode needs only the pieces, and control /
    // added tokens match atomically without any merging — which is exactly
    // what a transcriber needs (whisper.cpp's ggml container ships the
    // vocabulary and no merge list; the model never encodes free text, only
    // looks up control tokens by name). Free-text tok_encode on such a
    // vocabulary falls back to per-byte pieces — lossless, just not the
    // model's segmentation — so it is not silently wrong, merely unmerged.

    // piece → id (last one wins on a duplicate piece, like llama.cpp's
    // token_to_id map), and for BPE "A B" → merge rank: maps of their own
    // copies of the text, built before the pieces move into the Tok.
    : ( HashMap String i ) lookup ( map_with_cap [String i] * nvocab 2 \ String x → i { ^ ( hash_string ( string_data x ) ) } )
    : ~ i k 0
    ~ < k nvocab {
        ?? ( vec_get [String] pieces k ) { T p → { ( __tk_set lookup ( string_data p ) k ) } F → {} }
        = k + k 1
    }
    : ( HashMap String i ) ranks ( map_new [String i] )
    ? == mode TOK_BPE {
        = k 0
        ~ < k ( vec_len [String] merges ) {
            ?? ( vec_get [String] merges k ) { T own → { ( __tk_set ranks ( string_data own ) k ) } F → {} }
            = k + k 1
        }
    } {}

    // Built here, then shared: an Arc's payload is fixed once made, so every
    // reader below takes it through arc_get with no lock.
    // (gemma4's BPE has no byte remap: its bytes are `<0xNN>` pieces)
    : b spm_bytes | == mode TOK_SPM == . spec pre PRE_GEMMA4
    : ~ TokImpl t @ TokImpl {
        mode pieces scores types lookup ranks merges
        ? spm_bytes ( vec_new [String] ) ( _tk_build_byte_enc )
        ( vec_new [i] ) . spec pre . spec bos . spec eos . spec unk
        . spec add_bos . spec add_eos . spec add_space_prefix
        ( vec_new [i] ) ( vec_new [i] )
    }

    // types default to NORMAL when the source gave none
    = k ( vec_len [i] . t ttype )
    ~ < k nvocab {
        ( vec_push [i] . t ttype TT_NORMAL )
        = k + k 1
    }

    // Special-token index: every CONTROL / USER_DEFINED piece, plus the table
    // of first bytes so ordinary text is not scanned against the whole list.
    = k 0
    ~ < k 256 {
        ( vec_push [i] . t sp_first 0 )
        = k + k 1
    }
    = k 0
    ~ < k nvocab {
        : i ty ( _tk_geti . t ttype k TT_NORMAL )
        ? | == ty TT_CONTROL == ty TT_USER {
            : s pc ( _tk_piece_data t k )
            ? > ( nurl_str_len pc ) 0 {
                : i b0 ( nurl_str_get pc 0 )
                ( vec_push [i] . t sp_ids k )
                ( vec_set [i] . t sp_first b0 1 )
            } {}
        } {}
        = k + k 1
    }

    // byte → id table: SPM <0xNN> BYTE pieces; BPE remapped singles
    = k 0
    ~ < k 256 {
        ( vec_push [i] . t byte_id -1 )
        = k + k 1
    }
    ? spm_bytes {
        = k 0
        ~ < k nvocab {
            : i bv ( __tk_parse_byte_piece ( _tk_piece_data t k ) )
            ? >= bv 0 { ( vec_set [i] . t byte_id bv k ) } {}
            = k + k 1
        }
    } {
        = k 0
        ~ < k 256 {
            ?? ( vec_get [String] . t byte_enc k ) {
                T e → {
                    ?? ( __tk_get . t lookup ( string_data e ) ) {
                        T id → { ( vec_set [i] . t byte_id k id ) }
                        F → {}
                    }
                }
                F → {}
            }
            = k + k 1
        }
    }

    ^ @ !Tok String { T @ Tok { ( arc_new [TokImpl] t ) } }
}

// Let go of `t` now rather than at the end of its owner's scope.
@ tok_free sink Tok t → v {}

@ tok_n_vocab Tok t__h → i {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    ^ ( vec_len [String] . t pieces )
}

@ tok_bos Tok t__h → i {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    ^ . t bos
}

@ tok_eos Tok t__h → i {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    ^ . t eos
}

@ tok_unk Tok t__h → i {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    ^ . t unk
}

// ── SPM encode ──────────────────────────────────────────────────────

// Push token(s) for one unmerged symbol: vocab piece, else per-byte
// <0xNN>, else UNK once.
@ __tk_spm_emit TokImpl t s esc ( Slice u ) esc_v i off i len ( Vec i ) out → v {
    : String sym ( string_new )
    ( string_push_window sym esc_v off len )
    ?? ( __tk_get . t lookup ( string_data sym ) ) {
        T id → { ( vec_push [i] out id ) }
        F → {
            : ~ i j 0
            ~ < j len {
                : i bv ( slice_byte esc_v + off j )
                : i bid ( _tk_geti . t byte_id bv -1 )
                ? >= bid 0 { ( vec_push [i] out bid ) } {
                    ? >= . t unk 0 { ( vec_push [i] out . t unk ) } {}
                }
                = j + j 1
            }
        }
    }
}

// ── SPM bigram heap ─────────────────────────────────────────────────
// Parallel columns (score, left, right, size) of a binary max-heap.

// llama.cpp's order: the higher score first, the leftmost (lowest left
// index) among equal scores.
@ __tk_bg_before ( Vec f ) sc ( Vec i ) lf i a i b → b {
    : f sa ( __tk_getf sc a )
    : f sb ( __tk_getf sc b )
    ? > sa sb { ^ T } {}
    ? < sa sb { ^ F } {}
    ^ < ( _tk_geti lf a 0 ) ( _tk_geti lf b 0 )
}

@ __tk_bg_swap ( Vec f ) sc ( Vec i ) lf ( Vec i ) rt ( Vec i ) sz i a i b → v {
    : b _s1 ( vec_swap [f] sc a b )
    : b _s2 ( vec_swap [i] lf a b )
    : b _s3 ( vec_swap [i] rt a b )
    : b _s4 ( vec_swap [i] sz a b )
}

@ __tk_bg_push ( Vec f ) sc ( Vec i ) lf ( Vec i ) rt ( Vec i ) sz f score i l i r i n → v {
    ( vec_push [f] sc score )
    ( vec_push [i] lf l )
    ( vec_push [i] rt r )
    ( vec_push [i] sz n )
    : ~ i k - ( vec_len [f] sc ) 1
    ~ > k 0 {
        : i par / - k 1 2
        ? ( __tk_bg_before sc lf k par ) { ( __tk_bg_swap sc lf rt sz k par ) = k par } { = k 0 }
    }
}

// Drop the top entry: the last one takes its place and sinks.
@ __tk_bg_pop ( Vec f ) sc ( Vec i ) lf ( Vec i ) rt ( Vec i ) sz → v {
    : i last - ( vec_len [f] sc ) 1
    ( __tk_bg_swap sc lf rt sz 0 last )
    : ?f _p1 ( vec_pop [f] sc )
    : ?i _p2 ( vec_pop [i] lf )
    : ?i _p3 ( vec_pop [i] rt )
    : ?i _p4 ( vec_pop [i] sz )
    : ~ i k 0
    ~ T {
        : i c1 + * k 2 1
        ? >= c1 last { ^ v } {}
        : ~ i best c1
        : i c2 + c1 1
        ? < c2 last { ? ( __tk_bg_before sc lf c2 c1 ) { = best c2 } {} } {}
        ? ( __tk_bg_before sc lf best k ) { ( __tk_bg_swap sc lf rt sz k best ) = k best } { ^ v }
    }
}

// Push the pair (left, right) if the vocabulary knows their concatenation.
@ __tk_spm_try TokImpl t ( Slice u ) e_v String pair ( Vec i ) starts ( Vec i ) lens ( Vec f ) sc ( Vec i ) lf ( Vec i ) rt ( Vec i ) sz i left i right → v {
    ? | < left 0 < right 0 { ^ v } {}
    : i o1 ( _tk_geti starts left 0 )
    : i n + ( _tk_geti lens left 0 ) ( _tk_geti lens right 0 )
    ( string_clear pair )
    ( string_push_window pair e_v o1 n )
    ?? ( __tk_get . t lookup ( string_data pair ) ) {
        T id → { ( __tk_bg_push sc lf rt sz ( __tk_getf . t scores id ) left right n ) }
        F → {}
    }
}

@ __tk_spm_encode TokImpl t s text ( Vec i ) out → v {
    : ( Slice u ) text_v ( slice_of_str text )
    // escape: optional leading space, then every ' ' → ▁ (E2 96 81)
    : String esc ( string_new )
    ? & . t add_space_prefix > ( nurl_str_len text ) 0 {
        ( string_push_str esc `▁` )
    } {}
    : ~ i p 0
    : i tn ( nurl_str_len text )
    ~ < p tn {
        : i b2 ( slice_byte text_v p )
        ? == b2 32 { ( string_push_str esc `▁` ) } { ( string_push_char esc b2 ) }
        = p + p 1
    }
    : s e ( string_data esc )
    : i en ( string_len esc )
    // Measured once: utf8_decode would measure the whole text again for
    // every character.
    : ( Slice u ) e_v ( slice_of_str e )

    // split into UTF-8 characters: parallel start/len + doubly-linked
    // alive list (nxt/prv by symbol index, -1 = end)
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) lens ( vec_new [i] )
    : ( Vec i ) nxt ( vec_new [i] )
    : ( Vec i ) prv ( vec_new [i] )
    = p 0
    : ~ i nsym 0
    ~ < p en {
        : Utf8Dec d ( utf8_decode_at e_v p )
        ? < . d width 1 { = p en } {
            ( vec_push [i] starts p )
            ( vec_push [i] lens . d width )
            ( vec_push [i] nxt + nsym 1 )
            ( vec_push [i] prv - nsym 1 )
            = nsym + nsym 1
            = p + p . d width
        }
    }
    ? == nsym 0 {
        ^ v
    } {}
    ( vec_set [i] nxt - nsym 1 -1 )

    // bigram merge: highest-score vocab pair wins, leftmost on ties —
    // llama.cpp llm_tokenizer_spm order, and its algorithm: every adjacent
    // pair the vocabulary knows sits in a max-heap; the best is popped and
    // merged, and only the two pairs the merge creates are looked up. A
    // pair whose symbols changed since it was pushed (one merged away, or
    // lengths that no longer add up) is skipped when popped. Rescanning
    // every pair per merge was O(n²) lookups — 222 s for a 99 KB text.
    : String pair ( string_new )
    : ( Vec f ) hsc ( vec_new [f] )
    : ( Vec i ) hlf ( vec_new [i] )
    : ( Vec i ) hrt ( vec_new [i] )
    : ( Vec i ) hsz ( vec_new [i] )
    : ~ i j 0
    ~ >= j 0 {
        : i nj ( _tk_geti nxt j -1 )
        ( __tk_spm_try t e_v pair starts lens hsc hlf hrt hsz j nj )
        = j nj
    }
    ~ > ( vec_len [f] hsc ) 0 {
        : i l ( _tk_geti hlf 0 0 )
        : i r ( _tk_geti hrt 0 0 )
        : i size ( _tk_geti hsz 0 0 )
        ( __tk_bg_pop hsc hlf hrt hsz )
        : i ll ( _tk_geti lens l 0 )
        : i rl ( _tk_geti lens r 0 )
        ? & & > ll 0 > rl 0 == + ll rl size {
            ( vec_set [i] lens l + ll rl )
            ( vec_set [i] lens r 0 )
            : i nn ( _tk_geti nxt r -1 )
            ( vec_set [i] nxt l nn )
            ? >= nn 0 { ( vec_set [i] prv nn l ) } {}
            ( __tk_spm_try t e_v pair starts lens hsc hlf hrt hsz ( _tk_geti prv l -1 ) l )
            ( __tk_spm_try t e_v pair starts lens hsc hlf hrt hsz l nn )
        } {}
    }

    = j 0
    ~ >= j 0 {
        ( __tk_spm_emit t e e_v ( _tk_geti starts j 0 ) ( _tk_geti lens j 0 ) out )
        = j ( _tk_geti nxt j -1 )
    }
}

// ── BPE encode ──────────────────────────────────────────────────────

@ __tk_is_ascii_letter i b2 → b {
    ^ | & >= b2 65 <= b2 90 & >= b2 97 <= b2 122
}

@ __tk_is_ascii_digit i b2 → b { ^ & >= b2 48 <= b2 57 }

// GPT-2 contraction after an apostrophe at text[p]: returns the length
// INCLUDING the apostrophe, or 0.
@ __tk_contraction ( Slice u ) text_v i p i n → i {
    ? >= + p 1 n { ^ 0 } {}
    : i c1 ( slice_byte text_v + p 1 )
    ? | | == c1 115 == c1 116 | == c1 109 == c1 100 { ^ 2 } {}
    ? >= + p 2 n { ^ 0 } {}
    : i c2 ( slice_byte text_v + p 2 )
    ? & == c1 114 == c2 101 { ^ 3 } {}
    ? & == c1 118 == c2 101 { ^ 3 } {}
    ? & == c1 108 == c2 108 { ^ 3 } {}
    ^ 0
}

// The codepoint the byte at r belongs to (a continuation byte answers
// for the character it is part of), so a run that steps byte by byte
// classifies every byte of a character alike.
@ __tk_cp_at ( Slice u ) t i r i n → i {
    : ~ i k r
    ~ & > k 0 & < - r k 3 == & ( slice_byte t k ) 192 128 { = k - k 1 }
    : i b0 ( slice_byte t k )
    ? < b0 128 { ^ b0 } {}
    : i len ? >= b0 240 4 ? >= b0 224 3 ? >= b0 192 2 1
    ? | == len 1 > + k len n { ^ 65533 } {}
    : ~ i c & b0 ? == len 2 31 ? == len 3 15 7
    : ~ i j 1
    ~ < j len { = c | << c 6 & ( slice_byte t + k j ) 63 = j + j 1 }
    ^ c
}

// Bytes in the character that starts at p.
@ __tk_cp_len ( Slice u ) t i p i n → i {
    : i b0 ( slice_byte t p )
    : i len ? >= b0 240 4 ? >= b0 224 3 ? >= b0 192 2 1
    ^ ? > + p len n - n p len
}

// \p{L}, \p{N} and \s at byte r (ASCII answered without decoding).
@ __tk_letter_at ( Slice u ) t i r i n → b {
    : i b ( slice_byte t r )
    ? < b 128 { ^ ( __tk_is_ascii_letter b ) } {}
    ^ ( uc_is_letter ( __tk_cp_at t r n ) )
}

// A letter, or with `marks` a letter or a combining mark: the word class of
// qwen2's split (\p{L}) or qwen35's ([\p{L}\p{M}]).
@ __tk_word_at ( Slice u ) t i r i n b marks → b {
    : i b ( slice_byte t r )
    ? < b 128 { ^ ( __tk_is_ascii_letter b ) } {}
    : i c ( __tk_cp_at t r n )
    ? ( uc_is_letter c ) { ^ T } {}
    ^ & marks ( uc_is_mark c )
}

@ __tk_digit_at ( Slice u ) t i r i n → b {
    : i b ( slice_byte t r )
    ? < b 128 { ^ ( __tk_is_ascii_digit b ) } {}
    ^ ( uc_is_number ( __tk_cp_at t r n ) )
}

@ __tk_ws_at ( Slice u ) t i r i n → b {
    : i b ( slice_byte t r )
    ? < b 128 { ^ | == b 32 & >= b 9 <= b 13 } {}
    ^ ( uc_is_space ( __tk_cp_at t r n ) )
}

// qwen2's pre-tokenizer, alternation by alternation — the order is what
// decides the token ids:
//
//   1  (?i:'s|'t|'re|'ve|'m|'ll|'d)      case-insensitive contractions
//   2  [^\r\n\p{L}\p{N}]?\p{L}+          letters, optionally absorbing ONE
//                                        leading non-letter/digit char
//                                        (a space, but also "(" in "(foo")
//   3  \p{N}                              ONE digit (GPT-2 groups runs);
//                                        with `maxdig` 3 (llama3) \p{N}{1,3}:
//                                        up to three
//   4   ?[^\s\p{L}\p{N}]+[\r\n]*         punctuation run + trailing newlines
//   5  \s*[\r\n]+                        whitespace ending in newlines
//   6  \s+(?!\S)                         whitespace NOT followed by a
//                                        non-space — a run of k spaces
//                                        before a word yields k−1 here and
//                                        leaves the last space to rule 2
//   7  \s+                                anything left
//
// With `marks` (qwen35) the word class of 2 and 4 is [\p{L}\p{M}]: a run of
// letters goes on through a combining accent, and an accent is not
// punctuation.
@ __tk_pretoken_len_qwen2 ( Slice u ) text_v i p i n b marks i maxdig → i {
    : i b0 ( slice_byte text_v p )

    // 1
    ? == b0 39 {
        : i cl ( __tk_contraction_ci text_v p n )
        ? > cl 0 { ^ cl } {}
    } {}

    // 2 — the lead char must not be a letter, a digit or a newline; the
    // letters start after the whole of it (a CJK comma `，` is 3 bytes)
    ? & ! ( __tk_letter_at text_v p n ) & ! ( __tk_digit_at text_v p n ) & != b0 10 != b0 13 {
        : i lc ( __tk_cp_len text_v p n )
        ? & < + p lc n ( __tk_word_at text_v + p lc n marks ) {
            : ~ i r + p lc
            ~ & < r n ( __tk_word_at text_v r n marks ) { = r + r 1 }
            ^ - r p
        } {}
    } {}
    ? ( __tk_word_at text_v p n marks ) {
        : ~ i r p
        ~ & < r n ( __tk_word_at text_v r n marks ) { = r + r 1 }
        ^ - r p
    } {}

    // 3
    ? ( __tk_digit_at text_v p n ) {
        : ~ i r + p ( __tk_cp_len text_v p n )
        : ~ i nd 1
        ~ & & < nd maxdig < r n ( __tk_digit_at text_v r n ) {
            = r + r ( __tk_cp_len text_v r n )
            = nd + nd 1
        }
        ^ - r p
    } {}

    // 4 — an optional single space, then a punctuation run, then newlines
    : ~ i q p
    : ~ i lead 0
    ? & == b0 32 < + p 1 n {
        : i b1 ( slice_byte text_v + p 1 )
        ? & ! ( __tk_ws_at text_v + p 1 n ) & ! ( __tk_word_at text_v + p 1 n marks ) ! ( __tk_digit_at text_v + p 1 n ) {
            = q + p 1
            = lead 1
        } {}
    } {}
    ? | > lead 0 & ! ( __tk_ws_at text_v p n ) & ! ( __tk_word_at text_v p n marks ) ! ( __tk_digit_at text_v p n ) {
        : ~ i r q
        : ~ b more T
        ~ & more < r n {
            : i cc ( slice_byte text_v r )
            ? | | ( __tk_ws_at text_v r n ) ( __tk_word_at text_v r n marks ) ( __tk_digit_at text_v r n ) { = more F } { = r + r 1 }
        }
        ? > r q {
            ~ & < r n | == ( slice_byte text_v r ) 10 == ( slice_byte text_v r ) 13 { = r + r 1 }
            ^ - r p
        } {}
    } {}

    // 5/6/7 — whitespace
    : i ws ( __tk_ws_len text_v p n )
    ? > ws 0 { ^ ws } {}

    ^ 1
}

// The word class of tekken's split the codepoint at byte r is in: 1 an
// upper-case letter (\p{Lu}, \p{Lt}), 2 a lower-case one (\p{Ll}), 3 a letter
// without case or a combining mark (\p{Lm}, \p{Lo}, \p{M}), 0 none.
@ __tk_case_at ( Slice u ) t i r i n → i {
    : i b ( slice_byte t r )
    ? < b 128 { ^ ? & >= b 65 <= b 90 1 ? & >= b 97 <= b 122 2 0 } {}
    : i c ( __tk_cp_at t r n )
    ? ( uc_is_lower c ) { ^ 2 } {}
    ? ( uc_is_upper c ) { ^ 1 } {}
    ^ ? | ( uc_is_letter c ) ( uc_is_mark c ) 3 0
}

// The end of a word of tekken's split that starts at q (q: none does). With
// U = [\p{Lu}\p{Lt}\p{Lm}\p{Lo}\p{M}] and L = [\p{Ll}\p{Lm}\p{Lo}\p{M}]:
//   `low`    U*L+   U* takes all it can; where no L follows it gives back
//                   down to its last caseless character, which is one
//   ! `low`  U+L*
@ __tk_tekken_word ( Slice u ) t i q i n b low → i {
    : ~ i r q
    : ~ i last q  // the end of the last caseless character of U*
    : ~ i c ? < r n ( __tk_case_at t r n ) 0
    ~ | == c 1 == c 3 {
        = r + r ( __tk_cp_len t r n )
        ? == c 3 { = last r } {}
        = c ? < r n ( __tk_case_at t r n ) 0
    }
    ? & ! low == r q { ^ q } {}
    ? & low != c 2 { ^ last } {}
    ~ | == c 2 == c 3 {
        = r + r ( __tk_cp_len t r n )
        = c ? < r n ( __tk_case_at t r n ) 0
    }
    ^ r
}

// Mistral's pre-tokenizer (tekken), alternation by alternation:
//
//   1  [^\r\n\p{L}\p{N}]?U*L+            (U, L: __tk_tekken_word)
//   2  [^\r\n\p{L}\p{N}]?U+L*
//   3  \p{N}                             or, `num3`,
//      \p{N}{1,3}(?=(?:\p{N}{3})*(?!\p{N}))  what leaves threes to its right
//   4   ?[^\s\p{L}\p{N}]+[\r\n/]*
//   5  \s*[\r\n]+|\s+(?!\S)|\s+
//
// `digits`: how many digits the run at p has, where a group before p counted
// them (0: not known) — a caller that walks a text passes the same one on,
// and a long run is counted once, not once a group.
@ __tk_pretoken_len_tekken ( Slice u ) text_v i p i n b num3 inout i digits → i {
    : i b0 ( slice_byte text_v p )
    : b dig ( __tk_digit_at text_v p n )
    // 1, 2 — each with a lead character first, where the character at p can
    // be one, then without
    ? dig {} {
        : i q ? | | == b0 10 == b0 13 ( __tk_letter_at text_v p n ) p + p ( __tk_cp_len text_v p n )
        : ~ i alt 0
        ~ < alt 2 {
            ? > q p {
                : i e ( __tk_tekken_word text_v q n == alt 0 )
                ? > e q { ^ - e p } {}
            } {}
            : i e ( __tk_tekken_word text_v p n == alt 0 )
            ? > e p { ^ - e p } {}
            = alt + alt 1
        }
    }

    // 3
    ? dig {
        : i one ( __tk_cp_len text_v p n )
        ? num3 {} { ^ one }
        : ~ i r p
        ? == digits 0 {
            ~ & < r n ( __tk_digit_at text_v r n ) {
                = r + r ( __tk_cp_len text_v r n )
                = digits + digits 1
            }
        } {}
        : ~ i take ? == 0 % digits 3 3 % digits 3
        = digits - digits take
        = r p
        ~ > take 0 { = r + r ( __tk_cp_len text_v r n ) = take - take 1 }
        ^ - r p
    } {}

    // 4
    : ~ i r p
    ? & == b0 32 < + p 1 n { = r + p 1 } {}
    : i q0 r
    ~ & < r n ! | | ( __tk_ws_at text_v r n ) ( __tk_letter_at text_v r n ) ( __tk_digit_at text_v r n ) { = r + r ( __tk_cp_len text_v r n ) }
    ? > r q0 {
        ~ & < r n | | == ( slice_byte text_v r ) 10 == ( slice_byte text_v r ) 13 == ( slice_byte text_v r ) 47 { = r + r 1 }
        ^ - r p
    } {}

    // 5
    : i ws ( __tk_ws_len text_v p n )
    ^ ? > ws 0 ws ( __tk_cp_len text_v p n )
}

// Rules 5, 6 and 7 of qwen2's split, which every split here ends with: the
// white space at p, 0 when there is none.
@ __tk_ws_len ( Slice u ) text_v i p i n → i {
    ? ( __tk_ws_at text_v p n ) {} { ^ 0 }
    : ~ i r p
    ~ & < r n ( __tk_ws_at text_v r n ) { = r + r 1 }
    // 5: through the LAST newline inside the run, if any
    : ~ i nl -1
    : ~ i k p
    ~ < k r {
        : i cc ( slice_byte text_v k )
        ? | == cc 10 == cc 13 { = nl k } {}
        = k + k 1
    }
    ? >= nl 0 { ^ - + nl 1 p } {}
    // 6: a run followed by a non-space yields all but its last char —
    // a word rule (or the punctuation one) picks that one up as its
    // leading character
    // 7: else all of it
    ^ - ( __tk_ws_back text_v r p n ) p
}

// Where a white-space run [p, r) ends as a pre-token: before its last
// character when a non-space follows and it has another, else at r.
@ __tk_ws_back ( Slice u ) t i r i p i n → i {
    ? >= r n { ^ r } {}
    : i lastc ( __tk_cp_start t - r 1 p )
    ^ ? > lastc p lastc r
}

// The byte the character byte r belongs to starts at (not before p).
@ __tk_cp_start ( Slice u ) t i r i p → i {
    : ~ i k r
    ~ & > k p == & ( slice_byte t k ) 192 128 { = k - k 1 }
    ^ k
}

// Case-insensitive contraction after the apostrophe at text[p]
// ('s 't 're 've 'm 'll 'd, either case). Length includes the quote.
@ __tk_contraction_ci ( Slice u ) text_v i p i n → i {
    ? >= + p 1 n { ^ 0 } {}
    : i c1 ( __tk_lower ( slice_byte text_v + p 1 ) )
    ? | | == c1 115 == c1 116 | == c1 109 == c1 100 { ^ 2 } {}
    ? >= + p 2 n { ^ 0 } {}
    : i c2 ( __tk_lower ( slice_byte text_v + p 2 ) )
    ? & == c1 114 == c2 101 { ^ 3 } {}
    ? & == c1 118 == c2 101 { ^ 3 } {}
    ? & == c1 108 == c2 108 { ^ 3 } {}
    ^ 0
}

@ __tk_lower i c → i {
    ^ ? & >= c 65 <= c 90 + c 32 c
}

// One GPT-2 pre-token starting at p; returns its byte length (≥ 1).
@ __tk_pretoken_len ( Slice u ) text_v i p i n → i {
    : i b0 ( slice_byte text_v p )
    ? == b0 39 {
        : i cl ( __tk_contraction text_v p n )
        ? > cl 0 { ^ cl } {}
    } {}
    // ' ?<run>': a single leading space glues to a following letter /
    // digit / punct run
    : ~ i q p
    : ~ i lead 0
    ? & == b0 32 < + p 1 n {
        : i b1 ( slice_byte text_v + p 1 )
        ? ! ( __tk_ws_at text_v + p 1 n ) {
            = q + p 1
            = lead 1
        } {}
    } {}
    : i c ( slice_byte text_v q )
    ? ( __tk_letter_at text_v q n ) {
        : ~ i r q
        ~ & < r n ( __tk_letter_at text_v r n ) { = r + r 1 }
        ^ + lead - r q
    } {}
    ? ( __tk_digit_at text_v q n ) {
        : ~ i r q
        ~ & < r n ( __tk_digit_at text_v r n ) { = r + r 1 }
        ^ + lead - r q
    } {}
    ? ( __tk_ws_at text_v q n ) {
        // Whitespace run (only reachable with lead == 0). GPT-2's rule is
        // `\s+(?!\S)` BEFORE `\s+`: a run followed by a non-space gives its
        // LAST character back, so that the next token starts with it — " leading"
        // is one piece, not " " + "leading". Swallowing the whole run instead
        // produces ids no model has ever seen for text as ordinary as two
        // spaces. (The qwen2 variant below always had this; the default one did
        // not, and nothing noticed until a vocabulary without a merge for the
        // double space came along.)
        : ~ i r q
        ~ & < r n ( __tk_ws_at text_v r n ) { = r + r 1 }
        ^ - ( __tk_ws_back text_v r q n ) q
    } {}
    // punct run: neither ws nor letterish nor digit
    : ~ i r q
    : ~ b more T
    ~ & more < r n {
        : i cc ( slice_byte text_v r )
        ? | | ( __tk_ws_at text_v r n ) ( __tk_letter_at text_v r n ) ( __tk_digit_at text_v r n ) { = more F } { = r + r 1 }
    }
    ^ + lead - r q
}

// BPE-merge one pre-token (raw bytes text[off..off+len)) and append ids.
@ __tk_bpe_word TokImpl t ( Slice u ) text_v i off i len ( Vec i ) out → v {
    // word = remapped single-byte symbols
    : ( Vec String ) word ( vec_new [String] )
    : ~ i j 0
    ~ < j len {
        : i bv ( slice_byte text_v + off j )
        ?? ( vec_get [String] . t byte_enc bv ) {
            T e → { ( vec_push [String] word ( string_clone e ) ) }
            F → {}
        }
        = j + j 1
    }
    // ignore_merges (llama3, glm4, qwen4, tekken): a pre-token that is a whole piece is that piece
    ? | | == . t pre PRE_LLAMA3 == . t pre PRE_QWEN4 | == . t pre PRE_TEKKEN == . t pre PRE_TEKKEN3 {
        : String whole ( string_new )
        : ~ i w 0
        ~ < w ( vec_len [String] word ) {
            ?? ( vec_get [String] word w ) { T a → { ( string_push_str whole ( string_data a ) ) } F → {} }
            = w + w 1
        }
        ?? ( __tk_get . t lookup ( string_data whole ) ) {
            T id → {
                ( vec_push [i] out id )
                ^
            }
            F → {}
        }
    } {}
    // lowest-rank adjacent pair merges first (yoloe __bpe idiom, ranks
    // keyed as "A B" exactly as the merges array stores them)
    : String key ( string_new )
    : ~ b again T
    ~ again {
        = again F
        : ~ i best -1
        : ~ i best_rank 2147483647
        : ~ i k 0
        ~ < k - ( vec_len [String] word ) 1 {
            ( string_clear key )
            ?? ( vec_get [String] word k ) {
                T a → { ( string_push_str key ( string_data a ) ) }
                F → {}
            }
            ( string_push_char key 32 )
            ?? ( vec_get [String] word + k 1 ) {
                T b3 → { ( string_push_str key ( string_data b3 ) ) }
                F → {}
            }
            ?? ( __tk_get . t ranks ( string_data key ) ) {
                T r → {
                    ? < r best_rank {
                        = best k
                        = best_rank r
                    } {}
                }
                F → {}
            }
            = k + k 1
        }
        ? >= best 0 {
            // concat word[best] ++ word[best+1], drop word[best+1]: the right
            // piece leaves the word first, so the append reads a String of its own
            ?? ( vec_remove [String] word + best 1 ) {
                T b3 → {
                    ?? ( vec_get [String] word best ) {
                        T a → { ( string_push_str a ( string_data b3 ) ) }
                        F → {}
                    }
                }
                F → {}
            }
            = again T
        } {}
    }
    : ~ i k 0
    ~ < k ( vec_len [String] word ) {
        ?? ( vec_get [String] word k ) {
            T a → {
                ?? ( __tk_get . t lookup ( string_data a ) ) {
                    T id → { ( vec_push [i] out id ) }
                    F → { ? >= . t unk 0 { ( vec_push [i] out . t unk ) } {} }
                }
            }
            F → {}
        }
        = k + k 1
    }
}

// The text is measured once and every pre-token scanner reads the view:
// each of them used to measure it again from its start (strnlen per byte),
// which made encoding a corpus without special tokens quadratic.
@ __tk_bpe_encode TokImpl t s text ( Vec i ) out → v {
    : ( Slice u ) text_v ( slice_of_str text )
    : i n ( slice_len [u] text_v )
    // (qwen35 and qwen4 split alike: combining marks in the word class)
    : b marks | == . t pre PRE_QWEN35 == . t pre PRE_QWEN4
    : b q2 | | == . t pre PRE_QWEN2 marks == . t pre PRE_LLAMA3
    : b num3 == . t pre PRE_TEKKEN3
    : b tk | num3 == . t pre PRE_TEKKEN
    : ~ i p 0
    : ~ i digits 0
    ~ < p n {
        : i len ? tk ( __tk_pretoken_len_tekken text_v p n num3 digits ) ? q2
        ( __tk_pretoken_len_qwen2 text_v p n marks ? == . t pre PRE_LLAMA3 3 1 ) ( __tk_pretoken_len text_v p n )
        ( __tk_bpe_word t text_v p ? < len 1 1 len out )
        = p + p ? < len 1 1 len
    }
}

// ── gemma4 BPE encode (PRE_GEMMA4) ──────────────────────────────────

// Push the pair (left, right) if a merge joins their texts: its rank as a
// negative score, so the bigram heap pops the lowest rank first, the
// leftmost among equal ones — llama.cpp's llm_bigram_bpe order.
@ __tk_g4_try TokImpl t ( Slice u ) e_v String key ( Vec i ) starts ( Vec i ) lens ( Vec f ) sc ( Vec i ) lf ( Vec i ) rt ( Vec i ) sz i left i right → v {
    ? | < left 0 < right 0 { ^ v } {}
    : i n1 ( _tk_geti lens left 0 )
    : i n2 ( _tk_geti lens right 0 )
    ( string_clear key )
    ( string_push_window key e_v ( _tk_geti starts left 0 ) n1 )
    ( string_push_char key 32 )
    ( string_push_window key e_v ( _tk_geti starts right 0 ) n2 )
    ?? ( __tk_get . t ranks ( string_data key ) ) {
        T r → { ( __tk_bg_push sc lf rt sz - 0.0 # f r left right + n1 n2 ) }
        F → {}
    }
}

// One merged symbol's id(s): its piece, else its bytes' `<0xNN>` pieces
// (a byte with none is dropped, as llama.cpp drops it).
@ __tk_g4_emit TokImpl t ( Slice u ) e_v i off i len ( Vec i ) out → v {
    : String sym ( string_new )
    ( string_push_window sym e_v off len )
    ?? ( __tk_get . t lookup ( string_data sym ) ) {
        T id → { ( vec_push [i] out id ) }
        F → {
            : ~ i j 0
            ~ < j len {
                : i bid ( _tk_geti . t byte_id ( slice_byte e_v + off j ) -1 )
                ? >= bid 0 { ( vec_push [i] out bid ) } {}
                = j + j 1
            }
        }
    }
}

// One chunk (e_v[off, off + len): a run of newlines or a run of none):
// its characters merged by rank through the bigram heap — only the two
// pairs a merge creates are looked up (rescanning every pair per merge is
// quadratic, and a gemma4 chunk is a whole line).
@ __tk_g4_chunk TokImpl t ( Slice u ) e_v i off i len String key ( Vec i ) out → v {
    : i end + off len
    ? == ( slice_byte e_v off ) 10 {
        : String w ( string_new )
        ( string_push_window w e_v off len )
        ?? ( __tk_get . t lookup ( string_data w ) ) {
            T id → {
                ( vec_push [i] out id )
                ^
            }
            F → {}
        }
    } {}
    : ( Vec i ) starts ( vec_new [i] )
    : ( Vec i ) lens ( vec_new [i] )
    : ( Vec i ) nxt ( vec_new [i] )
    : ( Vec i ) prv ( vec_new [i] )
    : ~ i p off
    : ~ i nsym 0
    ~ < p end {
        : i w ( __tk_cp_len e_v p end )
        ( vec_push [i] starts p )
        ( vec_push [i] lens w )
        ( vec_push [i] nxt + nsym 1 )
        ( vec_push [i] prv - nsym 1 )
        = nsym + nsym 1
        = p + p w
    }
    ( vec_set [i] nxt - nsym 1 -1 )
    : ( Vec f ) hsc ( vec_new [f] )
    : ( Vec i ) hlf ( vec_new [i] )
    : ( Vec i ) hrt ( vec_new [i] )
    : ( Vec i ) hsz ( vec_new [i] )
    : ~ i j 0
    ~ < j - nsym 1 {
        ( __tk_g4_try t e_v key starts lens hsc hlf hrt hsz j + j 1 )
        = j + j 1
    }
    ~ > ( vec_len [f] hsc ) 0 {
        : i l ( _tk_geti hlf 0 0 )
        : i r ( _tk_geti hrt 0 0 )
        : i size ( _tk_geti hsz 0 0 )
        ( __tk_bg_pop hsc hlf hrt hsz )
        : i ll ( _tk_geti lens l 0 )
        : i rl ( _tk_geti lens r 0 )
        ? & & > ll 0 > rl 0 == + ll rl size {
            ( vec_set [i] lens l + ll rl )
            ( vec_set [i] lens r 0 )
            : i nn ( _tk_geti nxt r -1 )
            ( vec_set [i] nxt l nn )
            ? >= nn 0 { ( vec_set [i] prv nn l ) } {}
            ( __tk_g4_try t e_v key starts lens hsc hlf hrt hsz ( _tk_geti prv l -1 ) l )
            ( __tk_g4_try t e_v key starts lens hsc hlf hrt hsz l nn )
        } {}
    }
    = j 0
    ~ >= j 0 {
        ( __tk_g4_emit t e_v ( _tk_geti starts j 0 ) ( _tk_geti lens j 0 ) out )
        = j ( _tk_geti nxt j -1 )
    }
}

@ __tk_g4_encode TokImpl t s text ( Vec i ) out → v {
    : ( Slice u ) text_v ( slice_of_str text )
    : i tn ( slice_len [u] text_v )
    : String esc ( string_with_cap + tn 16 )
    : ~ i p 0
    ~ < p tn {
        : i b2 ( slice_byte text_v p )
        ? == b2 32 { ( string_push_str esc `▁` ) } { ( string_push_char esc b2 ) }
        = p + p 1
    }
    : ( Slice u ) e_v ( slice_of_str ( string_data esc ) )
    : i en ( slice_len [u] e_v )
    : String key ( string_new )
    = p 0
    ~ < p en {
        : i nl ? == ( slice_byte e_v p ) 10 1 0
        : ~ i q + p 1
        ~ & < q en == nl ? == ( slice_byte e_v q ) 10 1 0 { = q + q 1 }
        ( __tk_g4_chunk t e_v p - q p key out )
        = p q
    }
}

// ── public encode / decode ──────────────────────────────────────────

// The longest special-token piece matching `text` (its bytes `tv`, n of
// them) at `p`, or -1. Only called when text[p] is a byte some special piece
// starts with.
@ __tk_special_at TokImpl t ( Slice u ) tv i p i n → i {
    : ~ i best -1
    : ~ i best_len 0
    : ~ i j 0
    : i ns ( vec_len [i] . t sp_ids )
    ~ < j ns {
        : i id ( _tk_geti . t sp_ids j -1 )
        : s pc ( _tk_piece_data t id )
        : i pl ( nurl_str_len pc )
        ? & > pl best_len <= + p pl n {
            : ~ b eq T
            : ~ i c 0
            // A slice measured once, not nurl_str_get: `text` is the WHOLE
            // corpus here and nurl_str_get re-runs strlen on every call, which
            // turns this scan quadratic (2 MB took 98 s; 25 MB, hours)
            : ( Slice u ) pv ( slice_of_str pc )
            ~ & eq < c pl {
                ? != ( slice_byte tv + p c ) ( slice_byte pv c ) { = eq F } {}
                = c + c 1
            }
            ? eq { = best id = best_len pl } {}
        } {}
        = j + j 1
    }
    ^ ? >= best 0 best -1
}

// Encode one run of ordinary text (no special tokens inside it).
@ __tk_encode_raw TokImpl t s text ( Vec i ) out → v {
    ? == . t mode TOK_SPM { ( __tk_spm_encode t text out ) } ? == . t pre PRE_GEMMA4 { ( __tk_g4_encode t text out ) } { ( __tk_bpe_encode t text out ) }
}

@ tok_encode Tok t__h s text b add_special → ( Vec i ) {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    : ( Vec i ) out ( vec_new [i] )
    ? & & add_special . t add_bos >= . t bos 0 { ( vec_push [i] out . t bos ) } {}
    // Split the text on special tokens (`<start_of_turn>`, `<|im_start|>`, …)
    // and emit each as its own id — a chat template writes them as text, and
    // shredding them into ordinary pieces feeds the model a prompt it has
    // never seen. Only done under add_special, which is exactly llama.cpp's
    // parse_special: `nurllama tokenize --no-special` still treats the markers
    // as literal text.
    ? & add_special > ( vec_len [i] . t sp_ids ) 0 {
        // Measured once — nurl_str_get would run strlen over the whole
        // corpus once per BYTE
        : ( Slice u ) tv ( slice_of_str text )
        : i n ( slice_len [u] tv )
        : String buf ( string_new )
        : ~ i p 0
        ~ < p n {
            : i b0 ( slice_byte tv p )
            : ~ i hit -1
            ? != 0 ( _tk_geti . t sp_first b0 0 ) { = hit ( __tk_special_at t tv p n ) } {}
            ? >= hit 0 {
                ? > ( string_len buf ) 0 {
                    ( __tk_encode_raw t ( string_data buf ) out )
                    ( string_clear buf )
                } {}
                ( vec_push [i] out hit )
                = p + p ( nurl_str_len ( _tk_piece_data t hit ) )
            } {
                ( string_push_char buf b0 )
                = p + p 1
            }
        }
        ? > ( string_len buf ) 0 { ( __tk_encode_raw t ( string_data buf ) out ) } {}
    } {
        ( __tk_encode_raw t text out )
    }
    ? & & add_special . t add_eos >= . t eos 0 { ( vec_push [i] out . t eos ) } {}
    ^ out
}

// Raw bytes of one token: SPM BYTE pieces become their byte, ▁ becomes
// a space, control tokens become nothing; BPE pieces run the inverse
// byte remap.
@ tok_piece Tok t__h i id → ( Vec u ) { ^ ( __tk_piece ( arc_get [TokImpl] . t__h a ) id ) }

// The text of piece `id` as stored in the vocabulary (borrowed: valid while
// the Tok is; "" out of range).
@ tok_piece_str Tok t__h i id → s { ^ ( _tk_piece_data ( arc_get [TokImpl] . t__h a ) id ) }

// The id of the piece whose stored text is `text` exactly, -1 when the
// vocabulary has none.
@ tok_id_of Tok t__h s text → i {
    ?? ( __tk_get . ( arc_get [TokImpl] . t__h a ) lookup text ) {
        T id → { ^ id }
        F → { ^ -1 }
    }
}

@ __tk_piece TokImpl t i id → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ? | < id 0 >= id ( vec_len [String] . t pieces ) { ^ out } {}
    : i ty ( _tk_geti . t ttype id TT_NORMAL )
    ? == ty TT_CONTROL { ^ out } {}
    : s p ( _tk_piece_data t id )
    : ( Slice u ) p_v ( slice_of_str p )
    ? | == . t mode TOK_SPM == . t pre PRE_GEMMA4 {
        ? == ty TT_BYTE {
            : i bv ( __tk_parse_byte_piece p )
            ? >= bv 0 {
                ( vec_push [u] out # u bv )
                ^ out
            } {}
        } {}
        // copy piece bytes, ▁ (E2 96 81) → ' '
        : i n ( nurl_str_len p )
        : ~ i j 0
        ~ < j n {
            : i b2 ( slice_byte p_v j )
            ? & & == b2 226 < + j 2 n & == ( slice_byte p_v + j 1 ) 150 == ( slice_byte p_v + j 2 ) 129 {
                ( vec_push [u] out # u 32 )
                = j + j 3
            } {
                ( vec_push [u] out # u b2 )
                = j + j 1
            }
        }
        ^ out
    } {}
    // BPE: decode remapped codepoints back to bytes
    : ~ i j 0
    : i n ( nurl_str_len p )
    ~ < j n {
        : Utf8Dec d ( utf8_decode_at p_v j )
        ? < . d width 1 { = j n } {
            // find the byte whose enc codepoint is d.cp — 256-entry scan
            // is fine at decode granularity
            : ~ i bv 0
            : ~ i hit -1
            ~ < bv 256 {
                ?? ( vec_get [String] . t byte_enc bv ) {
                    T e → {
                        : Utf8Dec de ( utf8_decode ( string_data e ) 0 )
                        ? == . de cp . d cp { = hit bv = bv 256 } { = bv + bv 1 }
                    }
                    F → { = bv + bv 1 }
                }
            }
            ? >= hit 0 { ( vec_push [u] out # u hit ) } {}
            = j + j . d width
        }
    }
    ^ out
}

@ tok_decode Tok t__h ( Vec i ) ids → ( Vec u ) {
    : TokImpl t ( arc_get [TokImpl] . t__h a )
    : ( Vec u ) out ( vec_new [u] )
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        : ( Vec u ) pb ( __tk_piece t ( _tk_geti ids k -1 ) )
        ( vec_extend [u] out pb )
        = k + k 1
    }
    ^ out
}
