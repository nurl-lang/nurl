// stdlib/std/float.nu — IEEE-754 double helpers (libm bridge)
//
// Pure-NURL FFI to libm — `sqrt` / `fabs` / `sin` / `cos` / … are
// declared directly via `& `m` @ … → …` below, no `runtime.c`
// pass-through. All trigonometric functions take/return radians;
// `atan2 y x` returns the principal angle of the point (x, y).
//
//   ( float_abs   x )       → f
//   ( float_sqrt  x )       → f
//   ( float_floor x )       → f
//   ( float_ceil  x )       → f
//   ( float_round x )       → f      half-away-from-zero
//   ( float_pow   x y )     → f      x^y, allows fractional and negative y
//   ( float_log   x )       → f      natural log   } the same bits on every
//   ( float_exp   x )       → f      e^x           } host (see below)
//   ( float_sin / cos / tan x ) → f
//   ( float_atan2 y x )     → f      angle of (x, y), range [-π, π]
//   ( float_trunc x )       → f      round toward zero
//   ( float_cbrt  x )       → f      real cube root (handles x < 0)
//   ( float_hypot x y )     → f      sqrt(x²+y²) without over/underflow
//   ( float_log2  x )       → f      base-2 log
//   ( float_log10 x )       → f      base-10 log
//   ( float_erf   x )       → f      Gauss error function
//   ( float_erfc  x )       → f      1 − erf(x), accurate in the tail
//   ( float_sign  x )       → f      -1.0 / 0.0 / +1.0 (0 and NaN → 0.0)
//
// Predicates (no libm needed — pure NURL):
//   ( float_is_nan x )      → b      NaN ≠ itself by IEEE-754
//   ( float_is_inf x )      → b      +∞ or −∞
//
// The two values no literal can spell:
//   ( float_nan )           → f      a quiet NaN — "no value" in a stream of doubles
//   ( float_inf )           → f      +∞ (negate for −∞)
//
// Strict parser:
//   ( float_parse s )       → ! f ParseErr
//     - empty string                → Empty
//     - leading whitespace ok       → BadFormat only on real malformed input
//     - trailing garbage / overflow → BadFormat
//   ( float_parse_slice b ) → ! f ParseErr   the same of a view
//
// Constants exported as module-level globals:
//   PI       = 3.141592653589793
//   E        = 2.718281828459045
//   TAU      = 2·π = 6.283185307179586
//   PI_2     = π/2
//   SQRT_2   = 1.4142135623730951
//   LN_2     = 0.6931471805599453
//   LN_10    = 2.302585092994046

$ `stdlib/core/string.nu`
$ `stdlib/core/errors.nu`

// ── Constants ──────────────────────────────────────────────────────

: f PI 3.141592653589793
: f E 2.718281828459045
: f TAU 6.283185307179586
: f PI_2 1.5707963267948966
: f SQRT_2 1.4142135623730951
: f LN_2 0.6931471805599453
: f LN_10 2.302585092994046

// ── libm FFI (pure NURL — direct linker calls to libm) ────────────
//
// On glibc/musl/macOS-libsystem these are plain `double f(double)`
// exports from libm.so / libSystem; on Windows MSVCRT/UCRT they're
// part of the C runtime and resolve under the same name. `m` is
// in `__ffi_lib_check`'s whitelist so no `stdlib/runtime.m`
// sentinel is needed.

& `m` @ sqrt f x → f

& `m` @ fabs f x → f

& `m` @ floor f x → f

& `m` @ ceil f x → f

& `m` @ round f x → f

// Round to the nearest integer, ties to even (IEEE 754 roundTiesToEven, the
// default rounding mode) — wasm's `f*.nearest`, where `round` takes ties
// away from zero.
& `m` @ rint f x → f

& `m` @ log f x → f

& `m` @ exp f x → f

& `m` @ sin f x → f

& `m` @ cos f x → f

& `m` @ tan f x → f

& `m` @ pow f x f y → f

& `m` @ atan2 f y f x → f

& `m` @ trunc f x → f

& `m` @ cbrt f x → f

& `m` @ hypot f x f y → f

