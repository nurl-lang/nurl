$ `stdlib/core/io.nu`
$ `stdlib/std/time.nu`
$ `src/pine.nu`

@ num f x → v { ( nurl_print ( nurl_str_int # i ( float_floor + 0.5 * 100.0 x ) ) ) ( nurl_print ` ` ) }

@ main → i {
    ( nurl_println `years closed | height dbh crown-base reach cm | segments living ms` )
    : ( Vec f ) ages ( vec_new [f] )
    ( vec_push [f] ages 5.0 ) ( vec_push [f] ages 10.0 ) ( vec_push [f] ages 15.0 ) ( vec_push [f] ages 25.0 ) ( vec_push [f] ages 45.0 ) ( vec_push [f] ages 80.0 ) ( vec_push [f] ages 130.0 )
    : ~ i c 0
    ~ < c 2 {
        ~ a ages {
            : ~ Habitat h ( habitat_new )
            = . h rich 0.35
            : i t0 ( monotonic_ns )
            : PineTree p ( pine_grow ( pine_ways h a ? == c 0 0.0 0.85 5 ) )
            : i t1 ( monotonic_ns )
            : ~ f dbh 0.0
            : ~ f base 1.0e9
            : ~ f reach 0.0
            : ~ i living 0
            : ~ i k 0
            ~ < k ( pine_segments p ) {
                : V3 e ( pine_end p k )
                ? < ( vec_at [i] . p died k ) 0 {
                    = living + living 1
                    ? & & == 1 ( vec_at [i] . p order k ) <= . ( vec_at [V3] . p from k ) y 1.3 > . e y 1.3 { = dbh * 2.0 ( vec_at [f] . p r k ) } {}
                    ? & > ( vec_at [i] . p order k ) 1 > ( pine_needles p k ) 0.0 { = base ( f_min base . e y ) = reach ( f_max reach ( float_sqrt + * . e x . e x * . e z . e z ) ) } {}
                } {}
                = k + k 1
            }
            ( nurl_print ( nurl_str_int # i a ) ) ( nurl_print ? == c 0 ` open  | ` ` closed | ` )
            ( num ( pine_height p ) ) ( nurl_print `(site ` ) ( num ( tree_high ( tree_species PINE ) h a ) ) ( nurl_print `) ` ) ( num * dbh 10.0 ) ( nurl_print `mm/10 ` ) ( num base ) ( num reach ) ( nurl_print `| ` )
            ( nurl_print ( nurl_str_int ( pine_segments p ) ) ) ( nurl_print ` ` ) ( nurl_print ( nurl_str_int living ) ) ( nurl_print ` ` ) ( nurl_println ( nurl_str_int / - t1 t0 1000000 ) )
        }
        = c + c 1
    }
    ^ 0
}
