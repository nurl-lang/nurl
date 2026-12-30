// prep_test.nu — M1 unit tests: preprocessing, projection, scaler,
// metadata JSON round-trip. Prints one `ok`/`FAIL` line per check and
// exits non-zero if anything failed. Run via tests/anomaly_test.sh.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/ext/json.nu`
$ `src/prep.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ pline s x → v {
    ( nurl_print x )
    ( nurl_print `\n` )
}

@ check b cond s label → v {
    ? cond {
        ( nurl_print `ok ` )
        ( pline label )
        = g_pass + g_pass 1
    } {
        ( nurl_print `FAIL ` )
        ( pline label )
        = g_fail + g_fail 1
    }
}

@ feq f a f b → b {
    ^ < ( float_abs - a b ) 0.000000001
}

// Value of feature `name` in an encoded point, or NaN-ish sentinel.
@ enc_val EncPoint p s name → f {
    : i at ( enc_find p name )
    ? < at 0 { ^ -999999.0 } {}
    ?? ( vec_get [f] . p vals at ) { T x → { ^ x } F _ → { ^ -999999.0 } }
}

// Value of feature `name` of a point put into the order `m` derives now.
@ feat_val Meta m EncPoint p s name → f {
    : FeatOrder o ( meta_derived_order m )
    : ( Vec String ) fs . o names
    : ( Vec f ) x ( anomaly_project p fs . o blocks )
    : ~ i k 0
    ~ < k ( vec_len [String] fs ) {
        ? ( feat_eq fs k name ) { ^ ( vec_at [f] x k ) } {}
        = k + k 1
    }
    ^ -999999.0
}

// Name of feature k in a ( Vec String ), as borrowed data (test-only).
@ feat_eq ( Vec String ) fs i k s want → b {
    ?? ( vec_get [String] fs k ) {
        T x → { ^ == ( nurl_str_eq ( string_data x ) want ) 1 }
        F _ → { ^ F }
    }
}

// ── 1. Golden mixed-type record ───────────────────────────────────────

@ test_golden → v {
    : ~ Meta m ( meta_new `t1` `2026-07-03T00:00:00Z` )
    : !Json JsonError r ( json_parse `{"temp": 21.5, "status": "ok", "when": "2026-07-03T12:34:56Z", "timestamp": "2026-07-03T12:00:00Z"}` )
    ?? r {
        T j → {
            : !EncPoint String er ( anomaly_preprocess m j )
            ?? er {
                T p → {
                    ( check == ( vec_len [f] . p vals ) 7 `golden: 7 numbers (timestamp key skipped)` )
                    ( check == ( vec_len [String] . p cvals ) 1 `golden: 1 text` )
                    ( check ( feq ( enc_val p `temp` ) 21.5 ) `golden: numeric passthrough` )
                    ( check ( feq ( feat_val m p `status_ok` ) 1.0 ) `golden: one-hot fires` )
                    // 12:34 → hour 12 of 24: sin(π) ≈ 0, cos(π) = -1.
                    ( check ( feq ( enc_val p `when_hour_sin` ) 0.0 ) `golden: hour sin` )
                    ( check ( feq ( enc_val p `when_hour_cos` ) -1.0 ) `golden: hour cos` )
                    // Friday = 4 of 7 (Monday = 0, Python convention).
                    ( check ( feq ( enc_val p `when_weekday_sin` ) ( float_sin / * 8.0 PI 7.0 ) ) `golden: weekday sin (Fri=4)` )
                    ( check ( feq ( enc_val p `when_weekday_cos` ) ( float_cos / * 8.0 PI 7.0 ) ) `golden: weekday cos` )
                    // July = position 6 of 12: sin(π) ≈ 0, cos(π) = -1.
                    ( check ( feq ( enc_val p `when_month_sin` ) 0.0 ) `golden: month sin` )
                    ( check ( feq ( enc_val p `when_month_cos` ) -1.0 ) `golden: month cos` )
                }
                F e → {
                    ( nurl_eprint `preprocess error: ` )
                    ( nurl_eprintln ( string_data e ) )
                    ( check F `golden: preprocess succeeds` )
                }
            }
            // Derived feature order: cols first-seen, canonical expansion.
            : ( Vec String ) fs ( meta_derived_feats m )
            ( check == ( vec_len [String] fs ) 8 `golden: derived feature count` )
            ( check ( feat_eq fs 0 `temp` ) `golden: feat[0] temp` )
            ( check ( feat_eq fs 1 `status_ok` ) `golden: feat[1] status_ok` )
            ( check ( feat_eq fs 2 `when_hour_sin` ) `golden: feat[2] when_hour_sin` )
            // A calendar cycle the training span has not been round twice
            // is a date, not a cycle: eight days keep the hour pair only,
            // three weeks add the weekday pair, an unknown span keeps all.
            = . m train_span * 8 86400
            : ( Vec String ) f8 ( meta_derived_feats m )
            ( check == ( vec_len [String] f8 ) 4 `cycles: eight days keep only the hour pair` )
            ( check ( feat_eq f8 3 `when_hour_cos` ) `cycles: the pair is hour sin/cos` )
            = . m train_span * 21 86400
            : ( Vec String ) f21 ( meta_derived_feats m )
            ( check == ( vec_len [String] f21 ) 6 `cycles: three weeks add the weekday pair` )
            ( check ( feat_eq f21 5 `when_weekday_cos` ) `cycles: weekday follows hour` )
            = . m train_span 0
        }
        F _ → { ( check F `golden: test json parses` ) }
    }
}

// ── 1b. Calendar features read the clock the stamp was written in ─────

// The hour_sin/hour_cos pair of `stamp`'s encoding, as (sin, cos) of the
// hour it names; -999999 when the stamp is rejected.
@ hour_of Meta m s stamp → f {
    : String src ( string_from `{"when": "` )
    ( string_push_str src stamp )
    ( string_push_str src `"}` )
    : ~ f got -999999.0
    ?? ( json_parse ( string_data src ) ) {
        T j → {
            ?? ( anomaly_preprocess m j ) {
                T p → {
                    // atan2 of the pair gives the angle back; 24·angle/2π is the hour.
                    : f ang ( float_atan2 ( enc_val p `when_hour_sin` ) ( enc_val p `when_hour_cos` ) )
                    : ~ f h / * 24.0 ang * 2.0 PI
                    ? < h -0.5 { = h + h 24.0 } {}
                    = got h
                }
                F e → {}
            }
        }
        F _ → {}
    }
    ^ got
}

