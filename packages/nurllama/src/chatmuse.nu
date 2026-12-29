// packages/nurllama/src/chatmuse.nu — Muse Glimmer's chat dialect.
//
// A turn is one or more messages, `<|start|>ROLE<|message|>…` closed by
// <|eom|> (more of the same role follows) or <|eot|>. The assistant's carry
// whom they are for, `<|start|>assistant to=WHO<|message|>`: `self` for its
// reasoning, `commentary` for what it says between calls, `user` for the
// answer, or a function's name for a call, written
//   <atem:function_calls>
//   <atem:invoke name="NAME">
//   <atem:parameter name="KEY">VALUE</atem:parameter>
//   </atem:invoke>
//   </atem:function_calls>
// The generation prompt is `<|start|>assistant`: the model writes the rest of
// the header itself.
//
//   ( chat_muse msgs opts )           → String    the prompt (the BOS is the
//                                                 tokenizer's)
//   ( chat_flow style prompt )        → ChatFlow  a reply's text as it comes …
//   ( chat_flow_take flow piece raw ) → String    … token by token (`raw`: its
//                                                 name in the vocabulary, for a
//                                                 control token has no text), as the rest
//                                                 of nurllama reads one: the
//                                                 reasoning in <think> tags, the
//                                                 headers gone. Another style's
//                                                 pieces are their own text.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/char.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/json.nu`
$ `chat.nu`

// A caller's text, with nothing in it that would read as structure.
@ __cm_esc String t → String {
    : String a ( string_replace t `<|` `< |` )
    : String b ( string_replace a `<image>` `< image>` )
    ^ ( string_replace b `<video>` `< video>` )
}

@ __cm_header String t → String {
    : String a ( string_replace ( __cm_esc t ) `\r` ` ` )
    ^ ( string_replace a `\n` ` ` )
}

@ __cm_attr String t → String {
    : String a ( string_replace ( __cm_header t ) `&` `&amp;` )
    : String b ( string_replace a `"` `&quot;` )
    : String c ( string_replace b `'` `&#39;` )
    : String d ( string_replace c `<` `&lt;` )
    ^ ( string_replace d `>` `&gt;` )
}

@ __cm_unattr String t → String {
    : String a ( string_replace t `&quot;` `"` )
    : String b ( string_replace a `&#39;` `'` )
    : String c ( string_replace b `&lt;` `<` )
    : String d ( string_replace c `&gt;` `>` )
    ^ ( string_replace d `&amp;` `&` )
}

@ __cm_put inout String out String t → v { ( string_push_str out ( string_data t ) ) }

@ __cm_json Json j → String {
    : ~ String t ( string_new )
    ( _chat_pyjson j t )
    ^ t
}

// The reasoning strength of an effort (the template's own four, and OpenAI's
// other words for the ends of the scale), `xhigh` when none is given.
@ __cm_strength ChatOpts o → s {
    ? == . o thinking 0 { ^ `8` } {}
    : s e ( string_data . o effort )
    ? | | | ( nurl_str_eq e `low` ) ( nurl_str_eq e `minimal` ) ( nurl_str_eq e `none` ) ( nurl_str_eq e `off` ) { ^ `8` } {}
    ? ( nurl_str_eq e `medium` ) { ^ `32` } {}
    ? ( nurl_str_eq e `high` ) { ^ `256` } {}
    ^ `512`
}

// The k-th tool's function object.
@ __cm_fn Json tools i k → Json {
    ?? ( json_arr_get tools k ) {
        T t → { ^ ?? ( json_obj_get t `function` ) { T f → ( json_clone f ) F → ( json_clone t ) } }
        F → { ^ ( json_obj_new ) }
    }
}

@ __cm_str Json f s key → String {
    ?? ( json_obj_get f key ) { T v → { ? ( json_is_str v ) { ^ ( string_from ( json_str_data v ) ) } {} } F → {} }
    ^ ( string_new )
}

