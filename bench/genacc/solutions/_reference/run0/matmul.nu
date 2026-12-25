// matmul — multiply two 128x128 integer matrices, print the trace of
// the product. Deterministic fill: A[i][j] = (i*N+j) % 7,
// B[i][j] = (i+j) % 5. Stresses nested loops + flat-array indexing.
$ `stdlib/core/vec.nu`

@ main → i {
    : i N 128
    : ( Vec i ) a ( vec_new [i] )
    : ( Vec i ) b ( vec_new [i] )
    : ( Vec i ) c ( vec_new [i] )

    : ~ i i 0
    ~ < i N {
        : ~ i j 0
        ~ < j N {
            : i idx + * i N j
            ( vec_push [i] a % idx 7 )
            ( vec_push [i] b % + i j 5 )
            ( vec_push [i] c 0 )
            = j + j 1
        }
        = i + i 1
    }

    : ~ i ri 0
    ~ < ri N {
        : ~ i cj 0
        ~ < cj N {
            : ~ i s 0
            : ~ i k 0
            ~ < k N {
                : i av ( vec_at [i] a + * ri N k )
                : i bv ( vec_at [i] b + * k N cj )
                = s + s * av bv
                = k + k 1
            }
            ( vec_set [i] c + * ri N cj s )
            = cj + cj 1
        }
        = ri + ri 1
    }

    : ~ i tr 0
    : ~ i d 0
    ~ < d N {
        = tr + tr ( vec_at [i] c + * d N d )
        = d + d 1
    }
    ( nurl_println_int tr )
    ^ 0
}