@ test_calendar_clock → v {
    : ~ Meta m ( meta_new `t1b` `2026-07-03T00:00:00Z` )
    // Midnight in +03:00 is midnight to the sender, not 21:00 UTC.
    ( check ( feq ( hour_of m `2026-08-01T00:00:00+03:00` ) 0.0 ) `calendar: +03:00 midnight is hour 0` )
    ( check ( feq ( hour_of m `2026-08-01T00:00:00-05:30` ) 0.0 ) `calendar: -05:30 midnight is hour 0` )
    ( check ( feq ( hour_of m `2026-08-01T23:00:00Z` ) 23.0 ) `calendar: Z is UTC` )
    ( check ( feq ( hour_of m `2026-08-01T07:15:00` ) 7.0 ) `calendar: no designator = as written` )
    ( check ( feq ( hour_of m `2026-08-01T07:15:00.250+02:00` ) 7.0 ) `calendar: fraction before the offset` )
    ( check == ( _an_iso_offset `2026-08-01T00:00:00+0300` ) 10800 `calendar: offset without colon` )
    ( check == ( _an_iso_offset `2026-08-01T00:00:00-05:30` ) -19800 `calendar: negative offset` )
    ( check == ( _an_iso_offset `2026-08-01T00:00:00Z` ) 0 `calendar: Z offset 0` )
    ( check ! ( meta_retrain_required m ) `calendar: a current model needs no retrain` )

    // A model stored under encoding 1 still encodes its points the old
    // way (its frozen feature order names them) and says so.
    = . m feat_enc 1
    ( meta_refresh_feats m )
    ( check ( meta_retrain_required m ) `calendar: encoding-1 model needs a retrain` )
    ?? ( json_parse `{"when": "2026-08-01T00:00:00+03:00"}` ) {
        T j → {
            ?? ( anomaly_preprocess m j ) {
                T p → {
                    ( check ( feq ( enc_val p `when_hour` ) 21.0 ) `calendar: encoding 1 keeps its UTC hour` )
                    ( check ( feq ( enc_val p `when_day` ) 31.0 ) `calendar: encoding 1 keeps day-of-month` )
                }
                F e → {}
            }
        }
        F _ → {}
    }
    : ( Vec String ) fs ( meta_derived_feats m )
    ( check ( feat_eq fs 0 `when_hour` ) `calendar: encoding 1 keeps its feature names` )
}

// ── 2. Category growth is deterministic and sorted ────────────────────

@ test_categories → v {
    : Meta m ( meta_new `t2` `2026-07-03T00:00:00Z` )
    : !Json JsonError r1 ( json_parse `{"status": "warn"}` )
    : !Json JsonError r2 ( json_parse `{"status": "alert"}` )
    ?? r1 {
        T j1 → {
            : !EncPoint String e1 ( anomaly_preprocess m j1 )
            ?? e1 { T p → {} F e → {} }
        }
        F _ → {}
    }
    ?? r2 {
        T j2 → {
            : !EncPoint String e2 ( anomaly_preprocess m j2 )
            ?? e2 {
                T p → {
                    // Both categories known now; "alert" is hot.
                    ( check ( feq ( feat_val m p `status_alert` ) 1.0 ) `cats: new category hot` )
                    ( check ( feq ( feat_val m p `status_warn` ) 0.0 ) `cats: old category cold` )
                }
                F e → { ( check F `cats: preprocess succeeds` ) }
            }
        }
        F _ → {}
    }
    // Sorted order: alert before warn regardless of arrival order.
    : ( Vec String ) fs ( meta_derived_feats m )
    ( check ( feat_eq fs 0 `status_alert` ) `cats: sorted feat[0] status_alert` )
    ( check ( feat_eq fs 1 `status_warn` ) `cats: sorted feat[1] status_warn` )
}

// ── 2b. Categories are bounded, and settled by the rows of a train ────

// Row `k` of a table {a, id, b} encoded: `text` in the middle, "" for none.
@ cat_row Meta m i k s text → EncPoint {
    : Json o ( json_obj_new )
    ( json_obj_set o `a` ( json_int k ) )
    ? > ( nurl_str_len text ) 0 { ( json_obj_set o `id` ( json_str_lit text ) ) } {}
    ( json_obj_set o `b` ( json_int - 0 k ) )
    ?? ( anomaly_preprocess m o ) {
        T p → { ^ p }
        F e → { ( nurl_panic ( string_data e ) ) }
    }
}

