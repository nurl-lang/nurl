// report.nu — the review document of a certificate bundle (AGORA-1012,
// certify S2, spec.program-cert.3 §9): `nurl-cert report <prog.cert>`
// reads the bundle (manifest.json, Program.core for the map) and writes
// report.md, the document a
// reader who does not read code decides from: the verdict on one screen
// (level 1), then the coverage, the hashes, the whole trust ledger and
// how to check the bundle herself.
//
// Rules (spec §9): R1 the document is a pure function of the bundle —
// the same bundle contents give the same bytes: no timestamp, no path of the
// machine it was generated on; R2 no sentence without evidence — every
// normative line names the claim id or ledger row it resolves to, and
// all fixed text is the templates below, one reviewed file, English and
// Finnish from the start; R3 one fixed look per status, an effective
// status shown with its claim; R4 the weakest status and the coverage on
// the first screen. report.md carries level 1; the architecture map
// (level 2) and the evidence pages (level 3) come with report.html
// (AGORA-1012, later steps). English first, then Finnish.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/json.nu`
$ `util.nu`
$ `manifest.nu`
$ `caps.nu`
$ `coverage.nu`

// ── The templates (R2) ────────────────────────────────────────────────
// Every fixed sentence of the report, English and Finnish. No free text
// in the normative part: a rendered line resolves to a claim id, a
// ledger row, or one of these.

@ rp_t_title b fi → s { ^ ? fi `Sertifikaatin katselmointi: ` `Certificate review: ` }

@ rp_t_meta b fi → s { ^ ? fi `Päätös: ` `Verdict: ` }

@ rp_t_profile b fi → s { ^ ? fi ` · profiili: ` ` · profile: ` }

@ rp_t_weakest b fi → s { ^ ? fi `**Heikoin tila: ` `**Weakest status: ` }

@ rp_t_coverage b fi → s { ^ ? fi `Kattavuus: ` `Coverage: ` }

@ rp_t_own_functions b fi → s { ^ ? fi ` omaa funktiota (` ` own functions (` }

@ rp_t_lines b fi → s { ^ ? fi ` riviä): ` ` lines): ` }

@ rp_t_no_functions b fi → s { ^ ? fi ` ei yhtään omaa funktiota` ` no own functions` }

@ rp_t_block_memory b fi → s { ^ ? fi `## Muistiturvallisuus` `## Memory safety` }

@ rp_t_block_does b fi → s { ^ ? fi `## Mitä se tekee` `## What it does` }

@ rp_t_block_never b fi → s { ^ ? fi `## Mitä se ei tee` `## What it does not do` }

@ rp_t_block_coverage b fi → s { ^ ? fi `## Kattavuus` `## Coverage` }

@ rp_t_block_hashes b fi → s { ^ ? fi `## Tiivisteet` `## Hashes` }

@ rp_t_block_ledger b fi → s { ^ ? fi `## Luottamusloki` `## Trust ledger` }

@ rp_t_block_check b fi → s { ^ ? fi `## Näin tarkistat tämän itse` `## How to check this yourself` }

@ rp_t_map b fi → s { ^ ? fi `## Arkkitehtuurikartta` `## Architecture map` }

// The map needs the bundle's Program.core; a bundle without it says so.
@ rp_t_map_none b fi → s {
    ^ ? fi `Ei väitetty: arkkitehtuurikartta tarvitsee bundlen Program.core-tiedoston, jota tällä bundlella ei ole.`
    `Not claimed: the architecture map needs the bundle's Program.core, which this bundle does not have.`
}

// Calls to library or foreign functions are not drawn in the map.
@ rp_t_ext_note b fi → s {
    ^ ? fi ` kutsua kirjasto- tai vieraisiin funktioihin, joita ei ole piirretty (ne ovat luottamuslokin rivejä).`
    ` calls to library or foreign functions, not drawn (they are trust-ledger rows).`
}

// The term's spawn list, as indices.
@ rp_t_spawns b fi → s { ^ ? fi `Käynnistettyjen säikeiden aloitus-wrapperit (termin indeksejä): ` `Spawned thread-entry wrappers (term indices): ` }

// A block whose family is not claimed at all (R3: never nothing).
@ rp_t_not_claimed b fi → s {
    ^ ? fi `Ei väitetty: tätä ei väitetä tälle sertifikaatille.`
    `Not claimed: this is not claimed for this bundle.`
}

// N.cap claimed: the lead-in of the "can" list and of the "never" list
// (the same words caps.nu's claim sentence uses).
@ rp_t_can_lead b fi → s { ^ ? fi `oman muistinsa ulkopuolella se voi vain:` `outside its own memory it can only:` }

// When an unclassed runtime function is reachable (ffi.unknown) the claim
// sentence deliberately drops the restriction (caps.nu's __cp_sentence):
// the lead-in must not say "only".
@ rp_t_can_lead_unknown b fi → s { ^ ? fi `oman muistinsa ulkopuolella se voi:` `outside its own memory it can:` }

@ rp_t_can_none b fi → s { ^ ? fi `se ei tee mitään oman muistinsa ulkopuolella.` `it does nothing outside its own memory.` }

@ rp_t_never_lead b fi → s { ^ ? fi `se ei koskaan:` `it never:` }

@ rp_t_never_none b fi → s { ^ ? fi `ei mitään — jokainen luokiteltu luokka on tavoitettu` `nothing — every classed door is reached` }

// N.cap claimed but an unclassed runtime function is reachable: no
// "never" is claimed (caps.nu's sentence says the same).
@ rp_t_unbounded b fi → s {
    ^ ? fi `Väitettä "ei koskaan" ei ole: se tavoittaa funktion, jota kyvykkyystaulukko ei luokittele, joten sen vaikutuksia oman muistinsa ulkopuolella ei ole rajattu.`
    `No "never" is claimed: an unclassed runtime function is reachable, so its effects outside its own memory are not bounded.`
}

// N.cap not claimed: what it never does is not proved either.
@ rp_t_never_open b fi → s {
    ^ ? fi `Ei väitetty: mitä se ei koskaan tee oman muistinsa ulkopuolella, ei ole todistettu tälle ohjelmalle.`
    `Not claimed: what it never does outside its own memory is not proved for this program.`
}

// A claim's reason, when the manifest gives one.
@ rp_t_note b fi → s { ^ ? fi `huomio: ` `note: ` }

// The binary-level status of an M claim, when it differs from the
// model-level one (R3: an effective status shows with its claim).
@ rp_t_binary b fi → s { ^ ? fi `, binaaritasolla: ` `, binary level: ` }

// A capability's call chain.
@ rp_t_chain b fi → s { ^ ? fi ` — ketju: ` ` — chain: ` }

// Hand-vouched places (the ledger's user section).
@ rp_t_vouched b fi → s { ^ ? fi `Käsin vakuutetut kohdat: ` `Hand-vouched places: ` }

// Hand-vouched places (the ledger's user section). The <n> placeholders are
// backslash-escaped: only \n \t \r \\ are lexer escapes, so \< writes the
// lone backslash and Markdown renders the brackets literally instead of
// reading <n> as an HTML tag (review of github#3118).
@ rp_t_vouched_note b fi → s {
    ^ ? fi ` (lokin unsafe-\<n\>- ja assumed-fn:-rivit)` ` (the ledger's unsafe-\<n\> and assumed-fn: rows)`
}

// Table headers.
@ rp_t_cov_head b fi → s { ^ ? fi `| tila | funktioita | riviä |\n|---:|---:|---:|` `| status | functions | lines |\n|---:|---:|---:|` }

@ rp_t_hash_head b fi → s { ^ ? fi `| tiedosto | sha256 |\n|---|---|` `| file | sha256 |\n|---|---|` }

@ rp_t_ledger_head b fi → s {
    ^ ? fi `| tunnus | mitä | miksi | missä | vakuuttaa | väitteet |\n|---|---|---|---|---|---|`
    `| id | what | why | where | vouches | claims |\n|---|---|---|---|---|---|`
}

