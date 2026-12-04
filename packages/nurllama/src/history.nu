// packages/nurllama/src/history.nu — the conversation store (nurldb).
//
// Every chat a web client has with a model is persisted, scoped to the
// client's cookie GUID, in a nurldb database: the directory
// $NURLLAMA_HOME/history. The server opens it once at startup
// (hist_open) and every request works through a Session of its own on
// the one shared Db; hist_close checkpoints it when the server stops.
// The Db holds the directory's lock while it is open, so a second
// nurllama server on the same NURLLAMA_HOME is refused at startup
// instead of writing the same files.
//
// nurldb has no AUTOINCREMENT: the ids come from counters this process
// keeps, read from the tables' largest id at open — the lock makes this
// process the only writer. Text reaches SQL as a literal with its quotes
// doubled (nurldb's only escape in a literal); a message of any length
// fits, its bytes kept on overflow pages when it is long.
//
//   ( hist_dir root )                         → String  the database directory
//   ( hist_open dir )                         → String  "" = open, else why not
//   ( hist_close )                            → v
//   ( hist_ensure_client guid now )           → b
//   ( hist_new_conversation guid model now )  → i   its id, -1 on error
//   ( hist_add_message conv role content now ) → b
//   ( hist_conversation_owner conv )          → String  ("" = none)
//   ( hist_list_conversations guid )          → Json  array
//   ( hist_get_messages conv )                → Json  array
//   ( hist_delete_conversation conv guid )    → b
//   ( hist_read_system guid )                 → !String String  the client's system prompt ("" = none)
//   ( hist_set_system guid text )             → b       ("" clears it)
//   ( hist_add_message_id conv role content now ) → i  the message's id, -1 on error
//   ( hist_branch conv upto guid now )        → i       a new conversation: the messages up to `upto`
//   ( hist_att_new guid name mime size file now ) → i  an upload not yet in a message
//   ( hist_att_get id )                       → ?HistAtt
//   ( hist_att_link ids guid conv msg )       → b       the uploads become the message's
//   ( hist_conv_files conv )                  → ( Vec String )  the files its attachments keep
//   ( hist_file_refs file )                   → i       the attachments that keep `file`
//   ( hist_open_p )                           → b       the database is open
//   ( hist_rem_open id head next drops )      → b       a remote session's first row (drops: the ones evicted)
//   ( hist_rem_head id head )                 → b       its state, replaced
//   ( hist_rem_events id evs n0 from head full ) → b    events n0.. added (full: all of them), those before `from` gone, the state
//   ( hist_rem_load )                         → ( Vec HistRem )  every one kept, by id, with its events
//   ( hist_rem_next )                         → i       the last session id ever given out (-1: not read)
//   ( hist_rem_gen )                          → i       the restart generation, bumped (-1: not written)
//   ( hist_rem_drop id )                      → b       a session and its events gone

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/time.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`
$ `deps/nurldb/src/nurldb.nu`

@ __hist_blank → ( Locked ? Db ) { ^ ( locked_new [? Db] @ ?Db { F } ) }

: ( Locked ? Db ) g_hist ( __hist_blank )  // the open database (F = none)

@ __hist_ids0 → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_hist_conv_id ( __hist_ids0 )  // the last conversation id given out

: ( Locked i ) g_hist_msg_id ( __hist_ids0 )  // the last message id given out

: ( Locked i ) g_hist_att_id ( __hist_ids0 )  // the last attachment id given out

: ( Locked i ) g_hist_rev_id ( __hist_ids0 )  // the last remote event row's id

@ hist_dir String root → String {
    ^ ( path_join ( string_data root ) `history` )
}

@ hist_now → i {
    ^ ( time_to_unix ( time_now ) )
}

// One more owner of the open database, or none.
@ __hist_db → ?Db {
    : ?Db cur ( locked_take [? Db] g_hist )
    : ~ ? Db out @ ?Db { F }
    ?? cur { T d → { = out @ ?Db { T ( Db_share d ) } } F → {} }
    ( locked_restore [? Db] g_hist cur )
    ^ out
}

// The next id of a counter.
@ __hist_next ( Locked i ) ids → i {
    : ~ i got 0
    ( locked_update [i] ids \ inout i last → v { = last + last 1 = got last } )
    ^ got
}

// `t` as an SQL literal: in quotes, each quote doubled.
@ __hist_lit s t → String {
    : String q ( string_from `'` )
    : ( Slice u ) b ( slice_of_str t )
    : ~ i k 0
    ~ < k ( slice_len [u] b ) {
        : i c ( slice_byte b k )
        ? == c 39 { ( string_push_str q `''` ) } { ( string_push_char q c ) }
        = k + k 1
    }
    ( string_push_char q 39 )
    ^ q
}

// Run one statement on `s`: its rows (none for a statement that returns
// none), or why it failed.
@ __hist_exec inout Session s String q → !( Vec ( Vec Value ) ) String {
    ?? ( session_exec s q ) {
        T r → { ^ @ !( Vec ( Vec Value ) ) String { T ( mem_dup . r rows ) } }
        F e → { ^ @ !( Vec ( Vec Value ) ) String { F e } }
    }
}

@ __hist_ok inout Session s String q → b {
    ^ ?? ( session_exec s q ) { T _ → T F _ → F }
}

// Column `col` of row `row`, as an INT (0 for anything else) and as text
// ("" for anything else).
@ __hist_int ( Vec ( Vec Value ) ) rows i row i col → i {
    ^ ?? ( vec_at [Value] ( vec_at [( Vec Value )] rows row ) col ) { VInt x → x _ → 0 }
}

@ __hist_text ( Vec ( Vec Value ) ) rows i row i col → String {
    ^ ?? ( vec_at [Value] ( vec_at [( Vec Value )] rows row ) col ) { VText x → ( string_clone x ) _ → ( string_new ) }
}