& `m` @ log2 f x → f

& `m` @ log10 f x → f

& `m` @ erf f x → f

& `m` @ erfc f x → f

// float_exp / float_log are NURL's own, not libm's (AGORA-568): glibc,
// UCRT, MinGW and macOS round them differently, so a program gave other
// numbers on another OS. These give the same bits everywhere, within 0.52
// ulp (stdlib/nurl_detmath.h: musl's table-driven exp and log, without
// fma). The raw `exp` / `log` above stay the host's.
& `c` @ nurl_det_exp f x → f

& `c` @ nurl_det_log f x → f

// ── float_* wrappers ──────────────────────────────────────────────

@ float_abs f x → f { ^ ( fabs x ) }

@ float_sqrt f x → f { ^ ( sqrt x ) }

@ float_floor f x → f { ^ ( floor x ) }

@ float_ceil f x → f { ^ ( ceil x ) }

@ float_round f x → f { ^ ( round x ) }

@ float_round_even f x → f { ^ ( rint x ) }

@ float_log f x → f { ^ ( nurl_det_log x ) }

@ float_exp f x → f { ^ ( nurl_det_exp x ) }

@ float_sin f x → f { ^ ( sin x ) }

@ float_cos f x → f { ^ ( cos x ) }

@ float_tan f x → f { ^ ( tan x ) }

@ float_pow f x f y → f { ^ ( pow x y ) }

@ float_atan2 f y f x → f { ^ ( atan2 y x ) }

// Round toward zero (drop the fractional part). Distinct from floor:
// trunc(-2.7) = -2.0 where floor(-2.7) = -3.0.
@ float_trunc f x → f { ^ ( trunc x ) }

// Real cube root — handles negative inputs (cbrt(-8) = -2.0), unlike
// pow(x, 1.0/3.0) which is NaN for x < 0.
@ float_cbrt f x → f { ^ ( cbrt x ) }

// The Gauss error function, erf(x) = 2/√π ∫₀ˣ e^{−t²} dt. The building
// block of the normal distribution's CDF — and of exact GELU,
// 0.5x(1 + erf(x/√2)), which is what torch's nn.GELU computes by
// default (its `approximate="tanh"` form is a different function that
// differs in the fourth decimal).
@ float_erf f x → f { ^ ( erf x ) }

// 1 − erf(x), computed directly. For x ≳ 3 the subtraction in
// `1 − erf(x)` cancels almost everything; this keeps the precision.
@ float_erfc f x → f { ^ ( erfc x ) }

// sqrt(x*x + y*y) without intermediate overflow/underflow (libm hypot).
@ float_hypot f x f y → f { ^ ( hypot x y ) }

// Base-2 / base-10 logarithms (libm). Domain error (x <= 0) yields the
// platform libm result (-inf at 0, NaN below) — probe with float_is_*.
@ float_log2 f x → f { ^ ( log2 x ) }

@ float_log10 f x → f { ^ ( log10 x ) }

// Sign as a float: -1.0 / 0.0 / +1.0. Zero and NaN both map to 0.0
// (NaN compares false to everything).
@ float_sign f x → f {
    ? < x 0.0 { ^ - 0.0 1.0 } {}
    ? > x 0.0 { ^ 1.0 } {}
    ^ 0.0
}

// ── Predicates ─────────────────────────────────────────────────────

// NURL's `!=` lowers to `fcmp one` (ordered), so the usual `x != x`
// trick can't detect NaN. Defer to libm via the runtime helper.
@ float_is_nan f x → b {
    ^ != 0 ( nurl_is_nan x )
}

@ float_is_inf f x → b {
    ^ != 0 ( nurl_is_inf x )
}

// ── The unspellable values ─────────────────────────────────────────
//
// IEEE-754 gives 0/0 a quiet NaN and 1/0 +∞; the compiler does not
// assume finite arithmetic, so these are what they say at run time and
// when folded.
@ float_nan → f {
    ^ / 0.0 0.0
}

@ float_inf → f {
    ^ / 1.0 0.0
}

