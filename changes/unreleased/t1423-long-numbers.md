### Added

- **`bigint_divrem`, `bigint_pow10` and `bigint_trailing_zero_bits`** in
  `stdlib/std/bigint.nu`: quotient and remainder in one division, a power of ten,
  and how often two divides a number (AGORA-1423).

### Performance

- **Big integers and decimals of many digits multiply, divide, parse and print
  far faster, and short ones faster too** (AGORA-1423). A `BigInt` keeps 64-bit
  limbs instead of 16-bit ones, in a quarter of the memory, multiplies long
  numbers by Karatsuba's method, and divides, reads and writes them by halves. In instructions, for numbers of so many digits:

  | digits | 9 | 38 | 300 | 2 500 | 20 000 |
  |---|---:|---:|---:|---:|---:|
  | `bigint_mul` before | 950 | 2 030 | 55 600 | 3 540 000 | 224 000 000 |
  | now | 890 | 940 | 3 800 | 115 000 | 3 230 000 |
  | `bigint_div`, twice the digits by these, before | 3 800 | 12 100 | 243 000 | 12 100 000 | 738 000 000 |
  | now | 1 660 | 2 020 | 6 600 | 183 000 | 6 020 000 |
  | `bigint_from_string` before | 1 440 | 4 580 | 92 400 | 5 040 000 | 313 000 000 |
  | now | 1 120 | 1 530 | 6 400 | 141 000 | 4 020 000 |
  | `bigint_to_string` before | 2 100 | 5 150 | 48 200 | 2 230 000 | 136 000 000 |
  | now | 1 480 | 2 220 | 12 500 | 181 000 | 4 920 000 |
  | `dec_add` before | 3 020 | 3 680 | 9 900 | 59 900 | 452 000 |
  | now | 780 | 800 | 960 | 2 700 | 20 000 |
  | `dec_div` before | 27 200 | 119 000 | 3 590 000 | 218 000 000 | – |
  | now | 2 660 | 4 240 | 12 200 | 286 000 | 9 230 000 |

  `dec_normalize` finds how many zeros to drop by dividing by powers of ten that
  halve, not by ten once a zero: 1 with 2 500 zeros behind the point takes 73 000
  instructions instead of 48 million.