// Whether table `t` has an index named `name`.
@ __hist_has_index Db d s t s name → b {
    ?? ( db_table d ( string_from t ) ) {
        T ti → {
            ~ ix . ( ti_meta ti ) indexes {
                ? != 0 ( nurl_str_eq ( string_data . ix name ) name ) { ^ T } {}
            }
        }
        F → {}
    }
    ^ F
}

@ __hist_has_table Db d s t → b {
    ^ ?? ( db_table d ( string_from t ) ) { T _ → T F → F }
}

// Each table and index, made unless it is there: a crash between two of
// them leaves the rest for the next open.
@ __hist_schema Db d → String {
    : ~ Session s ( session_new d )
    : ~ String err ( string_new )
    ? ( __hist_has_table d `clients` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE clients (guid TEXT PRIMARY KEY, created_at INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_table d `conversations` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE conversations (id INT PRIMARY KEY, client_guid TEXT NOT NULL,
            model TEXT NOT NULL, title TEXT NOT NULL, created_at INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_index d `conversations` `idx_conv_client` ) {} {
        ?? ( session_exec s ( string_from `CREATE INDEX idx_conv_client ON conversations (client_guid)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_table d `messages` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE messages (id INT PRIMARY KEY, conversation_id INT NOT NULL,
            role TEXT NOT NULL, content TEXT NOT NULL, created_at INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_index d `messages` `idx_msg_conv` ) {} {
        ?? ( session_exec s ( string_from `CREATE INDEX idx_msg_conv ON messages (conversation_id)` ) ) { T _ → {} F e → { = err e } }
    }
    // (added in 0.29: an older history directory gains it on its next open)
    ? ( __hist_has_table d `client_settings` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE client_settings (guid TEXT PRIMARY KEY, system_prompt TEXT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    // (added in 0.30) a branch's parent and the message it branched after
    ? ( __hist_has_table d `conversation_branches` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE conversation_branches (id INT PRIMARY KEY, parent_id INT NOT NULL,
            from_message_id INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    // (added in 0.30) files sent with a message; `message_id` 0 = uploaded,
    // not yet sent. `file` names the bytes in $NURLLAMA_HOME/uploads — a
    // branch's copy of a message keeps the same file.
    ? ( __hist_has_table d `attachments` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE attachments (id INT PRIMARY KEY, client_guid TEXT NOT NULL,
            conversation_id INT NOT NULL, message_id INT NOT NULL, name TEXT NOT NULL, mime TEXT NOT NULL,
            size INT NOT NULL, file TEXT NOT NULL, created_at INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_index d `attachments` `idx_att_conv` ) {} {
        ?? ( session_exec s ( string_from `CREATE INDEX idx_att_conv ON attachments (conversation_id)` ) ) { T _ → {} F e → { = err e } }
    }
    // (added in 0.31) remote sessions (src/remote.nu) outlive a restart:
    // a session's state as one JSON text, its events a row each (`n`: the
    // event's number in the session, the oldest trimmed away), and the
    // last session id given out — never given out again
    ? ( __hist_has_table d `remote_sessions` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE remote_sessions (id INT PRIMARY KEY, head TEXT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_table d `remote_events` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE remote_events (id INT PRIMARY KEY, session_id INT NOT NULL, n INT NOT NULL, ev TEXT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_index d `remote_events` `idx_rev_sess` ) {} {
        ?? ( session_exec s ( string_from `CREATE INDEX idx_rev_sess ON remote_events (session_id)` ) ) { T _ → {} F e → { = err e } }
    }
    ? ( __hist_has_table d `remote_meta` ) {} {
        ?? ( session_exec s ( string_from `CREATE TABLE remote_meta (id INT PRIMARY KEY, next INT NOT NULL)` ) ) { T _ → {} F e → { = err e } }
    }
    ( session_close s )
    ^ err
}

// The largest id in `table` (0 when it is empty).
@ __hist_max_id Db d s table → i {
    : ~ Session s ( session_new d )
    : String q ( string_from `SELECT MAX(id) FROM ` )
    ( string_push_str q table )
    : ~ i m 0
    ?? ( __hist_exec s q ) {
        T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = m ( __hist_int rows 0 0 ) } {} }
        F _ → {}
    }
    ( session_close s )
    ^ m
}

// Open (or create) the database in `dir` for this process: "" when it is
// open, else why not — another nurllama has it open, say.
@ hist_open String dir → String {
    : DbOpts o @ DbOpts { 256 T }
    ?? ( db_open ( string_data dir ) o ) {
        F e → {
            : String m ( string_from `cannot open the conversation history (` )
            ( string_push_str m ( string_data dir ) )
            ( string_push_str m `): ` )
            ( string_push_str m ( string_data e ) )
            ^ m
        }
        T d → {
            : String err ( __hist_schema d )
            ? > ( string_len err ) 0 {
                ( db_close d )
                : String m ( string_from `cannot set up the conversation history: ` )
                ( string_push_str m ( string_data err ) )
                ^ m
            } {}
            ( locked_set [i] g_hist_conv_id ( __hist_max_id d `conversations` ) )
            ( locked_set [i] g_hist_msg_id ( __hist_max_id d `messages` ) )
            ( locked_set [i] g_hist_att_id ( __hist_max_id d `attachments` ) )
            ( locked_set [i] g_hist_rev_id ( __hist_max_id d `remote_events` ) )
            ( locked_set [? Db] g_hist @ ?Db { T d } )
        }
    }
    ^ ( string_new )
}

// Checkpoint and let go of the database (the server is stopping).
@ hist_close → v {
    ?? ( __hist_db ) { T d → { ( db_close d ) } F → {} }
    ( locked_set [? Db] g_hist @ ?Db { F } )
}

@ hist_ensure_client s guid i now → b {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT guid FROM clients WHERE guid = ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            : ~ b ok F
            ?? ( __hist_exec s q ) {
                T rows → {
                    ? > ( vec_len [( Vec Value )] rows ) 0 { = ok T } {
                        : String ins ( string_from `INSERT INTO clients VALUES (` )
                        ( string_push_str ins ( string_data ( __hist_lit guid ) ) )
                        ( string_push_str ins `, ` )
                        ( string_push_int ins now )
                        ( string_push_str ins `)` )
                        = ok ( __hist_ok s ins )
                    }
                }
                F _ → {}
            }
            ( session_close s )
            ^ ok
        }
        F → {}
    }
    ^ F
}

@ hist_new_conversation s guid s model i now → i {
    ?? ( __hist_db ) {
        T d → {
            : i id ( __hist_next g_hist_conv_id )
            : ~ Session s ( session_new d )
            : String q ( string_from `INSERT INTO conversations VALUES (` )
            ( string_push_int q id )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit model ) ) )
            ( string_push_str q `, '', ` )
            ( string_push_int q now )
            ( string_push_str q `)` )
            : b ok ( __hist_ok s q )
            ( session_close s )
            ^ ? ok id -1
        }
        F → {}
    }
    ^ -1
}

// The first 60 bytes of `content`, line breaks as spaces, and "…" when
// there was more: a conversation's title.
@ __hist_title s content → String {
    : ( Slice u ) cv ( slice_of_str content )
    : String title ( string_new )
    : i n ( slice_len [u] cv )
    : i take ? < n 60 n 60
    : ~ i k 0
    ~ < k take {
        : i c ( slice_byte cv k )
        ( string_push_char title ? | == c 10 == c 13 32 c )
        = k + k 1
    }
    ? > n 60 { ( string_push_str title `…` ) } {}
    ^ title
}

// The message, and — for the first user message of a conversation with
// no title yet — its opening as the title, so the sidebar has a label
// without a round trip. One transaction: both or neither.
@ hist_add_message i conv s role s content i now → b {
    ^ >= ( hist_add_message_id conv role content now ) 0
}

// hist_add_message, answering with the message's id (-1 on error).
@ hist_add_message_id i conv s role s content i now → i {
    ^ ( __hist_add_msg conv role content now ( vec_new [i] ) `` )
}

// A user's turn with the uploads `atts` of `guid`'s sent along (ids from
// hist_att_unsent): the message and the files' links in one transaction —
// both or neither. The message's id, -1 on error.
@ hist_add_user_turn i conv s content ( Vec i ) atts s guid i now → i {
    ^ ( __hist_add_msg conv `user` content now atts guid )
}

// Which of the uploads `ids` are `guid`'s and not yet sent, in order.
@ hist_att_unsent ( Vec i ) ids s guid → ( Vec i ) {
    : ~ ( Vec i ) out ( vec_new [i] )
    ? == 0 ( vec_len [i] ids ) { ^ out } {}
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : ~ String q ( string_from `SELECT id FROM attachments WHERE client_guid = ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            ( string_push_str q ` AND message_id = 0 AND id IN (` )
            ( __hist_push_ids q ids )
            ( string_push_str q `) ORDER BY id` )
            ?? ( __hist_exec s q ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        ( vec_push [i] out ( __hist_int rows k 0 ) )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            ( session_close s )
        }
        F → {}
    }
    ^ out
}

@ __hist_push_ids inout String q ( Vec i ) ids → v {
    : ~ i k 0
    ~ < k ( vec_len [i] ids ) {
        ? > k 0 { ( string_push_str q `, ` ) } {}
        ( string_push_int q ( vec_at [i] ids k ) )
        = k + k 1
    }
}

@ __hist_add_msg i conv s role s content i now ( Vec i ) atts s guid → i {
    ?? ( __hist_db ) {
        T d → {
            : i id ( __hist_next g_hist_msg_id )
            : ~ Session s ( session_new d )
            : String q ( string_from `INSERT INTO messages VALUES (` )
            ( string_push_int q id )
            ( string_push_str q `, ` )
            ( string_push_int q conv )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit role ) ) )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit content ) ) )
            ( string_push_str q `, ` )
            ( string_push_int q now )
            ( string_push_str q `)` )
            : ~ b ok ( __hist_ok s ( string_from `BEGIN` ) )
            ? ok { = ok ( __hist_ok s q ) } {}
            ? & ok != 0 ( nurl_str_eq role `user` ) {
                : String u ( string_from `UPDATE conversations SET title = ` )
                ( string_push_str u ( string_data ( __hist_lit ( string_data ( __hist_title content ) ) ) ) )
                ( string_push_str u ` WHERE id = ` )
                ( string_push_int u conv )
                ( string_push_str u ` AND title = ''` )
                = ok ( __hist_ok s u )
            } {}
            ? & ok > ( vec_len [i] atts ) 0 {
                : ~ String l ( string_from `UPDATE attachments SET conversation_id = ` )
                ( string_push_int l conv )
                ( string_push_str l `, message_id = ` )
                ( string_push_int l id )
                ( string_push_str l ` WHERE client_guid = ` )
                ( string_push_str l ( string_data ( __hist_lit guid ) ) )
                ( string_push_str l ` AND message_id = 0 AND id IN (` )
                ( __hist_push_ids l atts )
                ( string_push_str l `)` )
                = ok ( __hist_ok s l )
                // every file named, or none: one another message took
                // meanwhile fails the turn (its text would reach the
                // model with no file to show for it)
                ? ok {
                    : ~ String cq ( string_from `SELECT id FROM attachments WHERE message_id = ` )
                    ( string_push_int cq id )
                    ?? ( __hist_exec s cq ) {
                        T rows → {
                            ? != ( vec_len [( Vec Value )] rows ) ( vec_len [i] atts ) {
                                : b _rb ( __hist_ok s ( string_from `ROLLBACK` ) )
                                = ok F
                            } {}
                        }
                        F _ → { = ok F }
                    }
                } {}
            } {}
            // A failed statement has already rolled the transaction back.
            ? ok { = ok ( __hist_ok s ( string_from `COMMIT` ) ) } {}
            ( session_close s )
            ^ ? ok id -1
        }
        F → {}
    }
    ^ -1
}

