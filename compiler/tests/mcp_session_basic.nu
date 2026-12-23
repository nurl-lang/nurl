// Regression: stdlib/ext/mcp_session.nu — stateful MCP session store,
// outbound notification queue, and server→client (reverse) RPC
// correlation for sampling/createMessage. Pure in-memory; no sockets.
// Returns the failure count.

$ `stdlib/ext/mcp_session.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/mcp.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`

@ main → i {
    : ~ i fails 0

    : McpSessionStore store ( mcp_session_store_new )
    ? != ( mcp_session_count store ) 0 { ( nurl_print `  FAIL count0\n` ) = fails + fails 1 } {}

    : String id ( mcp_session_create store )
    : s sid ( string_data id )
    ? != ( mcp_session_count store ) 1 { ( nurl_print `  FAIL count1\n` ) = fails + fails 1 } {}
    ? ! ( mcp_session_valid store sid ) { ( nurl_print `  FAIL valid\n` ) = fails + fails 1 } {}
    ? ( mcp_session_valid store `bogus` ) { ( nurl_print `  FAIL valid-bogus\n` ) = fails + fails 1 } {}
    // 32 hex chars of session id
    ? != ( nurl_str_len sid ) 32 { ( nurl_print `  FAIL id-len\n` ) = fails + fails 1 } {}
    ? ! ( mcp_session_touch store sid 12345 ) { ( nurl_print `  FAIL touch\n` ) = fails + fails 1 } {}

    // ── Outbound notification queue ──
    ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_str_lit `hi` ) ) )
    ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_str_lit `bye` ) ) )
    : ( Vec Json ) q1 ( mcp_session_drain_notify store sid )
    ? != ( vec_len [Json] q1 ) 2 { ( nurl_print `  FAIL drain2\n` ) = fails + fails 1 } {}
    ( vec_free [Json] q1 )
    // Drain again → empty (queue cleared).
    : ( Vec Json ) q2 ( mcp_session_drain_notify store sid )
    ? != ( vec_len [Json] q2 ) 0 { ( nurl_print `  FAIL drain-empty\n` ) = fails + fails 1 } {}
    ( vec_free [Json] q2 )

    // ── Reverse RPC: sampling/createMessage ──
    : ( Vec Json ) msgs ( vec_new [Json] )
    ( vec_push [Json] msgs ( mcp_sampling_message `user` `What is 2+2?` ) )
    : i rpc_id ( mcp_session_request_sampling store sid msgs `Be terse.` 64 )
    ? != rpc_id 1 { ( nurl_print `  FAIL rpc-id\n` ) = fails + fails 1 } {}
    ? ! ( mcp_session_is_pending store sid rpc_id ) { ( nurl_print `  FAIL pending\n` ) = fails + fails 1 } {}

    // The request must be queued for the client; inspect method + id.
    : ( Vec Json ) outq ( mcp_session_drain_notify store sid )
    ? != ( vec_len [Json] outq ) 1 { ( nurl_print `  FAIL rpc-queued\n` ) = fails + fails 1 } {}
    : ?Json reqo ( vec_get [Json] outq 0 )
    ?? reqo {
        T req → {
            : ?Json mo ( json_obj_get req `method` )
            ?? mo { T mj → { ? != 1 ( nurl_str_eq ( json_str_data mj ) `sampling/createMessage` ) { ( nurl_print `  FAIL rpc-method\n` ) = fails + fails 1 } {} } F → { ( nurl_print `  FAIL no-method\n` ) = fails + fails 1 } }
            : ?Json io ( json_obj_get req `id` )
            ?? io { T ij → { ? != ( json_as_int ij ) 1 { ( nurl_print `  FAIL rpc-reqid\n` ) = fails + fails 1 } {} } F → {} }
        }
        F → {}
    }
    ( vec_free [Json] outq )

    // Take before resolve → None.
    ?? ( mcp_session_take_result store sid rpc_id ) { T j → { ( nurl_print `  FAIL early-result\n` ) ( json_free j ) = fails + fails 1 } F → {} }

    // Client posts back the response → resolve.
    : Json result ( json_obj_new )
    ( json_obj_set result `role` ( json_str_lit `assistant` ) )
    ( json_obj_set result `content` ( mcp_text_content `4` ) )
    : Json id_node ( json_int rpc_id )
    : Json response ( mcp_response_result id_node result )
    ( json_free id_node )
    ? ! ( mcp_session_resolve_rpc store sid response ) { ( nurl_print `  FAIL resolve\n` ) = fails + fails 1 } {}
    // Pending marker cleared.
    ? ( mcp_session_is_pending store sid rpc_id ) { ( nurl_print `  FAIL still-pending\n` ) = fails + fails 1 } {}

    // Caller collects the result.
    ?? ( mcp_session_take_result store sid rpc_id ) {
        T j → {
            : ?Json ro ( json_obj_get j `result` )
            ? ?? ro { T _ → F F → T } { ( nurl_print `  FAIL result-shape\n` ) = fails + fails 1 } {}
            ( json_free j )
        }
        F → { ( nurl_print `  FAIL no-result\n` ) = fails + fails 1 }
    }
    // Taken once → gone.
    ?? ( mcp_session_take_result store sid rpc_id ) { T j → { ( nurl_print `  FAIL double-take\n` ) ( json_free j ) = fails + fails 1 } F → {} }

    // ── SSE frame format ──
    : Json sse_data ( json_str_lit `ok` )
    : String frame ( mcp_sse_frame `message` sse_data )
    ( json_free sse_data )  // mcp_sse_frame borrows its data
    ? ! ( string_starts_with frame `event: message\r\ndata: ` ) { ( nurl_print `  FAIL sse-prefix\n` ) = fails + fails 1 } {}
    ? ! ( string_ends_with frame `\r\n\r\n` ) { ( nurl_print `  FAIL sse-suffix\n` ) = fails + fails 1 } {}
    ( string_free frame )

    // ── Id-tagged SSE frame ──
    : Json sse_data2 ( json_str_lit `ok` )
    : String frame2 ( mcp_sse_frame_id 7 `message` sse_data2 )
    ( json_free sse_data2 )
    ? ! ( string_starts_with frame2 `id: 7\r\nevent: message\r\ndata: ` ) { ( nurl_print `  FAIL sse-id-prefix\n` ) = fails + fails 1 } {}
    ? ! ( string_ends_with frame2 `\r\n\r\n` ) { ( nurl_print `  FAIL sse-id-suffix\n` ) = fails + fails 1 } {}
    ( string_free frame2 )

    // ── Event ids + replay backlog ──
    ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_str_lit `e1` ) ) )
    ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_str_lit `e2` ) ) )
    : ( Vec String ) fr1 ( mcp_session_drain_frames store sid )
    ? != ( vec_len [String] fr1 ) 2 { ( nurl_print `  FAIL frames2\n` ) = fails + fails 1 } {}
    ?? ( vec_get [String] fr1 0 ) {
        T f → { ? ! ( string_starts_with f `id: 1\r\nevent: message\r\ndata: ` ) { ( nurl_print `  FAIL frame-id1\n` ) = fails + fails 1 } {} }
        F → { ( nurl_print `  FAIL frame0-missing\n` ) = fails + fails 1 }
    }
    ?? ( vec_get [String] fr1 1 ) {
        T f → { ? ! ( string_starts_with f `id: 2\r\n` ) { ( nurl_print `  FAIL frame-id2\n` ) = fails + fails 1 } {} }
        F → { ( nurl_print `  FAIL frame1-missing\n` ) = fails + fails 1 }
    }
    ( vec_free [String] fr1 )
    // Drained events moved into the backlog: replay from 0 → both.
    : ( Vec String ) rp0 ( mcp_session_replay store sid 0 )
    ? != ( vec_len [String] rp0 ) 2 { ( nurl_print `  FAIL replay-all\n` ) = fails + fails 1 } {}
    ( vec_free [String] rp0 )
    // Replay from 1 → only event 2.
    : ( Vec String ) rp1 ( mcp_session_replay store sid 1 )
    ? != ( vec_len [String] rp1 ) 1 { ( nurl_print `  FAIL replay-tail\n` ) = fails + fails 1 } {}
    ?? ( vec_get [String] rp1 0 ) {
        T f → { ? ! ( string_starts_with f `id: 2\r\n` ) { ( nurl_print `  FAIL replay-tail-id\n` ) = fails + fails 1 } {} }
        F → { ( nurl_print `  FAIL replay-tail-missing\n` ) = fails + fails 1 }
    }
    ( vec_free [String] rp1 )
    // Replay when current → empty; unknown session → empty.
    : ( Vec String ) rp2 ( mcp_session_replay store sid 2 )
    ? != ( vec_len [String] rp2 ) 0 { ( nurl_print `  FAIL replay-current\n` ) = fails + fails 1 } {}
    ( vec_free [String] rp2 )
    : ( Vec String ) rpx ( mcp_session_replay store `bogus` 0 )
    ? != ( vec_len [String] rpx ) 0 { ( nurl_print `  FAIL replay-unknown\n` ) = fails + fails 1 } {}
    ( vec_free [String] rpx )
    // Backlog is bounded at mcp_session_backlog_cap (64): after 70 more
    // events (ids 3..72), replay-from-0 best-effort returns only the
    // retained window — 64 frames, the oldest being id 9.
    : ~ i pi 0
    ~ < pi 70 {
        ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_str_lit `x` ) ) )
        = pi + pi 1
    }
    : ( Vec String ) frB ( mcp_session_drain_frames store sid )
    ? != ( vec_len [String] frB ) 70 { ( nurl_print `  FAIL frames70\n` ) = fails + fails 1 } {}
    ( vec_free [String] frB )
    : ( Vec String ) rpB ( mcp_session_replay store sid 0 )
    ? != ( vec_len [String] rpB ) ( mcp_session_backlog_cap ) { ( nurl_print `  FAIL backlog-cap\n` ) = fails + fails 1 } {}
    ?? ( vec_get [String] rpB 0 ) {
        T f → { ? ! ( string_starts_with f `id: 9\r\n` ) { ( nurl_print `  FAIL backlog-evict\n` ) = fails + fails 1 } {} }
        F → { ( nurl_print `  FAIL backlog-first-missing\n` ) = fails + fails 1 }
    }
    ( vec_free [String] rpB )

    // ── Resource subscriptions + change notifications ──
    // A second session proves routing: only subscribers get the update.
    : String id2 ( mcp_session_create store )
    : s sid2 ( string_data id2 )
    ? ! ( mcp_session_subscribe store sid `file:///a.txt` ) { ( nurl_print `  FAIL sub\n` ) = fails + fails 1 } {}
    // duplicate subscribe is an idempotent no-op
    ? ! ( mcp_session_subscribe store sid `file:///a.txt` ) { ( nurl_print `  FAIL sub-dup\n` ) = fails + fails 1 } {}
    ? ! ( mcp_session_is_subscribed store sid `file:///a.txt` ) { ( nurl_print `  FAIL is-sub\n` ) = fails + fails 1 } {}
    ? ( mcp_session_is_subscribed store sid2 `file:///a.txt` ) { ( nurl_print `  FAIL is-sub-other\n` ) = fails + fails 1 } {}
    ? ( mcp_session_subscribe store `bogus` `file:///a.txt` ) { ( nurl_print `  FAIL sub-bogus\n` ) = fails + fails 1 } {}
    ? != ( mcp_session_notify_resource_updated store `file:///a.txt` ) 1 { ( nurl_print `  FAIL notify-count\n` ) = fails + fails 1 } {}
    // subscriber's queue carries the spec-shaped notification…
    : ( Vec String ) sfr ( mcp_session_drain_frames store sid )
    ? != ( vec_len [String] sfr ) 1 { ( nurl_print `  FAIL notify-drain\n` ) = fails + fails 1 } {}
    ?? ( vec_get [String] sfr 0 ) {
        T f → {
            ? < ( nurl_str_find ( string_data f ) `notifications/resources/updated` ) 0 { ( nurl_print `  FAIL notify-method\n` ) = fails + fails 1 } {}
            ? < ( nurl_str_find ( string_data f ) `file:///a.txt` ) 0 { ( nurl_print `  FAIL notify-uri\n` ) = fails + fails 1 } {}
        }
        F → { ( nurl_print `  FAIL notify-frame-missing\n` ) = fails + fails 1 }
    }
    ( vec_free [String] sfr )
    // …the non-subscriber's queue stays empty.
    : ( Vec String ) nfr ( mcp_session_drain_frames store sid2 )
    ? != ( vec_len [String] nfr ) 0 { ( nurl_print `  FAIL notify-other\n` ) = fails + fails 1 } {}
    ( vec_free [String] nfr )
    // unsubscribe stops delivery; unsubscribing a never-subscribed URI is F.
    ? ! ( mcp_session_unsubscribe store sid `file:///a.txt` ) { ( nurl_print `  FAIL unsub\n` ) = fails + fails 1 } {}
    ? ( mcp_session_unsubscribe store sid `file:///a.txt` ) { ( nurl_print `  FAIL unsub-twice\n` ) = fails + fails 1 } {}
    ? != ( mcp_session_notify_resource_updated store `file:///a.txt` ) 0 { ( nurl_print `  FAIL notify-after-unsub\n` ) = fails + fails 1 } {}
    ( mcp_session_delete store sid2 )
    ( string_free id2 )

    // ── A request that falls out of a full queue ──
    // Its caller gets an error; it waited for good, since the client never saw
    // the request and the session went on calling it pending.
    : ( Vec String ) _seen ( mcp_session_drain_frames store sid )
    : i lost ( mcp_session_begin_rpc store sid `roots/list` ( json_obj_new ) )
    : ~ i q 0
    ~ < q ( mcp_session_max_queued ) { ( mcp_session_push_notify store sid ( mcp_notification `notifications/message` ( json_obj_new ) ) ) = q + q 1 }
    ? ( mcp_session_is_pending store sid lost ) { ( nurl_print `  FAIL dropped-request-pending
` ) = fails + fails 1 } {}
    ?? ( mcp_session_take_result store sid lost ) {
        T r → { ?? ( json_obj_get r `error` ) { T _ → {} F → { ( nurl_print `  FAIL dropped-request-no-error
` ) = fails + fails 1 } } }
        F → { ( nurl_print `  FAIL dropped-request-no-answer
` ) = fails + fails 1 }
    }

    // ── Delete ──
    ? ! ( mcp_session_delete store sid ) { ( nurl_print `  FAIL delete\n` ) = fails + fails 1 } {}
    ? != ( mcp_session_count store ) 0 { ( nurl_print `  FAIL count-after-delete\n` ) = fails + fails 1 } {}
    ? ( mcp_session_valid store sid ) { ( nurl_print `  FAIL valid-after-delete\n` ) = fails + fails 1 } {}

    ( string_free id )
    ( mcp_session_store_free store )

    ? == fails 0 { ( nurl_print `mcp_session: all checks PASS\n` ) } {
        ( nurl_print `mcp_session: ` ) ( nurl_print ( nurl_str_int fails ) ) ( nurl_print ` FAILURES\n` )
    }
    ^ fails
}
