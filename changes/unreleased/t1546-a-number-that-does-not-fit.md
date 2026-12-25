### Changed

- **A number that its type does not hold is an error** (AGORA-1546).
  `: u x 300` was 44, `: i8 x 200` was -56 and `: i x 99999999999999999999`
  was 7766279631452241919, without a word. A literal in a binding, an
  assignment, a field, an element, a payload, an argument or a global has
  to be a value of the type it goes into, and the message gives the range
  and a cure. A decimal number past the largest `i` is a `u64`.
  Migration: write a number in the range, give the binding a wider type, or
  cut it on purpose, `# u 300`. The bits of a signed type may be written in
  hexadecimal: `: i8 x 0xFF`.
- **An integer kept in a `b` is whether it is not 0** (AGORA-1546), as a
  condition reads it. It was the low bit: `: b found n` with `n` 2 was `F`,
  and so was `# b n`. The literals 0 and 1 are flags; any other is an error.
- **Numbers written as in another language are errors that name the
  number** (AGORA-1546): `1_000`, `10u8`, `1.5f`, `1e3`, `1.`, `.5`,
  `-0x10`, `0o17`, `0644`. `1e3` was read as 1 and a name `e3`.
- **`p.x`, `xs.0` and `t.len()` are answered with the NURL form**
  (AGORA-1546): `. p x`, `. xs 0`, and how a function is called.
- **`nurlfmt` leaves such a word whole** (AGORA-1546): `1_000` and `p.x`
  came out as `1 _000` and `p . x`, which is another mistake.
- **A number after `^` is one of the declared type where that type holds
  it** (AGORA-1546): `@ f → u { ^ 5 }` compiles; it asked for `# u 5`.