// `n` rows; row k's text is "c" and the number of its class: class j has every
// row while j's share (`shares`, in rows of `per`) lasts, and then come texts
// of one row each.
@ cat_rows Meta m i n i per ( Vec i ) shares → ( Vec EncPoint ) {
    : ( Vec EncPoint ) out ( vec_new [EncPoint] )
    : ~ i k 0
    ~ < k n {
        : ~ i left % k per
        : ~ i j 0
        ~ & < j ( vec_len [i] shares ) >= left ( vec_at [i] shares j ) { = left - left ( vec_at [i] shares j ) = j + j 1 }
        : String t ( string_from `c` )
        ? < j ( vec_len [i] shares ) { ( string_push_int t j ) } { ( string_push_str t `-` ) ( string_push_int t k ) }
        ( vec_push [EncPoint] out ( cat_row m k ( string_data t ) ) )
        = k + k 1
    }
    ^ out
}

@ cat_list Meta m → ( Vec String ) { ^ ( vec_at [( Vec String )] . m cats 1 ) }

@ test_settle → v {
    // Each row its own text: no more is kept of 5,000 than of any other
    // number, and a point costs its columns.
    : ~ Meta m ( meta_new `ids` `2026-07-03T00:00:00Z` )
    : ( Vec i ) none ( vec_new [i] )
    : ( Vec EncPoint ) ids ( cat_rows m 5000 1 none )
    ( check == ( vec_len [String] ( cat_list m ) ) ANOM_CATS_MAX `settle: a stream of ids fills the list and no more` )
    : EncPoint last ( vec_at [EncPoint] ids 4999 )
    ( check & == ( vec_len [String] . last names ) 2 == ( vec_len [String] . last cvals ) 1 `settle: a point is its 2 numbers and its text` )
    ( meta_settle_cats m ids )
    ( meta_refresh_feats m )
    ( check == ( vec_len [String] . m feats ) 2 `settle: a column of ids has no feature` )
    ( check & == ( vec_len [String] ( meta_left_out m ) ) 1 ( feat_eq ( meta_left_out m ) 0 `id` ) `settle: and is named as left out` )
    : ( Vec f ) x ( anomaly_project last . m feats . m blocks )
    ( check & ( feq ( vec_at [f] x 0 ) 4999.0 ) ( feq ( vec_at [f] x 1 ) -4999.0 ) `settle: the numbers around it are where they were` )
    // …and it is not asked for, nor does it learn, until a train.
    ?? ( json_parse `{"a": 1, "b": 2}` ) {
        T j → { ( check == ( vec_len [String] ( anomaly_missing_cols m j ) ) 0 `settle: a column left out is not missed` ) }
        F _ → {}
    }
    : EncPoint _more ( cat_row m 5000 `another` )
    ( check == ( vec_len [String] ( cat_list m ) ) 0 `settle: nothing is learned of it` )

    // 49 rows are too few to say so.
    : ~ Meta few ( meta_new `few` `2026-07-03T00:00:00Z` )
    : ( Vec EncPoint ) rows49 ( cat_rows few 49 1 none )
    ( meta_settle_cats few rows49 )
    ( check == ( vec_len [String] ( meta_derived_feats few ) ) 51 `settle: 49 rows of different texts keep them` )

    // Two frequent texts among ids: they have their features, the rest one.
    : ~ Meta mix ( meta_new `mix` `2026-07-03T00:00:00Z` )
    : ( Vec i ) two ( vec_new [i] )
    ( vec_push [i] two 5 )
    ( vec_push [i] two 3 )
    : ( Vec EncPoint ) mixed ( cat_rows mix 4000 10 two )
    ( meta_settle_cats mix mixed )
    ( meta_refresh_feats mix )
    ( check == ( vec_len [String] . mix feats ) 5 `settle: 2 numbers, 2 frequent texts and the rest` )
    ( check & & ( feat_eq . mix feats 1 `id_c0` ) ( feat_eq . mix feats 2 `id_c1` ) ( feat_eq . mix feats 3 `id_(other)` ) `settle: their names, sorted, and the rest` )
    ( check & & ( feq ( feat_val mix ( vec_at [EncPoint] mixed 0 ) `id_c0` ) 1.0 ) ( feq ( feat_val mix ( vec_at [EncPoint] mixed 0 ) `id_(other)` ) 0.0 ) ( feq ( feat_val mix ( vec_at [EncPoint] mixed 0 ) `id_c1` ) 0.0 ) `settle: a frequent text is its feature` )
    ( check & ( feq ( feat_val mix ( vec_at [EncPoint] mixed 9 ) `id_(other)` ) 1.0 ) ( feq ( feat_val mix ( vec_at [EncPoint] mixed 9 ) `id_c0` ) 0.0 ) `settle: a rare one is the rest` )
    ( check ( feq ( feat_val mix ( cat_row mix 1 `never seen` ) `id_(other)` ) 1.0 ) `settle: so is one that was never seen` )
    ( check ( float_is_nan ( feat_val mix ( cat_row mix 1 `` ) `id_(other)` ) ) `settle: a point without the column has none of them` )
    ( check == ( vec_len [String] ( meta_left_out mix ) ) 0 `settle: nothing is left out` )

    // One on fewer than 1 row in 1,000 is not frequent.
    : ~ Meta rare ( meta_new `rare` `2026-07-03T00:00:00Z` )
    : ( Vec i ) shares ( vec_new [i] )
    ( vec_push [i] shares 1500 )
    ( vec_push [i] shares 2 )
    ( vec_push [i] shares 1 )
    : ( Vec EncPoint ) rares ( cat_rows rare 4000 2000 shares )
    ( meta_settle_cats rare rares )
    ( check & == ( vec_len [String] ( cat_list rare ) ) 2 ( feat_eq ( cat_list rare ) 1 `c1` ) `settle: 4 of 4,000 rows are enough, 2 are not` )

    // More frequent ones than there is room for: the most frequent.
    : ~ Meta many ( meta_new `many` `2026-07-03T00:00:00Z` )
    : ( Vec i ) even ( vec_new [i] )
    : ~ i k 0
    ~ < k 300 { ( vec_push [i] even ? == % k 2 0 3 2 ) = k + k 1 }
    : ( Vec EncPoint ) lots ( cat_rows many 1500 750 even )
    ( meta_settle_cats many lots )
    ( check == ( vec_len [String] ( cat_list many ) ) ANOM_CATS_MAX `settle: the list is at most the limit` )
    ( check == ( vec_len [String] ( meta_derived_feats many ) ) + ANOM_CATS_MAX 3 `settle: and there is a rest` )
    : ~ b all T
    = k 0
    ~ < k 300 {
        : String name ( string_from `id_c` )
        ( string_push_int name k )
        ? == % k 2 0 { ? < ( feat_val many ( vec_at [EncPoint] lots 0 ) ( string_data name ) ) 0.0 { = all F } {} } {}
        = k + k 1
    }
    ( check all `settle: every one of the more frequent half is kept` )

    // A later train whose rows have few texts opens the list again.
    : ( Vec i ) three ( vec_new [i] )
    ( vec_push [i] three 1 )
    ( vec_push [i] three 1 )
    ( vec_push [i] three 1 )
    : ( Vec EncPoint ) calm ( cat_rows many 600 3 three )
    ( meta_settle_cats many calm )
    ( check == ( vec_len [String] ( cat_list many ) ) 3 `settle: rows with 3 texts have 3 again` )
    : EncPoint _new ( cat_row many 1 `c9` )
    ( check == ( vec_len [String] ( cat_list many ) ) 4 `settle: and a new one is learned` )

    // What is learned survives the metadata's file, and it says what is out.
    ?? ( meta_from_json ( meta_to_json m ) ) {
        T back → {
            ( check == ( vec_len [String] ( meta_left_out back ) ) 1 `settle: a reload leaves the same column out` )
            ( check == ( vec_len [String] ( meta_derived_feats back ) ) 2 `settle: and derives the same order` )
        }
        F → { ( check F `settle: the metadata reads back` ) }
    }
    ?? ( json_obj_get ( meta_to_json m ) `left_out` ) {
        T lo → { ( check == ( json_arr_len lo ) 1 `settle: left_out is in the metadata` ) }
        F _ → { ( check F `settle: left_out is in the metadata` ) }
    }
}

