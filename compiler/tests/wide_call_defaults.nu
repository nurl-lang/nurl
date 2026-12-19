@ f i p00 = 0 i p01 = 1 i p02 = 2 i p03 = 3 i p04 = 4 i p05 = 5 i p06 = 6 i p07 = 7 i p08 = 8 i p09 = 9 i p10 = 10 i p11 = 11 i p12 = 12 i p13 = 13 i p14 = 14 i p15 = 15 i p16 = 16 i p17 = 17 i p18 = 18 i p19 = 19 → i {
    ^ + p00 + p01 + p02 + p03 + p04 + p05 + p06 + p07 + p08 + p09 + p10 + p11 + p12 + p13 + p14 + p15 + p16 + p17 + p18 p19
}

@ main → i {
    ( nurl_print ( nurl_str_int ( f p19 : 1000 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f p16 : 2000 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f p17 : 3000 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f p15 : 4000 p19 : 5000 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 p19 : 1000 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f 100 101 102 103 104 105 106 107 108 109 110 111 112 113 114 115 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f 200 201 202 203 204 205 206 207 208 209 210 211 212 213 214 215 216 ) ) ) ( nurl_print `\n` )
    ( nurl_print ( nurl_str_int ( f ) ) ) ( nurl_print `\n` )
    ^ 0
}
