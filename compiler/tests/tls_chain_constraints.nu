// tls_chain_constraints.nu — what a trusted certificate may sign is read off
// the trusted one, not off what the server presents: a CA whose key usage is not
// to sign certificates, or whose pathLenConstraint is 0 with another CA below it,
// anchors nothing, sent along or not, as a root of the caller's own or in the
// system's store. And a server's own certificate, trusted by itself, is that one
// alone: another with the same name and key can say it is any host.
//
// The ROOT… certificates have one name and one key; ROLLED is the same CA with a
// new key, signed with the old one, which a path length does not count.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/tls_verify.nu`

: s ROOT `-----BEGIN CERTIFICATE-----
MIIBZTCCAQqgAwIBAgIUfHbKGYRuhPumIHEoXg6st7UHVUEwCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwNzU1MzVaGA8yMTI2MTEzMDA3NTUz
NVowDzENMAsGA1UEAwwEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABJBr
Wp9wDqSULnVu0nEOhB9PikceRnWRtkN6KUISG27RMxCJh/cKelTuXst5zdjO+vs6
EjGmp5UFbWyOBjw2u8KjQjBAMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQD
AgIEMB0GA1UdDgQWBBRS+M+DvOEfiiVEocKVEKt6T0Y0AzAKBggqhkjOPQQDAgNJ
ADBGAiEAy10GJhPkRGYtJwJaZjWvY5F7rkGogRmT0A5xZWk3f4gCIQCRHj9OkGmT
MS0sR12RT0YcZ77/w/m0CGljTHexf2c07w==
-----END CERTIFICATE-----
`

: s ROOT_NO_SIGN `-----BEGIN CERTIFICATE-----
MIIBZTCCAQqgAwIBAgIUXO5xIOYy8aNpr4u8vE6UBk6jGmMwCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwNzU1MzVaGA8yMTI2MTEzMDA3NTUz
NVowDzENMAsGA1UEAwwEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABJBr
Wp9wDqSULnVu0nEOhB9PikceRnWRtkN6KUISG27RMxCJh/cKelTuXst5zdjO+vs6
EjGmp5UFbWyOBjw2u8KjQjBAMA8GA1UdEwEB/wQFMAMBAf8wDgYDVR0PAQH/BAQD
AgeAMB0GA1UdDgQWBBRS+M+DvOEfiiVEocKVEKt6T0Y0AzAKBggqhkjOPQQDAgNJ
ADBGAiEAryosSXRg/zi4D3QpBsZLaBGx4SLZbuDtJvMl1QV5wsYCIQD6hGsofBOg
EYEyesXCwpihZVEKMsdDXq9w+/2Jicd9yQ==
-----END CERTIFICATE-----
`

: s ROOT_PATH_0 `-----BEGIN CERTIFICATE-----
MIIBVTCB/aADAgECAhRbH0htMYizwEnrRIohXSUN7+WXEzAKBggqhkjOPQQDAjAP
MQ0wCwYDVQQDDARSb290MCAXDTI2MTIyNDA3NTUzNVoYDzIxMjYxMTMwMDc1NTM1
WjAPMQ0wCwYDVQQDDARSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEkGta
n3AOpJQudW7ScQ6EH0+KRx5GdZG2Q3opQhIbbtEzEImH9wp6VO5ey3nN2M76+zoS
MaanlQVtbI4GPDa7wqM1MDMwEgYDVR0TAQH/BAgwBgEB/wIBADAdBgNVHQ4EFgQU
UvjPg7zhH4olRKHClRCrek9GNAMwCgYIKoZIzj0EAwIDRwAwRAIgUc1DQsEdkrRH
VtGEzu3jq3btpeOicGN6ljzkweaJrOoCIETK6rO0q6+d7iKIfgf49KTzH0cVxjD+
iS8CTj5gBYTi
-----END CERTIFICATE-----
`

: s ROOT_NOT_A_CA `-----BEGIN CERTIFICATE-----
MIIBTzCB96ADAgECAhQoPhdS+nNDHQyLSYjEKLXVx1Lm0TAKBggqhkjOPQQDAjAP
MQ0wCwYDVQQDDARSb290MCAXDTI2MTIyNDA3NTUzNVoYDzIxMjYxMTMwMDc1NTM1
WjAPMQ0wCwYDVQQDDARSb290MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEkGta
n3AOpJQudW7ScQ6EH0+KRx5GdZG2Q3opQhIbbtEzEImH9wp6VO5ey3nN2M76+zoS
MaanlQVtbI4GPDa7wqMvMC0wDAYDVR0TAQH/BAIwADAdBgNVHQ4EFgQUUvjPg7zh
H4olRKHClRCrek9GNAMwCgYIKoZIzj0EAwIDRwAwRAIgOlDofWyJkNrXcwAV5Kq8
6ExS1UzVt4hmh+H4g+xwxhMCICBvJXsh9lCSzdZd6Ns149TWuL+Ncggy6tjESU4P
JFfv
-----END CERTIFICATE-----
`