// How to check the bundle herself, in parts (assembled in rp_check_box:
// the backticks around commands and words are pushed as character 96,
// the way coverage.nu writes a backquote — no backtick inside a literal).
@ rp_t_check1a b fi → s {
    ^ ? fi ` tarkistaa tämän sertifikaatin uudelleen ilman nurlc-kääntäjää: sen tiivisteet, jokaisen mallin tavu tavulta ja jokaisen todistuksen uudelleen Lealla. Se tulostaa `
    ` re-checks this bundle without nurlc: its hashes, every template byte for byte, and every proof again with Lean. It prints `
}

// Run from the source root or name it: a bundle names every file relative
// to its root and verify looks for the sources there (default: the working
// directory) — review of github#3118.
@ rp_t_check_root b fi → s {
    ^ ? fi ` Suorita ohjelman lähdekoodin juuresta tai anna --root DIR, jotta verify löytää tallennetut lähteet (oletuksena työskentelyhakemisto).`
    ` Run from the program's source root or pass --root DIR so verify finds the recorded sources (default: the working directory).`
}

// The one time verification runs a compiler again. The replay sits inside
// the --binary path in verify.nu: it runs only when the displayed command
// carries --binary (a recorded binary hash), and --binary on a bundle with
// no recorded binary hash fails the binary check first. So the replay is
// promised only in that case, and an object-only bundle gets the honest
// note that the displayed command does not replay the build — reviews of
// github#3118 (the first review round suggested naming the plain verify
// command; verify.nu shows the replay nested inside the --binary path).
@ rp_t_check_replay b fi → s {
    ^ ? fi ` Kun sertifikaatti tallentaa objektirakennuksen (build.cc, build.flags) ja binäärin, yllä oleva verify --binary -komento toistaa rakennuksen tallennetulla kääntäjällä.`
    ` When the bundle records an object build (build.cc, build.flags) and a binary, the verify --binary command above replays that build with the recorded compiler.`
}

@ rp_t_check_noreplay b fi → s {
    ^ ? fi ` Sertifikaatti tallentaa objektirakennuksen (build.cc, build.flags) mutta ei binääriä: yllä oleva komento ei toista rakennusta.`
    ` The bundle records an object build (build.cc, build.flags) but no binary: the command above does not replay the build.`
}

@ rp_t_check1b b fi → s { ^ ? fi ` tai ` ` or ` }

@ rp_t_check1c b fi → s {
    ^ ? fi ` jokaisesta tarkistuksesta ja poistuu koodilla 0 vain kun kaikki menevät läpi.`
    ` for each check and exits 0 only when all pass.`
}

@ rp_t_check2a b fi → s {
    ^ ? fi `- Tämä dokumentti on generoitu sertifikaatin tiedostoista komennolla `
    `- This document is generated from the bundle's files by `
}

@ rp_t_check2b b fi → s { ^ ? fi `; sama bundle antaa samat tavut (R1).` `; the same bundle contents give the same bytes (R1).` }

// When the manifest records a binary, its hash is checked too — against
// the path the reader gives with --binary (verify checks it only then).
@ rp_t_check_core_only b fi → s {
    ^ ? fi `  nurlc ei käännä tätä ohjelmaa: todistus koskee vain sen ydinkoodia, eikä binääriä ole. Siksi --core-only.`
    `  nurlc refuses to compile this program: the certificate is of its core IR alone, and there is no binary. Hence --core-only.`
}

@ rp_t_check_bin b fi → s {
    ^ ? fi `  Myös tallennetun binäärin tiiviste tarkistetaan --binary-valinnalla annettua polkua vasten.`
    `  The recorded binary's hash is checked too, against the path given with --binary.`
}

// The command names the bundle (and the binary) as placeholders: certify's
// --out can name the bundle anything, so the report must not infer the
// directory from the source name (review of github#3118).
@ rp_t_check_ph b fi → String {
    : String o ( string_new )
    ? fi {
        ( string_push_str o `Korvaa ` )
    } {
        ( string_push_str o `Replace ` )
    }
    ( string_push_char o 96 )
    ( string_push_str o `<bundle>` )
    ( string_push_char o 96 )
    ? fi {
        ( string_push_str o ` (ja ` )
    } {
        ( string_push_str o ` (and ` )
    }
    ( string_push_char o 96 )
    ( string_push_str o `<binary>` )
    ( string_push_char o 96 )
    ? fi {
        ( string_push_str o ` kun näkyy) tarkistettavilla poluilla.` )
    } {
        ( string_push_str o ` when shown) with the paths being reviewed.` )
    }
    ^ o
}

// A status word, glossed in Finnish (the token itself is the schema's
// vocabulary, the same in both languages).
@ rp_status_word s st b fi → String {
    ? ! fi { ^ ( string_from st ) } {}
    ? ( nurl_str_eq st `proved` ) { ^ ( string_from `proved (todistettu)` ) } {}
    ? ( nurl_str_eq st `validated` ) { ^ ( string_from `validated (vahvistettu)` ) } {}
    ? ( nurl_str_eq st `assumed` ) { ^ ( string_from `assumed (oletettu)` ) } {}
    ? ( nurl_str_eq st `open` ) { ^ ( string_from `open (avoin)` ) } {}
    ? ( nurl_str_eq st `refuted` ) { ^ ( string_from `refuted (kumottu)` ) } {}
    ? ( nurl_str_eq st `not-claimed` ) { ^ ( string_from `not-claimed (ei väitetty)` ) } {}
    ^ ( string_from st )
}

// ── Reading the manifest ──────────────────────────────────────────────

// The path of claim `k`'s field.
@ rp_cpath i k s field → String {
    : String o ( string_from `claims.` )
    ( string_push_int o k )
    ? > ( nurl_str_len field ) 0 {
        ( string_push_str o `.` )
        ( string_push_str o field )
    } {}
    ^ o
}

// The number of claims (0 when the manifest has none).
@ rp_claims_len Json m → i {
    ^ ?? ( json_get m `claims` ) { T c → ( json_arr_len c ) F → 0 }
}

