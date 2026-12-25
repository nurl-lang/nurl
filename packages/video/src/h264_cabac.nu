// packages/video/src/h264_cabac.nu — context-adaptive binary arithmetic
// decoding (ITU-T H.264, 9.3).
//
// A decision is a number below a range split in two; each of 460 contexts
// remembers how likely its next one is. The standard reads a bit at a time
// into a register of nine. Here the register is a word that holds up to 48
// bits more, `more` of them, and the range is shifted up to it for the one
// comparison a decision takes.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `h264_bits.nu`
$ `h264_sets.nu`

: i H4_CONTEXTS 460

: H4Cabac {
    ( Slice u ) data  // H4_PAD bytes longer than what it holds
    ( Slice u ) state  // of each context: probability state · 2, + the likelier decision; 1024 long
    ( Slice u ) tables  // _h4_cabac_tables
    i pos  // the next byte to take in
    i value
    i more
    i range
}

// ── Tables ──────────────────────────────────────────────────────────

// Table 9-44: the lower part of the range, by state and by two bits of the
// range.
@ __hk_lps → s { ^ `128 176 208 240 128 167 197 227 128 158 187 216 123 150 178 205 116 142 169 195 111 135 160 185 105 128 152 175 100 122 144 166 95 116 137 158 90 110 130 150 85 104 123 142 81 99 117 135 77 94 111 128 73 89 105 122 69 85 100 116 66 80 95 110 62 76 90 104 59 72 86 99 56 69 81 94 53 65 77 89 51 62 73 85 48 59 69 80 46 56 66 76 43 53 63 72 41 50 59 69 39 48 56 65 37 45 54 62 35 43 51 59 33 41 48 56 32 39 46 53 30 37 43 50 29 35 41 48 27 33 39 45 26 31 37 43 24 30 35 41 23 28 33 39 22 27 32 37 21 26 30 35 20 24 29 33 19 23 27 31 18 22 26 30 17 21 25 28 16 20 23 27 15 19 22 25 14 18 21 24 14 17 20 23 13 16 19 22 12 15 18 21 12 14 17 20 11 14 16 19 11 13 15 18 10 12 15 17 10 12 14 16 9 11 13 15 9 11 12 14 8 10 12 14 8 9 11 13 7 9 11 12 7 9 10 12 7 8 10 11 6 8 9 11 6 7 9 10 6 7 8 9 2 2 2 2` }

// Table 9-45: the state after the less likely decision.
@ __hk_after_lps → s { ^ `0 0 1 2 2 4 4 5 6 7 8 9 9 11 11 12 13 13 15 15 16 16 18 18 19 19 21 21 22 22 23 24 24 25 26 26 27 27 28 29 29 30 30 30 31 32 32 33 33 33 34 34 35 35 35 36 36 36 37 37 37 38 38 63` }