: s MIDDLE `-----BEGIN CERTIFICATE-----
MIIBdzCCAR2gAwIBAgIUc810z6uF/klbOC08tgXdqN6vEA4wCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwNzU1MzVaGA8yMTI2MTEzMDA3NTUz
NVowETEPMA0GA1UEAwwGTWlkZGxlMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE
WaidbxfH9qEUcdvWCe1+Dor4TgJ31aEGzhBldGaFhaF1TAcXE3I20MkIB3pdOard
OA9LMHqdw2tp2gGeHL14raNTMFEwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4EFgQU
OBlYDJT+vcmyT24dBpzOktcD6I8wHwYDVR0jBBgwFoAUUvjPg7zhH4olRKHClRCr
ek9GNAMwCgYIKoZIzj0EAwIDSAAwRQIhALopAOpParSSQs1Cco2OEudy1aCXdK4k
mwW95dKJ8OtaAiB+Pw/tXgSPpieLiCAfBTw+NkpLszbEIJTZMU47E7BEgg==
-----END CERTIFICATE-----
`

: s LEAF `-----BEGIN CERTIFICATE-----
MIIBijCCAS+gAwIBAgIUc810z6uF/klbOC08tgXdqN6vEA8wCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwNzU1MzVaGA8yMTI2MTEzMDA3NTUz
NVowETEPMA0GA1UEAwwGc2VydmVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE
lpbubwNqT26PCqMBbJ2s/KVKYsH1TrSpneRb+N19/yQAW1Olh/2i6XS//zLl4iav
WbryfwmIBxUVLA98FYL0qaNlMGMwCQYDVR0TBAIwADAWBgNVHREEDzANggtkYi5p
bnRlcm5hbDAdBgNVHQ4EFgQU7QJgLet0zRpdjl9jJnkZv/51hO0wHwYDVR0jBBgw
FoAUUvjPg7zhH4olRKHClRCrek9GNAMwCgYIKoZIzj0EAwIDSQAwRgIhAN6Sc5eq
l+1Vv15Mc85ycrITd9yzgVW0Crqzc+HKQ4SGAiEAgxB22K5q9e0VsTHZValcbx0u
9Us6W4lQyl3nG1Pweio=
-----END CERTIFICATE-----
`

: s LEAF_OF_MIDDLE `-----BEGIN CERTIFICATE-----
MIIBizCCATGgAwIBAgIUKzUgS0wga4Wg72Kk6jj9wvvHLM0wCgYIKoZIzj0EAwIw
ETEPMA0GA1UEAwwGTWlkZGxlMCAXDTI2MTIyNDA3NTUzNVoYDzIxMjYxMTMwMDc1
NTM1WjARMQ8wDQYDVQQDDAZzZXJ2ZXIwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC
AASWlu5vA2pPbo8KowFsnaz8pUpiwfVOtKmd5Fv43X3/JABbU6WH/aLpdL//MuXi
Jq9ZuvJ/CYgHFRUsD3wVgvSpo2UwYzAJBgNVHRMEAjAAMBYGA1UdEQQPMA2CC2Ri
LmludGVybmFsMB0GA1UdDgQWBBTtAmAt63TNGl2OX2MmeRm//nWE7TAfBgNVHSME
GDAWgBQ4GVgMlP69ybJPbh0GnM6S1wPojzAKBggqhkjOPQQDAgNIADBFAiEA76ko
D/HmiLoRrO4LrTvFJ+9sB9+Ff7HtXl2j+aLdK+oCIE1n2r89yhafjjuB03tsPG0R
CO5q/OcK6W2I+56oPKg/
-----END CERTIFICATE-----
`

: s LEAF_REMADE `-----BEGIN CERTIFICATE-----
MIIBbTCCAROgAwIBAgIUGGJEMXtByNGrY/n7cUwYJa8I4lgwCgYIKoZIzj0EAwIw
ETEPMA0GA1UEAwwGc2VydmVyMCAXDTI2MTIyNDA3NTUzNVoYDzIxMjYxMTMwMDc1
NTM1WjARMQ8wDQYDVQQDDAZzZXJ2ZXIwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC
AASWlu5vA2pPbo8KowFsnaz8pUpiwfVOtKmd5Fv43X3/JABbU6WH/aLpdL//MuXi
Jq9ZuvJ/CYgHFRUsD3wVgvSpo0cwRTAJBgNVHRMEAjAAMBkGA1UdEQQSMBCCDm90
aGVyLmludGVybmFsMB0GA1UdDgQWBBTtAmAt63TNGl2OX2MmeRm//nWE7TAKBggq
hkjOPQQDAgNIADBFAiACM6hTtBvt/qOSU2EVgvz3N1A9/QUYJza5LtIqJJbTCAIh
ANI9IlL5T5h8N9o0RU2xQ3Q0Ef3wDlRcoTbv4Lj5G1IS
-----END CERTIFICATE-----
`

