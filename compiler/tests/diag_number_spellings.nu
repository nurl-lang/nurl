// diag_number_spellings.nu — numbers written as other languages write them:
// each is one error, and the message gives the number NURL writes
// (AGORA-1546). Read on, `1_000` was 1 and a name `_000`, `1e3` was 1.

@ separator → i { ^ 1 _000_000 }

@ hex_separator → i { ^ 0xAB_CD }

@ integer_suffix → u { ^ # u 10 u8 }

@ float_suffix → f { ^ 1.5 f }

@ whole_float_suffix → f { ^ 2 f }

@ exponent → f { ^ 1 e3 }

@ exponent_signed → f { ^ -2 E -3 }

@ no_fraction → f { ^ 1 . }

@ no_whole → f { ^ . 5 }

@ two_points → f { ^ 1.2 . 3 }

@ signed_hex → i { ^ -0x10 }

@ octal → i { ^ 0o644 }

@ octal_as_c → i { ^ 0644 }

@ padded → i { ^ 0089 }

@ glued → i { : i x 5 ^ + 2 x 1 }

@ past_u64 → u64 { ^ 18446744073709551616 }

@ past_i64 → i { ^ -9223372036854775809 }

@ long_hex → i { ^ 0x1FFFFFFFFFFFFFFFF }

@ main → i { ^ 0 }