@ __cm_tools Json tools inout String out → v {
    ( string_push_str out `In this environment you have access to a set of tools you can use to answer the user's question.\n\nYou can invoke a function by writing a "<atem:function_calls>" block like the following:\n<atem:function_calls>\n<atem:invoke name="$FUNCTION_NAME">\n<atem:parameter name="$PARAMETER_NAME">$PARAMETER_VALUE</atem:parameter>\n...\n</atem:invoke>\n</atem:function_calls>\n\nString and scalar parameters should be specified as is, while lists and objects should use JSON format. Note that spaces for string values are not stripped. The output is not expected to be valid XML and is parsed with regular expressions.\nHere are the functions available in JSONSchema format:\n// Tool metadata\n{"name": "", "description": ""}\n// Function schemas` )
    : ~ i k 0
    ~ < k ( json_arr_len tools ) {
        : Json f ( __cm_fn tools k )
        ( string_push_str out `\n{"name": ` )
        ( __cm_put out ( __cm_esc ( __cm_json ( json_str_lit ( string_data ( __cm_str f `name` ) ) ) ) ) )
        ( string_push_str out `, "description": ` )
        ( __cm_put out ( __cm_esc ( __cm_json ( json_str_lit ( string_data ( __cm_str f `description` ) ) ) ) ) )
        ( string_push_str out `, "parameters": ` )
        // (a schema that does not say so takes no other parameters)
        : ~ String ps ( string_from `{"type": "object", "properties": {}, "additionalProperties": false}` )
        ?? ( json_obj_get f `parameters` ) {
            T p → {
                ? & ( json_is_obj p ) > ( vec_len [String] ( json_obj_keys p ) ) 0 {
                    = ps ( __cm_json p )
                    ?? ( json_obj_get p `additionalProperties` ) {
                        T _a → {}
                        F → {
                            = ps ( string_substr ps 0 - ( string_len ps ) 1 )
                            ( string_push_str ps `, "additionalProperties": false}` )
                        }
                    }
                } {}
            }
            F → {}
        }
        ( __cm_put out ( __cm_esc ps ) )
        ( string_push_str out `}` )
        = k + k 1
    }
    ( string_push_str out `\n\nHere are examples of how to call functions in the tool set. To make parallel tool calls, emit each call as its own message (one tool call per message) in consecutive messages, as shown below:\n(If the tool namespace is not specified, invoke the function directly as ` )
    ( string_push_char out 96 ) ( string_push_str out `example_function_name_1` ) ( string_push_char out 96 )
    ( string_push_str out ` rather than ` )
    ( string_push_char out 96 ) ( string_push_str out `example_tool_name_1.example_function_name_1` ) ( string_push_char out 96 )
    ( string_push_str out `)\n\nto=example_tool_name_1.example_function_name_1\n\n<atem:function_calls>\n<atem:invoke name="example_tool_name_1.example_function_name_1">\n<atem:parameter name="example_parameter_1">value_1</atem:parameter>\n</atem:invoke>\n</atem:function_calls>\n\nto=example_tool_name_2.example_function_name_2\n\n<atem:function_calls>\n<atem:invoke name="example_tool_name_2.example_function_name_2">\n<atem:parameter name="example_parameter_2">This is the value for the second parameter\nthat can span\n"multiple" lines\n</atem:parameter>\n<atem:parameter name="example_parameter_3">value_3</atem:parameter>\n</atem:invoke>\n</atem:function_calls>\n\nTool Use Constraints:\nYou can only invoke one tool call in a single message. To invoke multiple tools in parallel, emit them across separate messages in the same assistant turn, one per message.` )
}