// The GUID that owns `conv`, or "" when the conversation does not exist.
// The web layer checks this before returning any conversation's contents.
@ hist_conversation_owner i conv → String {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT client_guid FROM conversations WHERE id = ` )
            ( string_push_int q conv )
            : ~ String owner ( string_new )
            ?? ( __hist_exec s q ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = owner ( __hist_text rows 0 0 ) } {} }
                F _ → {}
            }
            ( session_close s )
            ^ owner
        }
        F → {}
    }
    ^ ( string_new )
}

// A JSON array of this client's conversations, newest first; a branch
// names the conversation it branched from (-1: none):
//   [ { "id":N, "model":"…", "title":"…", "created_at":T, "parent_id":P }, … ]
@ hist_list_conversations s guid → Json {
    : Json arr ( json_arr_new )
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            // the branches among them first
            : ~ ( Vec i ) bids ( vec_new [i] )
            : ~ ( Vec i ) bpar ( vec_new [i] )
            : String qb ( string_from `SELECT b.id, b.parent_id FROM conversation_branches b JOIN conversations c ON b.id = c.id WHERE c.client_guid = ` )
            ( string_push_str qb ( string_data ( __hist_lit guid ) ) )
            ?? ( __hist_exec s qb ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        ( vec_push [i] bids ( __hist_int rows k 0 ) )
                        ( vec_push [i] bpar ( __hist_int rows k 1 ) )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            : String q ( string_from `SELECT id, model, title, created_at FROM conversations WHERE client_guid = ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            ( string_push_str q ` ORDER BY id DESC` )
            ?? ( __hist_exec s q ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        : i cid ( __hist_int rows k 0 )
                        : ~ i parent -1
                        : ~ i j 0
                        ~ < j ( vec_len [i] bids ) {
                            ? == ( vec_at [i] bids j ) cid { = parent ( vec_at [i] bpar j ) } {}
                            = j + j 1
                        }
                        : Json o ( json_obj_new )
                        : b _1 ( json_obj_set o `id` ( json_int cid ) )
                        : String md ( __hist_text rows k 1 )
                        : b _2 ( json_obj_set o `model` ( json_str_lit ( string_data md ) ) )
                        : String tt ( __hist_text rows k 2 )
                        : b _3 ( json_obj_set o `title` ( json_str_lit ( string_data tt ) ) )
                        : b _4 ( json_obj_set o `created_at` ( json_int ( __hist_int rows k 3 ) ) )
                        : b _6 ( json_obj_set o `parent_id` ( json_int parent ) )
                        : b _5 ( json_arr_push arr o )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            ( session_close s )
        }
        F → {}
    }
    ^ arr
}

