// dynamic_test.nu — M4 tests: streaming dynamic model.
//
// Two scenarios:
//   stream    — production limits (min 50, schedule 50/1000), a gaussian-ish
//               deterministic stream: warm-up gating, no false alarms, a
//               step change flagged. The margin 0.17 sits between our
//               deterministic worst normal df (-0.1389) and the outlier df
//               (-0.2080); the forest is seeded, so these never drift.
//               (sklearn on the same data: -0.148 / -0.209 — same story.)
//   mechanics — tiny limits: retrain cadence, ring eviction, lifetime
//               counter, detect_only immutability, reopen-from-disk
//               continuity, bad-value rejection, reset, delete.
//
// Store root: $ANOMALY_TEST_DIR (default ./anomaly_dyn_test).

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/ext/env.nu`
$ `stdlib/ext/json.nu`
$ `src/prep.nu`
$ `src/model.nu`
$ `src/score.nu`
$ `src/store.nu`
$ `src/dynamic.nu`

: ~ i g_pass 0
: ~ i g_fail 0
: i T0 1700000000
: ~ i g_lcg 1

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

// Deterministic uniform in [0,1): the classic LCG, same on every platform.
@ lcg_u01 → f {
    = g_lcg % + * g_lcg 1103515245 12345 2147483648
    ^ / # f g_lcg 2147483648.0
}

// Gaussian-ish jitter (Irwin–Hall of 3 uniforms, centred, std ≈ 0.5).
@ gauss3 → f {
    ^ - + + ( lcg_u01 ) ( lcg_u01 ) ( lcg_u01 ) 1.5
}

: IngestOut {
    b ok
    b ready
    b anomaly
    f score
    i n_versions
}

@ ingest_pt inout Model mo f temp f load i idx → IngestOut {
    : Json j ( json_obj_new )
    ( json_obj_set j `temp` ( json_float temp ) )
    ( json_obj_set j `load` ( json_float load ) )
    : !Verdict String r ( model_ingest_at mo j + T0 * idx 60 )
    ?? r {
        T vd → {
            : IngestOut out @ IngestOut { T . vd ready . vd anomaly . vd score ( vec_len [VerVerdict] . vd versions ) }
            ^ out
        }
        F e → {
            ^ @ IngestOut { F F F 0.0 0 }
        }
    }
}

@ set_all_margins inout Model mo f margin → v {
    : b a ( model_set_margin mo `short_term` margin )
    : b b2 ( model_set_margin mo `daily` margin )
    : b c ( model_set_margin mo `weekly` margin )
    : b d ( model_set_margin mo `seasonal` margin )
    : b e ( model_set_margin mo `timevector` margin )
}

// ── Scenario A: statistical behaviour at production limits ────────────

@ test_stream Store st → v {
    = g_lcg 1
    : ~ Model mo ( model_open_at st `stream` T0 )
    ( check == ( store_exists st `stream` ) T `stream: created on first use` )
    ( set_all_margins mo 0.17 )

    : ~ b all_warming T
    : ~ b any_false_alarm F
    : ~ b ready_from_50 T
    : ~ i k 1
    ~ <= k 100 {
        : f temp + 20.0 ( gauss3 )
        : f load + 5.0 * ( gauss3 ) 0.5
        : IngestOut o ( ingest_pt mo temp load k )
        ? < k 50 {
            ? & . o ok == . o ready F {} { = all_warming F }
        } {
            ? & . o ok . o ready {} { = ready_from_50 F }
            ? . o anomaly { = any_false_alarm T } {}
        }
        = k + k 1
    }
    ( check all_warming `stream: points 1-49 warming up (ready=false)` )
    ( check ready_from_50 `stream: ready from point 50 (first train)` )
    ( check == any_false_alarm F `stream: no false alarms on 51 normal points` )
    : ~ Meta mm ( model_metadata mo )
    ( check == . mm last_trained 100 `stream: schedule retrained at 100` )

    // The step change: extreme in both features, flagged immediately.
    : IngestOut o101 ( ingest_pt mo 26.0 8.0 101 )
    ( check . o101 anomaly `stream: step change flagged` )
    ( check <= . o101 score -0.17 `stream: step change crosses the margin` )
    ( check == . o101 n_versions 7 `stream: verdict carries all 7 versions` )

    // detect_only sees the same outlier without touching anything.
    : Json probe ( json_obj_new )
    ( json_obj_set probe `temp` ( json_float 26.0 ) )
    ( json_obj_set probe `load` ( json_float 8.0 ) )
    : !Verdict String dr ( model_detect_only mo probe )
    ?? dr {
        T vd → {
            ( check . vd anomaly `stream: detect_only flags the outlier` )
        }
        F e → { ( check F `stream: detect_only succeeds` ) }
    }
}

// ── Scenario C: one absurd reading, and a reading left out ────────────
//
// A point of 1.0e200 once took the whole service down: the scaler's sum of
// squares overflowed, the persisted std became a JSON null, the metadata
// no longer parsed, the model reopened empty over it and the old forests
// walked a point of no columns off address zero.

@ test_extreme Store st → v {
    = g_lcg 7
    : ~ Model mo ( model_open_at st `extreme` T0 )
    : ~ i k 1
    ~ <= k 60 {
        : IngestOut o ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 * ( gauss3 ) 0.5 k )
        = k + k 1
    }
    ( check ( model_is_trained mo ) `extreme: trained on 60 normal points` )

    // A reading the model cannot know: absent, not zero. Zero was 40
    // standard deviations below a temperature of 20 and the range guard
    // blamed a value nobody sent.
    : Json half ( json_obj_new )
    ( json_obj_set half `load` ( json_float 5.0 ) )
    : !Verdict String hr ( model_ingest_at mo half + T0 * 61 60 )
    ?? hr {
        T vd → {
            : ~ f guard 1.0
            : ~ b guard_seen F
            : i nv ( vec_len [VerVerdict] . vd versions )
            : ~ i v 0
            ~ < v nv {
                ?? ( vec_get [VerVerdict] . vd versions v ) {
                    T vv → { ? == ( nurl_str_eq ( string_data . vv vvname ) `range_guard` ) 1 { = guard . vv score = guard_seen T } {} }
                    F _ → {}
                }
                = v + v 1
            }
            ( check guard_seen `extreme: the range guard judged the half point` )
            ( check > guard -3.0 `extreme: an absent reading is not blamed by the range guard` )
            ( check ! . vd anomaly `extreme: an absent reading is not an anomaly` )
        }
        F e → { ( check F `extreme: a point missing a column is still stored` ) }
    }

    // 1.0e200 goes in (it is a finite number), the model retrains over it,
    // and keeps scoring — finitely.
    : IngestOut big ( ingest_pt mo 1.0e200 5.0 62 )
    ( check . big ok `extreme: 1.0e200 is stored` )
    ( check . big anomaly `extreme: 1.0e200 is flagged` )
    ( check ( _an_finite . big score ) `extreme: the score of 1.0e200 is finite` )
    : i used ( model_force_train_at mo + T0 * 63 60 )
    ( check == used 62 `extreme: retrain over the extreme point` )
    : IngestOut after ( ingest_pt mo 20.0 5.0 63 )
    ( check . after ok `extreme: scoring after the retrain does not crash` )
    ( check ( _an_finite . after score ) `extreme: the score after the retrain is finite` )
    : ~ Meta mm ( model_metadata mo )
    : ~ b std_ok T
    : i nsd ( vec_len [f] . mm sc_std )
    : ~ i c 0
    ~ < c nsd {
        ?? ( vec_get [f] . mm sc_std c ) { T sd → { ? & ( _an_finite sd ) > sd 0.0 {} { = std_ok F } } F _ → {} }
        = c + c 1
    }
    ( check & > nsd 0 std_ok `extreme: every persisted std is finite and positive` )

    // Reopened from disk: the metadata parses, the columns are still there.
    : ~ Model mo2 ( model_open_at st `extreme` + T0 * 64 60 )
    : ~ Meta mm2 ( model_metadata mo2 )
    ( check == ( vec_len [String] . mm2 feats ) 2 `extreme: the reopened model keeps its two features` )
    ( check ( model_is_trained mo2 ) `extreme: the reopened model is trained` )
    : IngestOut o2 ( ingest_pt mo2 20.0 5.0 64 )
    ( check & . o2 ok ( _an_finite . o2 score ) `extreme: the reopened model scores` )

    // A point of 1.0e308: still a finite number, still a finite score.
    : ~ Model mo3 ( model_open_at st `extreme` + T0 * 65 60 )
    : IngestOut huge ( ingest_pt mo3 1.0e308 5.0 65 )
    ( check & . huge ok ( _an_finite . huge score ) `extreme: 1.0e308 scores finitely` )

    // The reading was flagged and stored — and it did NOT set the scale.
    // Before this, one of them left the feature with a std of 1e199, and
    // every real reading standardised to nought: the feature stopped
    // being watched until the reading left the ring.
    : ~ Model mo4 ( model_open_at st `extreme` + T0 * 66 60 )
    : ~ Meta mm4 ( model_metadata mo4 )
    : ~ b scale_sane F
    ?? ( vec_get [f] . mm4 sc_std 0 ) { T sd → { = scale_sane & > sd 0.01 < sd 100.0 } F _ → {} }
    ( check scale_sane `extreme: the absurd readings did not set the scale` )
    : ~ f absurd_count 0.0
    ?? ( vec_get [f] . mm4 absurd_n 0 ) { T c → { = absurd_count c } F _ → {} }
    ( check > absurd_count 0.0 `extreme: and the metadata says how many were left out` )

    // The feature is still watched: a reading five degrees out is flagged.
    : Json probe ( json_obj_new )
    ( json_obj_set probe `temp` ( json_float 26.0 ) )
    ( json_obj_set probe `load` ( json_float 5.0 ) )
    : !Verdict String pr ( model_detect_only mo4 probe )
    ?? pr {
        T vd → {
            : ~ f guard 0.0
            : i nv ( vec_len [VerVerdict] . vd versions )
            : ~ i v 0
            ~ < v nv {
                ?? ( vec_get [VerVerdict] . vd versions v ) {
                    T vv → { ? == ( nurl_str_eq ( string_data . vv vvname ) `range_guard` ) 1 { = guard - 0.0 . vv score } {} }
                    F _ → {}
                }
                = v + v 1
            }
            ( check > guard 2.0 `extreme: the feature is still watched afterwards` )
        }
        F e → { ( check F `extreme: the reopened model scores a probe` ) }
    }
}

// ── Scenario D: a metadata file that does not parse ───────────────────
//
// Not overwritten: set aside under a name that says what happened, the
// model reopens empty, and the forests of the vanished metadata are not
// loaded over it.

@ test_corrupt_meta Store st → v {
    = g_lcg 9
    : ~ Model mo ( model_open_at st `corrupt` T0 )
    : ~ i k 1
    ~ <= k 55 {
        : IngestOut o ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 * ( gauss3 ) 0.5 k )
        = k + k 1
    }
    ( check ( model_is_trained mo ) `corrupt: trained` )

    // Break the stored metadata behind the model's back.
    ( __st_meta_put_on_test st `corrupt` `{"name": "corrupt", "created": "x", "scaler": {"mean": [null], "std": [null]}` )

    : ~ Model mo2 ( model_open_at st `corrupt` + T0 * 56 60 )
    ( check ! ( model_is_trained mo2 ) `corrupt: the model reopens untrained (no forest over no columns)` )
    : IngestOut o2 ( ingest_pt mo2 20.0 5.0 56 )
    ( check . o2 ok `corrupt: the reopened model takes a point without crashing` )

    ( check ( __st_corrupt_rows_test st `corrupt` ) `corrupt: the metadata that would not parse is kept aside` )
}

// Write a metadata row directly, to break it the way a truncated write or
// a value that will not serialise would.
@ __st_meta_put_on_test Store st s name s txt → v {
    ?? ( _st_conn st ) {
        F _ → {}
        T db → { : b _w ( _st_meta_put_on db name ( string_from txt ) ) }
    }
}

// Whether anything sits in this model's quarantine table.
@ __st_corrupt_rows_test Store st s name → b {
    : ~ b there F
    ?? ( _st_conn st ) {
        F _ → {}
        T db → {
            ?? ( sqlite_prepare db `SELECT 1 FROM models_meta_corrupt WHERE name = ?1` ) {
                F _ → {}
                T q → {
                    ( _st_bind_str q 1 ( string_from name ) )
                    ?? ( sqlite_step q ) { T has → { = there has } F _ → {} }
                }
            }
        }
    }
    ^ there
}

// ── Scenario B: streaming mechanics at tiny limits ────────────────────

@ test_mechanics Store st → v {
    : ~ Model mo ( model_open_at st `mech` T0 )
    ( model_set_limits mo 10 30 )
    ( model_set_schedule mo 10 20 )
    ( check ( model_set_margin mo `weekly` 0.5 ) `mech: margin update accepted` )
    ( check == ( model_set_margin mo `nosuch` 0.5 ) F `mech: unknown version margin rejected` )
    ( set_all_margins mo 0.5 )
    ( check == ( model_is_trained mo ) F `mech: starts untrained` )

    : ~ b all_warming T
    : ~ i k 1
    ~ <= k 9 {
        : IngestOut o ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 ( gauss3 ) k )
        ? & . o ok == . o ready F {} { = all_warming F }
        = k + k 1
    }
    ( check all_warming `mech: points 1-9 warming up` )

    : IngestOut o10 ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 ( gauss3 ) 10 )
    ( check . o10 ready `mech: point 10 trains and is ready` )
    ( check ( model_is_trained mo ) `mech: trained after warm-up` )
    : ~ Meta mm ( model_metadata mo )
    ( check == . mm last_trained 10 `mech: last_trained = 10` )

    = k 11
    ~ <= k 25 {
        : IngestOut o ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 ( gauss3 ) k )
        = k + k 1
    }
    ( check == . ( model_metadata mo ) last_trained 20 `mech: schedule retrained at 20` )

    // detect_only mutates nothing: not metadata, not the ring, not disk.
    : String meta_before ( meta_to_json_str ( model_metadata mo ) )
    : i pts_before ( model_n_points mo )
    : Json probe ( json_obj_new )
    ( json_obj_set probe `temp` ( json_float 1000.0 ) )
    ( json_obj_set probe `load` ( json_float 5.0 ) )
    ( json_obj_set probe `newcol` ( json_float 5.0 ) )
    ( json_obj_set probe `status` ( json_str_lit `newcat` ) )
    : !Verdict String dr ( model_detect_only mo probe )
    ?? dr {
        T vd → { ( check T `mech: detect_only succeeds` ) }
        F e → { ( check F `mech: detect_only succeeds` ) }
    }
    // A point without a column the model knows is refused, by name: scored
    // as 0 it would be a value nobody sent.
    : Json half ( json_obj_new )
    ( json_obj_set half `temp` ( json_float 20.0 ) )
    : !Verdict String hr ( model_detect_only mo half )
    ?? hr {
        T vd → { ( check F `mech: detect_only refuses a point without a known column` ) }
        F e → {
            ( check >= ( nurl_str_find ( string_data e ) `Missing columns: load` ) 0 `mech: detect_only refuses a point without a known column` )
        }
    }
    : String meta_after ( meta_to_json_str ( model_metadata mo ) )
    ( check ( string_eq meta_before meta_after ) `mech: detect_only leaves metadata untouched` )
    ( check == ( model_n_points mo ) pts_before `mech: detect_only leaves the ring untouched` )
    : ( Vec String ) disk_pts ( store_load_points st `mech` )
    ( check == ( vec_len [String] disk_pts ) pts_before `mech: detect_only leaves disk untouched` )

    // Ring eviction: cap is 30, lifetime counter keeps going.
    = k 26
    ~ <= k 40 {
        : IngestOut o ( ingest_pt mo + 20.0 ( gauss3 ) + 5.0 ( gauss3 ) k )
        = k + k 1
    }
    ( check == ( model_n_points mo ) 30 `mech: ring capped at 30` )
    ( check == . ( model_metadata mo ) n_seen 40 `mech: n_seen counts past the cap` )
    ( check == . ( model_metadata mo ) n_stored 30 `mech: n_stored is the ring's fill, not the lifetime count` )
    ?? ( vec_get [i] . mo times 0 ) {
        T t0 → { ( check > t0 T0 `mech: oldest point evicted` ) }
        F _ → {}
    }
    : ( Vec String ) disk2 ( store_load_points st `mech` )
    ( check == ( vec_len [String] disk2 ) 30 `mech: eviction persisted` )

    // Reopen from disk: trained state, counters, schedule survive.
    : ~ Model mo2 ( model_open_at st `mech` + T0 * 41 60 )
    ( model_set_limits mo2 10 30 )
    ( check ( model_is_trained mo2 ) `mech: reopened model is trained` )
    ( check == ( model_n_points mo2 ) 30 `mech: reopened ring intact` )
    : ~ Meta mm2 ( model_metadata mo2 )
    ( check == . mm2 n_seen 40 `mech: reopened n_seen intact` )
    ( check == . mm2 n_stored 30 `mech: reopened n_stored intact` )
    ( check == . mm2 sched_below 10 `mech: reopened schedule intact` )

    // Bad values are hard errors and leave no trace.
    : i seen_before . mm2 n_seen
    : Json badj ( json_obj_new )
    ( json_obj_set badj `temp` ( json_str_lit `not-a-number` ) )
    : !Verdict String br ( model_ingest_at mo2 badj + T0 * 42 60 )
    ?? br {
        T vd → { ( check F `mech: bad numeric rejected` ) }
        F e → { ( check T `mech: bad numeric rejected` ) }
    }
    ( check == . ( model_metadata mo2 ) n_seen seen_before `mech: rejected point not counted` )

    // Reset: data and forests gone, identity/schedule kept.
    ( model_reset mo2 )
    ( check == ( model_n_points mo2 ) 0 `mech: reset drops the ring` )
    ( check == . ( model_metadata mo2 ) n_stored 0 `mech: reset zeroes n_stored` )
    ( check == ( model_is_trained mo2 ) F `mech: reset drops the forests` )
    ( check == . ( model_metadata mo2 ) sched_below 10 `mech: reset keeps the schedule` )
    ( check ( store_exists st `mech` ) `mech: reset keeps the model` )

    // Delete: everything gone.
    ( check ( model_delete st `mech` ) `mech: delete` )
    ( check == ( store_exists st `mech` ) F `mech: deleted model gone` )
}