@ __cm_recipients Json tools inout String out → v {
    : b any > ( json_arr_len tools ) 0
    ( string_push_str out `Use the appropriate recipient for each message:\n\n- "self": private reasoning and tool planning.\n- "commentary": user-visible intermediate updates while the assistant will continue working, including messages sent to the user before or between tool calls.\n` )
    ? any { ( string_push_str out `- "tool" or "[tool name]": the name of the tool to call.\n` ) } {}
    ( string_push_str out `- "user": messages that end the assistant turn, such as a completed response or clarification question that waits for the user's reply; do not use for pre-tool updates or partial responses.\n\n# Valid recipients: "self", "commentary", ` )
    ? any {
        ( string_push_str out `"[func_name] (e.g., ` )
        ( __cm_put out ( __cm_header ( __cm_str ( __cm_fn tools 0 ) `name` ) ) )
        ( string_push_str out `)", ` )
    } {}
    ( string_push_str out `"user".` )
}

@ __cm_call ToolCall tc inout String out → v {
    ( string_push_str out `<|start|>assistant to=` )
    ( __cm_put out ( __cm_header . tc name ) )
    ( string_push_str out `<|message|><atem:function_calls>\n<atem:invoke name="` )
    ( __cm_put out ( __cm_attr . tc name ) )
    ( string_push_str out `">\n` )
    ?? ( json_parse ( string_data . tc args ) ) {
        T a → {
            ? ( json_is_obj a ) {
                : ( Vec String ) ks ( json_obj_keys a )
                : ~ i k 0
                ~ < k ( vec_len [String] ks ) {
                    : String key ( string_clone ( vec_at [String] ks k ) )
                    ( string_push_str out `<atem:parameter name="` )
                    ( __cm_put out ( __cm_attr key ) )
                    ( string_push_str out `">` )
                    ?? ( json_obj_get a ( string_data key ) ) {
                        T v → { ( __cm_put out ( __cm_esc ? ( json_is_str v ) ( string_from ( json_str_data v ) ) ( __cm_json v ) ) ) }
                        F → {}
                    }
                    ( string_push_str out `</atem:parameter>\n` )
                    = k + k 1
                }
            } {}
        }
        F _ → {}
    }
    ( string_push_str out `</atem:invoke>\n</atem:function_calls>` )
}

// The function whose call message `at`, a tool's result, answers: the last one
// before it with its id (none has it: the id).
@ __cm_called ( Vec ChatMsg ) msgs i at → String {
    : ChatMsg res ( vec_at [ChatMsg] msgs at )
    : ~ i k - at 1
    ~ >= k 0 {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        : ~ i c - ( vec_len [ToolCall] . m calls ) 1
        ~ >= c 0 {
            : ToolCall tc ( vec_at [ToolCall] . m calls c )
            ? ( string_eq . tc id . res call_id ) { ^ ( string_clone . tc name ) } {}
            = c - c 1
        }
        = k - k 1
    }
    ^ ( string_clone . res call_id )
}

@ __cm_is_system ChatMsg m → b { ^ | ( _chat_is m `system` ) ( _chat_is m `developer` ) }

