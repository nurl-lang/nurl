// stdlib/ext/mcp_stdio.nu — MCP (Model Context Protocol) client over
// stdio. Many MCP servers (filesystem, git, Postgres, …) ship as
// command-line programs that speak newline-delimited JSON-RPC on
// stdin/stdout — this module spawns one as a child process and drives
// it through `tools/list`, `tools/call`, etc. Symmetric counterpart to
// `mcp_client.nu` (HTTP transport) so a NURL host can consume any MCP
// server regardless of how it was packaged.
//
// Layered on:
//
//   stdlib/std/process.nu  → process_spawn / proc_read_line / proc_write_line
//   stdlib/ext/json.nu     → json_stringify / json_parse / json_obj_get/set
//
// Wire format — one request per line, one response per line. The MCP
// stdio spec (`MCP §3.1 — stdio transport`) requires:
//   * each JSON-RPC message followed by a single '\n'
//   * no embedded newlines in the message itself
//   * stderr is for diagnostics, NOT JSON-RPC traffic
// `json_stringify` already escapes embedded '\n' as `\n`, so writing
// `( json_stringify req ) + '\n'` is conformant.
//
// API:
//
//   ( mcp_stdio_spawn s cmd ( Vec s ) args )       → ! McpStdioClient McpStdioErr
//   ( mcp_stdio_spawn0 s cmd )                     → ! McpStdioClient McpStdioErr
//   ( mcp_stdio_spawn1 s cmd s a0 )                → ! McpStdioClient McpStdioErr
//   ( mcp_stdio_spawn2 s cmd s a0 s a1 )           → ! McpStdioClient McpStdioErr
//
//   ( mcp_stdio_call McpStdioClient c s method ? Json params i timeout_ms )
//                                                  → ! Json McpStdioErr
//
//   ( mcp_stdio_initialize  McpStdioClient c s name s ver ) → ! Json McpStdioErr
//                                    the legacy handshake, ending with the
//                                    client's notifications/initialized
//   ( mcp_stdio_notify McpStdioClient c s method ? Json params ) → i
//                                    a notification (no reply); < 0 on failure
//   ( mcp_stdio_ping        McpStdioClient c )              → ! Json McpStdioErr
//   ( mcp_stdio_tools_list  McpStdioClient c )              → ! ( Vec Json ) McpStdioErr
//   ( mcp_stdio_tools_call  McpStdioClient c s name Json args )
//                                                  → ! Json McpStdioErr
//   ( mcp_stdio_prompts_list   McpStdioClient c )  → ! ( Vec Json ) McpStdioErr
//   ( mcp_stdio_resources_list McpStdioClient c )  → ! ( Vec Json ) McpStdioErr
//                                    the *_list calls follow nextCursor over
//                                    every page, and answer McpStdioRpc when
//                                    the server's reply is a JSON-RPC error
//
//   ( mcp_stdio_response_is_error      Json r ) → b
//   ( mcp_stdio_response_error_code    Json r ) → i
//   ( mcp_stdio_response_error_message Json r ) → s
//
//   ( mcp_stdio_free McpStdioClient c )            → v    early release (optional)
//   ( mcp_stdio_err_name McpStdioErr e )           → s
//
// Memory model — single-owner, LLM-friendly:
//
//   * `mcp_stdio_spawn` returns an OWNED McpStdioClient that wraps the
//     child handle (a ProcChild): when its last owner goes, the server
//     is shut down and reaped (stdin/stdout closed, SIGTERM then SIGKILL
//     fallback) — nothing to free by hand. Every copy of the client
//     talks to the same server.
//   * `params` / `args` Json values are CONSUMED by the call.
//   * `mcp_stdio_call` returns the full JSON-RPC response on success;
//     server-reported `error` envelopes ARE the Ok arm — distinguish
//     via `mcp_stdio_response_is_error`. McpStdioErr covers transport,
//     framing, JSON-shape, and timeout failures.
//   * Per-call timeout is in MILLISECONDS; <= 0 means block forever.
//     The convenience wrappers default to 30 seconds.

