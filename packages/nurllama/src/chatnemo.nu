// packages/nurllama/src/chatnemo.nu — the Nemotron models' chat dialect.
//
// ChatML with a system turn always there, the tools in it as XML, calls as
// <tool_call>\n<function=NAME>\n<parameter=KEY>\nVALUE\n</parameter>\n…, a run
// of results in one user turn, and every assistant turn opened by a think
// block: its reasoning, or an empty one — always an empty one in a turn before
// the last question.
//
//   ( chat_nemo msgs opts )   → String    the prompt
//   ( chat_nemo_is template ) → b         is it the model's?

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/ext/json.nu`
$ `chat.nu`

@ chat_nemo_is s tpl → b { ^ & >= ( nurl_str_find tpl `truncate_history_thinking` ) 0 >= ( nurl_str_find tpl `{reasoning effort: efficient}` ) 0 }

@ __cn_put inout String out String t → v { ( string_push_str out ( string_data t ) ) }

// A value as Python's str() has it, which is how the template writes one that
// is not an object: a list by its members' repr().
@ __cn_str Json j b inner inout String out → v {
    ? ( json_is_bool j ) { ( string_push_str out ? ( json_bool_val j ) `True` `False` ) ^ } {}
    ? ( json_is_null j ) { ( string_push_str out `None` ) ^ } {}
    ? ( json_is_str j ) {
        : s t ( json_str_data j )
        ? inner {} { ( string_push_str out t ) ^ }
        // (in double quotes where it has a single one and no double)
        : b dq & >= ( nurl_str_find t `'` ) 0 < ( nurl_str_find t `"` ) 0
        : String a ( string_replace ( string_from t ) `\\` `\\\\` )
        : String b_ ( string_replace a `\n` `\\n` )
        : String c ( string_replace b_ `'` ? dq `'` `\\'` )
        ( string_push_str out ? dq `"` `'` )
        ( __cn_put out c )
        ( string_push_str out ? dq `"` `'` )
        ^
    } {}
    ? ( json_is_arr j ) {
        ( string_push_str out `[` )
        : ~ i k 0
        ~ < k ( json_arr_len j ) {
            ? > k 0 { ( string_push_str out `, ` ) } {}
            ?? ( json_arr_get j k ) { T v → { ( __cn_str v T out ) } F → {} }
            = k + k 1
        }
        ( string_push_str out `]` )
        ^
    } {}
    ( _chat_pyjson j out )
}

// … an object or a list as JSON, the rest as str().
@ __cn_value Json j inout String out → v {
    ? | ( json_is_obj j ) ( json_is_arr j ) { ( _chat_pyjson j out ) } { ( __cn_str j F out ) }
}

@ __cn_tag s name String body inout String out → v {
    ( string_push_str out `\n<` ) ( string_push_str out name ) ( string_push_str out `>` )
    ( __cn_put out body )
    ( string_push_str out `</` ) ( string_push_str out name ) ( string_push_str out `>` )
}

// The keys of `j` that are none of `known` (words between spaces), a tag each.
@ __cn_extra Json j s known inout String out → v {
    ? ( json_is_obj j ) {} { ^ }
    : ( Vec String ) ks ( json_obj_keys j )
    : ~ i k 0
    ~ < k ( vec_len [String] ks ) {
        : String key ( string_clone ( vec_at [String] ks k ) )
        : ~ String word ( string_from ` ` )
        ( __cn_put word key )
        ( string_push_str word ` ` )
        ? < ( nurl_str_find known ( string_data word ) ) 0 {
            : ~ String v ( string_new )
            ?? ( json_obj_get j ( string_data key ) ) { T x → { ( __cn_value x v ) } F → {} }
            ( __cn_tag ( string_data key ) v out )
        } {}
        = k + k 1
    }
}

// j's `key` as text into a tag of that name, where it is there.
@ __cn_field Json j s key inout String out → v {
    ?? ( json_obj_get j key ) {
        T v → {
            : ~ String t ( string_new )
            ? ( nurl_str_eq key `enum` ) { ( _chat_pyjson v t ) } { ( __cn_str v F t ) }
            ( __cn_tag key ? ( nurl_str_eq key `description` ) ( string_trim t ) t out )
        }
        F → {}
    }
}