// One attachment as the page sees it: { id, name, mime, size }.
@ __hist_att_json ( Vec ( Vec Value ) ) rows i k → Json {
    : Json o ( json_obj_new )
    : b _1 ( json_obj_set o `id` ( json_int ( __hist_int rows k 0 ) ) )
    : String nm ( __hist_text rows k 2 )
    : b _2 ( json_obj_set o `name` ( json_str_lit ( string_data nm ) ) )
    : String mt ( __hist_text rows k 3 )
    : b _3 ( json_obj_set o `mime` ( json_str_lit ( string_data mt ) ) )
    : b _4 ( json_obj_set o `size` ( json_int ( __hist_int rows k 4 ) ) )
    ^ o
}

// A JSON array of a conversation's messages in order, each with the files
// sent with it:
//   [ { "id":N, "role":"user|assistant", "content":"…", "created_at":T,
//       "attachments":[ { "id", "name", "mime", "size" }, … ] }, … ]
@ hist_get_messages i conv → Json {
    : Json arr ( json_arr_new )
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String qa ( string_from `SELECT id, message_id, name, mime, size FROM attachments WHERE conversation_id = ` )
            ( string_push_int qa conv )
            ( string_push_str qa ` ORDER BY id` )
            : ( Vec ( Vec Value ) ) atts ?? ( __hist_exec s qa ) { T r → r F _ → ( vec_new [( Vec Value )] ) }
            : String q ( string_from `SELECT id, role, content, created_at FROM messages WHERE conversation_id = ` )
            ( string_push_int q conv )
            ( string_push_str q ` ORDER BY id` )
            ?? ( __hist_exec s q ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        : i mid ( __hist_int rows k 0 )
                        : Json o ( json_obj_new )
                        : b _0 ( json_obj_set o `id` ( json_int mid ) )
                        : String rl ( __hist_text rows k 1 )
                        : b _1 ( json_obj_set o `role` ( json_str_lit ( string_data rl ) ) )
                        : String ct ( __hist_text rows k 2 )
                        : b _2 ( json_obj_set o `content` ( json_str_lit ( string_data ct ) ) )
                        : b _3 ( json_obj_set o `created_at` ( json_int ( __hist_int rows k 3 ) ) )
                        : Json aa ( json_arr_new )
                        : ~ i j 0
                        ~ < j ( vec_len [( Vec Value )] atts ) {
                            ? == ( __hist_int atts j 1 ) mid { : b _p ( json_arr_push aa ( __hist_att_json atts j ) ) } {}
                            = j + j 1
                        }
                        : b _5 ( json_obj_set o `attachments` aa )
                        : b _4 ( json_arr_push arr o )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            ( session_close s )
        }
        F → {}
    }
    ^ arr
}

