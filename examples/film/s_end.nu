// s_end.nu — what is still open, what to paste, and two words.

$ `kit.nu`
$ `s_open.nu`

: f ENDT 74.5

@ hole i k → s {
    ^ ?? k {
        0 → `#1980  one value as two arguments`
        1 → `#1981  a closure that resets an inout`
        2 → `#1989  a closure over a borrowed view`
        3 → `#2005  a sink parameter with no copy`
        4 → `#2049  a destructor run twice`
        _ → `#2055  a copy that panics halfway`
    }
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ honest Cv c * Pen p f t → v {
    : f a ( cue `h1` 0 ) : f op ( cue `h1` 2 ) : f so ( cue `h1` 10 )
    : f in ( ease_out / - t - a 0.3 0.6 ) : f out ( ease_io ( lin - so 0.1 + so 0.9 t ) )
    ( pen_id p ) ( disc p 540.0 1000.0 400.0 ) ( glow c p ( c_amber ) * 0.05 - 1.0 out 180.0 )
    ( pose p 0.0 + ( mix 260.0 70.0 in ) * 60.0 out * 900.0 out ( mix 0.55 0.12 in ) ( mix 0.3 + 0.05 * 0.5 out in ) 0.0 1.0 )
    ( pen_move p -480.0 -400.0 )
    : f al * in - 1.0 * 0.92 out
    ( window c p 960.0 800.0 `docs/LIMITATIONS.md` al ( c_amber ) 1.1 )
    ( word_in c p ( u8f ) `Six soundness holes` 66.0 60.0 160.0 ( c_white ) * al ( lin op + op 0.25 t ) )
    ( word_in c p ( u8f ) `are known open` 66.0 60.0 234.0 ( scale3 ( c_amber ) 1.2 ) * al ( lin + op 0.12 + op 0.4 t ) )
    : ~ i k 0
    ~ < k 6 {
        : f q ( lin + op * 0.20 # f k + + op * 0.20 # f k 0.25 t )
        : f y + 330.0 * 62.0 # f k
        ? > q 0.0 {
            ( disc p 74.0 - y 10.0 * 8.0 ( ease_back q ) ) ( paint c p ( scale3 ( c_amber ) 1.6 ) al )
            : f z ( text p ( m5 ) ( hole k ) 33.0 104.0 y ) ( paint c p ( c_white ) * * 0.92 al q )
        } {}
        = k + k 1
    }
    ( word_in c p ( u6 ) `Pick one and help close it.` 40.0 60.0 742.0 ( scale3 ( c_mint ) 1.15 ) * al ( lin + op 1.2 + op 1.5 t ) )
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ paste Cv c * Pen p f t → v {
    : f a ( cue `h2` 0 ) : f th ( cue `h2` 4 ) : f tn ( cue `h2` 6 ) : f pv ( cue `h2` 9 )
    : f in ( ease_out / - t - a 0.35 0.55 )
    : f two ( ease_io ( lin - tn 0.2 + tn 0.35 t ) )
    ( pen_id p ) ( disc p 540.0 980.0 380.0 ) ( glow c p ( c_teal ) + 0.08 * 0.10 two 180.0 )
    ( pose p 0.0 ( mix 420.0 + 30.0 * 0.0 two in ) 0.0 ( mix -0.5 -0.06 in ) ( mix 0.35 0.05 in ) 0.0 + 1.0 * 0.03 ( lin a ENDT t ) )
    ( pen_move p -490.0 -330.0 )
    ( window c p 980.0 ( mix 470.0 690.0 two ) `Claude Code` in ( c_mint ) + 1.2 * 1.2 ( hit t th 0.4 ) )
    : f z ( text p ( m8 ) `>` 52.0 48.0 168.0 ) ( paint c p ( scale3 ( c_mint ) 1.3 ) in )
    ? < t th {
        ? < % # i * t 4.0 2 1 { ( rect p 100.0 124.0 26.0 54.0 ) ( paint c p ( c_mint ) in ) } {}
    } {
        // pasted: there all at once, still selected for a moment
        : f se ( hit t th 0.35 )
        : ~ i k 0
        ~ < k 4 {
            : s ln ?? k { 0 → `Install NURL from` 1 → `nurl-lang.org, read` 2 → `its docs, and build` _ → `me Game of Life.` }
            : f y + 168.0 * 76.0 # f k
            ? > se 0.02 { ( rrect p 92.0 - y 52.0 + 16.0 ( width ( m8 ) ln 60.0 ) 70.0 6.0 ) ( paint c p ( c_mint ) * 0.6 se ) } {}
            : f z2 ( text p ( m8 ) ln 60.0 100.0 y ) ( paint c p ( scale3 ( c_white ) 1.05 ) 1.0 )
            = k + k 1
        }
    }
    ? > two 0.3 {
        : f al ( sat / - two 0.3 0.5 )
        ( rect p 48.0 452.0 884.0 2.0 ) ( paint c p ( scale3 ( c_teal ) 0.6 ) al )
        : f z3 ( text p ( m8 ) `>` 88.0 48.0 588.0 ) ( paint c p ( scale3 ( c_mint ) 1.6 ) al )
        : s pr `prove it`
        : i sh # i * 8.01 ( lin - pv 0.45 pv t )
        ? > sh 0 { : f z4 ( text_run p ( m8 ) pr 0 sh 104.0 130.0 588.0 0.0 T ) ( paint2 c p ( scale3 ( c_white ) 1.2 ) ( scale3 ( c_mint ) 1.1 ) 1.0 T 1.0 0.0 ) } {}
        ? & < sh 8 < % # i * t 6.0 2 1 { ( rect p + 134.0 * 62.4 # f sh 506.0 40.0 92.0 ) ( paint c p ( scale3 ( c_mint ) 1.5 ) al ) } {}
    } {}
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ last_card Cv c * Pen p f t i sub → v {
    ( mark c p t ENDT 800.0 sub )
    : f q - t ENDT
    : f k ( ease_back ( lin 0.0 0.35 q ) )
    ( pose p 0.0 420.0 0.0 0.0 0.0 0.0 * ( fmax 0.1 k ) + 1.0 * 0.025 ( lin 0.0 2.5 q ) )
    ( text_c p ( u8f ) `Prove it.` 214.0 0.0 0.0 )
    ( paint2 c p ( scale3 ( c_white ) + 1.1 * 2.0 ( hit q 0.0 0.3 ) ) ( mix3 ( c_white ) ( c_mint ) 0.55 ) ( ramp 0.0 0.1 q ) T 1.0 0.0 )
    ( pen_id p )
    ( word_in_c c p ( u8f ) `nurl-lang.org` 66.0 540.0 1494.0 ( scale3 ( c_mint ) 1.25 ) ( lin 0.45 0.75 q ) )
    ( word_in_c c p ( u6 ) `open source · contributors welcome` 36.0 540.0 1548.0 ( scale3 ( c_white ) 0.7 ) ( lin 0.6 0.9 q ) )
}

// SAFETY: c and p are W × H, the fonts and the timeline are loaded.
raw @ ending Cv c * Pen p f t i sub → v {
    ( cv_fill c ( c_bg ) )
    ? >= t ENDT { ( last_card c p t sub ) ^ } {}
    : f a - ( cue `h2` 0 ) 0.30
    ? < t a { ( honest c p t ) } { ( paste c p t ) }
}
