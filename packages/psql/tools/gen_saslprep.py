"""Writes src/saslprep.nu: python3 tools/gen_saslprep.py > src/saslprep.nu

The tables are RFC 3454's, as Python's stringprep has them.
"""
import stringprep as S
import sys


def ranges(pred):
    out = []
    for c in range(0x110000):
        if pred(chr(c)):
            if out and out[-1][1] == c - 1:
                out[-1][1] = c
            else:
                out.append([c, c])
    return out


def text(rs):
    flat = [str(x) for r in rs for x in r]
    return "\n".join(" ".join(flat[k:k + 16]) for k in range(0, len(flat), 16))


refused = ranges(lambda c: not "\ud800" <= c <= "\udfff" and (
    S.in_table_a1(c) or S.in_table_c12(c) or S.in_table_c21_c22(c) or S.in_table_c3(c) or S.in_table_c4(c)
    or S.in_table_c5(c) or S.in_table_c6(c) or S.in_table_c7(c) or S.in_table_c8(c) or S.in_table_c9(c)))
spaces = ranges(S.in_table_c12)
nothing = ranges(S.in_table_b1)
rtl = ranges(S.in_table_d1)
ltr = ranges(S.in_table_d2)

sys.stdout.reconfigure(encoding="utf-8", newline="\n")
print(f"""// packages/psql/src/saslprep.nu — a password as SCRAM has it: SASLprep
// (RFC 4013), so that one typed another way ("é" as one code point or two,
// a wide space) is the same password. Written by tools/gen_saslprep.py:
// change that.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/uninorm.nu`
$ `stdlib/std/utf8.nu`

// Ranges of code points, first and last (RFC 3454): spaces (C.1.2); what is
// dropped (B.1); what no password has (A.1, C); right to left (D.1); left to
// right (D.2).
: s __PG_PREP_SPACES `{text(spaces)}`

: s __PG_PREP_NOTHING `{text(nothing)}`

: s __PG_PREP_REFUSED `{text(refused)}`

: s __PG_PREP_RTL `{text(rtl)}`

: s __PG_PREP_LTR `{text(ltr)}`

@ __pg_ranges s text → ( Vec i ) {{
    : ( Slice u ) t ( slice_of_str text )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i x 0
    : ~ i k 0
    ~ < k ( slice_len [u] t ) {{
        : i c ( slice_byte t k )
        ? >= c 48 {{ = x + * x 10 - c 48 }} {{ ( vec_push [i] out x ) = x 0 }}
        = k + k 1
    }}
    ( vec_push [i] out x )
    ^ out
}}

@ __pg_in_ranges ( Vec i ) ranges i c → b {{
    : ( Slice i ) r ( slice_from_vec [i] ranges )
    : ~ i lo 0
    : ~ i hi / ( slice_len [i] r ) 2
    ~ < lo hi {{
        : i mid / + lo hi 2
        ? < c ( slice_at [i] r * mid 2 ) {{ = hi mid }} {{
            ? > c ( slice_at [i] r + * mid 2 1 ) {{ = lo + mid 1 }} {{ ^ T }}
        }}
    }}
    ^ F
}}

// The password prepared. One that SASLprep refuses, or that is not UTF-8, is
// used as it is, and so is any of ASCII alone: the server does the same.
@ _pg_saslprep s password → String {{ ^ ?? ( __pg_prepared password ) {{ T x → x F → ( string_from password ) }} }}

@ __pg_prepared s password → ?String {{
    : ( Slice u ) t ( slice_of_str password )
    : ~ i a 0
    ~ & < a ( slice_len [u] t ) < ( slice_byte t a ) 128 {{ = a + a 1 }}
    ? | == a ( slice_len [u] t ) ! ( utf8_valid password ) {{ ^ @ ?String {{ F }} }} {{}}
    : ( Vec i ) spaces ( __pg_ranges __PG_PREP_SPACES )
    : ( Vec i ) nothing ( __pg_ranges __PG_PREP_NOTHING )
    : ( Vec i ) cps ( utf8_codepoints password )
    : ( Vec i ) mapped ( vec_new [i] )
    ~ c cps {{
        ? ( __pg_in_ranges spaces c ) {{ ( vec_push [i] mapped 32 ) }} {{
            ? ! ( __pg_in_ranges nothing c ) {{ ( vec_push [i] mapped c ) }} {{}}
        }}
    }}
    : i n ( vec_len [i] mapped )
    ? == n 0 {{ ^ @ ?String {{ F }} }} {{}}
    : ( Vec i ) refused ( __pg_ranges __PG_PREP_REFUSED )
    : ( Vec i ) rtl ( __pg_ranges __PG_PREP_RTL )
    : ( Vec i ) ltr ( __pg_ranges __PG_PREP_LTR )
    : ~ b right F
    : ~ b left F
    // (Looked at before the normal form is made, as PostgreSQL does; the RFC
    // looks after it. What counts is to come to the password that it has.)
    ~ c mapped {{
        ? ( __pg_in_ranges refused c ) {{ ^ @ ?String {{ F }} }} {{}}
        ? ( __pg_in_ranges rtl c ) {{ = right T }} {{}}
        ? ( __pg_in_ranges ltr c ) {{ = left T }} {{}}
    }}
    // One with letters from right to left starts and ends with one, and has
    // none of the others.
    ? right {{
        : ( Slice i ) f ( slice_from_vec [i] mapped )
        ? | left ! & ( __pg_in_ranges rtl ( slice_at [i] f 0 ) ) ( __pg_in_ranges rtl ( slice_at [i] f - n 1 ) ) {{ ^ @ ?String {{ F }} }} {{}}
    }} {{}}
    ^ @ ?String {{ T ( utf8_from_codepoints ( uninorm_cps mapped T T ) ) }}
}}""")