@ chat_muse ( Vec ChatMsg ) msgs ChatOpts o → String {
    : i n ( vec_len [ChatMsg] msgs )
    : ~ String out ( string_from `<|start|>system<|message|>You are an open source large language model trained by Meta Superintelligence Labs\n\nKnowledge cutoff: 2026-02-28.\n\nCurrent date: ` )
    ( __cm_put out ( time_format ( time_now_local ) `%Y-%m-%d` ) )
    ( string_push_str out `.` )
    // the first system message is part of the model's own system turn
    : ~ i k 0
    : ~ b said F
    ? > n 0 {
        : ChatMsg m ( vec_at [ChatMsg] msgs 0 )
        ? ( __cm_is_system m ) {
            = k 1
            : String a ( string_replace ( __cm_esc . m content ) `Reasoning effort` `Reasoning strength` )
            : String b ( string_replace a `Reasoning Effort` `Reasoning Strength` )
            : String c ( string_replace b `reasoning effort` `reasoning strength` )
            : String t ( string_replace c `REASONING EFFORT` `REASONING STRENGTH` )
            ? > ( string_len t ) 0 { ( string_push_str out `\n\n` ) ( __cm_put out t ) } {}
            = said >= ( nurl_str_find ( string_data ( string_to_lower t ) ) `reasoning strength:` ) 0
        } {}
    } {}
    ? > ( json_arr_len . o tools ) 0 {
        ( string_push_str out `\n\n` )
        ( __cm_tools . o tools out )
        // (a call is asked for, of any of several functions: the reply cannot be
        // begun with one, so the model is told)
        ? & != 0 ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) > ( json_arr_len . o tools ) 1 {
            ( string_push_str out `\nIn this turn you have to call at least one of the functions.` )
        } {}
    } {}
    ? said {} {
        ( string_push_str out `\n\nReasoning strength: ` )
        ( string_push_str out ( __cm_strength o ) )
        ( string_push_str out `.` )
    }
    ( string_push_str out `\n\n` )
    ( __cm_recipients . o tools out )
    ( string_push_str out `<|eot|>` )
    ~ < k n {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        : String body ( __cm_esc . m content )
        ? | ( __cm_is_system m ) ( _chat_is m `user` ) {
            ( string_push_str out `<|start|>` )
            ( string_push_str out ( _chat_role m ) )
            ( string_push_str out `<|message|>` )
            ( __cm_put out body )
            ( string_push_str out `<|eot|>` )
        } {}
        ? ( _chat_is m `tool` ) {
            : String name ( __cm_called msgs k )
            ( string_push_str out `<|start|>tool ` )
            ( __cm_put out ( __cm_header name ) )
            ( string_push_str out `<|message|><tool_output name="` )
            ( __cm_put out ( __cm_attr name ) )
            ( string_push_str out `">\n` )
            ( __cm_put out body )
            ( string_push_str out `\n</tool_output><|eot|>` )
        } {}
        ? ( _chat_is m `assistant` ) {
            : b why & . m has_reasoning > ( string_len . m reasoning ) 0
            ? why {
                ( string_push_str out `<|start|>assistant to=self<|message|>` )
                ( __cm_put out ( __cm_esc . m reasoning ) )
                ( string_push_str out `<|eom|>` )
            } {}
            : i nc ( vec_len [ToolCall] . m calls )
            ? > nc 0 {
                ? > ( string_len body ) 0 {
                    ( string_push_str out `<|start|>assistant to=commentary<|message|>` )
                    ( __cm_put out body )
                    ( string_push_str out `<|eom|>` )
                } {}
                : b more & < + k 1 n ( _chat_is ( vec_at [ChatMsg] msgs ? < + k 1 n + k 1 k ) `assistant` )
                : ~ i c 0
                ~ < c nc {
                    ( __cm_call ( vec_at [ToolCall] . m calls c ) out )
                    ( string_push_str out ? | more < c - nc 1 `<|eom|>` `<|eot|>` )
                    = c + c 1
                }
            } ? | > ( string_len body ) 0 ! why {
                ( string_push_str out `<|start|>assistant to=user<|message|>` )
                ( __cm_put out body )
                ( string_push_str out `<|eot|>` )
            } {}
        } {}
        = k + k 1
    }
    ( string_push_str out `<|start|>assistant` )
    ^ out
}

// What a prompt that wants the answer at once ends with, after the generation
// prompt (a JSON reply: its grammar holds from the first token).
@ chat_muse_answer → s { ^ ` to=user<|message|>` }

// What begins a forced call (ChatOpts.force: one function's name, or any —
// which can be begun only where there is one).
@ chat_muse_prefill ChatOpts o → String {
    : ~ String name ( string_clone . o force )
    ? ( nurl_str_eq ( string_data name ) ( chat_force_any ) ) {
        ? != ( json_arr_len . o tools ) 1 { ^ ( string_new ) } {}
        = name ( __cm_str ( __cm_fn . o tools 0 ) `name` )
    } {}
    : ~ String out ( string_from ` to=` )
    ( __cm_put out ( __cm_header name ) )
    ( string_push_str out `<|message|><atem:function_calls>\n<atem:invoke name="` )
    ( __cm_put out ( __cm_attr name ) )
    ( string_push_str out `">\n` )
    ^ out
}