// Tables 9-12 to 9-24: a slope and an offset for each context, for an I slice
// and for the three sets a P or B slice picks from.
@ __hk_start i set → s {
    ? == set 0 { ^ `20 -15 2 54 3 74 20 -15 2 54 3 74 -28 127 -23 104 -6 53 -1 54 7 51 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 41 0 63 0 63 0 63 -9 83 4 86 0 97 -7 72 13 41 3 62 0 11 1 55 0 69 -17 127 -13 102 0 82 -7 74 -21 107 -27 127 -31 127 -24 127 -18 95 -27 127 -21 114 -30 127 -17 123 -12 115 -16 122 -11 115 -12 63 -2 68 -15 84 -13 104 -3 70 -8 93 -10 90 -30 127 -1 74 -6 97 -7 91 -20 127 -4 56 -5 82 -7 76 -22 125 -7 93 -11 87 -3 77 -5 71 -4 63 -4 68 -12 84 -7 62 -7 65 8 61 5 56 -2 66 1 64 0 61 -2 78 1 50 7 52 10 35 0 44 11 38 1 45 0 46 5 44 31 17 1 51 7 50 28 19 16 33 14 62 -13 108 -15 100 -13 101 -13 91 -12 94 -10 88 -16 84 -10 86 -7 83 -13 87 -19 94 1 70 0 72 -5 74 18 59 -8 102 -15 100 0 95 -4 75 2 72 -11 75 -3 71 15 46 -13 69 0 62 0 65 21 37 -15 72 9 57 16 54 0 62 12 72 24 0 15 9 8 25 13 18 15 9 13 19 10 37 12 18 6 29 20 33 15 30 4 45 1 58 0 62 7 61 12 38 11 45 15 39 11 42 13 44 16 45 12 41 10 49 30 34 18 42 10 55 17 51 17 46 0 89 26 -19 22 -17 26 -17 30 -25 28 -20 33 -23 37 -27 33 -23 40 -28 38 -17 33 -11 40 -15 41 -6 38 1 41 17 30 -6 27 3 26 22 37 -16 35 -4 38 -8 38 -3 37 3 38 5 42 0 35 16 39 22 14 48 27 37 21 60 12 68 2 97 -3 71 -6 42 -5 50 -3 54 -2 62 0 58 1 63 -2 72 -1 74 -9 91 -5 67 -5 27 -3 39 -2 44 0 46 -16 64 -8 68 -10 78 -6 77 -10 86 -12 92 -15 55 -10 60 -6 62 -4 65 -12 73 -8 76 -7 80 -9 88 -17 110 -11 97 -20 84 -11 79 -6 73 -4 74 -13 86 -13 96 -11 97 -19 117 -8 78 -5 33 -4 48 -2 53 -3 62 -13 71 -10 79 -12 86 -13 90 -14 97 0 0 -6 93 -6 84 -8 79 0 66 -1 71 0 62 -2 60 -2 59 -5 75 -3 62 -4 58 -9 66 -1 79 0 71 3 68 10 44 -7 62 15 36 14 40 16 27 12 29 1 44 20 36 18 32 5 42 1 48 10 62 17 46 9 64 -12 104 -11 97 -16 96 -7 88 -8 85 -7 85 -9 85 -13 88 4 66 -3 77 -3 76 -6 76 10 58 -1 76 -1 83 -7 99 -14 95 2 95 0 76 -5 74 0 70 -11 75 1 68 0 65 -14 73 3 62 4 62 -1 68 -13 75 11 55 5 64 12 70 15 6 6 19 7 16 12 14 18 13 13 11 13 15 15 16 12 23 13 23 15 20 14 26 14 44 17 40 17 47 24 17 21 21 25 22 31 27 22 29 19 35 14 50 10 57 7 63 -2 77 -4 82 -3 94 9 69 -12 109 36 -35 36 -34 32 -26 37 -30 44 -32 34 -18 34 -15 40 -15 33 -7 35 -5 33 0 38 2 33 13 23 35 13 58 29 -3 26 0 22 30 31 -7 35 -15 34 -3 34 3 36 -1 34 5 32 11 35 5 34 12 39 11 30 29 34 26 29 39 19 66 31 21 31 31 25 50 -17 120 -20 112 -18 114 -11 85 -15 92 -14 89 -26 71 -15 81 -14 80 0 68 -14 70 -24 56 -23 68 -24 50 -11 74 23 -13 26 -13 40 -15 49 -14 44 3 45 6 44 34 33 54 19 82 -3 75 -1 23 1 34 1 43 0 54 -2 55 0 61 1 64 0 68 -9 92 -14 106 -13 97 -15 90 -12 90 -18 88 -10 73 -9 79 -14 86 -10 73 -10 70 -10 69 -5 66 -9 64 -5 58 2 59 21 -10 24 -11 28 -8 28 -1 29 3 29 9 35 20 29 36 14 67` } {}
    ? == set 1 { ^ `20 -15 2 54 3 74 20 -15 2 54 3 74 -28 127 -23 104 -6 53 -1 54 7 51 23 33 23 2 21 0 1 9 0 49 -37 118 5 57 -13 78 -11 65 1 62 12 49 -4 73 17 50 18 64 9 43 29 0 26 67 16 90 9 104 -46 127 -20 104 1 67 -13 78 -11 65 1 62 -6 86 -17 95 -6 61 9 45 -3 69 -6 81 -11 96 6 55 7 67 -5 86 2 88 0 58 -3 76 -10 94 5 54 4 69 -3 81 0 88 -7 67 -5 74 -4 74 -5 80 -7 72 1 58 0 41 0 63 0 63 0 63 -9 83 4 86 0 97 -7 72 13 41 3 62 0 45 -4 78 -3 96 -27 126 -28 98 -25 101 -23 67 -28 82 -20 94 -16 83 -22 110 -21 91 -18 102 -13 93 -29 127 -7 92 -5 89 -7 96 -13 108 -3 46 -1 65 -1 57 -9 93 -3 74 -9 92 -8 87 -23 126 5 54 6 60 6 59 6 69 -1 48 0 68 -4 69 -8 88 -2 85 -6 78 -1 75 -7 77 2 54 5 50 -3 68 1 50 6 42 -4 81 1 63 -4 70 0 67 2 57 -2 76 11 35 4 64 1 61 11 35 18 25 12 24 13 29 13 36 -10 93 -7 73 -2 73 13 46 9 49 -7 100 9 53 2 53 5 53 -2 61 0 56 0 56 -13 63 -5 60 -1 62 4 57 -6 69 4 57 14 39 4 51 13 68 3 64 1 61 9 63 7 50 16 39 5 44 4 52 11 48 -5 60 -1 59 0 59 22 33 5 44 14 43 -1 78 0 60 9 69 11 28 2 40 3 44 0 49 0 46 2 44 2 51 0 47 4 39 2 62 6 46 0 54 3 54 2 58 4 63 6 51 6 57 7 53 6 52 6 55 11 45 14 36 8 53 -1 82 7 55 -3 78 15 46 22 31 -1 84 25 7 30 -7 28 3 28 4 32 0 34 -1 30 6 30 6 32 9 31 19 26 27 26 30 37 20 28 34 17 70 1 67 5 59 9 67 16 30 18 32 18 35 22 29 24 31 23 38 18 43 20 41 11 63 9 59 9 64 -1 94 -2 89 -9 108 -6 76 -2 44 0 45 0 52 -3 64 -2 59 -4 70 -4 75 -8 82 -17 102 -9 77 3 24 0 42 0 48 0 55 -6 59 -7 71 -12 83 -11 87 -30 119 1 58 -3 29 -1 36 1 38 2 43 -6 55 0 58 0 64 -3 74 -10 90 0 70 -4 29 5 31 7 42 1 59 -2 58 -3 72 -3 81 -11 97 0 58 8 5 10 14 14 18 13 27 2 40 0 58 -3 70 -6 79 -8 85 0 0 -13 106 -16 106 -10 87 -21 114 -18 110 -14 98 -22 110 -21 106 -18 103 -21 107 -23 108 -26 112 -10 96 -12 95 -5 91 -9 93 -22 94 -5 86 9 67 -4 80 -10 85 -1 70 7 60 9 58 5 61 12 50 15 50 18 49 17 54 10 41 7 46 -1 51 7 49 8 52 9 41 6 47 2 55 13 41 10 44 6 50 5 53 13 49 4 63 6 64 -2 69 -2 59 6 70 10 44 9 31 12 43 3 53 14 34 10 38 -3 52 13 40 17 32 7 44 7 38 13 50 10 57 26 43 14 11 11 14 9 11 18 11 21 9 23 -2 32 -15 32 -15 34 -21 39 -23 42 -33 41 -31 46 -28 38 -12 21 29 45 -24 53 -45 48 -26 65 -43 43 -19 39 -10 30 9 18 26 20 27 0 57 -14 82 -5 75 -19 97 -35 125 27 0 28 0 31 -4 27 6 34 8 30 10 24 22 33 19 22 32 26 31 21 41 26 44 23 47 16 65 14 71 8 60 6 63 17 65 21 24 23 20 26 23 27 32 28 23 28 24 23 40 24 32 28 29 23 42 19 57 22 53 22 61 11 86 12 40 11 51 14 59 -4 79 -7 71 -5 69 -9 70 -8 66 -10 68 -19 73 -12 69 -16 70 -15 67 -20 62 -19 70 -16 66 -22 65 -20 63 9 -2 26 -9 33 -9 39 -7 41 -2 45 3 49 9 45 27 36 59 -6 66 -7 35 -7 42 -8 45 -5 48 -12 56 -6 60 -5 62 -8 66 -8 76 -5 85 -6 81 -10 77 -7 81 -17 80 -18 73 -4 74 -10 83 -9 71 -9 67 -1 61 -8 66 -14 66 0 59 2 59 21 -13 33 -14 39 -7 46 -2 51 2 60 6 61 17 55 34 42 62` } {}
    ? == set 2 { ^ `20 -15 2 54 3 74 20 -15 2 54 3 74 -28 127 -23 104 -6 53 -1 54 7 51 22 25 34 0 16 0 -2 9 4 41 -29 118 2 65 -6 71 -13 79 5 52 9 50 -3 70 10 54 26 34 19 22 40 0 57 2 41 36 26 69 -45 127 -15 101 -4 76 -6 71 -13 79 5 52 6 69 -13 90 0 52 8 43 -2 69 -5 82 -10 96 2 59 2 75 -3 87 -3 100 1 56 -3 74 -6 85 0 59 -3 81 -7 86 -5 95 -1 66 -1 77 1 70 -2 86 -5 72 0 61 0 41 0 63 0 63 0 63 -9 83 4 86 0 97 -7 72 13 41 3 62 13 15 7 51 2 80 -39 127 -18 91 -17 96 -26 81 -35 98 -24 102 -23 97 -27 119 -24 99 -21 110 -18 102 -36 127 0 80 -5 89 -7 94 -4 92 0 39 0 65 -15 84 -35 127 -2 73 -12 104 -9 91 -31 127 3 55 7 56 7 55 8 61 -3 53 0 68 -7 74 -9 88 -13 103 -13 91 -9 89 -14 92 -8 76 -12 87 -23 110 -24 105 -10 78 -20 112 -17 99 -78 127 -70 127 -50 127 -46 127 -4 66 -5 78 -4 71 -8 72 2 59 -1 55 -7 70 -6 75 -8 89 -34 119 -3 75 32 20 30 22 -44 127 0 54 -5 61 0 58 -1 60 -3 61 -8 67 -25 84 -14 74 -5 65 5 52 2 57 0 61 -9 69 -11 70 18 55 -4 71 0 58 7 61 9 41 18 25 9 32 5 43 9 47 0 44 0 51 2 46 19 38 -4 66 15 38 12 42 9 34 0 89 4 45 10 28 10 31 33 -11 52 -43 18 15 28 0 35 -22 38 -25 34 0 39 -18 32 -12 102 -94 0 0 56 -15 33 -4 29 10 37 -5 51 -29 39 -9 52 -34 69 -58 67 -63 44 -5 32 7 55 -29 32 1 0 0 27 36 33 -25 34 -30 36 -28 38 -28 38 -27 34 -18 35 -16 34 -14 32 -8 37 -6 35 0 30 10 28 18 26 25 29 41 0 75 2 72 8 77 14 35 18 31 17 35 21 30 17 45 20 42 18 45 27 26 16 54 7 66 16 56 11 73 10 67 -10 116 -23 112 -15 71 -7 61 0 53 -5 66 -11 77 -9 80 -9 84 -10 87 -34 127 -21 101 -3 39 -5 53 -7 61 -11 75 -15 77 -17 91 -25 107 -25 111 -28 122 -11 76 -10 44 -10 52 -10 57 -9 58 -16 72 -7 69 -4 69 -5 74 -9 86 2 66 -9 34 1 32 11 31 5 52 -2 55 -2 67 0 73 -8 89 3 52 7 4 10 8 17 8 16 19 3 37 -1 61 -5 73 -1 70 -4 78 0 0 -21 126 -23 124 -20 110 -26 126 -25 124 -17 105 -27 121 -27 117 -17 102 -26 117 -27 116 -33 122 -10 95 -14 100 -8 95 -17 111 -28 114 -6 89 -2 80 -4 82 -9 85 -8 81 -1 72 5 64 1 67 9 56 0 69 1 69 7 69 -7 69 -6 67 -16 77 -2 64 2 61 -6 67 -3 64 2 57 -3 65 -3 66 0 62 9 51 -1 66 -2 71 -2 75 -1 70 -9 72 14 60 16 37 0 47 18 35 11 37 12 41 10 41 2 48 12 41 13 41 0 59 3 50 19 40 3 66 18 50 19 -6 18 -6 14 0 26 -12 31 -16 33 -25 33 -22 37 -28 39 -30 42 -30 47 -42 45 -36 49 -34 41 -17 32 9 69 -71 63 -63 66 -64 77 -74 54 -39 52 -35 41 -10 36 0 40 -1 30 14 28 26 23 37 12 55 11 65 37 -33 39 -36 40 -37 38 -30 46 -33 42 -30 40 -24 49 -29 38 -12 40 -10 38 -3 46 -5 31 20 29 30 25 44 12 48 11 49 26 45 22 22 23 22 27 21 33 20 26 28 30 24 27 34 18 42 25 39 18 50 12 70 21 54 14 71 11 83 25 32 21 49 21 54 -5 85 -6 81 -10 77 -7 81 -17 80 -18 73 -4 74 -10 83 -9 71 -9 67 -1 61 -8 66 -14 66 0 59 2 59 17 -10 32 -13 42 -9 49 -5 53 0 64 3 68 10 66 27 47 57 -5 71 0 24 -1 36 -2 42 -2 52 -9 57 -6 63 -4 65 -4 67 -7 82 -3 81 -3 76 -7 72 -6 78 -12 72 -14 68 -3 70 -6 76 -5 66 -5 62 0 57 -4 61 -9 60 1 54 2 58 17 -10 32 -13 42 -9 49 -5 53 0 64 3 68 10 66 27 47 57` } {}
    ^ `20 -15 2 54 3 74 20 -15 2 54 3 74 -28 127 -23 104 -6 53 -1 54 7 51 29 16 25 0 14 0 -10 51 -3 62 -27 99 26 16 -4 85 -24 102 5 57 6 57 -17 73 14 57 20 40 20 10 29 0 54 0 37 42 12 97 -32 127 -22 117 -2 74 -4 85 -24 102 5 57 -6 93 -14 88 -6 44 4 55 -11 89 -15 103 -21 116 19 57 20 58 4 84 6 96 1 63 -5 85 -13 106 5 63 6 75 -3 90 -1 101 3 55 -4 79 -2 75 -12 97 -7 50 1 60 0 41 0 63 0 63 0 63 -9 83 4 86 0 97 -7 72 13 41 3 62 7 34 -9 88 -20 127 -36 127 -17 91 -14 95 -25 84 -25 86 -12 89 -17 91 -31 127 -14 76 -18 103 -13 90 -37 127 11 80 5 76 2 84 5 78 -6 55 4 61 -14 83 -37 127 -5 79 -11 104 -11 91 -30 127 0 65 -2 79 0 72 -4 92 -6 56 3 68 -8 71 -13 98 -4 86 -12 88 -5 82 -3 72 -4 67 -8 72 -16 89 -9 69 -1 59 5 66 4 57 -4 71 -2 71 2 58 -1 74 -4 44 -1 69 0 62 -7 51 -4 47 -6 42 -3 41 -6 53 8 76 -9 78 -11 83 9 52 0 67 -5 90 1 67 -15 72 -5 75 -8 80 -21 83 -21 64 -13 31 -25 64 -29 94 9 75 17 63 -8 74 -5 35 -2 27 13 91 3 65 -7 69 8 77 -10 66 3 62 -3 68 -20 81 0 30 1 7 -3 23 -21 74 16 66 -23 124 17 37 44 -18 50 -34 -22 127 4 39 0 42 7 34 11 29 8 31 6 37 7 42 3 40 8 33 13 43 13 36 4 47 3 55 2 58 6 60 8 44 11 44 14 42 7 48 4 56 4 52 13 37 9 49 19 58 10 48 12 45 0 69 20 33 8 63 35 -18 33 -25 28 -3 24 10 27 0 34 -14 52 -44 39 -24 19 17 31 25 36 29 24 33 34 15 30 20 22 73 20 34 19 31 27 44 19 16 15 36 15 36 21 28 25 21 30 20 31 12 27 16 24 42 0 93 14 56 15 57 26 38 -24 127 -24 115 -22 82 -9 62 0 53 0 59 -14 85 -13 89 -13 94 -11 92 -29 127 -21 100 -14 57 -12 67 -11 71 -10 77 -21 85 -16 88 -23 104 -15 98 -37 127 -10 82 -8 48 -8 61 -8 66 -7 70 -14 75 -10 79 -9 83 -12 92 -18 108 -4 79 -22 69 -16 75 -2 58 1 58 -13 78 -9 83 -4 81 -13 99 -13 81 -6 38 -13 62 -6 58 -2 59 -16 73 -10 76 -13 86 -9 83 -10 87 0 0 -22 127 -25 127 -25 120 -27 127 -19 114 -23 117 -25 118 -26 117 -24 113 -28 118 -31 120 -37 124 -10 94 -15 102 -10 99 -13 106 -50 127 -5 92 17 57 -5 86 -13 94 -12 91 -2 77 0 71 -1 73 4 64 -7 81 5 64 15 57 1 67 0 68 -10 67 1 68 0 77 2 64 0 68 -5 78 7 55 5 59 2 65 14 54 15 44 5 60 2 70 -2 76 -18 86 12 70 5 64 -12 70 11 55 5 56 0 69 2 65 -6 74 5 54 7 54 -6 76 -11 82 -2 77 -2 77 25 42 17 -13 16 -9 17 -12 27 -21 37 -30 41 -40 42 -41 48 -47 39 -32 46 -40 52 -51 46 -41 52 -39 43 -19 32 11 61 -55 56 -46 62 -50 81 -67 45 -20 35 -2 28 15 34 1 39 1 30 17 20 38 18 45 15 54 0 79 36 -16 37 -14 37 -17 32 1 34 15 29 15 24 25 34 22 31 16 35 18 31 28 33 41 36 28 27 47 21 62 18 31 19 26 36 24 24 23 27 16 24 30 31 29 22 41 22 42 16 60 15 52 14 60 3 78 -16 123 21 53 22 56 25 61 21 33 19 50 17 61 -3 78 -8 74 -9 72 -10 72 -18 75 -12 71 -11 63 -5 70 -17 75 -14 72 -16 67 -8 53 -14 59 -9 52 -11 68 9 -2 30 -10 31 -4 33 -1 33 7 31 12 37 23 31 38 20 64 -9 71 -7 37 -8 44 -11 49 -10 56 -12 59 -8 63 -9 67 -6 68 -10 79 -3 78 -8 74 -9 72 -10 72 -18 75 -12 71 -11 63 -5 70 -17 75 -14 72 -16 67 -8 53 -14 59 -9 52 -11 68 9 -2 30 -10 31 -4 33 -1 33 7 31 12 37 23 31 38 20 64`
}

