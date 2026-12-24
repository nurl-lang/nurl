// tls_chain_names.nu — a certificate's issuer and the subject of the one that
// signed it are the same name when they say the same (RFC 5280 §7.1), in every
// place a chain is checked: between two certificates that were sent, between
// the last one and a root, and where a path length leaves out a CA's
// certificate for itself.
//
// Here a subject is `PrintableString "Example Trust"`, `"Root"`; the issuer that
// names it `UTF8String "example  trust "`, `" ROOT"`.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/pkey.nu`
$ `stdlib/std/tls_verify.nu`

: s ROOT `-----BEGIN CERTIFICATE-----
MIIBZjCCAQugAwIBAgIUYY16dp/WoojNf7Xe/m6SDvp00OswCgYIKoZIzj0EAwIw
JzEWMBQGA1UEChMNRXhhbXBsZSBUcnVzdDENMAsGA1UEAxMEUm9vdDAgFw0yNjEy
MjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowJzEWMBQGA1UEChMNRXhhbXBsZSBU
cnVzdDENMAsGA1UEAxMEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABO2v
2ZyBAQQgOkpFGynRrVWl0niEbHsBSIMUeQuCyUtuz+VC3WpVIe87FqI9ZCkdzaqS
/i+FO5QBLQZ/P0oJpoWjEzARMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0EAwID
SQAwRgIhAIbaINbIP8AVxVtj4/1QzJiqHY+SG+ct9GLdSM9lLc+PAiEAsYOL3sVj
wOtiMOxHZL0I89lWgRxpstkG6Af1PVwM3UY=
-----END CERTIFICATE-----
`

: s ROOT_PATH_0 `-----BEGIN CERTIFICATE-----
MIIBaTCCAQ6gAwIBAgIUTnqNjE1aY7s3iF+asro6vLo/wzswCgYIKoZIzj0EAwIw
JzEWMBQGA1UEChMNRXhhbXBsZSBUcnVzdDENMAsGA1UEAxMEUm9vdDAgFw0yNjEy
MjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowJzEWMBQGA1UEChMNRXhhbXBsZSBU
cnVzdDENMAsGA1UEAxMEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABO2v
2ZyBAQQgOkpFGynRrVWl0niEbHsBSIMUeQuCyUtuz+VC3WpVIe87FqI9ZCkdzaqS
/i+FO5QBLQZ/P0oJpoWjFjAUMBIGA1UdEwEB/wQIMAYBAf8CAQAwCgYIKoZIzj0E
AwIDSQAwRgIhALkxFlatetW+1gY7zl0dFZ0NhrjyppjzM+03PcY+BFytAiEA1uzZ
FnGkHlgxPd1A17+LbEGWUIVRh3wvLohvtIqLieU=
-----END CERTIFICATE-----
`

: s LEAF `-----BEGIN CERTIFICATE-----
MIIBfjCCASWgAwIBAgIUVDmBqH658g89v01MBrFiQluZeD8wCgYIKoZIzj0EAwIw
KjEYMBYGA1UECgwPZXhhbXBsZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDAgFw0y
NjEyMjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowKTEWMBQGA1UECgwNRXhhbXBs
ZSBUcnVzdDEPMA0GA1UEAwwGc2VydmVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcD
QgAEDZsO0+vv6afEjCmZhFGRJCyW1ARqLpMg6pjO0xGhVvT5skDsjjvo+HM/3CNz
tSLoZAtGYovwEz9zNZIyNYaSsKMoMCYwDAYDVR0TAQH/BAIwADAWBgNVHREEDzAN
ggtkYi5pbnRlcm5hbDAKBggqhkjOPQQDAgNHADBEAiAo0lhQSXW3BOS/qDcNnWW+
OcLe4YZRnEcXJ3JpSNlKagIge8V/mmWJyjS7+wxsRt+TIPYW/2Nm8fhRY+KyRPXB
Pqg=
-----END CERTIFICATE-----
`