// The calls of a reply (chat_parse_tools' rules): one an <atem:invoke>, the
// text outside the blocks the answer.
@ chat_muse_parse String text Json tools inout ToolParse r → v {
    : s ts ( string_data text )
    : i n ( string_len text )
    : ~ String content ( string_new )
    : ~ i at 0
    ~ < at n {
        : i bs ( nurl_str_find_from ts at `<atem:function_calls>` )
        : ~ String gap ( string_trim_end ( string_substr text at - ? < bs 0 n bs at ) )
        ? > at 0 { = gap ( string_trim gap ) } {}
        : i from at
        ? < bs 0 { = at n } {
            : ~ i got 0
            : ~ i p + bs 21
            // (read tag by tag, so that what a value quotes is not one)
            : ~ b more T
            ~ more {
                : i iv ( nurl_str_find_from ts p `<atem:invoke name="` )
                : i be ( nurl_str_find_from ts p `</atem:function_calls>` )
                ? | < iv 0 & >= be 0 < be iv {
                    // (the last block of a reply cut short: as far as it goes)
                    = p ? < be 0 n + be 22
                    = more F
                } {
                    : i ne ( nurl_str_find_from ts + iv 19 `">` )
                    ? | < ne 0 & >= be 0 < be ne { = p ? < be 0 n + be 22 = more F } {
                        : String name ( __cm_unattr ( string_trim ( string_substr text + iv 19 - ne + iv 19 ) ) )
                        : Json args ( json_obj_new )
                        = p ( __cm_params text + ne 2 tools name args )
                        ? > ( string_len name ) 0 {
                            ( vec_push [ToolCall] . r calls @ ToolCall { ( string_new ) name ( json_stringify args ) } )
                            = got + got 1
                        } {}
                    }
                }
            }
            = at p
            // (a block with no call in it stays text)
            ? == got 0 { = gap ( string_substr text from - at from ) } {}
        }
        ? > ( string_len gap ) 0 {
            ? > ( string_len content ) 0 { ( string_push_str content `\n\n` ) } {}
            ( __cm_put content gap )
        } {}
    }
    = . r content content
}

// The parameters of a call to `name` from `at` on, into `args`; where they
// end: past </atem:invoke>, or where something else begins.
@ __cm_params String text i at Json tools String name Json args → i {
    : s ts ( string_data text )
    : i n ( string_len text )
    : ( Slice u ) tv ( slice_of_str ts )
    : ~ i p at
    ~ T {
        : i q ( nurl_str_find_from ts p `<atem:parameter name="` )
        : i ie ( nurl_str_find_from ts p `</atem:invoke>` )
        : i ke ? < q 0 -1 ( nurl_str_find_from ts + q 22 `">` )
        ? | | < q 0 < ke 0 & >= ie 0 < ie ke {
            // (a call that is never closed ends with its block, or where
            // another begins)
            : i be ( __cm_first ts p `</atem:function_calls>` `<atem:invoke name="` n )
            ^ ? | < ie 0 < be ie be + ie 14
        } {}
        : i be ( __cm_first ts p `</atem:function_calls>` `<atem:invoke name="` n )
        ? < be q { ^ be } {}
        : String key ( __cm_unattr ( string_substr text + q 22 - ke + q 22 ) )
        : i vs + ke 2
        : String ty ( _chat_param_type tools ( string_data name ) ( string_data key ) )
        : b words != 0 ( nurl_str_eq ( string_data ty ) `string` )
        // (an object's or a list's strings may quote the closing tag; a string
        // is one only when it reads as one: `{` alone is not)
        : ~ i from vs
        : ~ i js vs
        ~ & < js n != 0 ( is_space ( slice_byte tv js ) ) { = js + js 1 }
        ? & < js n | == ( slice_byte tv js ) 123 == ( slice_byte tv js ) 91 {
            : i je ( _chat_json_end tv js )
            : b whole & >= je 0 | ! words ?? ( json_parse ( string_data ( string_substr text js - je js ) ) ) { T _ → T F _ → F }
            ? whole { = from je } {}
        } {}
        // (a tag behind the next opening is that one's: this value is never
        // closed)
        : i op ( __cm_opening tv ts from n )
        : ~ i vx ( nurl_str_find_from ts from `</atem:parameter>` )
        ? < op vx { = vx -1 } {}
        : ~ i ve vx
        ? < vx 0 {
            = ve ( __cm_block_end ts from n )
            ? < op ve { = ve op } {}
        } {}
        : String raw ( string_substr text vs - ve vs )
        : ~ b done F
        ? words {} {
            ?? ( json_parse ( string_data raw ) ) {
                T v → { : b _1 ( json_obj_set args ( string_data key ) v ) = done T }
                F _ → {}
            }
        }
        ? done {} { : b _2 ( json_obj_set args ( string_data key ) ( json_str_lit ( string_data raw ) ) ) }
        ? < vx 0 {
            ? == ve ( nurl_str_find_from ts ve `<atem:parameter name="` ) { = p ve } { ^ ve }
        } { = p + vx 17 }
    }
    ^ p
}