// ── Strict parser ──────────────────────────────────────────────────
//
// Built on `nurl_fast_atof_ex` (runtime_core §2c), not on libc
// `strtod`. The parser is the same one the formatter's round-trip
// guarantee is stated against — one implementation for both directions
// of the conversion — and it is locale-independent, correctly rounded,
// and present on a target with no libc at all, which `strtod` is not.
//
// It answers all three questions in one call: the value, how many
// bytes belonged to the number, and whether the result was out of
// range. Strictness is enforced here:
//
//   - empty input                                → Empty
//   - leading whitespace ok, but at least one non-WS must follow → BadFormat
//   - nothing consumed                                           → BadFormat
//   - overflow to ±inf, or underflow below the smallest normal    → BadFormat
//     (the same condition libc reports as ERANGE)
//   - non-whitespace trailing garbage                            → BadFormat
//
// `inf` / `infinity` / `nan` ARE accepted, case-insensitively and with
// an optional sign, because `float_to_string` prints them. Hexadecimal
// floats (`0x1p3`) and `nan(payload)` are not — libc accepts both and
// nothing in NURL emits either.

// The runtime's strict parse (stdlib/runtime_core.c): 0 when the whole
// text is a number (spaces and tabs around it allowed), 1 when it is
// empty or only spaces and tabs, 2 otherwise — no number, trailing
// garbage, or a value out of range (overflow to ±inf, or underflow to
// zero). The value it
// read is `nurl_float_scanned`'s, asked next. One pass, and two calls of a
// text and numbers: nothing of the program's memory goes to C to write.
& `c` @ nurl_float_parse_strict s text → i

& `c` @ nurl_float_scanned → f

@ float_parse s str → !f ParseErr {
    : i st ( nurl_float_parse_strict str )
    ? == st 1 { ^ @ !f ParseErr { F @ ParseErr { Empty } } } {}
    ? != st 0 { ^ @ !f ParseErr { F @ ParseErr { BadFormat } } } {}
    ^ @ !f ParseErr { T ( nurl_float_scanned ) }
}

// The same of a view: a cell, a field, a line, with no copy and no search for
// its end.
& `c` @ nurl_float_read in *u p i n → f

& `c` @ nurl_float_read_state in *u p i n → i

& `c` @ nurl_float_json in *u p i n → f

// The value of a text that is a plain decimal as JSON writes it and nothing
// else: a sign or none, up to nineteen digits with no zero before another one,
// a point somewhere between them or none. A NaN for any other text, which
// float_parse_slice may still know.
inline @ float_json_slice ( Slice u ) text → f {
    ^ ( nurl_float_json ( slice_data [u] text ) ( slice_len [u] text ) )
}

& `c` @ nurl_float_json2 in *u p i n i n1 i at → v128

// The bits of two numbers at once: of the first `n1` bytes of `text`, and of
// those from `at` on, each of 16 digits or more, up to 19, and a point. Two
// zeros for any others, which float_json_slice may still know.
inline @ float_json_two ( Slice u ) text i n1 i at → v128 {
    ^ ( nurl_float_json2 ( slice_data [u] text ) ( slice_len [u] text ) n1 at )
}

@ float_parse_slice ( Slice u ) text → !f ParseErr {
    : f v ( nurl_float_read ( slice_data [u] text ) ( slice_len [u] text ) )
    ? == v v { ^ @ !f ParseErr { T v } } {}
    // Not a number, or no number.
    : i st ( nurl_float_read_state ( slice_data [u] text ) ( slice_len [u] text ) )
    ? == st 1 { ^ @ !f ParseErr { F @ ParseErr { Empty } } } {}
    ? != st 0 { ^ @ !f ParseErr { F @ ParseErr { BadFormat } } } {}
    ^ @ !f ParseErr { T v }
}

// Float → string: the shortest decimal that round-trips back to exactly
// `x` (Ryū, via `nurl_str_float`), so `3.141592653589793` and
// `1.0000000000000002` survive a write/read cycle unchanged. An integral
// value below 2^53 prints as a plain integer, without a point: `1.0` is
// `1`, and a negative zero is `-0`. Returns an owned string.
@ float_to_string f x → s {
    ^ ( nurl_str_float x )
}