// The index of the claim with id `id`, -1 when there is none.
@ rp_claim_at Json m s id → i {
    : i n ( rp_claims_len m )
    : ~ i k 0
    ~ < k n {
        : String cid ( mj_get_str m ( string_data ( rp_cpath k `id` ) ) )
        ? ( nc_is cid id ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The rank of a status: higher is stronger. An unknown status ranks
// lowest — the report never overstates (fail closed).
@ rp_rank s st → i {
    ? ( nurl_str_eq st `proved` ) { ^ 6 } {}
    ? ( nurl_str_eq st `validated` ) { ^ 5 } {}
    ? ( nurl_str_eq st `assumed` ) { ^ 4 } {}
    ? ( nurl_str_eq st `open` ) { ^ 3 } {}
    ? ( nurl_str_eq st `not-claimed` ) { ^ 2 } {}
    ? ( nurl_str_eq st `refuted` ) { ^ 1 } {}
    ^ 0
}

// The weakest status over the claims (R4): a claim's effective_status
// when the manifest has one, its status otherwise.
@ rp_weakest Json m → String {
    : i n ( rp_claims_len m )
    : ~ i worst 7
    : ~ String w ( string_from `not-claimed` )
    : ~ i k 0
    ~ < k n {
        : ~ String st ( mj_get_str m ( string_data ( rp_cpath k `effective_status` ) ) )
        ? == 0 ( string_len st ) { = st ( mj_get_str m ( string_data ( rp_cpath k `status` ) ) ) } {}
        : i r ( rp_rank ( string_data st ) )
        ? < r worst {
            = worst r
            = w ( string_clone st )
        } {}
        = k + k 1
    }
    ? == worst 7 { ^ ( string_from `not-claimed` ) } {}
    ^ w
}

// The reached door classes of a claimed N.cap, from the manifest's
// capabilities.classes[].class (membership is what matters; caps.nu's
// decomposition walks CAPS_DOORS itself).
@ rp_doors Json m → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    : i n ?? ( json_get m `capabilities.classes` ) { T c → ( json_arr_len c ) F → 0 }
    : ~ i k 0
    ~ < k n {
        : String p ( string_from `capabilities.classes.` )
        ( string_push_int p k )
        ( string_push_str p `.class` )
        : String c ( mj_get_str m ( string_data p ) )
        ? > ( string_len c ) 0 { ( vec_push [String] out c ) } {}
        = k + k 1
    }
    ^ out
}

// A string array field of a Json object, joined with `sep`.
@ rp_join_arr Json o s key s sep → String {
    : String out ( string_new )
    ?? ( json_obj_get o key ) {
        T arr → {
            : i n ( json_arr_len arr )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get arr k ) {
                    T v → {
                        ? > k 0 { ( string_push_str out sep ) } {}
                        ( string_push_str out ( json_as_str v ) )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// The call chain of the reached class `door`, `` when it has none.
@ rp_chain Json m s door → String {
    ^ ?? ( json_get m `capabilities.classes` ) {
        T cs → {
            : i n ( json_arr_len cs )
            : ~ i k 0
            : ~ String out ( string_new )
            ~ < k n {
                ?? ( json_arr_get cs k ) {
                    T row → {
                        : String c ?? ( json_obj_get row `class` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        ? ( nc_is c door ) { ^ ( rp_join_arr row `chain` ` → ` ) } {}
                    }
                    F → {}
                }
                = k + k 1
            }
            ^ out
        }
        F → ( string_new )
    }
}

// The number of hand-vouched places: the ledger's unsafe-<n> rows (not
// unsafe-report itself) and assumed-fn: rows.
@ rp_vouched Json m → i {
    : ~ i n 0
    ?? ( json_get m `ledger` ) {
        T rows → {
            : i nr ( json_arr_len rows )
            : ~ i k 0
            ~ < k nr {
                ?? ( json_arr_get rows k ) {
                    T row → {
                        : String id ?? ( json_obj_get row `id` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        ? | & ( string_starts_with id `unsafe-` ) ! ( nc_is id `unsafe-report` ) ( string_starts_with id `assumed-fn:` ) {
                            = n + n 1
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ n
}

// A Markdown table cell: `|` escaped, in code, a line break replaced
// by a space (coverage.nu's rule; review of #3118).
@ rp_cell s t → String {
    : ( Slice u ) w ( slice_of_str t )
    : i n ( slice_len [u] w )
    : String o ( string_with_cap + n 4 )
    ( string_push_char o 96 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte w k )
        ? == c 124 {
            ( string_push_char o 92 )
            ( string_push_char o 124 )
        } {
            ? == c 96 { ( string_push_char o 39 ) } {
                ? | == c 10 == c 13 { ( string_push_char o 32 ) } { ( string_push_char o c ) }
            }
        }
        = k + k 1
    }
    ( string_push_char o 96 )
    ^ o
}

// A Mermaid label fragment: `"` and `#` escaped as character entities
// and a line break replaced by a space (Mermaid's rules), so a file or
// function name taken from the bundle cannot break the flowchart
// syntax (review of #3121).
@ rp_mlabel String t → String {
    : ( Slice u ) w ( slice_of_str ( string_data t ) )
    : i n ( slice_len [u] w )
    : String o ( string_with_cap + n 8 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte w k )
        ? == c 34 {
            ( string_push_str o `#quot;` )
        } {
            ? == c 35 {
                ( string_push_str o `#35;` )
            } {
                ? | == c 10 == c 13 {
                    ( string_push_char o 32 )
                } {
                    ( string_push_char o c )
                }
            }
        }
        = k + k 1
    }
    ^ o
}

// ── The document ──────────────────────────────────────────────────────

// One claim line: `- **<id>** (<status>[<binary note>]): <sentence>`,
// and a note line with the claim's reason when the manifest has one.
@ rp_claim_line Json m i k b fi → String {
    : String o ( string_new )
    : String id ( mj_get_str m ( string_data ( rp_cpath k `id` ) ) )
    : String st ( mj_get_str m ( string_data ( rp_cpath k `status` ) ) )
    : String eff ( mj_get_str m ( string_data ( rp_cpath k `effective_status` ) ) )
    : s fld ? fi `sentence.fi` `sentence.en`
    : String sent ( mj_get_str m ( string_data ( rp_cpath k fld ) ) )
    : String reason ( mj_get_str m ( string_data ( rp_cpath k `reason` ) ) )
    : String stw ( rp_status_word ( string_data st ) fi )
    // `- **` as character codes
    ( string_push_char o 45 )
    ( string_push_char o 32 )
    ( string_push_char o 42 )
    ( string_push_char o 42 )
    ( string_push_str o ( string_data id ) )
    ( string_push_str o `** (` )
    ( string_push_str o ( string_data stw ) )
    ? & > ( string_len eff ) 0 ! ( nc_is eff ( string_data st ) ) {
        : String effw ( rp_status_word ( string_data eff ) fi )
        ( string_push_str o ( rp_t_binary fi ) )
        ( string_push_str o ( string_data effw ) )
    } {}
    ( string_push_str o `): ` )
    ( string_push_str o ( string_data sent ) )
    ( string_push_str o `\n` )
    ? > ( string_len reason ) 0 {
        ( string_push_str o `  - ` )
        ( string_push_str o ( rp_t_note fi ) )
        ( string_push_str o ( string_data reason ) )
        ( string_push_str o `\n` )
    } {}
    ^ o
}

// The `- **<id>** (` head of a claim line (the stars as character
// codes: no backtick-star literal).
@ rp_claim_head s id → String {
    : String o ( string_new )
    ( string_push_char o 45 )
    ( string_push_char o 32 )
    ( string_push_char o 42 )
    ( string_push_char o 42 )
    ( string_push_str o id )
    ( string_push_char o 42 )
    ( string_push_char o 42 )
    ( string_push_char o 32 )
    ( string_push_char o 40 )
    ^ o
}

// A not-claimed line for a claim the manifest does not carry (R3:
// never nothing).
@ rp_not_claimed_line s id b fi → String {
    : String o ( rp_claim_head id )
    : String w ( rp_status_word `not-claimed` fi )
    ( string_push_str o ( string_data w ) )
    ( string_push_str o `): ` )
    ( string_push_str o ( rp_t_not_claimed fi ) )
    ( string_push_str o `\n` )
    ^ o
}

// The Memory safety block: the M claims in their fixed order.
@ rp_block_memory Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_memory fi ) )
    ( string_push_str o `\n` )
    : ~ i any 0
    : ( Vec String ) ids ( string_split ( string_from `M.safe M.leak M.race M.unsafe` ) ` ` )
    : i n ( vec_len [String] ids )
    : ~ i k 0
    ~ < k n {
        : String id ( string_clone ( vec_at [String] ids k ) )
        : i at ( rp_claim_at m ( string_data id ) )
        ? >= at 0 {
            = any 1
            : String line ( rp_claim_line m at fi )
            ( string_push_str o ( string_data line ) )
        } {}
        = k + k 1
    }
    ? == any 0 {
        ( string_push_str o ( rp_t_not_claimed fi ) )
        ( string_push_str o `\n` )
    } {}
    ( string_push_str o `\n` )
    ^ o
}

// N.cap's line in the What it does block: the can list, each reached
// class with its call chain; the manifest's own sentence when N.cap is
// not claimed.
@ rp_ncap_does Json m b fi → String {
    : String o ( string_new )
    : i at ( rp_claim_at m `N.cap` )
    ? < at 0 { ^ ( rp_not_claimed_line `N.cap` fi ) } {}
    : String st ( mj_get_str m ( string_data ( rp_cpath at `status` ) ) )
    : String stw ( rp_status_word ( string_data st ) fi )
    : b claimed ?? ( json_get m `capabilities` ) { T _ → T F → F }
    ? ! claimed {
        : s fld ? fi `sentence.fi` `sentence.en`
        : String sent ( mj_get_str m ( string_data ( rp_cpath at fld ) ) )
        ( string_push_str o ( string_data ( rp_claim_head `N.cap` ) ) )
        ( string_push_str o ( string_data stw ) )
        ( string_push_str o `): ` )
        ( string_push_str o ( string_data sent ) )
        ( string_push_str o `\n` )
        ^ o
    } {}
    : ( Vec String ) doors ( rp_doors m )
    : ( Vec String ) can ( cert_caps_can_doors doors )
    : i nc ( vec_len [String] can )
    ( string_push_str o ( string_data ( rp_claim_head `N.cap` ) ) )
    ( string_push_str o ( string_data stw ) )
    ( string_push_str o `): ` )
    ? == nc 0 {
        ( string_push_str o ( rp_t_can_none fi ) )
        ( string_push_str o `\n` )
    } {
        ? ( cert_caps_unknown doors ) {
            ( string_push_str o ( rp_t_can_lead_unknown fi ) )
        } {
            ( string_push_str o ( rp_t_can_lead fi ) )
        }
        ( string_push_str o `\n` )
        : ~ i k 0
        ~ < k nc {
            : String d ( string_clone ( vec_at [String] can k ) )
            : s ph ? fi ( cert_caps_phrase_fi ( string_data d ) ) ( cert_caps_phrase_en ( string_data d ) )
            ( string_push_str o `  - ` )
            ( string_push_str o ph )
            : String chain ( rp_chain m ( string_data d ) )
            ? > ( string_len chain ) 0 {
                ( string_push_str o ( rp_t_chain fi ) )
                // The chain names recorded sources and lines: render it
                // through the same Markdown-escaping run as the title, so a
                // source path with markup bytes cannot split the bullet or
                // change its markup (review of github#3118).
                ( string_push_str o ( string_data ( rp_md_text ( string_data chain ) ) ) )
            } {}
            ( string_push_str o `\n` )
            = k + k 1
        }
    }
    ^ o
}

// F.model's line in the What it does block.
@ rp_fmodel_line Json m b fi → String {
    : i at ( rp_claim_at m `F.model` )
    ? < at 0 { ^ ( rp_not_claimed_line `F.model` fi ) } {}
    ^ ( rp_claim_line m at fi )
}

// The What it does block.
@ rp_block_does Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_does fi ) )
    ( string_push_str o `\n` )
    : String a ( rp_ncap_does m fi )
    ( string_push_str o ( string_data a ) )
    : String b2 ( rp_fmodel_line m fi )
    ( string_push_str o ( string_data b2 ) )
    ( string_push_str o `\n` )
    ^ o
}

// The What it does not do block: N.cap's never list, the unbounded note
// when an unclassed runtime function is reachable, the not-claimed line
// when N.cap is not claimed.
@ rp_block_never Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_never fi ) )
    ( string_push_str o `\n` )
    : i at ( rp_claim_at m `N.cap` )
    ? < at 0 {
        : String l ( rp_not_claimed_line `N.cap` fi )
        ( string_push_str o ( string_data l ) )
        ( string_push_str o `\n` )
        ^ o
    } {}
    : String st ( mj_get_str m ( string_data ( rp_cpath at `status` ) ) )
    : String stw ( rp_status_word ( string_data st ) fi )
    : b claimed ?? ( json_get m `capabilities` ) { T _ → T F → F }
    ? ! claimed {
        ( string_push_str o ( string_data ( rp_claim_head `N.cap` ) ) )
        ( string_push_str o ( string_data stw ) )
        ( string_push_str o `): ` )
        ( string_push_str o ( rp_t_never_open fi ) )
        ( string_push_str o `\n\n` )
        ^ o
    } {}
    : ( Vec String ) doors ( rp_doors m )
    ? ( cert_caps_unknown doors ) {
        ( string_push_str o ( string_data ( rp_claim_head `N.cap` ) ) )
        ( string_push_str o ( string_data stw ) )
        ( string_push_str o `): ` )
        ( string_push_str o ( rp_t_unbounded fi ) )
        ( string_push_str o `\n\n` )
        ^ o
    } {}
    : ( Vec String ) nev ( cert_caps_never_doors doors )
    : i nn ( vec_len [String] nev )
    ( string_push_str o ( string_data ( rp_claim_head `N.cap` ) ) )
    ( string_push_str o ( string_data stw ) )
    ( string_push_str o `): ` )
    ( string_push_str o ( rp_t_never_lead fi ) )
    ( string_push_str o `\n` )
    ? == nn 0 {
        ( string_push_str o `  - ` )
        ( string_push_str o ( rp_t_never_none fi ) )
        ( string_push_str o `\n` )
    } {
        : ~ i k 0
        ~ < k nn {
            : String d ( string_clone ( vec_at [String] nev k ) )
            : s ph ? fi ( cert_caps_phrase_fi ( string_data d ) ) ( cert_caps_phrase_en ( string_data d ) )
            ( string_push_str o `  - ` )
            ( string_push_str o ph )
            ( string_push_str o `\n` )
            = k + k 1
        }
    }
    ( string_push_str o `\n` )
    ^ o
}

// ── Coverage ──────────────────────────────────────────────────────────

// The number of own functions with status `st`.
@ rp_cov_count Json m s st → i {
    : ~ i n 0
    : i nf ?? ( json_get m `coverage.functions` ) { T f → ( json_arr_len f ) F → 0 }
    : ~ i k 0
    ~ < k nf {
        : String p ( string_from `coverage.functions.` )
        ( string_push_int p k )
        ( string_push_str p `.status` )
        : String s2 ( mj_get_str m ( string_data p ) )
        ? ( nc_is s2 st ) { = n + n 1 } {}
        = k + k 1
    }
    ^ n
}

// The source lines own functions with status `st` span.
@ rp_cov_lines Json m s st → i {
    : ~ i n 0
    : i nf ?? ( json_get m `coverage.functions` ) { T f → ( json_arr_len f ) F → 0 }
    : ~ i k 0
    ~ < k nf {
        : String p ( string_from `coverage.functions.` )
        ( string_push_int p k )
        ( string_push_str p `.status` )
        : String s2 ( mj_get_str m ( string_data p ) )
        ? ( nc_is s2 st ) {
            : String q ( string_from `coverage.functions.` )
            ( string_push_int q k )
            ( string_push_str q `.lines` )
            : i ln ?? ( json_get m ( string_data q ) ) { T v → ( json_as_int v ) F → 0 }
            = n + n ln
        } {}
        = k + k 1
    }
    ^ n
}

// The coverage line of the first screen (R4): how many own functions,
// how many lines, and the non-zero statuses.
@ rp_coverage_line Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_coverage fi ) )
    : i nf ?? ( json_get m `coverage.functions` ) { T f → ( json_arr_len f ) F → 0 }
    ? == nf 0 {
        ( string_push_str o ( rp_t_no_functions fi ) )
        ^ o
    } {}
    ( string_push_int o nf )
    ( string_push_str o ( rp_t_own_functions fi ) )
    : ~ i tl 0
    : ( Vec String ) sts ( string_split ( string_from COV_STATUSES ) ` ` )
    : i ns ( vec_len [String] sts )
    : ~ i k 0
    ~ < k ns {
        : String st ( string_clone ( vec_at [String] sts k ) )
        = tl + tl ( rp_cov_lines m ( string_data st ) )
        = k + k 1
    }
    ( string_push_int o tl )
    ( string_push_str o ( rp_t_lines fi ) )
    : ~ i first 1
    = k 0
    ~ < k ns {
        : String st ( string_clone ( vec_at [String] sts k ) )
        : i c ( rp_cov_count m ( string_data st ) )
        ? > c 0 {
            ? == first 0 { ( string_push_str o `, ` ) } {}
            = first 0
            ( string_push_str o ( string_data st ) )
            ( string_push_char o 32 )
            ( string_push_int o c )
        } {}
        = k + k 1
    }
    ^ o
}