// The metadata of `m` read back from its file, without the keys `drop1` and
// `drop2`.
@ reread Meta m s drop1 s drop2 → Meta {
    : Json j ( json_obj_new )
    ( json_obj_each ( meta_to_json m ) \ s key Json v → v {
        ? | == ( nurl_str_eq key drop1 ) 1 == ( nurl_str_eq key drop2 ) 1 {} { ( json_obj_set j key ( json_clone v ) ) }
    } )
    ?? ( meta_from_json j ) { T back → { ^ back } F → { ( nurl_panic `the metadata does not read back` ) } }
}

// A row of {a_c, a} or, with `text_first`, of {a, a_c}.
@ clash_row Meta m b text_first f x s text → EncPoint {
    : Json o ( json_obj_new )
    ? text_first { ( json_obj_set o `a` ( json_str_lit text ) ) } {}
    ( json_obj_set o `a_c` ( json_float x ) )
    ? text_first {} { ( json_obj_set o `a` ( json_str_lit text ) ) }
    ?? ( anomaly_preprocess m o ) { T p → { ^ p } F e → { ( nurl_panic ( string_data e ) ) } }
}

// Category c of column `a` has the name of the column `a_c`, a number.
@ test_clash b text_first → v {
    : ~ Meta m ( meta_new `clash` `2026-07-03T00:00:00Z` )
    : EncPoint _p ( clash_row m text_first 1.0 `b` )
    ( meta_refresh_feats m )
    : i num ? text_first 1 0
    : EncPoint q ( clash_row m text_first 42.0 `c` )
    : EncPoint r ( clash_row m text_first 42.0 `b` )
    : ( Vec f ) x ( anomaly_project r . m feats . m blocks )
    ( check & ( feq ( vec_at [f] x num ) 42.0 ) ( feq ( vec_at [f] x - 1 num ) 1.0 ) `clash: a category learned since the train takes no number's feature` )
    : ( Vec f ) y ( anomaly_project q . m feats . m blocks )
    ( check & ( feq ( vec_at [f] y num ) 42.0 ) ( feq ( vec_at [f] y - 1 num ) 0.0 ) `clash: and is no other category` )
    // The same of a model stored before the blocks were.
    : Meta old ( reread m `category_blocks` `with_rest` )
    : ( Vec f ) z ( anomaly_project r . old feats . old blocks )
    ( check & ( feq ( vec_at [f] z num ) 42.0 ) ( feq ( vec_at [f] z - 1 num ) 1.0 ) `clash: nor in a model of an older version` )
    // A train makes them two features of one name, each with its own value.
    ( meta_refresh_feats m )
    : ( Vec f ) w ( anomaly_project r . m feats . m blocks )
    : i at ? text_first 0 1
    ( check & & & == ( vec_len [f] w ) 3 ( feq ( vec_at [f] w ? text_first 2 0 ) 42.0 ) ( feq ( vec_at [f] w at ) 1.0 ) ( feq ( vec_at [f] w + at 1 ) 0.0 ) `clash: after a train both are there` )
    : Meta old3 ( reread m `category_blocks` `with_rest` )
    : ( Vec f ) v ( anomaly_project r . old3 feats . old3 blocks )
    ( check & ( feq ( vec_at [f] v ? text_first 2 0 ) 42.0 ) ( feq ( vec_at [f] v at ) 1.0 ) `clash: and are read by their names` )
}

