// stdlib/std/code_lengths.nu — the best prefix code whose words are not longer
// than a limit, for the encoders of std/deflate.nu and std/zstd.nu.
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`

// The lengths, `limit` at the most, of the best code for symbols that come
// `freq` times each, into `lens`: 0 for one that does not come. At least two
// symbols get a code.
@ _code_lengths ( Slice i ) freq i limit ( Slice u ) lens → v {
    : i n ( slice_len [i] freq )
    : ( Vec i ) work ( vec_zeroed [i] 2400 )
    : ( Slice i ) all ( slice_from_vec [i] work )
    : ( Slice i ) keys ( slice_window [i] all 0 288 )
    : ( Slice i ) other ( slice_window [i] all 288 288 )
    : ( Slice i ) weight ( slice_window [i] all 576 576 )
    : ( Slice i ) up ( slice_window [i] all 1152 576 )
    : ( Slice i ) count ( slice_window [i] all 1728 256 )
    : ~ i m 0
    : ~ i most 0
    : ~ i k 0
    ~ < k n {
        : i f ( slice_at [i] freq k )
        ( slice_put [u] lens k # u 0 )
        ? > f 0 {
            ( slice_put [i] keys m | << f 9 k )
            = m + m 1
            ? > f most { = most f } {}
        } {}
        = k + k 1
    }
    = k 0
    ~ < m 2 {
        ? == ( slice_at [i] freq k ) 0 {
            ( slice_put [i] keys m | 512 k )
            = m + m 1
            = most | most 1
        } {}
        = k + k 1
    }
    // By how often, then by symbol: eight bits of the count a pass.
    : ~ i shift 9
    ~ > >> most - shift 9 0 {
        = k 0
        ~ < k 256 { ( slice_put [i] count k 0 ) = k + k 1 }
        = k 0
        ~ < k m {
            : i b & >> ( slice_at [i] keys k ) shift 255
            ( slice_put [i] count b + ( slice_at [i] count b ) 1 )
            = k + k 1
        }
        : ~ i sum 0
        = k 0
        ~ < k 256 {
            : i c ( slice_at [i] count k )
            ( slice_put [i] count k sum )
            = sum + sum c
            = k + k 1
        }
        = k 0
        ~ < k m {
            : i x ( slice_at [i] keys k )
            : i b & >> x shift 255
            : i to ( slice_at [i] count b )
            ( slice_put [i] other to x )
            ( slice_put [i] count b + to 1 )
            = k + k 1
        }
        ( slice_copy [i] keys other )
        = shift + shift 8
    }
    // The two lightest trees become one until one is left. The leaves lie in
    // order, and so do the trees made of them.
    = k 0
    ~ < k m { ( slice_put [i] weight k >> ( slice_at [i] keys k ) 9 ) = k + k 1 }
    : ~ i leaf 0
    : ~ i tree m
    : ~ i made m
    : i nodes - * 2 m 1
    ~ < made nodes {
        : ~ i sum 0
        : ~ i j 0
        ~ < j 2 {
            : b by_leaf & < leaf m | >= tree made <= ( slice_at [i] weight leaf ) ( slice_at [i] weight tree )
            : i pick ? by_leaf leaf tree
            = sum + sum ( slice_at [i] weight pick )
            ( slice_put [i] up pick made )
            ? by_leaf { = leaf + leaf 1 } { = tree + tree 1 }
            = j + j 1
        }
        ( slice_put [i] weight made sum )
        = made + made 1
    }
    // How deep each lies: its parent is made after it.
    : ( Slice i ) deep weight
    ( slice_put [i] deep - nodes 1 0 )
    = k 0
    ~ < k 32 { ( slice_put [i] count k 0 ) = k + k 1 }
    = k - nodes 2
    : i full << 1 limit
    : ~ i used 0
    ~ >= k 0 {
        : i d + ( slice_at [i] deep ( slice_at [i] up k ) ) 1
        ( slice_put [i] deep k d )
        ? < k m {
            : i l ? > d limit limit d
            ( slice_put [i] count l + ( slice_at [i] count l ) 1 )
            = used + used << 1 - limit l
        } {}
        = k - k 1
    }
    // Leaves that were cut to the limit take more than there is: others go one
    // deeper, the deepest first, until all fit, and what is then left over
    // lets some of the deepest go up again.
    ~ > used full {
        : ~ i l - limit 1
        ~ == ( slice_at [i] count l ) 0 { = l - l 1 }
        ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
        ( slice_put [i] count + l 1 + ( slice_at [i] count + l 1 ) 1 )
        = used - used << 1 - - limit l 1
    }
    : ~ i l limit
    ~ & < used full > l 1 {
        ? & > ( slice_at [i] count l ) 0 <= + used << 1 - limit l full {
            ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
            ( slice_put [i] count - l 1 + ( slice_at [i] count - l 1 ) 1 )
            = used + used << 1 - limit l
        } { = l - l 1 }
    }
    // The rarest gets the longest.
    = k 0
    = l limit
    ~ < k m {
        ~ == ( slice_at [i] count l ) 0 { = l - l 1 }
        ( slice_put [i] count l - ( slice_at [i] count l ) 1 )
        ( slice_put [u] lens & ( slice_at [i] keys k ) 511 # u l )
        = k + k 1
    }
}