// The Coverage block: the table by status, and the hand-vouched count.
@ rp_coverage_table Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_coverage fi ) )
    ( string_push_str o `\n\n` )
    ( string_push_str o ( rp_t_cov_head fi ) )
    ( string_push_str o `\n` )
    : ( Vec String ) sts ( string_split ( string_from COV_STATUSES ) ` ` )
    : i ns ( vec_len [String] sts )
    : ~ i k 0
    ~ < k ns {
        : String st ( string_clone ( vec_at [String] sts k ) )
        ( string_push_str o `| ` )
        ( string_push_str o ( string_data st ) )
        ( string_push_str o ` | ` )
        ( string_push_int o ( rp_cov_count m ( string_data st ) ) )
        ( string_push_str o ` | ` )
        ( string_push_int o ( rp_cov_lines m ( string_data st ) ) )
        ( string_push_str o ` |\n` )
        = k + k 1
    }
    ( string_push_str o `\n` )
    ( string_push_str o ( rp_t_vouched fi ) )
    ( string_push_int o ( rp_vouched m ) )
    ( string_push_str o ( rp_t_vouched_note fi ) )
    ( string_push_str o `\n\n` )
    ^ o
}

// ── Hashes ────────────────────────────────────────────────────────────

// One hash row `| <label> | <sha256> |` when the manifest has the field,
// `` when it does not.
@ rp_hash_row Json m s field s label → String {
    : String p ( string_from `hashes.` )
    ( string_push_str p field )
    : String h ( mj_get_str m ( string_data p ) )
    ? == 0 ( string_len h ) { ^ ( string_new ) } {}
    : String o ( string_new )
    ( string_push_str o `| ` )
    ( string_push_str o label )
    ( string_push_str o ` | ` )
    : String cell ( rp_cell ( string_data h ) )
    ( string_push_str o ( string_data cell ) )
    ( string_push_str o ` |\n` )
    ^ o
}