@ __cn_tools ChatOpts o inout String out → v {
    ( string_push_str out `# Tools\n\nYou have access to the following functions:\n\n<tools>` )
    : ~ i k 0
    ~ < k ( json_arr_len . o tools ) {
        : Json f ?? ( json_arr_get . o tools k ) {
            T t → ?? ( json_obj_get t `function` ) { T g → ( json_clone g ) F → ( json_clone t ) }
            F → ( json_obj_new )
        }
        ( string_push_str out `\n<function>` )
        ( __cn_field f `name` out )
        ( __cn_field f `description` out )
        ( string_push_str out `\n<parameters>` )
        ?? ( json_obj_get f `parameters` ) {
            T ps → {
                ?? ( json_obj_get ps `properties` ) {
                    T pr → {
                        : ( Vec String ) ks ? ( json_is_obj pr ) ( json_obj_keys pr ) ( vec_new [String] )
                        : ~ i p 0
                        ~ < p ( vec_len [String] ks ) {
                            : String key ( string_clone ( vec_at [String] ks p ) )
                            ( string_push_str out `\n<parameter>` )
                            ( __cn_tag `name` key out )
                            ?? ( json_obj_get pr ( string_data key ) ) {
                                T fd → {
                                    ( __cn_field fd `type` out )
                                    ( __cn_field fd `description` out )
                                    ( __cn_field fd `enum` out )
                                    ( __cn_extra fd ` name type description enum ` out )
                                }
                                F → {}
                            }
                            ( string_push_str out `\n</parameter>` )
                            = p + p 1
                        }
                    }
                    F → {}
                }
                ( __cn_extra ps ` type properties required ` out )
                ?? ( json_obj_get ps `required` ) {
                    T rq → { : ~ String t ( string_new ) ( _chat_pyjson rq t ) ( __cn_tag `required` t out ) }
                    F → {}
                }
            }
            F → {}
        }
        ( string_push_str out `\n</parameters>` )
        ( __cn_extra f ` type name description parameters ` out )
        ( string_push_str out `\n</function>` )
        = k + k 1
    }
    ( string_push_str out `\n</tools>\n\nIf you choose to call a function ONLY reply in the following format with NO suffix:\n\n<tool_call>\n<function=example_function_name>\n<parameter=example_parameter_1>\nvalue_1\n</parameter>\n<parameter=example_parameter_2>\nThis is the value for the second parameter\nthat can span\nmultiple lines\n</parameter>\n</function>\n</tool_call>\n\n<IMPORTANT>\nReminder:\n- Function calls MUST follow the specified format: an inner <function=...></function> block must be nested within <tool_call></tool_call> XML tags\n- Required parameters MUST be specified\n- You may provide optional reasoning for your function call in natural language BEFORE the function call, but NOT after\n- If there is no function call available, answer the question like normal with your current knowledge and do not tell the user about function calls\n</IMPORTANT>` )
    // (a forced tool_choice, said here as in the other dialects: the template
    // has no switch for it)
    ? > ( string_len . o force ) 0 {
        ? ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) { ( string_push_str out `\n\nYou MUST call at least one of these functions.` ) } {
            ( string_push_str out `\n\nYou MUST call the function ` )
            ( string_push_str out ( string_data . o force ) )
            ( string_push_str out `.` )
        }
    } {}
}

@ __cn_calls ChatMsg m inout String out → v {
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] . m calls ) {
        : ToolCall tc ( vec_at [ToolCall] . m calls k )
        ( string_push_str out `<tool_call>\n<function=` )
        ( string_push_str out ( string_data . tc name ) )
        ( string_push_str out `>\n` )
        ?? ( json_parse ( string_data . tc args ) ) {
            T a → {
                : ( Vec String ) ks ? ( json_is_obj a ) ( json_obj_keys a ) ( vec_new [String] )
                : ~ i p 0
                ~ < p ( vec_len [String] ks ) {
                    : String key ( string_clone ( vec_at [String] ks p ) )
                    ( string_push_str out `<parameter=` )
                    ( __cn_put out key )
                    ( string_push_str out `>\n` )
                    ?? ( json_obj_get a ( string_data key ) ) { T v → { ( __cn_value v out ) } F → {} }
                    ( string_push_str out `\n</parameter>\n` )
                    = p + p 1
                }
            }
            F _ → {}
        }
        ( string_push_str out `</function>\n</tool_call>\n` )
        = k + k 1
    }
}