$ `stdlib/std/process.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/atomic.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

// ── McpStdioClient ──────────────────────────────────────────────────

: McpStdioClient {
    ProcChild child
    i default_timeout_ms
    Atomic seq  // the next request id: one sequence for every copy of the client
}

// ── McpStdioErr ─────────────────────────────────────────────────────

: | McpStdioErr {
    McpStdioSpawn  // child failed to start (cmd missing, fork/exec err)
    McpStdioIo  // pipe write/read failure mid-conversation
    McpStdioTimeout  // no response inside the call's deadline
    McpStdioEof  // child closed its stdout (server crash / clean exit)
    McpStdioJson  // server replied with non-JSON / malformed JSON
    McpStdioProtocol  // missing jsonrpc/id/result/error envelope fields
    McpStdioRpc  // the server answered with a JSON-RPC error (a *_list call)
    McpStdioOther
}

@ mcp_stdio_err_name McpStdioErr e → s {
    ^ ?? e {
        McpStdioSpawn → `McpStdioSpawn`
        McpStdioIo → `McpStdioIo`
        McpStdioTimeout → `McpStdioTimeout`
        McpStdioEof → `McpStdioEof`
        McpStdioJson → `McpStdioJson`
        McpStdioProtocol → `McpStdioProtocol`
        McpStdioRpc → `McpStdioRpc`
        McpStdioOther → `McpStdioOther`
    }
}

@ __mcp_stdio_proc_to_err ProcessErr pe → McpStdioErr {
    ^ ?? pe {
        ProcessNotFound → @ McpStdioErr { McpStdioSpawn }
        ProcessExecFailed → @ McpStdioErr { McpStdioSpawn }
        ProcessIo → @ McpStdioErr { McpStdioIo }
        ProcessOther → @ McpStdioErr { McpStdioOther }
    }
}

// ── Spawn ───────────────────────────────────────────────────────────

@ mcp_stdio_spawn s cmd ( Vec s ) args → !McpStdioClient McpStdioErr {
    : !ProcChild ProcessErr res ( process_spawn cmd args )
    ?? res {
        T child → {
            : McpStdioClient cli @ McpStdioClient { child 30000 ( atomic_new 1 ) }
            ^ @ !McpStdioClient McpStdioErr { T cli }
        }
        F pe → {
            : McpStdioErr me ( __mcp_stdio_proc_to_err pe )
            ^ @ !McpStdioClient McpStdioErr { F me }
        }
    }
}

@ mcp_stdio_spawn0 s cmd → !McpStdioClient McpStdioErr {
    : ( Vec s ) av ( vec_new [s] )
    : !McpStdioClient McpStdioErr r ( mcp_stdio_spawn cmd av )
    ^ r
}

@ mcp_stdio_spawn1 s cmd s a0 → !McpStdioClient McpStdioErr {
    : ( Vec s ) av ( vec_with_cap [s] 1 )
    ( vec_push [s] av a0 )
    : !McpStdioClient McpStdioErr r ( mcp_stdio_spawn cmd av )
    ^ r
}

@ mcp_stdio_spawn2 s cmd s a0 s a1 → !McpStdioClient McpStdioErr {
    : ( Vec s ) av ( vec_with_cap [s] 2 )
    ( vec_push [s] av a0 )
    ( vec_push [s] av a1 )
    : !McpStdioClient McpStdioErr r ( mcp_stdio_spawn cmd av )
    ^ r
}

// Let go of `c` now rather than at the end of its owner's scope.
@ mcp_stdio_free sink McpStdioClient c → v {}

// ── Envelope construction ───────────────────────────────────────────

@ __mcp_stdio_envelope i id s method ? Json params → Json {
    : Json out ( json_obj_new )
    ( json_obj_set out `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set out `id` ( json_int id ) )
    ( json_obj_set out `method` ( json_str_lit method ) )
    ?? params {
        T p → ( json_obj_set out `params` p )
        F _ → {}
    }
    ^ out
}

// ── Single round-trip ───────────────────────────────────────────────