// The rows of hashes.sources: every source file with its hash.
@ rp_source_rows Json m → String {
    : String o ( string_new )
    ?? ( json_get m `hashes.sources` ) {
        T arr → {
            : i n ( json_arr_len arr )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get arr k ) {
                    T row → {
                        : String path ?? ( json_obj_get row `path` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        : String sha ?? ( json_obj_get row `sha256` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        ( string_push_str o `| ` )
                        : String pcell ( rp_cell ( string_data path ) )
                        ( string_push_str o ( string_data pcell ) )
                        ( string_push_str o ` | ` )
                        : String cell ( rp_cell ( string_data sha ) )
                        ( string_push_str o ( string_data cell ) )
                        ( string_push_str o ` |\n` )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ o
}

// The Hashes block: the source files, then the bundle's artifacts in a
// fixed order (present ones only), then the binary when recorded.
@ rp_hashes_table Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_hashes fi ) )
    ( string_push_str o `\n\n` )
    ( string_push_str o ( rp_t_hash_head fi ) )
    ( string_push_str o `\n` )
    : String srcs ( rp_source_rows m )
    ( string_push_str o ( string_data srcs ) )
    : String r1 ( rp_hash_row m `core_ir` `Program.core` )
    ( string_push_str o ( string_data r1 ) )
    : String r2 ( rp_hash_row m `llvm_ir` `Program.ll` )
    ( string_push_str o ( string_data r2 ) )
    : String r3 ( rp_hash_row m `program_lean` `Program.lean` )
    ( string_push_str o ( string_data r3 ) )
    : String r4 ( rp_hash_row m `claims_lean` `Claims.lean` )
    ( string_push_str o ( string_data r4 ) )
    : String r5 ( rp_hash_row m `elab_lean` `Elab.lean` )
    ( string_push_str o ( string_data r5 ) )
    : String r6 ( rp_hash_row m `drops_lean` `Drops.lean` )
    ( string_push_str o ( string_data r6 ) )
    : String r7 ( rp_hash_row m `caps_lean` `Caps.lean` )
    ( string_push_str o ( string_data r7 ) )
    : String r8 ( rp_hash_row m `caps_tsv` `caps.tsv` )
    ( string_push_str o ( string_data r8 ) )
    : String r9 ( rp_hash_row m `model_core` `Model.core` )
    ( string_push_str o ( string_data r9 ) )
    : String r10 ( rp_hash_row m `model_lean` `Model.lean` )
    ( string_push_str o ( string_data r10 ) )
    : String r11 ( rp_hash_row m `object` `object` )
    ( string_push_str o ( string_data r11 ) )
    : String bpath ( mj_get_str m `hashes.binary.path` )
    : String bsha ( mj_get_str m `hashes.binary.sha256` )
    ? & > ( string_len bpath ) 0 > ( string_len bsha ) 0 {
        ( string_push_str o `| ` )
        : String bcell ( rp_cell ( string_data bpath ) )
        ( string_push_str o ( string_data bcell ) )
        ( string_push_str o ` | ` )
        : String cell ( rp_cell ( string_data bsha ) )
        ( string_push_str o ( string_data cell ) )
        ( string_push_str o ` |\n` )
    } {}
    ( string_push_str o `\n` )
    ^ o
}

// ── The trust ledger ──────────────────────────────────────────────────

// A string field of a ledger row, as a Markdown cell.
@ rp_obj_cell Json row s key → String {
    : String v ?? ( json_obj_get row key ) { T x → ( string_from ( json_as_str x ) ) F → ( string_new ) }
    ^ ( rp_cell ( string_data v ) )
}

// The Trust ledger block: every row, in the manifest's order.
@ rp_ledger_table Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_ledger fi ) )
    ( string_push_str o `\n\n` )
    ( string_push_str o ( rp_t_ledger_head fi ) )
    ( string_push_str o `\n` )
    ?? ( json_get m `ledger` ) {
        T rows → {
            : i n ( json_arr_len rows )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get rows k ) {
                    T row → {
                        ( string_push_str o `| ` )
                        : String c1 ( rp_obj_cell row `id` )
                        ( string_push_str o ( string_data c1 ) )
                        ( string_push_str o ` | ` )
                        : String c2 ( rp_obj_cell row `what` )
                        ( string_push_str o ( string_data c2 ) )
                        ( string_push_str o ` | ` )
                        : String c3 ( rp_obj_cell row `why` )
                        ( string_push_str o ( string_data c3 ) )
                        ( string_push_str o ` | ` )
                        : String c4 ( rp_obj_cell row `where` )
                        ( string_push_str o ( string_data c4 ) )
                        ( string_push_str o ` | ` )
                        : String c5 ( rp_obj_cell row `vouches` )
                        ( string_push_str o ( string_data c5 ) )
                        ( string_push_str o ` | ` )
                        : String cl ( rp_join_arr row `claims` ` ` )
                        : String c6 ( rp_cell ( string_data cl ) )
                        ( string_push_str o ( string_data c6 ) )
                        ( string_push_str o ` |\n` )
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ( string_push_str o `\n` )
    ^ o
}

// ── How to check ──────────────────────────────────────────────────────

// The How to check this yourself block. The command names the bundle as
// <bundle> (and the binary as <binary> when the manifest records one):
// certify's --out can name the bundle anything, so the report does not
// infer the directory from the source name (review of github#3118).
@ rp_check_box Json m b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_block_check fi ) )
    ( string_push_str o `\n\n` )
    : String bpath ( mj_get_str m `hashes.binary.path` )
    : String bsha ( mj_get_str m `hashes.binary.sha256` )
    : b hasbin & > ( string_len bpath ) 0 > ( string_len bsha ) 0
    // - `nurl verify <bundle>` [--binary <binary>]<check1a> `ok`<check1b> `FAIL`<check1c>
    ( string_push_str o `- ` )
    ( string_push_char o 96 )
    ( string_push_str o `nurl verify <bundle>` )
    ? hasbin { ( string_push_str o ` --binary <binary>` ) } {}
    // (AGORA-1983) an accepted bundle of a program nurlc refuses: verify takes
    // it only when told that there is no binary
    : b coreonly & ( nc_is ( mj_get_str m `program.verdict` ) `accepted` ) == 0 ( string_len ( mj_get_str m `hashes.llvm_ir` ) )
    ? coreonly { ( string_push_str o ` --core-only` ) } {}
    ( string_push_char o 96 )
    ( string_push_str o ( rp_t_check1a fi ) )
    ( string_push_char o 96 )
    ( string_push_str o `ok` )
    ( string_push_char o 96 )
    ( string_push_str o ( rp_t_check1b fi ) )
    ( string_push_char o 96 )
    ( string_push_str o `FAIL` )
    ( string_push_char o 96 )
    ( string_push_str o ( rp_t_check1c fi ) )
    ( string_push_str o `\n` )
    ( string_push_str o `- ` )
    ( string_push_str o ( rp_t_check_root fi ) )
    ( string_push_str o `\n` )
    ? coreonly {
        ( string_push_str o ( rp_t_check_core_only fi ) )
        ( string_push_str o `\n` )
    } {}
    ? hasbin {
        ( string_push_str o ( rp_t_check_bin fi ) )
        ( string_push_str o `\n` )
    } {}
    ? > ( string_len ( mj_get_str m `build.cc` ) ) 0 {
        ? hasbin {
            ( string_push_str o ( rp_t_check_replay fi ) )
        } {
            ( string_push_str o ( rp_t_check_noreplay fi ) )
        }
        ( string_push_str o `\n` )
    } {}
    : String ph ( rp_t_check_ph fi )
    ( string_push_str o `- ` )
    ( string_push_str o ( string_data ph ) )
    ( string_push_str o `\n` )
    // - <check2a>`nurl-cert report`<check2b>
    ( string_push_str o ( rp_t_check2a fi ) )
    ( string_push_char o 96 )
    ( string_push_str o `nurl-cert report` )
    ( string_push_char o 96 )
    ( string_push_str o ( rp_t_check2b fi ) )
    ( string_push_str o `\n` )
    ^ o
}