// Delete a conversation, its messages, its attachments and its branch
// link — only when `guid` owns it. One transaction: a crash leaves all or
// none. (The files go separately: hist_conv_files before, hist_file_refs
// after — a branch may share them.) A branch of it stays, as a
// conversation of its own: its parent becomes none (-1), since the ids
// restart from the largest one left when the store reopens — a deleted
// conversation's id may be given out again, and the branch must not
// then name a stranger as its parent.
@ hist_delete_conversation i conv s guid → b {
    : String owner ( hist_conversation_owner conv )
    ? != 0 ( nurl_str_eq ( string_data owner ) guid ) {} { ^ F }
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String qm ( string_from `DELETE FROM messages WHERE conversation_id = ` )
            ( string_push_int qm conv )
            : String qa ( string_from `DELETE FROM attachments WHERE conversation_id = ` )
            ( string_push_int qa conv )
            : String qb ( string_from `DELETE FROM conversation_branches WHERE id = ` )
            ( string_push_int qb conv )
            : String qo ( string_from `UPDATE conversation_branches SET parent_id = -1 WHERE parent_id = ` )
            ( string_push_int qo conv )
            : String qc ( string_from `DELETE FROM conversations WHERE id = ` )
            ( string_push_int qc conv )
            : ~ b ok ( __hist_ok s ( string_from `BEGIN` ) )
            ? ok { = ok ( __hist_ok s qm ) } {}
            ? ok { = ok ( __hist_ok s qa ) } {}
            ? ok { = ok ( __hist_ok s qb ) } {}
            ? ok { = ok ( __hist_ok s qo ) } {}
            ? ok { = ok ( __hist_ok s qc ) } {}
            ? ok { = ok ( __hist_ok s ( string_from `COMMIT` ) ) } {}
            ( session_close s )
            ^ ok
        }
        F → {}
    }
    ^ F
}

// Branch `conv` after its message `upto`: a new conversation of `guid`'s
// holding a copy of every message up to and including that one — and of
// the files sent with them — linked to `conv` as its parent. Its id, or -1
// when `guid` does not own `conv` or `upto` is not one of its messages.
// One transaction.
@ hist_branch i conv i upto s guid i now → i {
    : String owner ( hist_conversation_owner conv )
    ? != 0 ( nurl_str_eq ( string_data owner ) guid ) {} { ^ -1 }
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String qc ( string_from `SELECT model, title FROM conversations WHERE id = ` )
            ( string_push_int qc conv )
            : ~ String model ( string_new )
            : ~ String title ( string_new )
            // (a read that fails refuses the branch: never a copy short of
            // its title or its files)
            ?? ( __hist_exec s qc ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = model ( __hist_text rows 0 0 ) = title ( __hist_text rows 0 1 ) } {} }
                F _ → {
                    ( session_close s )
                    ^ -1
                }
            }
            : String qm ( string_from `SELECT id, role, content, created_at FROM messages WHERE conversation_id = ` )
            ( string_push_int qm conv )
            ( string_push_str qm ` AND id <= ` )
            ( string_push_int qm upto )
            ( string_push_str qm ` ORDER BY id` )
            : ~ ( Vec ( Vec Value ) ) msgs ( vec_new [( Vec Value )] )
            ?? ( __hist_exec s qm ) {
                T r → { = msgs r }
                F _ → {
                    ( session_close s )
                    ^ -1
                }
            }
            : i nm ( vec_len [( Vec Value )] msgs )
            // (`upto` must be a message of this conversation: the last one read)
            ? | == nm 0 != ( __hist_int msgs - nm 1 0 ) upto {
                ( session_close s )
                ^ -1
            } {}
            : String qa ( string_from `SELECT message_id, name, mime, size, file, created_at FROM attachments WHERE conversation_id = ` )
            ( string_push_int qa conv )
            ( string_push_str qa ` AND message_id > 0 AND message_id <= ` )
            ( string_push_int qa upto )
            ( string_push_str qa ` ORDER BY id` )
            : ~ ( Vec ( Vec Value ) ) atts ( vec_new [( Vec Value )] )
            ?? ( __hist_exec s qa ) {
                T r → { = atts r }
                F _ → {
                    ( session_close s )
                    ^ -1
                }
            }
            : i nid ( __hist_next g_hist_conv_id )
            : ~ b ok ( __hist_ok s ( string_from `BEGIN` ) )
            : String ic ( string_from `INSERT INTO conversations VALUES (` )
            ( string_push_int ic nid )
            ( string_push_str ic `, ` )
            ( string_push_str ic ( string_data ( __hist_lit guid ) ) )
            ( string_push_str ic `, ` )
            ( string_push_str ic ( string_data ( __hist_lit ( string_data model ) ) ) )
            ( string_push_str ic `, ` )
            ( string_push_str ic ( string_data ( __hist_lit ( string_data title ) ) ) )
            ( string_push_str ic `, ` )
            ( string_push_int ic now )
            ( string_push_str ic `)` )
            ? ok { = ok ( __hist_ok s ic ) } {}
            : String ib ( string_from `INSERT INTO conversation_branches VALUES (` )
            ( string_push_int ib nid )
            ( string_push_str ib `, ` )
            ( string_push_int ib conv )
            ( string_push_str ib `, ` )
            ( string_push_int ib upto )
            ( string_push_str ib `)` )
            ? ok { = ok ( __hist_ok s ib ) } {}
            // the messages, old id → new id
            : ~ ( Vec i ) olds ( vec_new [i] )
            : ~ ( Vec i ) news ( vec_new [i] )
            : ~ i k 0
            ~ & ok < k nm {
                : i mid ( __hist_next g_hist_msg_id )
                ( vec_push [i] olds ( __hist_int msgs k 0 ) )
                ( vec_push [i] news mid )
                : String im ( string_from `INSERT INTO messages VALUES (` )
                ( string_push_int im mid )
                ( string_push_str im `, ` )
                ( string_push_int im nid )
                ( string_push_str im `, ` )
                : String rl ( __hist_text msgs k 1 )
                ( string_push_str im ( string_data ( __hist_lit ( string_data rl ) ) ) )
                ( string_push_str im `, ` )
                : String ct ( __hist_text msgs k 2 )
                ( string_push_str im ( string_data ( __hist_lit ( string_data ct ) ) ) )
                ( string_push_str im `, ` )
                ( string_push_int im ( __hist_int msgs k 3 ) )
                ( string_push_str im `)` )
                = ok ( __hist_ok s im )
                = k + k 1
            }
            = k 0
            ~ & ok < k ( vec_len [( Vec Value )] atts ) {
                : i om ( __hist_int atts k 0 )
                : ~ i newm -1
                : ~ i j 0
                ~ < j ( vec_len [i] olds ) { ? == ( vec_at [i] olds j ) om { = newm ( vec_at [i] news j ) } {} = j + j 1 }
                ? >= newm 0 {
                    : i aid ( __hist_next g_hist_att_id )
                    : String ia ( string_from `INSERT INTO attachments VALUES (` )
                    ( string_push_int ia aid )
                    ( string_push_str ia `, ` )
                    ( string_push_str ia ( string_data ( __hist_lit guid ) ) )
                    ( string_push_str ia `, ` )
                    ( string_push_int ia nid )
                    ( string_push_str ia `, ` )
                    ( string_push_int ia newm )
                    ( string_push_str ia `, ` )
                    : String an ( __hist_text atts k 1 )
                    ( string_push_str ia ( string_data ( __hist_lit ( string_data an ) ) ) )
                    ( string_push_str ia `, ` )
                    : String amt ( __hist_text atts k 2 )
                    ( string_push_str ia ( string_data ( __hist_lit ( string_data amt ) ) ) )
                    ( string_push_str ia `, ` )
                    ( string_push_int ia ( __hist_int atts k 3 ) )
                    ( string_push_str ia `, ` )
                    : String af ( __hist_text atts k 4 )
                    ( string_push_str ia ( string_data ( __hist_lit ( string_data af ) ) ) )
                    ( string_push_str ia `, ` )
                    ( string_push_int ia ( __hist_int atts k 5 ) )
                    ( string_push_str ia `)` )
                    = ok ( __hist_ok s ia )
                } {}
                = k + k 1
            }
            ? ok { = ok ( __hist_ok s ( string_from `COMMIT` ) ) } {}
            ( session_close s )
            ^ ? ok nid -1
        }
        F → {}
    }
    ^ -1
}

