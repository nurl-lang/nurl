// AGORA-1625: a slice of numbers that an option or a result holds. The literal
// moves into it, a `match` lends it out, and its drop releases it.
@ some i n → ?[i { ? > n 0 { ^ @ ?[i { T [i | n 7] } } {} ^ @ ?[i { F } }

@ res i n → ![i i { ? > n 0 { ^ @ ![i i { T [i | n] } } {} ^ @ ![i i { F 3 } }

@ err i n → !i [i { ? > n 0 { ^ @ !i [i { T n } } {} ^ @ !i [i { F [i | 1 2] } }

@ total [i a → i { : ~ i t 0 ~ x a { = t + t x } ^ t }

@ first ? [i o → i { ^ ?? o { T s → . s 0 F → 0 } }

@ main → i {
    : ?[i o ( some 4 )
    : ~ i r ( first o )
    ?? o { T s → { = r + r ( total s ) ~ x s { = r + r x } } F → {} }
    ?? ( some 0 ) { T s → { = r + r . s 0 } F → { = r + r 1 } }
    ?? ( res 5 ) { T s → { = r + r . s length } F e → { = r + r e } }
    ?? ( res 0 ) { T s → { = r + r . s length } F e → { = r + r e } }
    ?? ( err 0 ) { T v → { = r + r v } F s → { = r + r . s 1 } }
    // 4 + 11 + 11 + 1 + 1 + 3 + 2
    ^ - r 33
}