// Numbers in a string, some of them negative.
@ __hk_numbers s text → ( Vec i ) {
    : ( Slice u ) d ( slice_of_str text )
    : ( Vec i ) out ( vec_new [i] )
    : ~ i p 0
    ~ < p ( slice_len [u] d ) {
        : b minus == 45 ( slice_byte d p )
        ? minus { = p + p 1 } {}
        : ~ i v 0
        ~ >= ( slice_byte d p ) 48 { = v + * v 10 - ( slice_byte d p ) 48 = p + p 1 }
        ( vec_push [i] out ? minus - 0 v v )
        = p + p 1
    }
    ^ out
}

// The lower part of the range, by twice its two bits and the context's byte:
// 512 places. Then the byte after a decision, around H4_AFTER: `s` places on
// for the likelier one, `s` + 1 places back for the other. Filled up to 1024,
// more than any byte leads to, so that no place need be checked.
: i H4_AFTER 640

@ _h4_cabac_tables → ( Vec u ) {
    : ( Vec u ) out ( vec_zeroed [u] 1024 )
    : ( Vec i ) lps ( __hk_numbers ( __hk_lps ) )
    : ( Vec i ) after ( __hk_numbers ( __hk_after_lps ) )
    : ~ i s 0
    ~ < s 128 {
        : i p >> s 1
        : ~ i q 0
        ~ < q 4 { ( vec_put [u] out + * q 128 s # u ( vec_at [i] lps + * p 4 q ) ) = q + q 1 }
        ( vec_put [u] out + H4_AFTER s # u + * 2 ? < p 62 + p 1 p & s 1 )
        // at the least certain state the two decisions change places
        : i likely ? < s 2 ^^ s 1 s
        ( vec_put [u] out - - H4_AFTER 1 s # u + * 2 ( vec_at [i] after p ) & likely 1 )
        = s + s 1
    }
    ^ out
}

// The slopes and offsets, 920 numbers for each of the four sets.
@ _h4_cabac_starts → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ~ i set 0
    ~ < set 4 { ( vec_extend [i] out ( __hk_numbers ( __hk_start set ) ) ) = set + set 1 }
    ^ out
}

// Every context as it is at the start of a slice with quantiser `qp`. `set`
// is 0 for an I slice, else cabac_init_idc + 1.
@ _h4_cabac_reset ( Slice u ) state ( Vec i ) starts i set i qp → v {
    : ~ i k 0
    ~ < k H4_CONTEXTS {
        : i at * 2 + * set H4_CONTEXTS k
        : i pre + >> * ( vec_at [i] starts at ) qp 4 ( vec_at [i] starts + at 1 )
        : i p ? < pre 1 1 ? > pre 126 126 pre
        ( slice_put [u] state k # u ? <= p 63 * 2 - 63 p + * 2 - p 64 1 )
        = k + k 1
    }
}

// ── The engine ──────────────────────────────────────────────────────

// Begin at byte `at`: nine bits into the register.
@ _h4_cabac_start inout H4Cabac c i at → v {
    = . c pos at
    = . c value 0
    = . c more -9
    = . c range 510
    ( __hk_fill c )
}

// Take in 32 bits. Past the end they are zeros.
@ __hk_fill inout H4Cabac c → v {
    : i last - ( slice_len [u] . c data ) 4
    : i four ? > . c pos last 0 # i ( nurl_bswap32 # u64 ( slice_u32_le . c data . c pos ) )
    = . c value | << . c value 32 four
    = . c pos + . c pos 4
    = . c more + . c more 32
}

// The bit after the last one the register took in for good: where data
// that is not arithmetic-coded goes on.
@ _h4_cabac_at H4Cabac c → i { ^ - * 8 . c pos . c more }

// One decision with context `k`. It is as likely as not to go either way, so
// nothing branches on it: `other` is all ones for the less likely decision
// and 0 for the likelier one. (The masks on counts and places cost nothing:
// they are what lets the compiler leave its own checks out.)
inline @ _h4_bin inout H4Cabac c i k → i {
    ? < . c more 8 { ( __hk_fill c ) } {}
    : i at & k 1023
    : i s # i ( slice_at [u] . c state at )
    : i low # i ( slice_at [u] . c tables + * 2 & . c range 192 s )
    : i high - . c range low
    : i split << high & . c more 63
    : i other ^^ >> - . c value split 63 -1
    = . c value - . c value & split other
    : i left + high & - low high other
    : i shift & - # i ( nurl_clz # u64 | left 1 ) 55 63
    = . c range << left shift
    = . c more - . c more shift
    : i turned ^^ s other
    ( slice_put [u] . c state at ( slice_at [u] . c tables + H4_AFTER turned ) )
    ^ & turned 1
}

// One decision where both ways are as likely.
inline @ _h4_bypass inout H4Cabac c → i {
    ? < . c more 8 { ( __hk_fill c ) } {}
    = . c more - . c more 1
    : i split << . c range & . c more 63
    : i one ^^ >> - . c value split 63 -1
    = . c value - . c value & split one
    ^ & one 1
}

// Whether the slice ends here, or raw samples follow.
@ _h4_final inout H4Cabac c → b {
    ? < . c more 8 { ( __hk_fill c ) } {}
    = . c range - . c range 2
    ? >= . c value << . c range . c more { ^ T } {}
    ? < . c range 256 { = . c range << . c range 1 = . c more - . c more 1 } {}
    ^ F
}

// ── A block of coefficients ─────────────────────────────────────────

// Table 9-43: which context the k-th place of an 8 x 8 block has, for "is it
// zero" and for "is it the last"; the former is another one in a field.
@ _h4_places8 b field → ( Vec i ) {
    : ( Vec i ) out ( __hk_numbers ? field `0 1 1 2 2 3 3 4 5 6 7 7 7 8 4 5 6 9 10 10 8 11 12 11 9 9 10 10 8 11 12 11 9 9 10 10 8 11 12 11 9 9 10 10 8 13 13 9 9 10 10 8 13 13 9 9 10 10 14 14 14 14 14 0` `0 1 2 3 4 5 5 4 4 3 3 4 4 4 5 5 4 4 4 4 3 3 6 7 7 7 8 9 10 9 8 7 7 6 11 12 13 11 6 7 8 9 14 10 9 8 6 11 12 13 11 6 9 14 10 9 11 12 13 11 14 10 12 0` )
    ( vec_extend [i] out ( __hk_numbers `0 1 1 1 1 1 1 1 1 1 1 1 1 1 1 1 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 2 3 3 3 3 3 3 3 3 4 4 4 4 4 4 4 4 5 5 5 5 6 6 6 6 7 7 7 7 8 8 8 0` ) )
    ^ out
}

// The coefficients of one block that has some, of kind `cat` (0 luma DC, 1
// luma without its DC, 2 luma, 3 chroma DC, 4 chroma without its DC, 5 luma
// of 8 x 8), at most `most` of them. Where they go and how they are scaled is
// as in _h4_cavlc. Answers how many there were. `field`: a field's blocks have
// contexts of their own for where the coefficients are. `found` is 64 words
// of room.
simd @ _h4_cabac_block inout H4Cabac from i cat b field i most ( Slice i ) scan ( Slice i32 ) scale i shift ( Slice i ) places ( Slice i ) found ( Slice i32 ) out → i {
    ? == cat 5 { ^ ( __hk_block from 5 ? field 436 402 ? field 451 417 426 4 64 scan scale 6 places found out ) } {}
    : i sig + ? field 277 105 ? == cat 0 0 ? == cat 1 15 ? == cat 2 29 ? == cat 3 44 47
    : i abs + 227 ? == cat 0 0 ? == cat 1 10 ? == cat 2 20 ? == cat 3 30 39
    ^ ( __hk_block from cat sig + sig 61 abs ? == cat 3 3 4 most scan scale shift places found out )
}

// `sig`, `last` and `abs` are where the block's contexts begin; at most `top`
// large values count for the choice among the latter.
inline @ __hk_block inout H4Cabac from i cat i sig i last i abs i top i most ( Slice i ) scan ( Slice i32 ) scale i shift ( Slice i ) places ( Slice i ) found ( Slice i32 ) out → i {
    // Lengths the compiler knows, and places that cannot reach past them.
    : ~ H4Cabac c @ H4Cabac { . from data ( slice_prefix [u] . from state 1024 ) ( slice_prefix [u] . from tables 1024 ) . from pos . from value . from more . from range }
    : ( Slice i ) spot ( slice_prefix [i] found 64 )
    // which places are not zero, up to the last one
    : ~ i n 0
    : ~ i k 0
    : i end - most 1
    ~ < k end {
        : i a ? == cat 5 ( slice_at [i] places k ) ? & == cat 3 > k 2 2 k
        ? != 0 ( _h4_bin c + sig a ) {
            ( slice_put [i] spot & n 63 k )
            = n + n 1
            : i z ? == cat 5 ( slice_at [i] places + 64 k ) a
            ? != 0 ( _h4_bin c + last z ) { = k 1000 } {}
        } {}
        = k + k 1
    }
    // got to the end without a last one: then it is that place
    ? == k end { ( slice_put [i] spot & n 63 end ) = n + n 1 } {}
    // their values, from the last one back
    : i round << 1 - shift 1
    : ~ i ones 1  // 0 once one was larger than 1, else at most 4
    : ~ i large 0
    : ~ i j - n 1
    ~ >= j 0 {
        : ~ i v 1
        ? != 0 ( _h4_bin c + abs ones ) {
            : i more + + abs 5 large
            = v 2
            ~ & < v 15 != 0 ( _h4_bin c more ) { = v + v 1 }
            ? == v 15 {
                // the rest as an Exp-Golomb number of plain bits
                : ~ i e 0
                ~ & < e 24 != 0 ( _h4_bypass c ) { = v + v << 1 e = e + e 1 }
                ~ > e 0 { = e - e 1 = v + v << ( _h4_bypass c ) e }
            } {}
            = large ? < large top + large 1 large
            = ones 0
        } { = ones + ones & 1 >> 14 ones }
        : i minus - 0 ( _h4_bypass c )
        : i level - ^^ v minus minus
        : i to & ( slice_at [i] scan ( slice_at [i] spot & j 63 ) ) 63
        ( slice_put [i32] out to # i32 >> + * level # i ( slice_at [i32] scale to ) round shift )
        = j - j 1
    }
    = . from pos . c pos
    = . from value . c value
    = . from more . c more
    = . from range . c range
    ^ n
}