// "(other)" is a text like any other.
@ test_other → v {
    : ~ Meta m ( meta_new `other` `2026-07-03T00:00:00Z` )
    : ( Vec EncPoint ) rows ( vec_new [EncPoint] )
    : ~ i k 0
    ~ < k 60 { ( vec_push [EncPoint] rows ( cat_row m k `(other)` ) ) = k + k 1 }
    ( meta_settle_cats m rows )
    ( meta_refresh_feats m )
    ( check & == ( vec_len [String] . m feats ) 3 == ( vec_len [String] ( meta_left_out m ) ) 0 `other: a column that says "(other)" has its feature` )
    ( check & ( feq ( feat_val m ( cat_row m 1 `(other)` ) `id_(other)` ) 1.0 ) ( feq ( feat_val m ( vec_at [EncPoint] rows 0 ) `id_(other)` ) 1.0 ) `other: which is on where it says so` )
    : EncPoint new ( cat_row m 1 `new` )
    : ( Vec f ) x ( anomaly_project new . m feats . m blocks )
    ( check ( feq ( vec_at [f] x 1 ) 0.0 ) `other: and off for a text that is new` )
    // Where there is a rest it is of the rest, and the name is there once.
    : ( Vec i ) two ( vec_new [i] )
    ( vec_push [i] two 5 )
    : ~ Meta n ( meta_new `mixed` `2026-07-03T00:00:00Z` )
    : ( Vec EncPoint ) mixed ( cat_rows n 1000 10 two )
    = k 0
    ~ < k 200 { ( vec_push [EncPoint] mixed ( cat_row n k `(other)` ) ) = k + k 1 }
    ( meta_settle_cats n mixed )
    ( meta_refresh_feats n )
    ( check & == ( vec_len [String] . n feats ) 4 ( feat_eq . n feats 2 `id_(other)` ) `other: with a rest there is one feature of the name` )
    ( check & ( feq ( feat_val n ( cat_row n 1 `(other)` ) `id_(other)` ) 1.0 ) ( feq ( feat_val n ( cat_row n 1 `seldom` ) `id_(other)` ) 1.0 ) `other: for it and for the rest` )
    : Meta back ( reread n `nothing` `nothing` )
    ( check & ( feq ( feat_val back ( cat_row back 1 `seldom` ) `id_(other)` ) 1.0 ) ( feq ( feat_val back ( cat_row back 1 `c0` ) `id_c0` ) 1.0 ) `other: the same after a reload` )
    ( check == ( vec_len [CatBlock] . back blocks ) 1 `other: with its blocks` )
}

// An order that a train froze while the list had fewer texts, and one of a
// model made before the list was bounded, are read as they were.
@ test_blocks → v {
    : ~ Meta m ( meta_new `blocks` `2026-07-03T00:00:00Z` )
    : EncPoint _p1 ( cat_row m 1 `m` )
    : EncPoint _p2 ( cat_row m 2 `d` )
    ( meta_refresh_feats m )
    : EncPoint q ( cat_row m 7 `a` )
    : EncPoint _p3 ( cat_row m 3 `z` )
    : EncPoint _p4 ( cat_row m 3 `f` )
    : ( Vec CatBlock ) bl . m blocks
    ( check & == ( vec_len [CatBlock] bl ) 1 & == . ( vec_at [CatBlock] bl 0 ) cb_from 1 == . ( vec_at [CatBlock] bl 0 ) cb_to 3 `blocks: an order older than the list has its own part of it` )
    : ( Vec f ) x ( anomaly_project q . m feats bl )
    ( check & & & ( feq ( vec_at [f] x 0 ) 7.0 ) ( feq ( vec_at [f] x 1 ) 0.0 ) ( feq ( vec_at [f] x 2 ) 0.0 ) ( feq ( vec_at [f] x 3 ) -7.0 ) `blocks: a text it has not is 0 in each` )

    : ~ Meta old ( meta_new `old` `2026-07-03T00:00:00Z` )
    : EncPoint _o ( cat_row old 0 `c0000` )
    : ( Vec String ) list ( cat_list old )
    : ~ i k 1
    ~ < k 600 {
        : String t ( string_from ? < k 10 `c000` ? < k 100 `c00` `c0` )
        ( string_push_int t k )
        ( vec_push [String] list t )
        = k + k 1
    }
    ( meta_refresh_feats old )
    ( check == ( vec_len [String] . old feats ) 602 `blocks: a longer list of an older model keeps its features` )
    ( check & ( feq ( feat_val old ( cat_row old 5 `c0599` ) `id_c0599` ) 1.0 ) == ( vec_len [String] list ) 600 `blocks: and scores by them` )
    : Meta file ( reread old `category_blocks` `with_rest` )
    : ( Vec f ) y ( anomaly_project ( cat_row file 5 `c0599` ) . file feats . file blocks )
    ( check & ( feq ( vec_at [f] y 600 ) 1.0 ) ( feq ( vec_at [f] y 599 ) 0.0 ) `blocks: read from its file, too` )
}