// One attachment: whose it is, where it was sent, what it is, where its
// bytes are.
: HistAtt {
    String guid
    i conv  // 0 while not sent
    i msg
    String name
    String mime
    i size
    String file  // the name of its bytes in $NURLLAMA_HOME/uploads
}

// A new upload of `guid`'s, not yet part of any message: its id, -1 on
// error.
@ hist_att_new s guid s name s mime i size s file i now → i {
    ?? ( __hist_db ) {
        T d → {
            : i id ( __hist_next g_hist_att_id )
            : ~ Session s ( session_new d )
            : String q ( string_from `INSERT INTO attachments VALUES (` )
            ( string_push_int q id )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            ( string_push_str q `, 0, 0, ` )
            ( string_push_str q ( string_data ( __hist_lit name ) ) )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit mime ) ) )
            ( string_push_str q `, ` )
            ( string_push_int q size )
            ( string_push_str q `, ` )
            ( string_push_str q ( string_data ( __hist_lit file ) ) )
            ( string_push_str q `, ` )
            ( string_push_int q now )
            ( string_push_str q `)` )
            : b ok ( __hist_ok s q )
            ( session_close s )
            ^ ? ok id -1
        }
        F → {}
    }
    ^ -1
}

@ hist_att_get i id → ?HistAtt {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT client_guid, conversation_id, message_id, name, mime, size, file FROM attachments WHERE id = ` )
            ( string_push_int q id )
            : ~ ? HistAtt out @ ?HistAtt { F }
            ?? ( __hist_exec s q ) {
                T rows → {
                    ? > ( vec_len [( Vec Value )] rows ) 0 {
                        = out @ ?HistAtt { T @ HistAtt {
                                ( __hist_text rows 0 0 ) ( __hist_int rows 0 1 ) ( __hist_int rows 0 2 )
                                ( __hist_text rows 0 3 ) ( __hist_text rows 0 4 ) ( __hist_int rows 0 5 ) ( __hist_text rows 0 6 )
                            } }
                    } {}
                }
                F _ → {}
            }
            ( session_close s )
            ^ out
        }
        F → {}
    }
    ^ @ ?HistAtt { F }
}

// The uploads `ids` of `guid`'s that no message has yet become message
// `msg`'s of conversation `conv` (someone else's, or one already sent, is
// left as it is).
@ hist_att_link ( Vec i ) ids s guid i conv i msg → b {
    ? == 0 ( vec_len [i] ids ) { ^ T } {}
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `UPDATE attachments SET conversation_id = ` )
            ( string_push_int q conv )
            ( string_push_str q `, message_id = ` )
            ( string_push_int q msg )
            ( string_push_str q ` WHERE client_guid = ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            ( string_push_str q ` AND message_id = 0 AND id IN (` )
            : ~ i k 0
            ~ < k ( vec_len [i] ids ) {
                ? > k 0 { ( string_push_str q `, ` ) } {}
                ( string_push_int q ( vec_at [i] ids k ) )
                = k + k 1
            }
            ( string_push_str q `)` )
            : b ok ( __hist_ok s q )
            ( session_close s )
            ^ ok
        }
        F → {}
    }
    ^ F
}