// Where the next parameter or call opens; n: nowhere. On a line of its own or
// right behind a tag of the format's, that is: anywhere else a value speaks of
// one. (A value with such a tag at the start of a line of its own is read as
// if it ended there: a value left open looks just the same.)
@ __cm_opening ( Slice u ) tv s ts i from i n → i {
    : ~ i at from
    ~ T {
        : i x ( __cm_first ts at `<atem:parameter name="` `<atem:invoke name="` n )
        ? >= x n { ^ n } {}
        : ~ i q - x 1
        ? & >= q from == ( slice_byte tv q ) 10 { ^ x } {}
        ~ & >= q from != 0 ( is_space ( slice_byte tv q ) ) { = q - q 1 }
        : ~ String before ( string_new )
        : i b0 ? > - q 24 from - q 24 from
        ? >= q b0 { ( string_push_window before tv b0 - + q 1 b0 ) } {}
        ? | | ( string_ends_with before `</atem:parameter>` ) ( string_ends_with before `</atem:invoke>` ) ( string_ends_with before `<atem:function_calls>` ) { ^ x } {}
        = at + x 1
    }
    ^ n
}

// The first of two tags from `from` on; n: neither.
@ __cm_first s ts i from s a s b i n → i {
    : i x ( nurl_str_find_from ts from a )
    : i y ( nurl_str_find_from ts from b )
    ^ ? & >= x 0 | < y 0 < x y x ? < y 0 n y
}

// Where a value or a call that is never closed ends: at the block's end.
@ __cm_block_end s ts i from i n → i {
    : i ie ( nurl_str_find_from ts from `</atem:invoke>` )
    : i be ( nurl_str_find_from ts from `</atem:function_calls>` )
    ^ ? & >= ie 0 | < be 0 < ie be ie ? < be 0 n be
}

: i CF_PLAIN 0  // another dialect, or a raw completion: every piece is text
: i CF_HEADER 1  // before a message's <|message|>
: i CF_SELF 2  // in the reasoning
: i CF_TEXT 3  // in a message for the user, or a call
: i CF_HIDDEN 4  // in reasoning that comes after some

: ChatFlow {
    i at
    String head  // the header so far; in the reasoning, the end of it
    b think  // the <think> block is open
    b said  // there is text outside it
    b shut  // the block is closed: a reply has one
}

@ chat_flow i style String prompt → ChatFlow {
    ? != style CHAT_MUSE { ^ @ ChatFlow { CF_PLAIN ( string_new ) F F F } } {}
    ^ @ ChatFlow { ? ( string_ends_with prompt `<|start|>assistant` ) CF_HEADER CF_TEXT ( string_new ) F F F }
}