// An assistant turn's text, its think block first; before the last question
// (`old`) an empty one in its place.
@ __cn_said ChatMsg m b old → String {
    : ~ String c ( string_clone . m content )
    ? & . m has_reasoning > ( string_len ( string_trim . m reasoning ) ) 0 {
        = c ( string_from `<think>\n` )
        ( __cn_put c . m reasoning )
        ( string_push_str c `</think>` )
        ( __cn_put c . m content )
    } {
        ? & < ( nurl_str_find ( string_data c ) `<think>` ) 0 < ( nurl_str_find ( string_data c ) `</think>` ) 0 {
            = c ( string_from `<think></think>` )
            ( __cn_put c . m content )
        } {}
    }
    ? old {} { ^ ( string_trim c ) }
    : b calls > ( vec_len [ToolCall] . m calls ) 0
    : s cs ( string_data c )
    : ~ i cut -1
    : ~ i at ( nurl_str_find cs `</think>` )
    ~ >= at 0 { = cut + at 8 = at ( slice_find_bytes ( string_bytes c ) cut ( slice_of_str `</think>` ) ) }
    : i open ( nurl_str_find cs `<think>` )
    : ~ String rest ( string_clone c )
    ? >= cut 0 {
        // (a turn without calls keeps a block it never opened)
        ? | calls >= open 0 { = rest ( string_substr c cut - ( string_len c ) cut ) } { ^ ( string_trim c ) }
    } {
        ? calls { = rest ( string_substr c 0 ? < open 0 ( string_len c ) open ) } { ^ ( string_trim c ) }
    }
    : ~ String t ( string_from `<think></think>` )
    ( __cn_put t rest )
    ^ ? calls t ( string_trim t )
}

// The efforts that ask for shorter reasoning (the template's medium_effort;
// OpenAI's words for less than its most).
@ __cn_short ChatOpts o → b {
    : s e ( string_data . o effort )
    ^ | | != 0 ( nurl_str_eq e `medium` ) != 0 ( nurl_str_eq e `low` ) != 0 ( nurl_str_eq e `minimal` )
}

@ chat_nemo ( Vec ChatMsg ) msgs ChatOpts o → String {
    : i n ( vec_len [ChatMsg] msgs )
    : ~ i k 0
    : ~ String out ( string_from `<|im_start|>system\n` )
    ? & > n 0 ( _chat_is ( vec_at [ChatMsg] msgs ? > n 0 0 0 ) `system` ) {
        ( __cn_put out . ( vec_at [ChatMsg] msgs 0 ) content )
        = k 1
    } {}
    ? > ( json_arr_len . o tools ) 0 {
        ? & == k 1 > ( string_len . ( vec_at [ChatMsg] msgs 0 ) content ) 0 { ( string_push_str out `\n\n` ) } {}
        ( __cn_tools o out )
    } {}
    ( string_push_str out `<|im_end|>\n` )
    : ~ i last -1
    : ~ i j k
    ~ < j n { ? ( _chat_is ( vec_at [ChatMsg] msgs j ) `user` ) { = last j } {} = j + j 1 }
    : i first k
    ~ < k n {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        ? ( _chat_is m `assistant` ) {
            ( string_push_str out `<|im_start|>assistant\n` )
            ( __cn_put out ( __cn_said m < k last ) )
            ? > ( vec_len [ToolCall] . m calls ) 0 {
                ( string_push_str out `\n` )
                ( __cn_calls m out )
            } {}
            ( string_push_str out `<|im_end|>\n` )
        } ? ( _chat_is m `tool` ) {
            ? & > k first ! ( _chat_is ( vec_at [ChatMsg] msgs - k 1 ) `tool` ) { ( string_push_str out `<|im_start|>user\n` ) } {}
            ( string_push_str out `<tool_response>\n` )
            ( __cn_put out . m content )
            ( string_push_str out `\n</tool_response>\n` )
            : b more & < + k 1 n ( _chat_is ( vec_at [ChatMsg] msgs ? < + k 1 n + k 1 k ) `tool` )
            ? more {} { ( string_push_str out `<|im_end|>\n` ) }
        } {
            ( string_push_str out `<|im_start|>` )
            ( string_push_str out ( _chat_role m ) )
            ( string_push_str out `\n` )
            ( __cn_put out . m content )
            ? & == k last ( __cn_short o ) { ( string_push_str out `\n\n{reasoning effort: efficient}` ) } {}
            ( string_push_str out `<|im_end|>\n` )
        }
        = k + k 1
    }
    : s e ( string_data . o effort )
    : b off | == . o thinking 0 & != . o thinking 1 | != 0 ( nurl_str_eq e `none` ) != 0 ( nurl_str_eq e `off` )
    ( string_push_str out ? off `<|im_start|>assistant\n<think></think>` `<|im_start|>assistant\n<think>\n` )
    ^ out
}