// ── The whole document ────────────────────────────────────────────────

// A Markdown text run: the characters Markdown reads as markup escaped
// with a backslash, a line break replaced by a space, so a recorded source
// name renders literally in the title and cannot inject markup or break the
// line (review of github#3118). Byte 126 (~) is escaped too: paired tildes
// read as strikethrough in GitHub-flavored Markdown.
@ rp_md_text s t → String {
    : ( Slice u ) w ( slice_of_str t )
    : i n ( slice_len [u] w )
    : String o ( string_with_cap + n 8 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte w k )
        ? | == c 10 == c 13 { ( string_push_char o 32 ) } {
            ? | | | | | | | | | | | | | == c 92 == c 96 == c 42 == c 95 == c 91 == c 93 == c 35 == c 124 == c 123 == c 125 == c 38 == c 60 == c 62 == c 126 {
                ( string_push_char o 92 )
                ( string_push_char o c )
            } {
                ( string_push_char o c )
            }
        }
        = k + k 1
    }
    ^ o
}

// One language's document.
@ rp_doc Json m b fi s core s lean → String {
    : String o ( string_with_cap 8192 )
    : String src ( mj_get_str m `program.source` )
    ( string_push_str o `# ` )
    ( string_push_str o ( rp_t_title fi ) )
    ( string_push_str o ( string_data ( rp_md_text ( string_data src ) ) ) )
    ( string_push_str o `\n\n` )
    : String verd ( mj_get_str m `program.verdict` )
    : String why ( mj_get_str m `program.reason` )
    : String prof ( mj_get_str m `profile` )
    : String tv ( mj_get_str m `tool.version` )
    : String nv ( mj_get_str m `versions.nurlc` )
    ( string_push_str o ( rp_t_meta fi ) )
    ( string_push_str o ( string_data verd ) )
    ? > ( string_len why ) 0 {
        ( string_push_char o 32 )
        ( string_push_char o 40 )
        ( string_push_str o ( string_data why ) )
        ( string_push_char o 41 )
    } {}
    ( string_push_str o ( rp_t_profile fi ) )
    ( string_push_str o ( string_data prof ) )
    ( string_push_str o ` · nurl-cert ` )
    ( string_push_str o ( string_data tv ) )
    ( string_push_str o ` · nurlc ` )
    ( string_push_str o ( string_data nv ) )
    ( string_push_str o `\n\n` )
    // R4: the weakest status and the coverage on the first screen
    : String weak ( rp_weakest m )
    : String weakw ( rp_status_word ( string_data weak ) fi )
    ( string_push_str o ( rp_t_weakest fi ) )
    ( string_push_str o ( string_data weakw ) )
    ( string_push_str o `** · ` )
    : String cov ( rp_coverage_line m fi )
    ( string_push_str o ( string_data cov ) )
    ( string_push_str o `\n\n` )
    : String b1 ( rp_block_memory m fi )
    ( string_push_str o ( string_data b1 ) )
    : String b2 ( rp_block_does m fi )
    ( string_push_str o ( string_data b2 ) )
    : String b3 ( rp_block_never m fi )
    ( string_push_str o ( string_data b3 ) )
    : String b3m ( rp_map_section m core lean fi )
    ( string_push_str o ( string_data b3m ) )
    : String b4 ( rp_coverage_table m fi )
    ( string_push_str o ( string_data b4 ) )
    : String b5 ( rp_hashes_table m fi )
    ( string_push_str o ( string_data b5 ) )
    : String b6 ( rp_ledger_table m fi )
    ( string_push_str o ( string_data b6 ) )
    : String b7 ( rp_check_box m fi )
    ( string_push_str o ( string_data b7 ) )
    ^ o
}

// report.md: English first, then Finnish (R2: both from the start).
@ report_md Json m s core s lean → String {
    : String o ( rp_doc m F core lean )
    ( string_push_str o `\n---\n\n` )
    : String d2 ( rp_doc m T core lean )
    ( string_push_str o ( string_data d2 ) )
    ^ o
}

// ── Level 2: the architecture map (AGORA-1012) ────────────────────────
// graph.json and the Mermaid map are built from the same scan of the
// bundle's Program.core the N.cap claim uses (caps.nu's cert_caps_scan),
// and from the manifest's coverage and capabilities.

// The path of coverage.functions[k]'s field.
@ rp_fpath i k s field → String {
    : String o ( string_from `coverage.functions.` )
    ( string_push_int o k )
    ? > ( nurl_str_len field ) 0 {
        ( string_push_str o `.` )
        ( string_push_str o field )
    } {}
    ^ o
}

// The status of the own function named `name`, `` when the manifest's
// coverage does not list it (a library or foreign function).
@ rp_fn_status Json m s name → String {
    : i nf ?? ( json_get m `coverage.functions` ) { T f → ( json_arr_len f ) F → 0 }
    : ~ i k 0
    ~ < k nf {
        : String n2 ( mj_get_str m ( string_data ( rp_fpath k `name` ) ) )
        ? ( nc_is n2 name ) { ^ ( mj_get_str m ( string_data ( rp_fpath k `status` ) ) ) } {}
        = k + k 1
    }
    ^ ( string_new )
}

// The source span of the own function named `name`, 0 when not listed.
@ rp_fn_lines Json m s name → i {
    : i nf ?? ( json_get m `coverage.functions` ) { T f → ( json_arr_len f ) F → 0 }
    : ~ i k 0
    ~ < k nf {
        : String n2 ( mj_get_str m ( string_data ( rp_fpath k `name` ) ) )
        ? ( nc_is n2 name ) {
            : String lp ( rp_fpath k `lines` )
            ^ ?? ( json_get m ( string_data lp ) ) { T v → ( json_as_int v ) F → 0 }
        } {}
        = k + k 1
    }
    ^ 0
}