// ── 3. Frozen projection: stability rule ──────────────────────────────

@ test_projection → v {
    : ~ Meta m ( meta_new `t3` `2026-07-03T00:00:00Z` )
    : !Json JsonError r1 ( json_parse `{"a": 1, "status": "ok"}` )
    ?? r1 {
        T j1 → {
            : !EncPoint String e1 ( anomaly_preprocess m j1 )
            ?? e1 { T p → {} F e → {} }
        }
        F _ → {}
    }
    ( meta_refresh_feats m )
    ( check ( meta_is_frozen m ) `proj: frozen after refresh` )
    : i nfroz ( vec_len [String] . m feats )
    ( check == nfroz 2 `proj: frozen order has 2 features` )

    // A later point brings a new column and a new category: the projected
    // vector must keep exactly the frozen shape (extras dropped, missing 0).
    : !Json JsonError r2 ( json_parse `{"status": "zzz", "extra": 9.0}` )
    ?? r2 {
        T j2 → {
            : !EncPoint String e2 ( anomaly_preprocess m j2 )
            ?? e2 {
                T p → {
                    : ( Vec f ) x ( anomaly_project p . m feats . m blocks )
                    ( check == ( vec_len [f] x ) 2 `proj: projected length = frozen length` )
                    ?? ( vec_get [f] x 0 ) { T v0 → { ( check ( float_is_nan v0 ) `proj: missing numeric = NaN (absent)` ) } F _ → {} }
                    ?? ( vec_get [f] x 1 ) { T v1 → { ( check ( feq v1 0.0 ) `proj: unseen category = all-zero one-hot` ) } F _ → {} }
                }
                F e → { ( check F `proj: preprocess succeeds` ) }
            }
        }
        F _ → {}
    }
    // Metadata itself kept learning (new col + category recorded for the
    // next retrain), even though the frozen order didn't move.
    : ( Vec String ) fs ( meta_derived_feats m )
    ( check == ( vec_len [String] fs ) 4 `proj: metadata still learns (4 derived feats)` )
}

// ── 4. Numeric parse failure is a hard error ──────────────────────────

@ test_numeric_error → v {
    : Meta m ( meta_new `t4` `2026-07-03T00:00:00Z` )
    : !Json JsonError r1 ( json_parse `{"temp": 1.0}` )
    ?? r1 {
        T j1 → {
            : !EncPoint String e1 ( anomaly_preprocess m j1 )
            ?? e1 { T p → {} F e → {} }
        }
        F _ → {}
    }
    : !Json JsonError r2 ( json_parse `{"temp": "abc"}` )
    ?? r2 {
        T j2 → {
            : !EncPoint String e2 ( anomaly_preprocess m j2 )
            ?? e2 {
                T p → { ( check F `numerr: bad value rejected` ) }
                F e → {
                    : ?i at ( string_index_of e `must be a number, a numeric string` )
                    ?? at { T _ → { ( check T `numerr: bad value rejected` ) } F _ → { ( check F `numerr: message names the rule` ) } }
                }
            }
        }
        F _ → {}
    }
}

// ── 5. Scaler: fit / apply / inverse / zero-variance ──────────────────