: s LEAF_OTHER_ISSUER `-----BEGIN CERTIFICATE-----
MIIBfTCCASOgAwIBAgIUF8n0w5eO6ZXU4pViPPPhj+6MW54wCgYIKoZIzj0EAwIw
KDEWMBQGA1UECgwNRXhhbXBsZSBUcnVzdDEOMAwGA1UEAwwFUm9vdHMwIBcNMjYx
MjI0MDAwMDAwWhgPMjEyNjAxMDEwMDAwMDBaMCkxFjAUBgNVBAoMDUV4YW1wbGUg
VHJ1c3QxDzANBgNVBAMMBnNlcnZlcjBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IA
BA2bDtPr7+mnxIwpmYRRkSQsltQEai6TIOqYztMRoVb0+bJA7I476PhzP9wjc7Ui
6GQLRmKL8BM/czWSMjWGkrCjKDAmMAwGA1UdEwEB/wQCMAAwFgYDVR0RBA8wDYIL
ZGIuaW50ZXJuYWwwCgYIKoZIzj0EAwIDSAAwRQIgbIWERG/ZFSHqpro4ReP4713H
OBdgO9cWPX5TzHci2KYCIQDIzjpT3gWbt3OyfSdX3Y7iC/MpHVoJB6qERu1wZRiW
jw==
-----END CERTIFICATE-----
`

: s MIDDLE `-----BEGIN CERTIFICATE-----
MIIBazCCARCgAwIBAgIUUfY0q+ImGi9ETLZzxI0VSfEdcMMwCgYIKoZIzj0EAwIw
KjEYMBYGA1UECgwPZXhhbXBsZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDAgFw0y
NjEyMjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowKTEWMBQGA1UEChMNRXhhbXBs
ZSBUcnVzdDEPMA0GA1UEAxMGTWlkZGxlMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcD
QgAEdkgfLHgCZCH7OxvUjJ9NQ0TNs2NOwRaEdtKcuUEJjRA4q+w8PZCSDjQFLaJg
vnpth/LlWwvxKNqofCb2Zb1676MTMBEwDwYDVR0TAQH/BAUwAwEB/zAKBggqhkjO
PQQDAgNJADBGAiEA91K1goh7okvoOUYNNFow6GZJ2eBZ5t1bL3Rx2j+kmLACIQD5
KcMi5svIrQmK04+nqGFx8T8cv77KHWC7xADogdfzfw==
-----END CERTIFICATE-----
`

: s LEAF_OF_MIDDLE `-----BEGIN CERTIFICATE-----
MIIBfjCCASSgAwIBAgIUJNo4NsBOv1FuA32licutHOY6kJIwCgYIKoZIzj0EAwIw
KTEWMBQGA1UECgwNRVhBTVBMRSBUUlVTVDEPMA0GA1UEAwwGbWlkZGxlMCAXDTI2
MTIyNDAwMDAwMFoYDzIxMjYwMTAxMDAwMDAwWjApMRYwFAYDVQQKDA1FeGFtcGxl
IFRydXN0MQ8wDQYDVQQDDAZzZXJ2ZXIwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC
AAQNmw7T6+/pp8SMKZmEUZEkLJbUBGoukyDqmM7TEaFW9PmyQOyOO+j4cz/cI3O1
IuhkC0Zii/ATP3M1kjI1hpKwoygwJjAMBgNVHRMBAf8EAjAAMBYGA1UdEQQPMA2C
C2RiLmludGVybmFsMAoGCCqGSM49BAMCA0gAMEUCICE6Pg2QOSYjaMMQATnD6gLr
hwwLokszpIlHAWItaKGFAiEAgHxhTIn/hq535BLxyim/2KRoH00BjXDjnNLNN6V9
PP0=
-----END CERTIFICATE-----
`

: s ROLLED `-----BEGIN CERTIFICATE-----
MIIBaDCCAQ6gAwIBAgIUI9YSQceuTyJBzgL6kHTlAawcy+cwCgYIKoZIzj0EAwIw
KjEYMBYGA1UECgwPZXhhbXBsZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDAgFw0y
NjEyMjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowJzEWMBQGA1UEChMNRXhhbXBs
ZSBUcnVzdDENMAsGA1UEAxMEUm9vdDBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IA
BMIlpMSiA6+cBrgeHjediRzprVDcRF5NRI2dDOeqnAJXXqBX1cwxm2c/MaHHQHqP
ZPwUU3pvOtVTIK2ZkbbpI8qjEzARMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZIzj0E
AwIDSAAwRQIgN1J/8nMw4xqBVGedWAcKe/c9ONiyJUJ0oViCoGMBv+YCIQD324zL
opMKcOrkx5lY9Xq3kV9CWria5BWpp0m5oSoH8A==
-----END CERTIFICATE-----
`