// The capability classes of the function named `name`, as the
// manifest's capabilities.functions gives them (empty when N.cap is not
// claimed or the function is not in the runs list).
@ rp_fn_classes Json m s name → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( json_get m `capabilities.functions` ) {
        T arr → {
            : i n ( json_arr_len arr )
            : ~ i k 0
            ~ < k n {
                ?? ( json_arr_get arr k ) {
                    T row → {
                        : String n2 ?? ( json_obj_get row `name` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        ? ( nc_is n2 name ) {
                            ?? ( json_obj_get row `classes` ) {
                                T cs → {
                                    : i nc ( json_arr_len cs )
                                    : ~ i j 0
                                    ~ < j nc {
                                        ?? ( json_arr_get cs j ) {
                                            T v → ( vec_push [String] out ( string_from ( json_as_str v ) ) )
                                            F → {}
                                        }
                                        = j + j 1
                                    }
                                }
                                F → {}
                            }
                            ^ out
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
        F → {}
    }
    ^ out
}

// An int vector as a Json array.
@ rp_ints ( Vec i ) v → Json {
    : Json a ( json_arr_new )
    : i n ( vec_len [i] v )
    : ~ i k 0
    ~ < k n { ( json_arr_push a ( json_int ( vec_at [i] v k ) ) ) = k + k 1 }
    ^ a
}

// The term's spawn list: the indices of its `def spawns : List Nat := […]`
// line (empty when the term has none or none is given).
@ rp_spawns s lean → ( Vec i ) {
    : ( Vec i ) out ( vec_new [i] )
    : ( Vec String ) ls ( nc_lines lean )
    : i n ( vec_len [String] ls )
    : ~ i k 0
    ~ < k n {
        : String l ( string_clone ( vec_at [String] ls k ) )
        ? ( string_starts_with l `def spawns` ) {
            : ( Slice u ) t ( slice_of_str ( string_data l ) )
            : i m ( slice_len [u] t )
            : ~ i a 0
            ~ & < a m != ( slice_byte t a ) 91 { = a + a 1 }
            = a + a 1
            : ~ i v 0
            : ~ b dig F
            : ~ b stop F
            ~ & < a m ! stop {
                : i c ( slice_byte t a )
                ? & >= c 48 <= c 57 {
                    = v + * v 10 - c 48
                    = dig T
                } {
                    ? == c 44 {
                        ? dig { ( vec_push [i] out v ) = v 0 = dig F } {}
                    } {
                        ? == c 93 { = stop T } {}
                    }
                }
                = a + a 1
            }
            ? dig { ( vec_push [i] out v ) } {}
        } {}
        = k + k 1
    }
    ^ out
}

// The index of the function named `name` in the scan, -1 when absent.
@ rp_fn_index CapIR ir s name → i {
    : i n ( vec_len [String] . ir names )
    : ~ i k 0
    ~ < k n {
        ? ( nc_is ( vec_at [String] . ir names k ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// The index of the dyn callee named `name` in the scan's virt records,
// -1 when absent (the impls are at the same index in . ir vimpls).
@ rp_virt_index CapIR ir s name → i {
    : i n ( vec_len [String] . ir vcallee )
    : ~ i k 0
    ~ < k n {
        ? ( nc_is ( vec_at [String] . ir vcallee k ) name ) { ^ k } {}
        = k + k 1
    }
    ^ -1
}

// graph.json: the architecture map's data. Functions in the core IR's
// order; the manifest's own functions (coverage.functions) carry their
// span, status and capability classes, the rest are marked library;
// each function's direct callees with the call's line and library mark,
// a dyn call's callee and impls; the term's runs (the manifest's) and
// spawns (Program.lean's) as indices, with the index→name map the
// manifest gives. The spawn indices are the translator's thread-entry
// wrapper indices (tolean.nu's `def fn` wrappers): they are past the
// core-IR names, so they carry no name here — the report's map labels
// them as thread-entry wrappers (review of #3121).
@ rp_graph Json m CapIR ir s lean → String {
    : Json root ( json_obj_new )
    : String src ( mj_get_str m `program.source` )
    ( mj_str root `schema` `nurl-cert-graph/1` )
    ( mj_str root `program` ( string_data src ) )
    : Json fns ( json_arr_new )
    : i n ( vec_len [String] . ir names )
    : ~ i k 0
    ~ < k n {
        : String name ( string_clone ( vec_at [String] . ir names k ) )
        : String file ( string_clone ( vec_at [String] . ir files k ) )
        : String st ( rp_fn_status m ( string_data name ) )
        : Json fo ( json_obj_new )
        ( mj_int fo `index` k )
        ( mj_str fo `name` ( string_data name ) )
        ( mj_str fo `file` ( string_data file ) )
        ( mj_int fo `line` ( vec_at [i] . ir lines k ) )
        ( mj_set fo `library` ( json_bool == 0 ( string_len st ) ) )
        ? > ( string_len st ) 0 {
            ( mj_str fo `status` ( string_data st ) )
            ( mj_int fo `lines` ( rp_fn_lines m ( string_data name ) ) )
            ( mj_set fo `classes` ( mj_strs ( rp_fn_classes m ( string_data name ) ) ) )
        } {}
        : Json cas ( json_arr_new )
        ? < k ( vec_len [( Vec String )] . ir callees ) {
            : ( Vec String ) cs ( vec_clone [String] ( vec_at [( Vec String )] . ir callees k ) )
            : ( Vec i ) cl ( vec_clone [i] ( vec_at [( Vec i )] . ir clines k ) )
            : i nc ( vec_len [String] cs )
            : ~ i j 0
            ~ < j nc {
                : String cn ( string_clone ( vec_at [String] cs j ) )
                : Json co ( json_obj_new )
                ( mj_str co `name` ( string_data cn ) )
                ? < j ( vec_len [i] cl ) { ( mj_int co `line` ( vec_at [i] cl j ) ) } {}
                // `library` marks a callee that is not the program's own
                // code. A dyn dispatch name has no coverage row of its own,
                // but when its virt record resolves to an own impl the call
                // targets own code, so it is not a library call either
                // (review of #3121).
                : ~ b lib == 0 ( string_len ( rp_fn_status m ( string_data cn ) ) )
                ? lib {
                    : i vi ( rp_virt_index ir ( string_data cn ) )
                    ? >= vi 0 {
                        : ( Vec String ) im ( vec_at [( Vec String )] . ir vimpls vi )
                        : ~ i z 0
                        ~ < z ( vec_len [String] im ) {
                            : String inm ( string_clone ( vec_at [String] im z ) )
                            ? & >= ( rp_fn_index ir ( string_data inm ) ) 0 > ( string_len ( rp_fn_status m ( string_data inm ) ) ) 0 { = lib F } {}
                            = z + z 1
                        }
                    } {}
                } {}
                ( mj_set co `library` ( json_bool lib ) )
                ( json_arr_push cas co )
                = j + j 1
            }
        } {}
        ( mj_set fo `callees` cas )
        ( json_arr_push fns fo )
        = k + k 1
    }
    ( mj_set root `functions` fns )
    // the core IR's virt records: a dyn call's callee and its impls
    : Json virts ( json_arr_new )
    : i nv ( vec_len [String] . ir vcallee )
    : ~ i k 0
    ~ < k nv {
        : Json vo ( json_obj_new )
        : String vc ( string_clone ( vec_at [String] . ir vcallee k ) )
        ( mj_str vo `callee` ( string_data vc ) )
        ( mj_set vo `impls` ( mj_strs ( vec_clone [String] ( vec_at [( Vec String )] . ir vimpls k ) ) ) )
        ( json_arr_push virts vo )
        = k + k 1
    }
    ( mj_set root `virts` virts )
    ?? ( json_get m `capabilities.runs` ) {
        T r → {
            : Json ra ( json_arr_new )
            : i nr ( json_arr_len r )
            : ~ i k 0
            ~ < k nr {
                ?? ( json_arr_get r k ) {
                    T v → ( json_arr_push ra ( json_int ( json_as_int v ) ) )
                    F → {}
                }
                = k + k 1
            }
            ( mj_set root `runs` ra )
        }
        F → {}
    }
    ?? ( json_get m `capabilities.functions` ) {
        T arr → {
            : Json terms ( json_obj_new )
            : i nr ( json_arr_len arr )
            : ~ i k 0
            ~ < k nr {
                ?? ( json_arr_get arr k ) {
                    T row → {
                        : String nm ?? ( json_obj_get row `name` ) { T v → ( string_from ( json_as_str v ) ) F → ( string_new ) }
                        : i iv ?? ( json_obj_get row `index` ) { T v → ( json_as_int v ) F → -1 }
                        ? >= iv 0 {
                            : String key ( string_new )
                            ( string_push_int key iv )
                            ( mj_str terms ( string_data key ) ( string_data nm ) )
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
            ( mj_set root `terms` terms )
        }
        F → {}
    }
    ( mj_set root `spawns` ( rp_ints ( rp_spawns lean ) ) )
    ^ ( json_stringify root )
}

// One call edge in the Mermaid map: `nk -->|line| nt`, the line label
// when the call's line is known.
@ rp_medge String o i k ( Vec i ) cl i j i t → v {
    ( string_push_str o `n` )
    ( string_push_int o k )
    ? < j ( vec_len [i] cl ) {
        ( string_push_str o ` -->|` )
        ( string_push_int o ( vec_at [i] cl j ) )
        ( string_push_str o `| n` )
    } {
        ( string_push_str o ` --> n` )
    }
    ( string_push_int o t )
    ( string_push_str o `\n` )
}

// The architecture map as a Mermaid flowchart for report.md (GitHub
// renders it): one subgraph per file of the program's own functions,
// each own function a node marked with its status, span and capability
// classes, call edges between own functions labelled with the call's
// line. A dyn call's edges go to its own impls (the callee is the
// dispatch, not a function of the program). Calls to library or
// foreign functions are counted in a note after the fence, not drawn
// (R3: statuses are text, never colour).
@ rp_mermaid Json m CapIR ir b fi → String {
    : String o ( string_new )
    ( string_push_char o 96 )
    ( string_push_char o 96 )
    ( string_push_char o 96 )
    ( string_push_str o `mermaid\nflowchart LR\n` )
    : i n ( vec_len [String] . ir names )
    // the own functions' files, in first-appearance order
    : ( Vec String ) files ( vec_new [String] )
    : ~ i k 0
    ~ < k n {
        ? > ( string_len ( rp_fn_status m ( string_data ( vec_at [String] . ir names k ) ) ) ) 0 {
            : String f ( string_clone ( vec_at [String] . ir files k ) )
            : ~ b seen F
            : ~ i j 0
            ~ < j ( vec_len [String] files ) {
                ? ( nc_is ( vec_at [String] files j ) ( string_data f ) ) { = seen T } {}
                = j + j 1
            }
            ? ! seen { ( vec_push [String] files f ) } {}
        } {}
        = k + k 1
    }
    : ~ i fi2 0
    ~ < fi2 ( vec_len [String] files ) {
        : String f ( string_clone ( vec_at [String] files fi2 ) )
        ( string_push_str o `subgraph s` )
        ( string_push_int o fi2 )
        ( string_push_str o `["` )
        ( string_push_str o ( string_data ( rp_mlabel f ) ) )
        ( string_push_str o `"]\n` )
        : ~ i k 0
        ~ < k n {
            : String name ( string_clone ( vec_at [String] . ir names k ) )
            ? & ( nc_is ( vec_at [String] . ir files k ) ( string_data f ) ) > ( string_len ( rp_fn_status m ( string_data name ) ) ) 0 {
                ( string_push_str o `n` )
                ( string_push_int o k )
                ( string_push_str o `["` )
                ( string_push_str o ( string_data ( rp_mlabel name ) ) )
                ( string_push_str o `<br/>` )
                : String st ( rp_fn_status m ( string_data name ) )
                ( string_push_str o ( string_data ( rp_mlabel st ) ) )
                ( string_push_str o ` · ` )
                ( string_push_int o ( rp_fn_lines m ( string_data name ) ) )
                ( string_push_str o ` lines` )
                : ( Vec String ) cls ( rp_fn_classes m ( string_data name ) )
                ? > ( vec_len [String] cls ) 0 {
                    ( string_push_str o `<br/>` )
                    : ~ i j 0
                    ~ < j ( vec_len [String] cls ) {
                        ? > j 0 { ( string_push_str o `, ` ) } {}
                        : String cl ( string_clone ( vec_at [String] cls j ) )
                        ( string_push_str o ( string_data ( rp_mlabel cl ) ) )
                        = j + j 1
                    }
                } {}
                ( string_push_str o `"]\n` )
            } {}
            = k + k 1
        }
        ( string_push_str o `end\n` )
        = fi2 + fi2 1
    }
    : ~ i ext 0
    : ~ i k 0
    ~ < k n {
        ? & > ( string_len ( rp_fn_status m ( string_data ( vec_at [String] . ir names k ) ) ) ) 0 < k ( vec_len [( Vec String )] . ir callees ) {
            : ( Vec String ) cs ( vec_clone [String] ( vec_at [( Vec String )] . ir callees k ) )
            : ( Vec i ) cl ( vec_clone [i] ( vec_at [( Vec i )] . ir clines k ) )
            : i nc ( vec_len [String] cs )
            : ~ i j 0
            ~ < j nc {
                : String cn ( string_clone ( vec_at [String] cs j ) )
                : i t ( rp_fn_index ir ( string_data cn ) )
                ? & >= t 0 > ( string_len ( rp_fn_status m ( string_data cn ) ) ) 0 {
                    ( rp_medge o k cl j t )
                } {
                    // Not an own function: a dyn call's callee is the
                    // dispatch and its impls the real targets, so draw
                    // the edges to the own impls and count only the
                    // rest as external (review of #3121).
                    : i vi ( rp_virt_index ir ( string_data cn ) )
                    ? >= vi 0 {
                        : ( Vec String ) im ( vec_at [( Vec String )] . ir vimpls vi )
                        ? == 0 ( vec_len [String] im ) {
                            = ext + ext 1
                        } {
                            : ~ i z 0
                            ~ < z ( vec_len [String] im ) {
                                : String inm ( string_clone ( vec_at [String] im z ) )
                                : i h ( rp_fn_index ir ( string_data inm ) )
                                ? & >= h 0 > ( string_len ( rp_fn_status m ( string_data inm ) ) ) 0 {
                                    ( rp_medge o k cl j h )
                                } {
                                    = ext + ext 1
                                }
                                = z + z 1
                            }
                        }
                    } {
                        = ext + ext 1
                    }
                }
                = j + j 1
            }
        } {}
        = k + k 1
    }
    ( string_push_char o 96 )
    ( string_push_char o 96 )
    ( string_push_char o 96 )
    ? > ext 0 {
        ( string_push_str o `\n\n` )
        ( string_push_int o ext )
        ( string_push_str o ( rp_t_ext_note fi ) )
        ( string_push_str o `\n` )
    } {}
    ^ o
}

// The Architecture map section (level 2): the Mermaid map and the spawn
// list when the bundle has Program.core, a not-claimed line when it
// does not.
@ rp_map_section Json m s core s lean b fi → String {
    : String o ( string_new )
    ( string_push_str o ( rp_t_map fi ) )
    ( string_push_str o `\n\n` )
    ? == 0 ( nurl_str_len core ) {
        ( string_push_str o ( rp_t_map_none fi ) )
        ( string_push_str o `\n\n` )
        ^ o
    } {}
    : CapIR ir ( cert_caps_scan core )
    : String mm ( rp_mermaid m ir fi )
    ( string_push_str o ( string_data mm ) )
    : ( Vec i ) sp ( rp_spawns lean )
    ? > ( vec_len [i] sp ) 0 {
        ( string_push_str o `\n` )
        ( string_push_str o ( rp_t_spawns fi ) )
        : ~ i k 0
        ~ < k ( vec_len [i] sp ) {
            ? > k 0 { ( string_push_str o `, ` ) } {}
            ( string_push_int o ( vec_at [i] sp k ) )
            = k + k 1
        }
        ( string_push_str o `\n` )
    } {}
    ( string_push_str o `\n` )
    ^ o
}