@ mcp_stdio_call McpStdioClient c s method ? Json params i timeout_ms → !Json McpStdioErr {
    // The JSON-RPC id: the client's own sequence, shared by every copy of
    // it, so no id repeats within the session (MCP 2025-06-18) however
    // close together two calls are.
    : i id ( atomic_add . c seq 1 )
    : i to ? > timeout_ms 0 timeout_ms . c default_timeout_ms

    // Build & write the request line.
    : Json req ( __mcp_stdio_envelope id method params )
    : String body ( json_stringify req )
    : i wn ( proc_write_line . c child ( string_data body ) )
    ? < wn 0 {
        // A failed write almost always means the child exited and
        // closed its stdin read-end (EPIPE). Disambiguate: if its
        // stdout is also at EOF the server is simply gone (McpStdioEof,
        // same as a write that lands then reads EOF); otherwise it is a
        // genuine transient pipe fault (McpStdioIo).
        //
        // proc_eof's flag is set lazily — it goes true only once a
        // `read(2)` has observed zero bytes. At write-fail time we have
        // not read from the child's stdout yet, so the flag is still
        // false even when the child has actually died. Force an EOF
        // observation here by attempting a short read probe: if the
        // child is gone the kernel returns 0 immediately (POLLHUP +
        // read → 0), the eof flag flips to true, and we land on
        // McpStdioEof. A genuinely-alive-but-broken-stdin pipe (the
        // McpStdioIo case proper) returns EAGAIN inside the timeout
        // window and the flag stays false.
        //
        // Why this used to flake: `false` exits before our write
        // arrives at the kernel ~50% of runs. The write-succeeded
        // path always read EOF and reported McpStdioEof; the write-
        // failed path skipped the EOF probe and reported McpStdioIo.
        // Probing here collapses both into McpStdioEof for dead
        // servers, which is what callers actually want.
        : ?String drop ( proc_read_line . c child 50 )
        ?? drop {
            T s → {}
            F _ → {}
        }
        ? ( proc_eof . c child ) {
            ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioEof } }
        } {
            ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioIo } }
        }
    } {}

    // Read response lines until we find one whose `id` matches our request.
    // MCP servers may interleave server→client notifications (no `id`
    // field) or unrelated notifications — skip those without erroring.
    // Practical loop bound: 64 frames per call. Most servers reply directly.
    : ~ i tries 64
    ~ > tries 0 {
        = tries - tries 1
        : ?String line_o ( proc_read_line . c child to )
        ?? line_o {
            T line → {
                : !Json JsonError pj ( json_parse ( string_data line ) )
                ?? pj {
                    T j → {
                        // Match on id field. Only return when ids align so we
                        // don't surface a stale notification for the wrong call.
                        : ?Json idj ( json_obj_get j `id` )
                        ?? idj {
                            T idjv → {
                                : ?i idn ( json_num_as_i idjv )
                                ?? idn {
                                    T n → {
                                        ? == n id {
                                            ^ @ !Json McpStdioErr { T j }
                                        } {
                                            // Different id — skip and keep reading.
                                        }
                                    }
                                    F _ → {}
                                }
                            }
                            F _ → {
                                // No id ⇒ server-initiated notification. Drop it.
                            }
                        }
                    }
                    F _ → {
                        // Malformed line. Surface as a JSON error rather than try
                        // to recover — MCP servers must emit one valid JSON object
                        // per line.
                        ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioJson } }
                    }
                }
            }
            F _ → {
                // None ⇒ either timeout or EOF on stdout. proc_eof tells us which.
                ? ( proc_eof . c child ) {
                    ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioEof } }
                } {
                    ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioTimeout } }
                }
            }
        }
    }
    ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioProtocol } }
}

// ── Convenience wrappers ────────────────────────────────────────────

@ mcp_stdio_initialize McpStdioClient c s client_name s client_version → !Json McpStdioErr {
    : Json caps ( json_obj_new )
    : Json info ( json_obj_new )
    ( json_obj_set info `name` ( json_str_lit client_name ) )
    ( json_obj_set info `version` ( json_str_lit client_version ) )
    : Json params ( json_obj_new )
    // Handshake-era revision — `initialize` IS the legacy path; the
    // modern (2026-07-28) revision has no handshake, see
    // mcp_stdio_discover.
    ( json_obj_set params `protocolVersion` ( json_str_lit ( mcp_protocol_version_initialize ) ) )
    ( json_obj_set params `capabilities` caps )
    ( json_obj_set params `clientInfo` info )
    : !Json McpStdioErr r ( mcp_stdio_call c `initialize` @ ?Json { T params } 0 )
    // The handshake ends with the client's `notifications/initialized`
    // (MCP basic/lifecycle): a server may refuse every request until it
    // has seen it (the Python SDK does).
    ?? r {
        T resp → {
            ? ( json_obj_has resp `error` ) {} {
                ? < ( proc_write_line . c child `{"jsonrpc":"2.0","method":"notifications/initialized"}` ) 0 {
                    ^ @ !Json McpStdioErr { F @ McpStdioErr { McpStdioIo } }
                } {}
            }
        }
        F _ → {}
    }
    ^ r
}