: s ROLLED `-----BEGIN CERTIFICATE-----
MIIBdjCCARugAwIBAgIUCD48zGafNtxFf4eEnAivRWXxebUwCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwODIyMTlaGA8yMTI2MTEzMDA4MjIx
OVowDzENMAsGA1UEAwwEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABCxg
y19DdQmTrqzrjVDgqr4mv6Fx8eUn9WNlCj/P7p/YJp3YYZ+U8PTtOtRaQg7/ds+g
6Mu3gYpND/LeYQt3a7OjUzBRMA8GA1UdEwEB/wQFMAMBAf8wHQYDVR0OBBYEFK47
5S2tUjWo1PZrq257JJKPTc/uMB8GA1UdIwQYMBaAFFL4z4O84R+KJUShwpUQq3pP
RjQDMAoGCCqGSM49BAMCA0kAMEYCIQDcTfi6B3ET2mk1VVmIqeN6M4XBPyMmwfH6
NkOC39FtHQIhAOmETSAK9E8NdHQ3XoC4QhefC7IawSVbxHqt4hFBPk9p
-----END CERTIFICATE-----
`

: s LEAF_OF_ROLLED `-----BEGIN CERTIFICATE-----
MIIBiTCCAS+gAwIBAgIUKnQwKTXP09otPZ4FsHT13VdvDbQwCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwODIyMTlaGA8yMTI2MTEzMDA4MjIx
OVowETEPMA0GA1UEAwwGc2VydmVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE
lpbubwNqT26PCqMBbJ2s/KVKYsH1TrSpneRb+N19/yQAW1Olh/2i6XS//zLl4iav
WbryfwmIBxUVLA98FYL0qaNlMGMwCQYDVR0TBAIwADAWBgNVHREEDzANggtkYi5p
bnRlcm5hbDAdBgNVHQ4EFgQU7QJgLet0zRpdjl9jJnkZv/51hO0wHwYDVR0jBBgw
FoAUrjvlLa1SNajU9murbnskko9Nz+4wCgYIKoZIzj0EAwIDSAAwRQIgCRxKVJ9W
CCr4vzmU3a7D5FmGcuO1GQaHDnOBxnh4fQwCIQDP8tHpvflJJaXjDjjva4RQz9YL
FlkqVR+xoOJg/J9KHg==
-----END CERTIFICATE-----
`

: s MIDDLE_OF_ROLLED `-----BEGIN CERTIFICATE-----
MIIBdjCCAR2gAwIBAgIUKnQwKTXP09otPZ4FsHT13VdvDbUwCgYIKoZIzj0EAwIw
DzENMAsGA1UEAwwEUm9vdDAgFw0yNjEyMjQwODIyMTlaGA8yMTI2MTEzMDA4MjIx
OVowETEPMA0GA1UEAwwGTWlkZGxlMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAE
WaidbxfH9qEUcdvWCe1+Dor4TgJ31aEGzhBldGaFhaF1TAcXE3I20MkIB3pdOard
OA9LMHqdw2tp2gGeHL14raNTMFEwDwYDVR0TAQH/BAUwAwEB/zAdBgNVHQ4EFgQU
OBlYDJT+vcmyT24dBpzOktcD6I8wHwYDVR0jBBgwFoAUrjvlLa1SNajU9murbnsk
ko9Nz+4wCgYIKoZIzj0EAwIDRwAwRAIgPALDQN3eqRtzUEUyqaUYcoWl2LEusaSd
/tfKIgDf/lsCIEYzoYYrBBVzdv6NfvoIjJtyhgclgLLIhcxOUgjRdbWE
-----END CERTIFICATE-----
`

@ say s label i got i want → v {
    ( nurl_print label )
    ? == got want { ( nurl_print `: ok\n` ) } { ( nurl_print `: FAILED, ` ) ( nurl_print ( nurl_str_int got ) ) ( nurl_print `\n` ) }
}