// The files the attachments of `conv` keep.
@ hist_conv_files i conv → ( Vec String ) {
    : ~ ( Vec String ) out ( vec_new [String] )
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT file FROM attachments WHERE conversation_id = ` )
            ( string_push_int q conv )
            ?? ( __hist_exec s q ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        ( vec_push [String] out ( __hist_text rows k 0 ) )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            ( session_close s )
        }
        F → {}
    }
    ^ out
}

// How many attachments keep `file` (-1: could not tell — keep it).
@ hist_file_refs s file → i {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT COUNT(*) FROM attachments WHERE file = ` )
            ( string_push_str q ( string_data ( __hist_lit file ) ) )
            : ~ i n -1
            ?? ( __hist_exec s q ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = n ( __hist_int rows 0 0 ) } {} }
                F _ → {}
            }
            ( session_close s )
            ^ n
        }
        F → {}
    }
    ^ -1
}

// The system prompt this client has set for its chats ("" = none), or why
// it could not be read — not the same as none: a settings page that took a
// failed read for an empty prompt would save the empty one over it.
@ hist_read_system s guid → !String String {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String q ( string_from `SELECT system_prompt FROM client_settings WHERE guid = ` )
            ( string_push_str q ( string_data ( __hist_lit guid ) ) )
            : ~ String out ( string_new )
            : ~ String err ( string_new )
            ?? ( __hist_exec s q ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = out ( __hist_text rows 0 0 ) } {} }
                F e → { = err e }
            }
            ( session_close s )
            ? > ( string_len err ) 0 { ^ @ !String String { F err } } {}
            ^ @ !String String { T out }
        }
        F → {}
    }
    ^ @ !String String { T ( string_new ) }
}

// Set (or, with "", clear) this client's system prompt. One transaction:
// the old row goes and the new one comes together.
@ hist_set_system s guid s text → b {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : String qd ( string_from `DELETE FROM client_settings WHERE guid = ` )
            ( string_push_str qd ( string_data ( __hist_lit guid ) ) )
            : ~ b ok ( __hist_ok s ( string_from `BEGIN` ) )
            ? ok { = ok ( __hist_ok s qd ) } {}
            ? & ok > ( nurl_str_len text ) 0 {
                : String qi ( string_from `INSERT INTO client_settings VALUES (` )
                ( string_push_str qi ( string_data ( __hist_lit guid ) ) )
                ( string_push_str qi `, ` )
                ( string_push_str qi ( string_data ( __hist_lit text ) ) )
                ( string_push_str qi `)` )
                = ok ( __hist_ok s qi )
            } {}
            ? ok { = ok ( __hist_ok s ( string_from `COMMIT` ) ) } {}
            ( session_close s )
            ^ ok
        }
        F → {}
    }
    ^ F
}

// ── remote sessions (src/remote.nu) ─────────────────────────────────
//
// A session's state is the JSON text src/remote.nu makes of it (its
// secret and owner among it: the database is in $NURLLAMA_HOME, beside
// the token config). Each change is one transaction, durable when it
// returns (the database syncs each commit).

@ hist_open_p → b { ^ ?? ( __hist_db ) { T _ → T F → F } }

@ __hist_rem_head_q i id s head → String {
    : String q ( string_from `INSERT INTO remote_sessions VALUES (` )
    ( string_push_int q id )
    ( string_push_str q `, ` )
    ( string_push_str q ( string_data ( __hist_lit head ) ) )
    ( string_push_str q `)` )
    ^ q
}

@ __hist_rem_del_q s table s col i id → String {
    : String q ( string_from `DELETE FROM ` )
    ( string_push_str q table ) ( string_push_str q ` WHERE ` ) ( string_push_str q col ) ( string_push_str q ` = ` )
    ( string_push_int q id )
    ^ q
}

// Statements `qs` in one transaction: all or none.
@ __hist_rem_tx ( Vec String ) qs → b {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : ~ b ok ( __hist_ok s ( string_from `BEGIN` ) )
            : ~ i k 0
            ~ & ok < k ( vec_len [String] qs ) {
                = ok ( __hist_ok s ( string_clone ( vec_at [String] qs k ) ) )
                = k + k 1
            }
            ? ok { = ok ( __hist_ok s ( string_from `COMMIT` ) ) } { : b _r ( __hist_ok s ( string_from `ROLLBACK` ) ) }
            ( session_close s )
            ^ ok
        }
        F → {}
    }
    ^ F
}

@ hist_rem_open i id s head i next ( Vec i ) drops → b {
    : ~ ( Vec String ) qs ( vec_new [String] )
    : ~ i k 0
    ~ < k ( vec_len [i] drops ) {
        ( vec_push [String] qs ( __hist_rem_del_q `remote_events` `session_id` ( vec_at [i] drops k ) ) )
        ( vec_push [String] qs ( __hist_rem_del_q `remote_sessions` `id` ( vec_at [i] drops k ) ) )
        = k + k 1
    }
    ( vec_push [String] qs ( __hist_rem_del_q `remote_sessions` `id` id ) )
    ( vec_push [String] qs ( __hist_rem_head_q id head ) )
    ( vec_push [String] qs ( string_from `DELETE FROM remote_meta WHERE id = 1` ) )
    : String m ( string_from `INSERT INTO remote_meta VALUES (1, ` )
    ( string_push_int m next ) ( string_push_str m `)` )
    ( vec_push [String] qs m )
    ^ ( __hist_rem_tx qs )
}