// ── Scenario E: a text column of many values (AGORA-2066, AGORA-2152) ─
//
// Row k of 600: a number, and a station: one of 20 that are all as common, but
// on every hundredth row the rare one.

@ station_row i k s station → Json {
    : Json o ( json_obj_new )
    ( json_obj_set o `v` ( json_float + 10.0 / # f % * k 37 101 101.0 ) )
    ( json_obj_set o `station` ( json_str_lit station ) )
    ( json_obj_set o `timestamp` ( json_int + T0 * k 60 ) )
    ^ o
}

@ station_name i k → String {
    ? == % k 100 99 { ^ ( string_from `rare` ) } {}
    : String s ( string_from `st` )
    ( string_push_int s % k 20 )
    ^ s
}

// What range_guard says of a point: its decision value, and whether it flags.
: GuardSays { b flags f score }

@ guard_says inout Model mo Json raw → GuardSays {
    ?? ( model_detect_only mo raw ) {
        T vd → {
            : ~ i k 0
            ~ < k ( vec_len [VerVerdict] . vd versions ) {
                : VerVerdict vv ( vec_at [VerVerdict] . vd versions k )
                ? == ( nurl_str_eq ( string_data . vv vvname ) ANOM_GUARD_NAME ) 1 { ^ @ GuardSays { . vv anomaly . vv score } } {}
                = k + k 1
            }
        }
        F e → { ( pline ( string_data e ) ) }
    }
    ( check F `range_guard has a verdict of each point` )
    ^ @ GuardSays { F 999.0 }
}

@ test_stations Store st → v {
    : ( Vec Json ) recs ( vec_new [Json] )
    : ( Vec Json ) idrecs ( vec_new [Json] )
    : ~ i k 0
    ~ < k 600 {
        ( vec_push [Json] recs ( station_row k ( string_data ( station_name k ) ) ) )
        : String id ( string_from `order ` )
        ( string_push_int id k )
        ( vec_push [Json] idrecs ( station_row k ( string_data id ) ) )
        = k + k 1
    }
    : ~ Model mo ( model_open_at st `stations` + T0 36000 )
    : ImportReport rep ( model_import_at mo recs + T0 36000 )
    ( check . rep trained `stations: trained` )
    ( check == ( vec_len [String] . . mo meta feats ) 22 `stations: a feature for each of 21 stations` )
    : ~ i flagged 0
    = k 0
    ~ < k 20 {
        ? . ( guard_says mo ( station_row k ( string_data ( station_name k ) ) ) ) flags { = flagged + flagged 1 } {}
        = k + k 1
    }
    ( check == flagged 0 `stations: range_guard flags none of 20 that are all as common` )
    // One on 1 row in 100 is sqrt(0.99 / 0.01) deviations out.
    : GuardSays g ( guard_says mo ( station_row 7 `rare` ) )
    ( check . g flags `stations: and the one that is rare` )
    ( check < ( float_abs + . g score ( float_sqrt 99.0 ) ) 0.000001 `stations: by how rare it is` )
    // A model opened again says the same.
    : ~ Model again ( model_open_at st `stations` + T0 36000 )
    : GuardSays g2 ( guard_says again ( station_row 7 `rare` ) )
    ( check & . g2 flags == . g2 score . g score `stations: the same after a reload` )
    ( check ! . ( guard_says again ( station_row 3 `st3` ) ) flags `stations: for a common one too` )

    // A number of its own on every row: the column is left out, and the model
    // is about the number.
    : ~ Model ids ( model_open_at st `orders` + T0 36000 )
    : ImportReport irep ( model_import_at ids idrecs + T0 36000 )
    ( check . irep trained `orders: trained` )
    ( check & == ( vec_len [String] . . ids meta feats ) 1 == ( vec_len [String] ( meta_left_out . ids meta ) ) 1 `orders: a column of order numbers is left out` )
    ( check ! . ( guard_says ids ( station_row 3 `order 9999` ) ) flags `orders: a new order is nothing out of the ordinary` )

    // And with nothing but that column there is nothing to learn: the model
    // says so, and does not read its whole ring again for each new point.
    : ~ Model only ( model_open_at st `only` T0 )
    = k 0
    ~ < k 60 {
        : Json o ( json_obj_new )
        : String id ( string_from `order ` )
        ( string_push_int id k )
        ( json_obj_set o `station` ( json_str_lit ( string_data id ) ) )
        ?? ( model_ingest_at only o + T0 * k 60 ) { T vd → {} F e → { ( pline ( string_data e ) ) } }
        = k + k 1
    }
    ( check & ! ( model_is_trained only ) > . only next_train_at 60 `only orders: not trained, and not tried at each point` )
    : ~ Model later ( model_open_at st `only` + T0 3600 )
    ( check == . later next_train_at . only next_train_at `only orders: nor at each opening` )
    ( check == ( vec_len [String] ( meta_left_out . later meta ) ) 1 `only orders: the column is named as left out` )
    ( check ( string_starts_with ( model_untrained_why only ) `Nothing to train on` ) `only orders: says why` )
}

@ main → i {
    : ~ String root ( string_from `./anomaly_dyn_test` )
    ?? ( env_get `ANOMALY_TEST_DIR` ) {
        T d → { = root d }
        F _ → {}
    }
    : !v IoErr junk ( dir_remove_all ( string_data root ) )
    ?? junk { T _ → {} F _ → {} }
    : Store st ( store_open ( string_data root ) )

    ( test_stream st )
    ( test_mechanics st )
    ( test_extreme st )
    ( test_corrupt_meta st )
    ( test_stations st )

    : !v IoErr fin ( dir_remove_all ( string_data root ) )
    ?? fin { T _ → {} F _ → {} }

    : String summary ( string_from `dynamic_test: ` )
    ( string_push_int summary g_pass )
    ( string_push_str summary ` passed, ` )
    ( string_push_int summary g_fail )
    ( string_push_str summary ` failed` )
    ( pline ( string_data summary ) )
    ? > g_fail 0 { ^ 1 } {}
    ^ 0
}
