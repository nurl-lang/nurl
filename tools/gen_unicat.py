import unicodedata, sys
def ranges(pred):
    out=[];start=None
    for cp in range(0x110000):
        ok=pred(cp)
        if ok and start is None: start=cp
        if not ok and start is not None: out.append((start,cp-1)); start=None
    if start is not None: out.append((start,0x10FFFF))
    return out
L=ranges(lambda c: unicodedata.category(chr(c)).startswith('L'))
N=ranges(lambda c: unicodedata.category(chr(c)).startswith('N'))
M=ranges(lambda c: unicodedata.category(chr(c)).startswith('M'))
S=ranges(lambda c: chr(c).isspace())
# The case tables alternate (Ā ā Ă ă …): one-codepoint ranges two apart
# are one (first, last, step) entry.
def stepped(rs):
    out=[];k=0
    while k<len(rs):
        a,b=rs[k]
        j=k
        if a==b:
            while j+1<len(rs) and rs[j+1][0]==rs[j+1][1] and rs[j+1][0]==rs[j][0]+2: j+=1
        if j>k: out.append((a,rs[j][0],2)); k=j+1
        else: out.append((a,b,1)); k+=1
    return out
U=stepped(ranges(lambda c: unicodedata.category(chr(c)) in ('Lu','Lt')))
W=stepped(ranges(lambda c: unicodedata.category(chr(c))=='Ll'))
# A table is one string literal, read at start: thousands of pushes in one
# function cost the linker's optimiser minutes in every program that
# imports this module.
def body(name,rs):
    flat=[str(x) for r in rs for x in r]
    lines=[" ".join(flat[k:k+16]) for k in range(0,len(flat),16)]
    return "\n".join([f"@ __uc_{name}_make → ( Arc ( Vec i ) ) {{",
        f"    ^ ( __uc_table {len(flat)} `"+"\n".join(lines)+"` )","}","",
        f": ( Arc ( Vec i ) ) g_uc_{name} ( __uc_{name}_make )",""])
print(f"""// stdlib/std/unicat.nu — Unicode general categories a tokenizer's
// pre-tokenizer asks about: is a codepoint a letter (\\p{{L}}), a mark
// (\\p{{M}}), a number (\\p{{N}}), white space (\\s), and of the letters an
// upper-case (\\p{{Lu}}, \\p{{Lt}}) or a lower-case one (\\p{{Ll}})? Generated from
// Unicode {unicodedata.unidata_version} (Python's unicodedata) by tools/gen_unicat.py: sorted
// [first, last] ranges, built once at start and searched by halves.
$ `stdlib/core/vec.nu`
$ `stdlib/std/arc.nu`
$ `stdlib/core/slice.nu`

// The `n` numbers `text` holds, a space or a newline between two.
@ __uc_table i n s text → ( Arc ( Vec i ) ) {{
    : ( Slice u ) t ( slice_of_str text )
    : i len ( slice_len [u] t )
    : ( Vec i ) v ( vec_with_cap [i] n )
    : ~ i x 0
    : ~ i k 0
    ~ < k len {{
        : i c ( slice_byte t k )
        ? >= c 48 {{ = x + * x 10 - c 48 }} {{
            ( vec_push [i] v x )
            = x 0
        }}
        = k + k 1
    }}
    ( vec_push [i] v x )
    ^ ( arc_new [( Vec i )] v )
}}

// Is `c` inside one of the ranges `rs` holds (first, last, first, …)?
@ __uc_in ( Vec i ) rs i c → b {{
    : ( Slice i ) r ( slice_from_vec [i] rs )
    : ~ i lo 0
    : ~ i hi / ( slice_len [i] r ) 2
    ~ < lo hi {{
        : i mid / + lo hi 2
        : i k * mid 2
        ? < c ( slice_at [i] r k ) {{ = hi mid }} {{
            ? > c ( slice_at [i] r + k 1 ) {{ = lo + mid 1 }} {{ ^ T }}
        }}
    }}
    ^ F
}}

// The same for ranges with a step (first, last, step, first, …): of
// first … last every step-th codepoint.
@ __uc_in_step ( Vec i ) rs i c → b {{
    : ( Slice i ) r ( slice_from_vec [i] rs )
    : ~ i lo 0
    : ~ i hi / ( slice_len [i] r ) 3
    ~ < lo hi {{
        : i mid / + lo hi 2
        : i k * mid 3
        ? < c ( slice_at [i] r k ) {{ = hi mid }} {{
            ? > c ( slice_at [i] r + k 1 ) {{ = lo + mid 1 }} {{ ^ == 0 % - c ( slice_at [i] r k ) ( slice_at [i] r + k 2 ) }}
        }}
    }}
    ^ F
}}

{body('l',L)}
{body('m',M)}
{body('n',N)}
{body('s',S)}
{body('u',U)}
{body('w',W)}
// A letter: general category L (Lu Ll Lt Lm Lo).
@ uc_is_letter i c → b {{
    ? < c 128 {{ ^ | & >= c 65 <= c 90 & >= c 97 <= c 122 }} {{}}
    ^ ( __uc_in ( arc_get [( Vec i )] g_uc_l ) c )
}}

// An upper-case or title-case letter: general categories Lu and Lt.
@ uc_is_upper i c → b {{
    ? < c 128 {{ ^ & >= c 65 <= c 90 }} {{}}
    ^ ( __uc_in_step ( arc_get [( Vec i )] g_uc_u ) c )
}}

// A lower-case letter: general category Ll. (A letter that is neither —
// Lm, Lo: a CJK ideograph, an Arabic letter — has no case.)
@ uc_is_lower i c → b {{
    ? < c 128 {{ ^ & >= c 97 <= c 122 }} {{}}
    ^ ( __uc_in_step ( arc_get [( Vec i )] g_uc_w ) c )
}}

// A mark: general category M (Mn Mc Me): a combining accent, a vowel
// sign. A pre-tokenizer that reads `[\\p{{L}}\\p{{M}}]+` (qwen35's) keeps
// "e" + U+0301 inside its word; one that knows only letters cuts the
// word at the accent. ASCII has none.
@ uc_is_mark i c → b {{
    ? < c 128 {{ ^ F }} {{}}
    ^ ( __uc_in ( arc_get [( Vec i )] g_uc_m ) c )
}}

// A number: general category N (Nd Nl No).
@ uc_is_number i c → b {{
    ? < c 128 {{ ^ & >= c 48 <= c 57 }} {{}}
    ^ ( __uc_in ( arc_get [( Vec i )] g_uc_n ) c )
}}

// White space, as a regex's \\s means it.
@ uc_is_space i c → b {{
    ? < c 128 {{ ^ | == c 32 & >= c 9 <= c 13 }} {{}}
    ^ ( __uc_in ( arc_get [( Vec i )] g_uc_s ) c )
}}""")
print(len(L),len(M),len(N),len(S),len(U),len(W),file=sys.stderr)