@ hist_rem_head i id s head → b {
    : ~ ( Vec String ) qs ( vec_new [String] )
    ( vec_push [String] qs ( __hist_rem_del_q `remote_sessions` `id` id ) )
    ( vec_push [String] qs ( __hist_rem_head_q id head ) )
    ^ ( __hist_rem_tx qs )
}

// Events `evs` (JSON texts) as numbers n0, n0 + 1, …; the session's events
// numbered below `from` (trimmed) gone; its state `head`. `full`: `evs`
// are all its events — the rows it had go first (after a write that
// failed, so no gap stays among the numbers).
@ hist_rem_events i id ( Vec String ) evs i n0 i from s head b full → b {
    : ~ ( Vec String ) qs ( vec_new [String] )
    ? full { ( vec_push [String] qs ( __hist_rem_del_q `remote_events` `session_id` id ) ) } {}
    : ~ i k 0
    ~ < k ( vec_len [String] evs ) {
        : String q ( string_from `INSERT INTO remote_events VALUES (` )
        ( string_push_int q ( __hist_next g_hist_rev_id ) ) ( string_push_str q `, ` )
        ( string_push_int q id ) ( string_push_str q `, ` )
        ( string_push_int q + n0 k ) ( string_push_str q `, ` )
        ( string_push_str q ( string_data ( __hist_lit ( string_data ( vec_at [String] evs k ) ) ) ) )
        ( string_push_str q `)` )
        ( vec_push [String] qs q )
        = k + k 1
    }
    : String dq ( string_from `DELETE FROM remote_events WHERE session_id = ` )
    ( string_push_int dq id ) ( string_push_str dq ` AND n < ` ) ( string_push_int dq from )
    ( vec_push [String] qs dq )
    ( vec_push [String] qs ( __hist_rem_del_q `remote_sessions` `id` id ) )
    ( vec_push [String] qs ( __hist_rem_head_q id head ) )
    ^ ( __hist_rem_tx qs )
}

@ hist_rem_drop i id → b {
    : ~ ( Vec String ) qs ( vec_new [String] )
    ( vec_push [String] qs ( __hist_rem_del_q `remote_events` `session_id` id ) )
    ( vec_push [String] qs ( __hist_rem_del_q `remote_sessions` `id` id ) )
    ^ ( __hist_rem_tx qs )
}

: HistRem {
    i id
    String head
    i n0  // the first event's number (0: none kept)
    i nlast  // the last one's
    ( Vec String ) events
    b ok  // its events were read (F: the query failed — not to be restored)
}

@ hist_rem_load → ( Vec HistRem ) {
    : ~ ( Vec HistRem ) out ( vec_new [HistRem] )
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            ?? ( __hist_exec s ( string_from `SELECT id, head FROM remote_sessions ORDER BY id` ) ) {
                T rows → {
                    : ~ i k 0
                    ~ < k ( vec_len [( Vec Value )] rows ) {
                        : i id ( __hist_int rows k 0 )
                        : String q ( string_from `SELECT n, ev FROM remote_events WHERE session_id = ` )
                        ( string_push_int q id ) ( string_push_str q ` ORDER BY n` )
                        : ~ ( Vec String ) evs ( vec_new [String] )
                        : ~ i n0 0
                        : ~ i nlast 0
                        : ~ b eok T
                        ?? ( __hist_exec s q ) {
                            T er → {
                                : ~ i j 0
                                ~ < j ( vec_len [( Vec Value )] er ) {
                                    ? == j 0 { = n0 ( __hist_int er 0 0 ) } {}
                                    = nlast ( __hist_int er j 0 )
                                    ( vec_push [String] evs ( __hist_text er j 1 ) )
                                    = j + j 1
                                }
                            }
                            F _ → { = eok F }
                        }
                        ( vec_push [HistRem] out @ HistRem { id ( __hist_text rows k 1 ) n0 nlast evs eok } )
                        = k + k 1
                    }
                }
                F _ → {}
            }
            ( session_close s )
        }
        F → {}
    }
    ^ out
}

// The restart generation, bumped and written (remote_meta row 2): a
// counter that only grows, whatever the clock does. -1 when the write
// failed.
@ hist_rem_gen → i {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : ~ i g 0
            ?? ( __hist_exec s ( string_from `SELECT next FROM remote_meta WHERE id = 2` ) ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = g ( __hist_int rows 0 0 ) } {} }
                F _ → {
                    ( session_close s )
                    ^ -1
                }
            }
            ( session_close s )
            = g + g 1
            : ~ ( Vec String ) qs ( vec_new [String] )
            ( vec_push [String] qs ( string_from `DELETE FROM remote_meta WHERE id = 2` ) )
            : String q ( string_from `INSERT INTO remote_meta VALUES (2, ` )
            ( string_push_int q g ) ( string_push_str q `)` )
            ( vec_push [String] qs q )
            ^ ? ( __hist_rem_tx qs ) g -1
        }
        F → {}
    }
    ^ -1
}

@ hist_rem_next → i {
    ?? ( __hist_db ) {
        T d → {
            : ~ Session s ( session_new d )
            : ~ i n 0
            ?? ( __hist_exec s ( string_from `SELECT next FROM remote_meta WHERE id = 1` ) ) {
                T rows → { ? > ( vec_len [( Vec Value )] rows ) 0 { = n ( __hist_int rows 0 0 ) } {} }
                F _ → { = n -1 }
            }
            ( session_close s )
            ^ n
        }
        F → {}
    }
    ^ 0
}