@ push24 ( Vec u ) v i n → v {
    ( vec_push [u] v # u & >> n 16 255 ) ( vec_push [u] v # u & >> n 8 255 ) ( vec_push [u] v # u & n 255 )
}

// A TLS 1.2 Certificate message of up to three certificates.
@ chain s a s b2 s c → ( Vec u ) {
    : ( Vec u ) list ( vec_new [u] )
    ( add list a ) ( add list b2 ) ( add list c )
    : ( Vec u ) m ( vec_new [u] )
    ( vec_push [u] m # u 11 )
    ( push24 m + ( vec_len [u] list ) 3 )
    ( push24 m ( vec_len [u] list ) )
    ( bytes_extend_bytes m list )
    ^ m
}

@ add ( Vec u ) list s pem → v {
    ? == ( nurl_str_len pem ) 0 { ^ } {}
    : ( Vec u ) der ?? ( pem_to_der pem ) { T v → v F _ → ( vec_new [u] ) }
    ( push24 list ( vec_len [u] der ) )
    ( bytes_extend_bytes list der )
}

// tls_chain_verify's code for the chain under one root of the caller's own.
@ under s root ( Vec u ) presented s host → i {
    : ( Vec u ) pem ( bytes_from_str root )
    ?? ( tls_roots_pem pem ) {
        T r → { ^ ( tls_chain_verify_as presented 1 host T @ ?TlsRoots { T r } ) }
        F _ → { ^ -1 }
    }
}

// …and with that root in the system's store.
@ stored s root ( Vec u ) presented → i {
    : String file ( env_temp_dir )
    ( string_push_str file `/nurl_tls_chain_constraints_` )
    ( string_push_int file ( monotonic_ns ) )
    ?? ( write_file ( string_data file ) root ) { T _ → {} F _ → { ^ -1 } }
    ?? ( env_set `SSL_CERT_FILE` ( string_data file ) ) { T _ → {} F _ → { ^ -2 } }
    : i rc ( tls_chain_verify presented 1 `db.internal` )
    ?? ( file_delete ( string_data file ) ) { T _ → {} F _ → {} }
    ^ rc
}

@ main → i {
    : s host `db.internal`
    : ( Vec u ) one ( chain LEAF `` `` )
    : ( Vec u ) one_root ( chain LEAF ROOT `` )
    : ( Vec u ) two ( chain LEAF_OF_MIDDLE MIDDLE `` )
    : ( Vec u ) two_root ( chain LEAF_OF_MIDDLE MIDDLE ROOT )
    ( say `a root` ( under ROOT one host ) 0 )
    ( say `…sent along` ( under ROOT one_root host ) 0 )
    ( say `…a CA between` ( under ROOT two host ) 0 )
    ( say `…both` ( under ROOT two_root host ) 0 )
    ( say `the CA between as the root` ( under MIDDLE two host ) 0 )
    ( say `not to sign certificates` ( under ROOT_NO_SIGN one host ) 5 )
    ( say `…another of its name and key sent along` ( under ROOT_NO_SIGN one_root host ) 5 )
    ( say `path length 0: the server's own below it` ( under ROOT_PATH_0 one host ) 0 )
    ( say `…sent along` ( under ROOT_PATH_0 one_root host ) 0 )
    ( say `…a CA between` ( under ROOT_PATH_0 two host ) 5 )
    ( say `…another of its name and key sent along` ( under ROOT_PATH_0 two_root host ) 5 )
    : ( Vec u ) rolled ( chain LEAF_OF_ROLLED ROLLED `` )
    ( say `…the same CA with a new key between` ( under ROOT_PATH_0 rolled host ) 0 )
    ( say `…sent along` ( under ROOT_PATH_0 ( chain LEAF_OF_ROLLED ROLLED ROOT_PATH_0 ) host ) 0 )
    ( say `…and another CA below that` ( under ROOT_PATH_0 ( chain LEAF_OF_MIDDLE MIDDLE_OF_ROLLED ROLLED ) host ) 5 )
    ( say `not a CA` ( under ROOT_NOT_A_CA one host ) 5 )
    ( say `…another of its name and key sent along` ( under ROOT_NOT_A_CA one_root host ) 5 )
    ( say `the server's own as the root` ( under LEAF one host ) 0 )
    ( say `…one remade with its key, for another host` ( under LEAF ( chain LEAF_REMADE `` `` ) `other.internal` ) 5 )
    ( say `in the store: a root` ( stored ROOT two ) 0 )
    ( say `…not to sign certificates` ( stored ROOT_NO_SIGN one ) 5 )
    ( say `…path length 0, the server's own below it` ( stored ROOT_PATH_0 one ) 0 )
    ( say `…a CA between` ( stored ROOT_PATH_0 two ) 5 )
    ( say `…another of its name and key sent along` ( stored ROOT_PATH_0 two_root ) 5 )
    ( say `…the same CA with a new key between` ( stored ROOT_PATH_0 rolled ) 0 )
    ( say `…sent along` ( stored ROOT_PATH_0 ( chain LEAF_OF_ROLLED ROLLED ROOT_PATH_0 ) ) 0 )
    ^ 0
}
