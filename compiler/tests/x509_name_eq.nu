// x509_name_eq.nu — two distinguished names are compared by what they say
// (RFC 5280 §7.1), not by their bytes: the string type a value is written in,
// white space around it and ASCII case do not count, an attribute that differs
// does, and a malformed name is equal to none.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/x509.nu`

: s C `550406`
: s O `55040a`
: s OU `55040b`
: s CN `550403`
: i UTF8 12
: i PRINTABLE 19
: i TELETEX 20
: i IA5 22
: i UNIVERSAL 28
: i BMP 30

@ hex s text → ( Vec u ) { ^ ?? ( bytes_from_hex text ) { T v → v F _ → { ( nurl_panic `bad hex` ) } } }

@ tlv i tag ( Vec u ) content → ( Vec u ) {
    : ( Vec u ) out ( vec_new [u] )
    ( vec_push [u] out # u tag )
    : i n ( vec_len [u] content )
    ? >= n 256 { ( vec_push [u] out # u 130 ) ( vec_push [u] out # u >> n 8 ) } { ? >= n 128 { ( vec_push [u] out # u 129 ) } {} }
    ( vec_push [u] out # u & n 255 )
    ( bytes_extend_bytes out content )
    ^ out
}

@ join ( Vec u ) a ( Vec u ) b2 → ( Vec u ) {
    : ( Vec u ) out ( bytes_slice a 0 ( vec_len [u] a ) )
    ( bytes_extend_bytes out b2 )
    ^ out
}

// An attribute whose value is the bytes `value` under `tag`.
@ raw s oid i tag ( Vec u ) value → ( Vec u ) { ^ ( tlv 48 ( join ( tlv 6 ( hex oid ) ) ( tlv tag value ) ) ) }

@ attr s oid i tag s value → ( Vec u ) { ^ ( raw oid tag ( bytes_from_str value ) ) }

@ rdn ( Vec u ) attrs → ( Vec u ) { ^ ( tlv 49 attrs ) }

@ name ( Vec u ) rdns → ( Vec u ) { ^ ( tlv 48 rdns ) }

// A name of one attribute, and of one string.
@ one ( Vec u ) a → ( Vec u ) { ^ ( name ( rdn a ) ) }

@ cn i tag s value → ( Vec u ) { ^ ( one ( attr CN tag value ) ) }

// Compared both ways round, which have to agree.
@ say s label ( Vec u ) a ( Vec u ) b2 b want → v {
    : b there ( x509_name_eq a b2 )
    : b back ( x509_name_eq b2 a )
    ( nurl_print label )
    ( nurl_print ? & == there want == back want `: ok\n` `: FAILED\n` )
}

@ same s label ( Vec u ) a ( Vec u ) b2 → v { ( say label a b2 T ) }

@ differ s label ( Vec u ) a ( Vec u ) b2 → v { ( say label a b2 F ) }

@ main → i {
    : ( Vec u ) example ( cn PRINTABLE `Example` )
    ( same `the same bytes` example ( cn PRINTABLE `Example` ) )
    ( same `another string type, spaces, case` example ( cn UTF8 `  example  ` ) )
    ( same `a run of white space` ( cn UTF8 `A B` ) ( cn IA5 `a \t\n  b` ) )
    ( differ `a space is not none` ( cn UTF8 `A B` ) ( cn UTF8 `AB` ) )
    ( same `only white space, and nothing` ( cn UTF8 `   ` ) ( cn PRINTABLE `` ) )
    ( same `BMPString` example ( one ( raw CN BMP ( hex `004500780061006d0070006c0065` ) ) ) )
    ( same `UniversalString` ( cn UTF8 `Éa` ) ( one ( raw CN UNIVERSAL ( hex `000000c900000041` ) ) ) )
    ( same `TeletexString is Latin-1` ( cn UTF8 `É` ) ( one ( raw CN TELETEX ( hex `c9` ) ) ) )
    ( differ `case outside ASCII` ( cn UTF8 `É` ) ( cn UTF8 `é` ) )
    ( differ `a longer value` example ( cn UTF8 `Examples` ) )
    ( differ `another attribute type` example ( one ( attr OU PRINTABLE `Example` ) ) )
    ( same `a value of no string type` ( one ( raw CN 3 ( hex `0041` ) ) ) ( one ( raw CN 3 ( hex `0041` ) ) ) )
    ( differ `…has a case` ( one ( raw CN 3 ( hex `0041` ) ) ) ( one ( raw CN 3 ( hex `0061` ) ) ) )
    ( differ `…is no string` ( one ( raw CN 3 ( hex `41` ) ) ) ( cn UTF8 `A` ) )

    : ( Vec u ) fi ( rdn ( attr C PRINTABLE `FI` ) )
    : ( Vec u ) org ( rdn ( attr O UTF8 `Org` ) )
    : ( Vec u ) org2 ( rdn ( attr O PRINTABLE `ORG` ) )
    ( same `several RDNs` ( name ( join fi org ) ) ( name ( join fi org2 ) ) )
    ( differ `…in another order` ( name ( join fi org ) ) ( name ( join org fi ) ) )
    ( differ `…one fewer` ( name ( join fi org ) ) ( name fi ) )
    ( differ `…one that differs` ( name ( join fi org ) ) ( name ( join fi ( rdn ( attr O UTF8 `Orh` ) ) ) ) )

    : ( Vec u ) a ( attr CN UTF8 `a` )
    : ( Vec u ) a2 ( attr CN PRINTABLE `A` )
    : ( Vec u ) u ( attr OU UTF8 `u` )
    : ( Vec u ) u2 ( attr OU UTF8 `w` )
    ( same `an RDN of two in another order` ( one ( join a u ) ) ( one ( join u a2 ) ) )
    ( differ `…one that differs` ( one ( join a u ) ) ( one ( join u2 a ) ) )
    ( differ `…one fewer` ( one ( join a u ) ) ( one a ) )
    ( differ `…two RDNs of one` ( one ( join a u ) ) ( name ( join ( rdn a ) ( rdn u ) ) ) )
    ( same `two of one type, the same bytes` ( one ( join u u2 ) ) ( one ( join u u2 ) ) )
    ( same `…in another order` ( one ( join u u2 ) ) ( one ( join u2 u ) ) )
    ( differ `…once and twice` ( one ( join a u ) ) ( one ( join a a ) ) )
    ( differ `…three, another one twice` ( one ( join a ( join a u ) ) ) ( one ( join a ( join u u ) ) ) )
    ( same `…three, the same one twice` ( one ( join a ( join a u ) ) ) ( one ( join u ( join a2 a ) ) ) )

    // Sixteen attributes are compared, seventeen are not looked into: the
    // limit is on the work a peer can ask for.
    : ~ ( Vec u ) many ( vec_new [u] )
    : ~ ( Vec u ) back ( vec_new [u] )
    : ~ i n 0
    ~ < n 16 {
        : ( Vec u ) next ( attr CN UTF8 ( nurl_str_int n ) )
        = many ( join many next )
        = back ( join next back )
        = n + n 1
    }
    ( same `sixteen the other way round` ( one many ) ( one back ) )
    ( differ `seventeen` ( one ( join many a ) ) ( one ( join many a ) ) )

    ( same `the empty name` ( name ( vec_new [u] ) ) ( name ( vec_new [u] ) ) )
    ( differ `…and another` ( name ( vec_new [u] ) ) example )

    // Malformed: not equal to itself.
    : ( Vec ( Vec u ) ) bad ( vec_new [( Vec u )] )
    ( vec_push [( Vec u )] bad ( vec_new [u] ) )
    ( vec_push [( Vec u )] bad ( join example ( hex `00` ) ) )
    ( vec_push [( Vec u )] bad ( bytes_slice example 0 - ( vec_len [u] example ) 1 ) )
    ( vec_push [( Vec u )] bad ( rdn ( attr CN UTF8 `a` ) ) )
    ( vec_push [( Vec u )] bad ( name ( attr CN UTF8 `a` ) ) )
    ( vec_push [( Vec u )] bad ( name ( rdn ( vec_new [u] ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( tlv 48 ( tlv 6 ( hex CN ) ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( tlv 48 ( join ( tlv 6 ( hex CN ) ) ( join ( tlv 12 ( hex `41` ) ) ( hex `0500` ) ) ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( tlv 48 ( join ( tlv 6 ( vec_new [u] ) ) ( tlv 12 ( hex `41` ) ) ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( tlv 48 ( join ( tlv 4 ( hex CN ) ) ( tlv 12 ( hex `41` ) ) ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( raw CN UTF8 ( hex `41c3` ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( raw CN UTF8 ( hex `c080` ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( raw CN BMP ( hex `004100` ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( raw CN BMP ( hex `d800` ) ) ) )
    ( vec_push [( Vec u )] bad ( one ( raw CN UNIVERSAL ( hex `00110000` ) ) ) )
    ( vec_push [( Vec u )] bad ( hex `308109310730050603550403` ) )
    : ~ i k 0
    ~ x bad {
        ? ( x509_name_eq x x ) { ( nurl_print `malformed ` ) ( nurl_print ( nurl_str_int k ) ) ( nurl_print `: FAILED\n` ) } {}
        = k + k 1
    }
    // A UTF-8 character cut off by the end of its value, whose rest follows in
    // the next attribute's bytes, is malformed too.
    ( differ `a character across two values` ( one ( join ( raw CN UTF8 ( hex `41c3` ) ) u ) ) ( one ( join u ( raw CN UTF8 ( hex `41c3` ) ) ) ) )
    ( nurl_print `malformed names: ` )
    ( nurl_print ( nurl_str_int k ) )
    ( nurl_print `\n` )
    ^ 0
}