: s LEAF_OF_ROLLED `-----BEGIN CERTIFICATE-----
MIIBfzCCASWgAwIBAgIUeVohhNBFs+RHk9NzHkv8GVj7YL4wCgYIKoZIzj0EAwIw
KjEYMBYGA1UECgwPZXhhbXBsZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDAgFw0y
NjEyMjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowKTEWMBQGA1UECgwNRXhhbXBs
ZSBUcnVzdDEPMA0GA1UEAwwGc2VydmVyMFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcD
QgAEDZsO0+vv6afEjCmZhFGRJCyW1ARqLpMg6pjO0xGhVvT5skDsjjvo+HM/3CNz
tSLoZAtGYovwEz9zNZIyNYaSsKMoMCYwDAYDVR0TAQH/BAIwADAWBgNVHREEDzAN
ggtkYi5pbnRlcm5hbDAKBggqhkjOPQQDAgNIADBFAiEAy8h2QVk9eUQ7PzadryXM
Zs20pezbZDPgK3lcmxIJFukCIBFF8CS9KH5Ehkn+5jp8x7bfFRZ64Sdr1OlGOdLt
9Mwn
-----END CERTIFICATE-----
`

: s ROOT_IN_UTF8 `-----BEGIN CERTIFICATE-----
MIIBajCCARGgAwIBAgIUXNSEDm7mpKKXS6xAOQc1DxKv2r4wCgYIKoZIzj0EAwIw
KjEYMBYGA1UECgwPZXhhbXBsZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDAgFw0y
NjEyMjQwMDAwMDBaGA8yMTI2MDEwMTAwMDAwMFowKjEYMBYGA1UECgwPZXhhbXBs
ZSAgdHJ1c3QgMQ4wDAYDVQQDDAUgUk9PVDBZMBMGByqGSM49AgEGCCqGSM49AwEH
A0IABO2v2ZyBAQQgOkpFGynRrVWl0niEbHsBSIMUeQuCyUtuz+VC3WpVIe87FqI9
ZCkdzaqS/i+FO5QBLQZ/P0oJpoWjEzARMA8GA1UdEwEB/wQFMAMBAf8wCgYIKoZI
zj0EAwIDRwAwRAIga3ks1DgSXMfaHLyhrz4NkPGVXpfnF/GcoyjWSdp/bHwCIHK6
WIA07oSAR6jWpPL9SVZJ77FE9MfwYrbAsrSmQx0s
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
    : String file ?? ( fs_tempfile `` `nurl_tls_chain_` ) { T x → x F _ → { ^ -3 } }
    ?? ( write_file ( string_data file ) root ) { T _ → {} F _ → { ^ -1 } }
    ?? ( env_set `SSL_CERT_FILE` ( string_data file ) ) { T _ → {} F _ → { ^ -2 } }
    : i rc ( tls_chain_verify presented 1 `db.internal` )
    ?? ( file_delete ( string_data file ) ) { T _ → {} F _ → {} }
    ^ rc
}

@ main → i {
    : s host `db.internal`
    : ( Vec u ) one ( chain LEAF `` `` )
    ( say `a root` ( under ROOT one host ) 0 )
    ( say `…sent along` ( under ROOT ( chain LEAF ROOT `` ) host ) 0 )
    ( say `…another certificate of it sent along` ( under ROOT ( chain LEAF ROOT_IN_UTF8 `` ) host ) 0 )
    ( say `a CA between` ( under ROOT ( chain LEAF_OF_MIDDLE MIDDLE `` ) host ) 0 )
    ( say `the same CA with a new key between, path length 0` ( under ROOT_PATH_0 ( chain LEAF_OF_ROLLED ROLLED `` ) host ) 0 )
    ( say `…another CA between` ( under ROOT_PATH_0 ( chain LEAF_OF_MIDDLE MIDDLE `` ) host ) 5 )
    ( say `another issuer, signed by the root's key` ( under ROOT ( chain LEAF_OTHER_ISSUER `` `` ) host ) 5 )
    ( say `…the root sent along` ( under ROOT ( chain LEAF_OTHER_ISSUER ROOT `` ) host ) 14 )
    ( say `in the store: a root` ( stored ROOT one ) 0 )
    ( say `…another certificate of it sent along` ( stored ROOT ( chain LEAF ROOT_IN_UTF8 `` ) ) 0 )
    ( say `…another issuer` ( stored ROOT ( chain LEAF_OTHER_ISSUER `` `` ) ) 5 )
    ^ 0
}