@ test_scaler → v {
    // 3 rows × 2 cols; col0 = 1,2,3 (varies), col1 = 5,5,5 (constant).
    : ( Vec f ) data ( vec_new [f] )
    ( vec_push [f] data 1.0 ) ( vec_push [f] data 5.0 )
    ( vec_push [f] data 2.0 ) ( vec_push [f] data 5.0 )
    ( vec_push [f] data 3.0 ) ( vec_push [f] data 5.0 )
    : Scaler sc ( scaler_fit data 3 2 )

    ?? ( vec_get [f] . sc mean 0 ) { T mu → { ( check ( feq mu 2.0 ) `scaler: mean` ) } F _ → {} }
    ?? ( vec_get [f] . sc inv_std 1 ) { T iv → { ( check ( feq iv 1.0 ) `scaler: zero-variance inv_std = 1` ) } F _ → {} }

    : ( Vec f ) pt ( vec_new [f] )
    ( vec_push [f] pt 3.0 ) ( vec_push [f] pt 5.0 )
    ( scaler_apply sc pt )
    // population std of {1,2,3} = sqrt(2/3); (3-2)/sqrt(2/3) = sqrt(1.5)
    ?? ( vec_get [f] pt 0 ) { T y0 → { ( check ( feq y0 ( float_sqrt 1.5 ) ) `scaler: standardises` ) } F _ → {} }
    ?? ( vec_get [f] pt 1 ) { T y1 → { ( check ( feq y1 0.0 ) `scaler: constant col centres to 0` ) } F _ → {} }

    // Inverse identity: x = y/inv + mean.
    ?? ( vec_get [f] pt 0 ) {
        T y0 → {
            ?? ( vec_get [f] . sc inv_std 0 ) {
                T iv0 → {
                    ?? ( vec_get [f] . sc mean 0 ) {
                        T mu0 → { ( check ( feq + / y0 iv0 mu0 3.0 ) `scaler: inverse identity` ) }
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }

    // Round-trip through metadata (mean/std persisted, rebuilt as inv_std).
    : ~ Meta m ( meta_new `t5` `2026-07-03T00:00:00Z` )
    ( meta_set_scaler m sc )
    : Scaler sc2 ( meta_scaler m )
    ?? ( vec_get [f] . sc inv_std 0 ) {
        T a0 → {
            ?? ( vec_get [f] . sc2 inv_std 0 ) {
                T b0 → { ( check ( feq a0 b0 ) `scaler: survives metadata round-trip` ) }
                F _ → {}
            }
        }
        F _ → {}
    }
}

// ── 6. Metadata JSON round-trip is byte-stable ────────────────────────

@ test_meta_roundtrip → v {
    : ~ Meta m ( meta_new `t6` `2026-07-03T00:00:00Z` )
    : !Json JsonError r1 ( json_parse `{"temp": 21.5, "status": "ok", "when": "2026-07-03T12:34:56Z"}` )
    ?? r1 {
        T j1 → {
            : !EncPoint String e1 ( anomaly_preprocess m j1 )
            ?? e1 { T p → {} F e → {} }
        }
        F _ → {}
    }
    ( meta_refresh_feats m )
    : ( Vec f ) data ( vec_new [f] )
    ( vec_push [f] data 1.0 ) ( vec_push [f] data 2.0 )
    ( vec_push [f] data 3.0 ) ( vec_push [f] data 4.0 )
    : Scaler sc ( scaler_fit data 2 2 )
    ( meta_set_scaler m sc )
    = . m n_seen 123
    = . m last_trained 100

    : String s1 ( meta_to_json_str m )
    : ?Meta m2o ( meta_from_json_str ( string_data s1 ) )
    ?? m2o {
        T m2 → {
            : String s2 ( meta_to_json_str m2 )
            ( check ( string_eq s1 s2 ) `meta: JSON round-trip byte-stable` )
            ( check == . m2 n_seen 123 `meta: n_points_seen survives` )
            ( check == . m2 sched_below 50 `meta: schedule default survives` )
            ( check == ( vec_len [VerCfg] . m2 versions ) 8 `meta: 8 default versions survive` )
            ( check == ( vec_len [String] . m2 feats ) 8 `meta: feature order survives` )
            ( check == . m2 feat_enc ANOM_FEAT_ENC `meta: feature encoding survives` )
        }
        F _ → { ( check F `meta: JSON parses back` ) }
    }

    // Corrupt / partial input is rejected cleanly, never UB.
    : ?Meta bad1 ( meta_from_json_str `{"name": 7}` )
    ?? bad1 { T mb → { ( check F `meta: mistyped name rejected` ) } F _ → { ( check T `meta: mistyped name rejected` ) } }
    : ?Meta bad2 ( meta_from_json_str `not json at all` )
    ?? bad2 { T mb → { ( check F `meta: garbage rejected` ) } F _ → { ( check T `meta: garbage rejected` ) } }
}

// ── 5b. Scaler: absent readings, extreme readings, the cap ────────────

@ test_scaler_robust → v {
    // col0 has an absent reading (NaN): the mean and std come from the
    // readings present, and the absent one standardises to 0.
    : ( Vec f ) data ( vec_new [f] )
    ( vec_push [f] data 1.0 ) ( vec_push [f] data 1.0e200 )
    ( vec_push [f] data ( float_nan ) ) ( vec_push [f] data 0.0 )
    ( vec_push [f] data 3.0 ) ( vec_push [f] data 0.0 )
    ( vec_push [f] data 2.0 ) ( vec_push [f] data 0.0 )
    : Scaler sc ( scaler_fit data 4 2 )
    ?? ( vec_get [f] . sc mean 0 ) { T mu → { ( check ( feq mu 2.0 ) `scaler: an absent reading is left out of the mean` ) } F _ → {} }
    // col1 holds a reading of 1.0e200: the old sum of squares overflowed to
    // infinity, the std was infinite and the persisted scaler became JSON
    // nulls. Now std ≈ 4.33e199 and every number stays finite.
    ?? ( vec_get [f] . sc mean 1 ) { T mu1 → { ( check ( _an_finite mu1 ) `scaler: the mean of a 1.0e200 column is finite` ) } F _ → {} }
    ?? ( vec_get [f] . sc inv_std 1 ) {
        T iv1 → {
            ( check & ( _an_finite iv1 ) > iv1 0.0 `scaler: inv_std of a 1.0e200 column is finite and positive` )
            : f sd / 1.0 iv1
            ( check & > sd 4.0e199 < sd 5.0e199 `scaler: std of {1.0e200,0,0,0} is about 4.33e199` )
        }
        F _ → {}
    }
    : ( Vec f ) pt ( vec_new [f] )
    ( vec_push [f] pt ( float_nan ) ) ( vec_push [f] pt 1.0e200 )
    ( scaler_apply sc pt )
    ?? ( vec_get [f] pt 0 ) { T y0 → { ( check ( feq y0 0.0 ) `scaler: an absent reading standardises to 0` ) } F _ → {} }
    ?? ( vec_get [f] pt 1 ) { T y1 → { ( check & ( _an_finite y1 ) > y1 1.0 `scaler: the extreme reading standardises to a finite z` ) } F _ → {} }

    // The cap: a reading a googol standard deviations out is ±1e6.
    : ( Vec f ) tiny ( vec_new [f] )
    ( vec_push [f] tiny 0.000 ) ( vec_push [f] tiny 0.001 ) ( vec_push [f] tiny 0.002 )
    : Scaler sc2 ( scaler_fit tiny 3 1 )
    : ( Vec f ) far ( vec_new [f] )
    ( vec_push [f] far 1.0e308 )
    ( scaler_apply sc2 far )
    ?? ( vec_get [f] far 0 ) { T z → { ( check ( feq z ANOM_Z_CAP ) `scaler: 1.0e308 against a std of 1e-3 is capped at 1e6` ) } F _ → {} }
    : ( Vec f ) far2 ( vec_new [f] )
    ( vec_push [f] far2 -1.0e308 )
    ( scaler_apply sc2 far2 )
    ?? ( vec_get [f] far2 0 ) { T z → { ( check ( feq z - 0.0 ANOM_Z_CAP ) `scaler: the cap is symmetric` ) } F _ → {} }

    // The persisted form never carries a non-finite std.
    : ~ Meta m ( meta_new `robust` `2026-01-01T00:00:00Z` )
    : ( Vec f ) badinv ( vec_new [f] )
    ( vec_push [f] badinv 0.0 )
    : ( Vec f ) badmean ( vec_new [f] )
    ( vec_push [f] badmean ( float_inf ) )
    : Scaler bad @ Scaler { badmean badinv }
    ( meta_set_scaler m bad )
    ?? ( vec_get [f] . m sc_std 0 ) { T s0 → { ( check ( feq s0 1.0 ) `scaler: a std that is not finite persists as 1` ) } F _ → {} }
    ?? ( vec_get [f] . m sc_mean 0 ) { T m0 → { ( check ( feq m0 0.0 ) `scaler: a mean that is not finite persists as 0` ) } F _ → {} }
}

// ── 5c. Absurd readings: out of the fit, not out of the data ──────────

@ test_absurd → v {
    // col0 is a temperature-shaped series with one reading of 1e200;
    // col1 is constant; col2 varies normally.
    : ( Vec f ) data ( vec_new [f] )
    : ~ i k 0
    ~ < k 40 {
        : f t + 20.0 / # f % k 7 10.0
        ( vec_push [f] data ? == k 20 1.0e200 t )
        ( vec_push [f] data 5.0 )
        ( vec_push [f] data + 100.0 # f % k 11 )
        = k + k 1
    }
    : ( Vec i ) counts ( vec_new [i] )
    : i total ( anomaly_mask_absurd data 40 3 counts )
    ( check == total 1 `absurd: exactly the one reading that cannot be a temperature` )
    ( check == ( vec_len [i] counts ) 3 `absurd: a count per column` )
    ?? ( vec_get [i] counts 0 ) { T c0 → { ( check == c0 1 `absurd: counted against its own feature` ) } F _ → {} }
    ?? ( vec_get [i] counts 1 ) { T c1 → { ( check == c1 0 `absurd: a constant column has no scale to be absurd against` ) } F _ → {} }
    ?? ( vec_get [i] counts 2 ) { T c2 → { ( check == c2 0 `absurd: an ordinary column is untouched` ) } F _ → {} }
    ?? ( vec_get [f] data * 20 3 ) { T v → { ( check ( float_is_nan v ) `absurd: the cell is absent for the fit` ) } F _ → {} }
    ?? ( vec_get [f] data * 21 3 ) { T v → { ( check ! ( float_is_nan v ) `absurd: the row after it is not` ) } F _ → {} }

    // And the scaler, which is what the reading used to destroy, now fits
    // the readings that are left.
    : Scaler sc ( scaler_fit data 40 3 )
    ?? ( vec_get [f] . sc inv_std 0 ) {
        T iv → {
            : f sd / 1.0 iv
            ( check & > sd 0.1 < sd 10.0 `absurd: the scale is the one the real readings imply` )
        }
        F _ → {}
    }

    // A column with too few readings to say is left alone: not being able
    // to tell is not a licence to erase.
    : ( Vec f ) few ( vec_new [f] )
    ( vec_push [f] few 1.0 ) ( vec_push [f] few 2.0 ) ( vec_push [f] few 1.0e200 )
    : ( Vec i ) fc2 ( vec_new [i] )
    ( check == ( anomaly_mask_absurd few 3 1 fc2 ) 0 `absurd: three readings are not enough to call one impossible` )
}

@ main → i {
    ( test_golden )
    ( test_absurd )
    ( test_calendar_clock )
    ( test_categories )
    ( test_settle )
    ( test_blocks )
    ( test_clash F )
    ( test_clash T )
    ( test_other )
    ( test_projection )
    ( test_numeric_error )
    ( test_scaler )
    ( test_scaler_robust )
    ( test_meta_roundtrip )
    : String summary ( string_from `prep_test: ` )
    ( string_push_int summary g_pass )
    ( string_push_str summary ` passed, ` )
    ( string_push_int summary g_fail )
    ( string_push_str summary ` failed` )
    ( pline ( string_data summary ) )
    ? > g_fail 0 { ^ 1 } {}
    ^ 0
}