// Send a notification — a message with no `id`, which no reply answers.
// Returns the bytes written, or < 0 when the write failed.
@ mcp_stdio_notify McpStdioClient c s method ? Json params → i {
    : Json out ( json_obj_new )
    ( json_obj_set out `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set out `method` ( json_str_lit method ) )
    ?? params {
        T p → ( json_obj_set out `params` p )
        F _ → {}
    }
    : String body ( json_stringify out )
    ^ ( proc_write_line . c child ( string_data body ) )
}

// server/discover (2026-07-28) — ALSO the stdio backward-compat probe:
// a dual-era client SHOULD send this first; a DiscoverResult (or a
// recognized modern error like -32022) identifies a modern server,
// anything else (e.g. -32601 method not found) identifies a legacy
// server → fall back to mcp_stdio_initialize.
@ mcp_stdio_discover McpStdioClient c s client_name s client_version → !Json McpStdioErr {
    : Json params ( json_obj_new )
    ( json_obj_set params `_meta` ( mcp_client_meta client_name client_version ) )
    ^ ( mcp_stdio_call c `server/discover` @ ?Json { T params } 0 )
}

@ mcp_stdio_ping McpStdioClient c → !Json McpStdioErr {
    ^ ( mcp_stdio_call c `ping` @ ?Json { F } 0 )
}

// The entries of `result.<field>` in `r`, appended to `out`.
@ __mcp_stdio_extract_into Json r s field ( Vec Json ) out → v {
    ?? ( json_obj_get r `result` ) {
        T res → {
            ?? ( json_obj_get res field ) {
                T arr → {
                    ( json_arr_each arr \ Json el → v {
                        ( vec_push [Json] out ( json_clone el ) )
                    } )
                }
                F _ → {}
            }
        }
        F _ → {}
    }
}

// `result.nextCursor` of `r`: `` when there is no further page.
@ __mcp_stdio_next_cursor Json r → String {
    ?? ( json_obj_get r `result` ) {
        T res → {
            ?? ( json_obj_get res `nextCursor` ) {
                T v → { ? ( json_is_str v ) { ^ ( string_from ( json_str_data v ) ) } {} }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ ( string_new )
}

// Every entry of a paginated *_list call: each reply's `nextCursor` is
// sent back as `cursor` for the next page, until a reply gives none. A
// server that hands back the cursor it was sent, or pages past 10 000,
// is not asked for ever: the call fails with McpStdioProtocol, since the
// list it gave is not the whole one.
@ __mcp_stdio_list McpStdioClient c s method s field → !( Vec Json ) McpStdioErr {
    : ( Vec Json ) all ( vec_new [Json] )
    : ~ String cursor ( string_new )
    : ~ i pages 0
    ~ < pages 10000 {
        : ~ ? Json params @ ?Json { F }
        ? > ( string_len cursor ) 0 {
            : Json p ( json_obj_new )
            ( json_obj_set p `cursor` ( json_str_lit ( string_data cursor ) ) )
            = params @ ?Json { T p }
        } {}
        ?? ( mcp_stdio_call c method params 0 ) {
            T resp → {
                ? ( mcp_stdio_response_is_error resp ) { ^ @ !( Vec Json ) McpStdioErr { F @ McpStdioErr { McpStdioRpc } } } {}
                ( __mcp_stdio_extract_into resp field all )
                : String next ( __mcp_stdio_next_cursor resp )
                ? == ( string_len next ) 0 { ^ @ !( Vec Json ) McpStdioErr { T all } } {}
                ? ( string_eq next cursor ) { ^ @ !( Vec Json ) McpStdioErr { F @ McpStdioErr { McpStdioProtocol } } } {}
                = cursor next
            }
            F e → { ^ @ !( Vec Json ) McpStdioErr { F e } }
        }
        = pages + pages 1
    }
    ^ @ !( Vec Json ) McpStdioErr { F @ McpStdioErr { McpStdioProtocol } }
}

@ mcp_stdio_tools_list McpStdioClient c → !( Vec Json ) McpStdioErr { ^ ( __mcp_stdio_list c `tools/list` `tools` ) }

@ mcp_stdio_prompts_list McpStdioClient c → !( Vec Json ) McpStdioErr { ^ ( __mcp_stdio_list c `prompts/list` `prompts` ) }

@ mcp_stdio_resources_list McpStdioClient c → !( Vec Json ) McpStdioErr { ^ ( __mcp_stdio_list c `resources/list` `resources` ) }

@ mcp_stdio_tools_call McpStdioClient c s name Json args → !Json McpStdioErr {
    : Json params ( json_obj_new )
    ( json_obj_set params `name` ( json_str_lit name ) )
    ( json_obj_set params `arguments` args )
    ^ ( mcp_stdio_call c `tools/call` @ ?Json { T params } 0 )
}

// ── Response inspection ─────────────────────────────────────────────

@ mcp_stdio_response_is_error Json r → b {
    : ?Json e ( json_obj_get r `error` )
    ?? e {
        T _ → ^ T
        F _ → ^ F
    }
}

@ mcp_stdio_response_error_code Json r → i {
    : ?Json e ( json_obj_get r `error` )
    ?? e {
        T err → {
            : ?Json codeo ( json_obj_get err `code` )
            ?? codeo {
                T j → {
                    : ?i n ( json_num_as_i j )
                    ?? n {
                        T x → { ^ x }
                        F _ → { ^ 0 }
                    }
                }
                F _ → { ^ 0 }
            }
        }
        F _ → { ^ 0 }
    }
    ^ 0
}

@ mcp_stdio_response_error_message Json r → s {
    : ?Json e ( json_obj_get r `error` )
    ?? e {
        T err → {
            : ?Json m ( json_obj_get err `message` )
            ?? m {
                T j → ^ ( json_str_data j )
                F _ → ^ ``
            }
        }
        F _ → ^ ``
    }
    ^ ``
}