@ chat_flow_take inout ChatFlow f String piece s raw → String {
    ? == . f at CF_PLAIN { ^ ( string_clone piece ) } {}
    ? == . f at CF_HEADER {
        ? ( nurl_str_eq raw `<|message|>` ) {} {
            ? ( nurl_str_eq raw `<|start|>` ) { ( string_clear . f head ) } { ( string_push_str . f head ( string_data piece ) ) }
            ^ ( string_new )
        }
        : i to ( nurl_str_find ( string_data . f head ) `to=` )
        : String who ? < to 0 ( string_new ) ( string_trim ( string_substr . f head + to 3 - ( string_len . f head ) + to 3 ) )
        ( string_clear . f head )
        : ~ String out ( string_new )
        ? ( nurl_str_eq ( string_data who ) `self` ) {
            // (reasoning behind text the reader has: the APIs give a reply's
            // reasoning before its answer, and it is not part of that)
            ? | . f said . f shut { = . f at CF_HIDDEN ^ out } {}
            = . f at CF_SELF
            // (one block for one message of reasoning after another)
            ( string_push_str out ? . f think `\n\n` `<think>` )
            = . f think T
            ^ out
        } {}
        = . f at CF_TEXT
        ? . f think { ( string_push_str out `</think>` ) = . f think F = . f shut T } {
            // (a call goes out as one: no white space before it)
            : b text | | == ( string_len who ) 0 != 0 ( nurl_str_eq ( string_data who ) `user` ) != 0 ( nurl_str_eq ( string_data who ) `commentary` )
            ? & . f said text { ( string_push_str out `\n\n` ) } {}
        }
        ^ out
    } {}
    // (a message begun where the last was not ended)
    ? ( nurl_str_eq raw `<|start|>` ) { = . f at CF_HEADER ( string_clear . f head ) ^ ( string_new ) } {}
    ? ( nurl_str_eq raw `<|eom|>` ) { = . f at CF_HEADER ( string_clear . f head ) ^ ( string_new ) } {}
    ? == . f at CF_SELF { ^ ( __cm_reasoned f piece ) } {}
    ? == . f at CF_HIDDEN { ^ ( string_new ) } {}
    // (a message with nothing in it is not text the reader has)
    ? & == . f at CF_TEXT > ( string_len piece ) 0 { = . f said T } {}
    ^ ( string_clone piece )
}

// A piece of the reasoning, as it goes out: the readers of the flow end the
// block at the first </think>, so one the model writes of gets a zero-width
// space before its last character. (`head`: the end of what went out, for a
// tag that comes in several pieces.)
@ __cm_reasoned inout ChatFlow f String piece → String {
    : ~ String out ( string_new )
    : ( Slice u ) pv ( slice_of_str ( string_data piece ) )
    : i n ( slice_len [u] pv )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte pv k )
        ? & == c 62 ( string_ends_with . f head `</think` ) { ( string_push_str out `​` ) } {}
        ( string_push_char out c )
        ( string_push_char . f head c )
        = k + k 1
    }
    : i h ( string_len . f head )
    ? > h 16 { = . f head ( string_substr . f head - h 16 16 ) } {}
    ^ out
}

// Is what the flow gave for a token the token's own text? (Else no record of
// the token stands for it: a header, or the white space between messages.)
@ chat_flow_own String piece String out → b { ^ ( string_eq piece out ) }

// A text the prompt began the reply with (chat_tool_prefill), as the flow
// would have given it: past its header.
@ chat_flow_prefill i style String prefill → String {
    ? != style CHAT_MUSE { ^ ( string_clone prefill ) } {}
    : i at ( nurl_str_find ( string_data prefill ) `<|message|>` )
    ? < at 0 { ^ ( string_clone prefill ) } {}
    ^ ( string_substr prefill + at 11 - ( string_len prefill ) + at 11 )
}
