// packages/nurllama/src/chat.nu — chat templates.
//
// Turns a message list into the exact prompt string a chat-tuned model
// was trained on. The template is chosen from the model's own GGUF
// metadata: `tokenizer.chat_template` is matched against the shapes we
// know, and the architecture/BOS conventions fill the rest — so a model
// carries its own dialect and the caller never guesses.
//
//   ( chat_style_of g )              → i           CHAT_* below
//   ( chat_render style msgs )       → String      prompt for generation
//   ( chat_stop_matches style piece ) → b          stop-token text guard
//
// Styles:
//   CHAT_LLAMA2   [INST] <<SYS>>…<</SYS>> user [/INST] assistant </s>
//   CHAT_LLAMA3   <|start_header_id|>role<|end_header_id|>…<|eot_id|>
//   CHAT_CHATML   <|im_start|>role\n…<|im_end|>   (qwen, many finetunes)
//   CHAT_CHATML_NT  ChatML whose template thinks only when asked
//                 (Qwen3.5, Qwen3.8: `enable_thinking is defined and
//                 enable_thinking is true`): by default its generation
//                 prompt closes an empty <think></think> block, so the
//                 model answers instead of reasoning aloud.
//   CHAT_PHI3     <|user|>\n…<|end|>\n<|assistant|>\n  (phi-3/3.5/4)
//   CHAT_GEMMA    <start_of_turn>user\n…<end_of_turn>  (gemma; the
//                 assistant's role is spelled "model", and gemma has NO
//                 system role — the system prompt folds into the first
//                 user turn, which is what its own template does)
//   CHAT_GLM5     [gMASK]<sop><|system|>…<|user|>…<|assistant|>…  (GLM-5,
//                 GLM-5.1: no newlines between turns; an earlier assistant
//                 turn is `</think>` + its answer, the last one keeps its
//                 <think>reasoning</think>; the generation prompt opens
//                 <think>)
//   CHAT_GLM53    GLM-5.2 / GLM-5.3: the same turns, opened by the
//                 template's `<|system|>Reasoning Effort: Max` (its default
//                 effort), and an assistant turn always carries its
//                 <think>…</think> block, empty when it has none
//   CHAT_GEMMA4   <|turn>user\n…<turn|>\n  (gemma4: a system turn of its
//                 own, which also carries `<|think|>` when thinking is
//                 asked for; the model reasons in <|channel>thought\n…
//                 <channel|>, and the generation prompt closes an empty
//                 such channel unless thinking is on)
//   CHAT_QWEN4    Qwen4: ChatML opened by the template's own system turn
//                 `Reasoning effort is set to E.` (xhigh | high | low |
//                 off; the tools follow it there), every assistant turn
//                 written <think>reasoning</think>answer, tool results in
//                 turns of their own role; the generation prompt opens
//                 <think> (closes it at once when the effort is off), so
//                 the reply reasons from its first token.
//   CHAT_MISTRAL  [INST]…[/INST] after a [MODEL_SETTINGS] with the
//                 reasoning effort; [THINK]…[/THINK] opened by the model
//                 itself, its own tool tags (Mistral's reasoning models)
//   CHAT_MUSE     <|start|>role<|message|>…<|eot|>, the assistant's messages
//                 addressed (` to=self` its reasoning), calls in
//                 <atem:function_calls> (Muse Glimmer: chatmuse.nu)
//   CHAT_NEMO     ChatML with a system turn always there, its tools as XML, an
//                 assistant's reasoning kept only after the last question
//                 (NVIDIA's Nemotron models: chatnemo.nu)
//   CHAT_PLAIN    no template — the messages are concatenated; a base
//                 (non-chat) model gets its raw prompt, which is the
//                 honest thing to do rather than inventing turns.
//
// A ChatMsg's role is one of `system` / `user` / `assistant`. An assistant
// message may carry its reasoning separately (OpenAI's `reasoning_content`,
// ollama's `thinking`) — a template that reads m.reasoning_content gets it.
//
// ChatOpts are the template's own switches, rendered as the template
// renders them: `effort` (GLM-5.3's reasoning_effort: low | high, any other
// value Max, its default) and `thinking` (GLM-5's enable_thinking: 0 = off
// — the generation prompt closes the think block at once —, 1 = on, -1 =
// not given).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/core/option.nu`
$ `stdlib/core/slice.nu`
$ `stdlib/core/char.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/ext/json.nu`
$ `stdlib/ext/uuid.nu`
$ `deps/gguf/src/gguf.nu`
$ `chatmuse.nu`
$ `chatnemo.nu`

: i CHAT_PLAIN 0
: i CHAT_LLAMA2 1
: i CHAT_LLAMA3 2
: i CHAT_CHATML 3
: i CHAT_GEMMA 4
: i CHAT_PHI3 5
: i CHAT_BAILING 6
: i CHAT_CHATML_NT 7
: i CHAT_GLM5 8
: i CHAT_GLM53 9
: i CHAT_GEMMA4 10
: i CHAT_QWEN4 11
: i CHAT_MISTRAL 12
: i CHAT_MUSE 13
: i CHAT_NEMO 14

: i TOOLS_JSON 1
: i TOOLS_XML 2
: i TOOLS_MISTRAL 3
: i TOOLS_ATEM 4

// ChatOpts.force for tool_choice `required`: no function can be named it
// (OpenAI's names are [A-Za-z0-9_-]), so a function called `required`
// stays a function.
@ chat_force_any → s { ^ `*` }

// One function call of an assistant turn (OpenAI's tool_calls[k]):
// `args` is the text of a JSON object.
: ToolCall {
    String id
    String name
    String args
}

: ChatMsg {
    String role
    String content
    b has_reasoning
    String reasoning
    ( Vec ToolCall ) calls  // an assistant turn's function calls
    String call_id  // a tool result's: the id of the call it answers ("" not said)
}

@ chat_msg s role s content → ChatMsg {
    ^ @ ChatMsg { ( string_from role ) ( string_from content ) F ( string_new ) ( vec_new [ToolCall] ) ( string_new ) }
}

// An assistant message with its reasoning given apart from its text.
@ chat_msg_r s role s content s reasoning → ChatMsg {
    ^ @ ChatMsg { ( string_from role ) ( string_from content ) T ( string_from reasoning ) ( vec_new [ToolCall] ) ( string_new ) }
}

// The template's switches, and the functions the model may call:
// `tools` the request's tool list (an array of {type, function}), `tfmt`
// how the model writes a call (TOOLS_*), `force` OpenAI's tool_choice
// beyond auto — chat_force_any (`required`), or the one function's name.
: ChatOpts {
    String effort
    i thinking
    Json tools
    i tfmt
    String force
}

@ chat_opts_none → ChatOpts { ^ @ ChatOpts { ( string_new ) -1 ( json_arr_new ) TOOLS_JSON ( string_new ) } }

// Pick the style from the model's own chat template (substring match on
// the marker tokens each dialect must contain), falling back to PLAIN
// when the model ships no template — a base model, honestly served.
@ chat_style_of Gguf g → i {
    : s tpl ( gguf_kv_str_or g `tokenizer.chat_template` `` )
    ? > ( nurl_str_len tpl ) 0 {
        // gemma4 before gemma: its template may still spell the older
        // turn markers in a comment
        ? >= ( nurl_str_find tpl `<|turn>` ) 0 { ^ CHAT_GEMMA4 } {}
        // GLM before the other `<|assistant|>` dialects: its turn tags are
        // phi3's, its format is not
        ? >= ( nurl_str_find tpl `[gMASK]<sop>` ) 0 {
            ? >= ( nurl_str_find tpl `Reasoning Effort` ) 0 { ^ CHAT_GLM53 } {}
            ^ CHAT_GLM5
        } {}
        ? >= ( nurl_str_find tpl `<|im_start|>` ) 0 {
            // Qwen4 before the other ChatML dialects: its system turn
            // always states the reasoning effort
            ? >= ( nurl_str_find tpl `Reasoning effort is set to ` ) 0 { ^ CHAT_QWEN4 } {}
            ? ( chat_nemo_is tpl ) { ^ CHAT_NEMO } {}
            ? >= ( nurl_str_find tpl `enable_thinking is defined and enable_thinking is true` ) 0 { ^ CHAT_CHATML_NT } {}
            ^ CHAT_CHATML
        } {}
        ? >= ( nurl_str_find tpl `<|start_header_id|>` ) 0 { ^ CHAT_LLAMA3 } {}
        // Mistral's reasoning models before llama2, whose turn tags they share
        ? >= ( nurl_str_find tpl `[MODEL_SETTINGS]` ) 0 { ^ CHAT_MISTRAL } {}
        ? >= ( nurl_str_find tpl `[INST]` ) 0 { ^ CHAT_LLAMA2 } {}
        ? >= ( nurl_str_find tpl `<atem:function_calls>` ) 0 { ^ CHAT_MUSE } {}
        ? >= ( nurl_str_find tpl `<start_of_turn>` ) 0 { ^ CHAT_GEMMA } {}
        ? >= ( nurl_str_find tpl `<|assistant|>` ) 0 { ^ CHAT_PHI3 } {}
        ? >= ( nurl_str_find tpl `<role>HUMAN</role>` ) 0 { ^ CHAT_BAILING } {}
    } {}
    ^ CHAT_PLAIN
}

// How the model's template writes function calls (OpenAI `tools`):
//   TOOLS_XML   Qwen3.5 / 3.8 / Qwen3-Coder: <tool_call>\n<function=NAME>\n
//               <parameter=KEY>\nVALUE\n</parameter>\n…</function>\n</tool_call>,
//               the tools listed first in the system turn
//   TOOLS_JSON  Hermes / Qwen2.5 / Qwen3: <tool_call>\n{"name": …,
//               "arguments": {…}}\n</tool_call>, after the system prompt —
//               and the form every other template is given, a convention
//               instruction-tuned models follow
//   TOOLS_MISTRAL  CHAT_MISTRAL's own: [TOOL_CALLS]NAME[ARGS]{…}, the tools in
//               [AVAILABLE_TOOLS], a result in [TOOL_RESULTS]
//   TOOLS_ATEM  CHAT_MUSE's own (chatmuse.nu)
// A tool's result goes back as <tool_response>\n…\n</tool_response> in a
// user turn, in the first two.

// Whether the model's own template takes tools (it names them): a
// template that does not was not trained to call any, and the web chat
// does not offer it its MCP servers' (an API client may still send tools:
// they are given in the convention above).
@ chat_takes_tools Gguf g → b {
    : s tpl ( gguf_kv_str_or g `tokenizer.chat_template` `` )
    ^ >= ( nurl_str_find tpl `tools` ) 0
}

@ chat_tool_fmt_of Gguf g → i {
    : s tpl ( gguf_kv_str_or g `tokenizer.chat_template` `` )
    ? >= ( nurl_str_find tpl `<function=` ) 0 { ^ TOOLS_XML } {}
    ? >= ( nurl_str_find tpl `[MODEL_SETTINGS]` ) 0 { ^ TOOLS_MISTRAL } {}
    ? >= ( nurl_str_find tpl `<atem:function_calls>` ) 0 { ^ TOOLS_ATEM } {}
    ^ TOOLS_JSON
}

@ _chat_role ChatMsg m → s { ^ ( string_data . m role ) }

@ __chat_text ChatMsg m → s { ^ ( string_data . m content ) }

// What stands for image `k` of a request in a message's text until a prompt
// is made of it (chat_spell_images): its number between two words of this
// process's own, each a random one beside U+FDD0 (a code point Unicode keeps
// for a program's own use) — so no text that comes in has it, and an image
// stays its message's wherever a template puts that. The words a dialect has
// for an image may well be what somebody asks about.
@ __chat_mark0 → ( Locked String ) { ^ ( locked_new [String] ( uuid_v4 ) ) }

: ( Locked String ) g_chat_mark ( __chat_mark0 )

@ __chat_mark_open → String {
    : String o ( string_from `﷐` )
    ( string_push_str o ( string_data ( locked_get [String] g_chat_mark ) ) )
    ( string_push_char o 58 )
    ^ o
}

@ __chat_mark_close → String {
    : String o ( string_from `:` )
    ( string_push_str o ( string_data ( locked_get [String] g_chat_mark ) ) )
    ( string_push_str o `﷐` )
    ^ o
}

@ chat_image_mark i k → String {
    : String o ( __chat_mark_open )
    ( string_push_int o k )
    ( string_push_str o ( string_data ( __chat_mark_close ) ) )
    ^ o
}

// A text with its images as the model spells them — `tekken`: Mistral's [IMG],
// else Qwen-VL's words; its vocabulary's matter, whatever the chat template —
// and the placeholders in it, in order: the number of the image behind each, -1 for one somebody
// wrote — the token is the same.
: ChatSpelled { String text ( Vec i ) pads }

@ chat_spell_images b tekken String marked → ChatSpelled {
    : ( Vec i ) pads ( vec_new [i] )
    : String open ( __chat_mark_open )
    : String close ( __chat_mark_close )
    : s pad ? tekken `[IMG]` `<|image_pad|>`
    : ( Slice u ) tv ( slice_of_str ( string_data marked ) )
    : ( Slice u ) pv ( slice_of_str pad )
    : ( Slice u ) ov ( slice_of_str ( string_data open ) )
    : i n ( slice_len [u] tv )
    : i np ( slice_len [u] pv )
    : i no ( slice_len [u] ov )
    : i nc ( string_len close )
    : i p0 ( slice_byte pv 0 )
    : i o0 ( slice_byte ov 0 )
    : String out ( string_with_cap + n 64 )
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte tv k )
        ? & & == c o0 <= + k no n ( slice_bytes_eq ( slice_window [u] tv k no ) ov ) {
            : ~ i num 0
            = k + k no
            ~ & < k n != ( slice_byte tv k ) 58 { = num + * num 10 - ( slice_byte tv k ) 48 = k + k 1 }
            = k + k nc
            ( vec_push [i] pads num )
            ( string_push_str out ? tekken `[IMG]` `<|vision_start|><|image_pad|><|vision_end|>` )
        } {
            ? & & == c p0 <= + k np n ( slice_bytes_eq ( slice_window [u] tv k np ) pv ) { ( vec_push [i] pads -1 ) } {}
            ( string_push_char out c )
            = k + k 1
        }
    }
    ^ @ ChatSpelled { out pads }
}

@ _chat_is ChatMsg m s want → b { ^ ? ( nurl_str_eq ( _chat_role m ) want ) T F }

// llama-2: one [INST] block per user turn, the system prompt folded
// into the FIRST block, assistant replies closed with </s>.
@ __chat_llama2 ( Vec ChatMsg ) msgs → String {
    : String out ( string_new )
    : ~ String sys ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `system` ) {
                    = sys ( string_from ( __chat_text m ) )
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    : ~ b first T
    = k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `user` ) {
                    ( string_push_str out `[INST] ` )
                    ? & first > ( string_len sys ) 0 {
                        ( string_push_str out `<<SYS>>\n` )
                        ( string_push_str out ( string_data sys ) )
                        ( string_push_str out `\n<</SYS>>\n\n` )
                    } {}
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out ` [/INST] ` )
                    = first F
                } {}
                ? ( _chat_is m `assistant` ) {
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out ` </s>` )
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ out
}

@ __chat_llama3 ( Vec ChatMsg ) msgs → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ( string_push_str out `<|start_header_id|>` )
                ( string_push_str out ( _chat_role m ) )
                ( string_push_str out `<|end_header_id|>\n\n` )
                ( string_push_str out ( __chat_text m ) )
                ( string_push_str out `<|eot_id|>` )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `<|start_header_id|>assistant<|end_header_id|>\n\n` )
    ^ out
}

@ __chat_chatml ( Vec ChatMsg ) msgs b nothink → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ( string_push_str out `<|im_start|>` )
                ( string_push_str out ( _chat_role m ) )
                ( string_push_char out 10 )
                ( string_push_str out ( __chat_text m ) )
                ( string_push_str out `<|im_end|>\n` )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `<|im_start|>assistant\n` )
    ? nothink { ( string_push_str out `<think>\n\n</think>\n\n` ) } {}
    ^ out
}

// phi-3: <|ROLE|>\n … <|end|>\n per turn, system included, then the open
// <|assistant|> tag the model completes.
@ __chat_phi3 ( Vec ChatMsg ) msgs → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ( string_push_str out `<|` )
                ( string_push_str out ( _chat_role m ) )
                ( string_push_str out `|>\n` )
                ( string_push_str out ( __chat_text m ) )
                ( string_push_str out `<|end|>\n` )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `<|assistant|>\n` )
    ^ out
}

// gemma: <start_of_turn>ROLE\n … <end_of_turn>\n, where the assistant is
// called "model". gemma's own template REJECTS a system role, so a system
// prompt is prepended to the first user turn (two newlines), exactly as the
// upstream template does.
@ __chat_gemma ( Vec ChatMsg ) msgs → String {
    : String out ( string_new )
    : ~ String sys ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `system` ) {
                    = sys ( string_from ( __chat_text m ) )
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    : ~ b first T
    = k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `system` ) {} {
                    : b usr ( _chat_is m `user` )
                    ( string_push_str out `<start_of_turn>` )
                    ( string_push_str out ? usr `user` `model` )
                    ( string_push_char out 10 )
                    ? & & usr first > ( string_len sys ) 0 {
                        ( string_push_str out ( string_data sys ) )
                        ( string_push_str out `\n\n` )
                    } {}
                    ? usr { = first F } {}
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out `<end_of_turn>\n` )
                }
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `<start_of_turn>model\n` )
    ^ out
}

// The reasoning a reply writes between `chat_think_open` and
// `chat_think_close` (ollama's thinking, OpenAI's reasoning_content):
// gemma4's thought channel, Mistral's [THINK] tags, every other dialect's
// <think> block.
@ chat_think_open i style → s { ^ ? == style CHAT_GEMMA4 `<|channel>thought\n` ? == style CHAT_MISTRAL `[THINK]` `<think>` }

@ chat_think_close i style → s { ^ ? == style CHAT_GEMMA4 `<channel|>` ? == style CHAT_MISTRAL `[/THINK]` `</think>` }

// What a reply opens a function call with.
@ chat_call_open i style → s { ^ ? == style CHAT_MISTRAL `[TOOL_CALLS]` ? == style CHAT_MUSE `<atem:function_calls>` `<tool_call>` }

// Whether the prompt leaves the reply inside its reasoning (GLM's end with
// <think>): the reply reasons from its first token.
@ chat_think_opened i style String prompt → b {
    : String open ( string_trim_end ( string_from ( chat_think_open style ) ) )
    ^ ( string_ends_with ( string_trim_end prompt ) ( string_data open ) )
}

// gemma4's strip_thinking: a model turn's text without its thought
// channels (`<|channel>…<channel|>`), trimmed.
@ __chat_g4_strip String t → String {
    : ( Vec String ) parts ( string_split t `<channel|>` )
    : ~ String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [String] parts ) {
        : String part ( vec_at [String] parts k )
        : String keep ( __chat_before_first part `<|channel>` )
        ( string_push_str out ( string_data keep ) )
        = k + k 1
    }
    ^ ( string_trim out )
}

// gemma4, as its template renders text messages: a leading system (or
// developer) message, or thinking asked for, opens a system turn of its
// own (`<|think|>` first when thinking); the assistant is "model", and
// consecutive assistant messages continue one model turn. An assistant
// message after the last user one carries its reasoning in a thought
// channel; its text loses any. The template's `bos_token` is the
// tokenizer's (it adds BOS), so it is not written here. The generation
// prompt opens a model turn and, unless thinking is on, closes an empty
// thought channel so the model answers at once.
@ __chat_gemma4 ( Vec ChatMsg ) msgs ChatOpts o → String {
    : String out ( string_new )
    : b think == . o thinking 1
    : i n ( vec_len [ChatMsg] msgs )
    : ~ b sys_first F
    ? > n 0 {
        : ChatMsg m0 ( vec_at [ChatMsg] msgs 0 )
        = sys_first | ( _chat_is m0 `system` ) ( _chat_is m0 `developer` )
    } {}
    ? | think sys_first {
        ( string_push_str out `<|turn>system\n` )
        ? think { ( string_push_str out `<|think|>\n` ) } {}
        ? sys_first { ( string_push_str out ( string_data ( string_trim . ( vec_at [ChatMsg] msgs 0 ) content ) ) ) } {}
        ( string_push_str out `<turn|>\n` )
    } {}
    : i first ? sys_first 1 0
    : i last_user ( __chat_last_user msgs )
    : ~ b prev_asst F
    : ~ i k first
    ~ < k n {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        : b asst ( _chat_is m `assistant` )
        ? & asst prev_asst {} {
            ( string_push_str out `<|turn>` )
            ( string_push_str out ? asst `model` ( _chat_role m ) )
            ( string_push_char out 10 )
        }
        ? & & asst . m has_reasoning & > k last_user > ( string_len . m reasoning ) 0 {
            ( string_push_str out `<|channel>thought\n` )
            ( string_push_str out ( string_data . m reasoning ) )
            ( string_push_str out `\n<channel|>` )
        } {}
        ( string_push_str out ( string_data ? asst ( __chat_g4_strip . m content ) ( string_trim . m content ) ) )
        // (an assistant message the next one continues leaves its turn open)
        : b next_asst & < + k 1 n ( _chat_is ( vec_at [ChatMsg] msgs + k 1 ) `assistant` )
        ? & asst next_asst {} { ( string_push_str out `<turn|>\n` ) }
        = prev_asst asst
        = k + k 1
    }
    ( string_push_str out `<|turn>model\n` )
    ? think {} { ( string_push_str out `<|channel>thought\n<channel|>` ) }
    ^ out
}

// Qwen4's reasoning effort as its template settles it from the request:
// enable_thinking false is `off`; else the reasoning_effort given, `high`
// when none is. The template refuses a value of its own set (xhigh, high,
// low, off) it was not given and a conflict between the two switches; an
// API request is answered instead: OpenAI's `none` is off, `minimal` low,
// any other value (`medium`) high, and enable_thinking true with effort
// off thinks at high.
@ __chat_q4_effort ChatOpts o → s {
    ? == . o thinking 0 { ^ `off` } {}
    ? == 0 ( string_len . o effort ) { ^ `high` } {}
    : s e ( string_data . o effort )
    ? | ( nurl_str_eq e `off` ) ( nurl_str_eq e `none` ) { ^ ? == . o thinking 1 `high` `off` } {}
    ? | ( nurl_str_eq e `low` ) ( nurl_str_eq e `minimal` ) { ^ `low` } {}
    ? ( nurl_str_eq e `xhigh` ) { ^ `xhigh` } {}
    ^ `high`
}

// Qwen4's tool list, inside its opening system turn: each tool as
// `{"type": "function", "function": …}` (a bare function is wrapped so),
// then the call format. A forced tool_choice is said after it, as for the
// other dialects (the template has no switch for it).
@ __chat_q4_tools ChatOpts o inout String out → v {
    ( string_push_str out `\n\n# Tools\n\nYou may call one or more functions to assist with the user query.\n\nYou are provided with function signatures within <tools></tools> XML tags:\n<tools>\n` )
    : ~ i k 0
    ~ < k ( json_arr_len . o tools ) {
        ?? ( json_arr_get . o tools k ) {
            T t → {
                : ~ b as_is F
                : ~ b has_fn F
                ? ( json_is_obj t ) {
                    ?? ( json_obj_get t `function` ) { T _f → { = has_fn T } F → {} }
                    ?? ( json_obj_get t `type` ) {
                        T ty → { ? & has_fn & ( json_is_str ty ) != 0 ( nurl_str_eq ( json_str_data ty ) `function` ) { = as_is T } {} }
                        F → {}
                    }
                } {}
                ? as_is { ( _chat_pyjson t out ) } {
                    : Json w ( json_obj_new )
                    : b _1 ( json_obj_set w `type` ( json_str_lit `function` ) )
                    ?? ( json_obj_get t `function` ) {
                        T f → { : b _2 ( json_obj_set w `function` ( json_clone f ) ) }
                        F → { : b _3 ( json_obj_set w `function` ( json_clone t ) ) }
                    }
                    ( _chat_pyjson w out )
                }
                ( string_push_char out 10 )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `</tools>\n\nIf you choose to call a function, use exactly this format:\n<tool_call>\n<function={function-name}>\n<parameter={parameter-name}>\n{parameter-value}\n</parameter>\n</function>\n</tool_call>` )
    ? > ( string_len . o force ) 0 {
        ? ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) {
            ( string_push_str out `\n\nYou MUST call at least one of these functions.` )
        } {
            ( string_push_str out `\n\nYou MUST call the function ` )
            ( string_push_str out ( string_data . o force ) )
            ( string_push_str out `.` )
        }
    } {}
}

// An assistant turn's calls as Qwen4 writes them: right after its answer,
// one <tool_call> block after another with nothing between, each argument
// a <parameter=…> (a string as it is, any other value as JSON).
@ __chat_q4_calls ChatMsg m inout String out → v {
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] . m calls ) {
        : ToolCall tc ( vec_at [ToolCall] . m calls k )
        ( string_push_str out `<tool_call>\n<function=` )
        ( string_push_str out ( string_data . tc name ) )
        ( string_push_str out `>\n` )
        ?? ( json_parse ( string_data . tc args ) ) {
            T args → {
                ? ( json_is_obj args ) {
                    : ( Vec String ) ks ( json_obj_keys args )
                    : ~ i p 0
                    ~ < p ( vec_len [String] ks ) {
                        : String key ( string_clone ( vec_at [String] ks p ) )
                        ( string_push_str out `<parameter=` )
                        ( string_push_str out ( string_data key ) )
                        ( string_push_str out `>\n` )
                        ?? ( json_obj_get args ( string_data key ) ) {
                            T v → { ? ( json_is_str v ) { ( string_push_str out ( json_str_data v ) ) } { ( _chat_pyjson v out ) } }
                            F → {}
                        }
                        ( string_push_str out `\n</parameter>\n` )
                        = p + p 1
                    }
                } {}
            }
            F _ → {}
        }
        ( string_push_str out `</function>\n</tool_call>` )
        = k + k 1
    }
}

// Qwen4 (its template, preserve_thinking at its default true): the opening
// system turn states the effort (and lists the tools); a system or
// developer message is a system turn of its own, a user one a user turn,
// both as given. An assistant turn is <think> + its reasoning given apart
// (trimmed; none is empty) + </think> + its trimmed answer + its calls; a
// tool result is a `tool` turn, its text followed by a newline. The
// generation prompt opens <think>, and closes it at once when the effort is
// off. Tool results are kept in the order given (the template sorts a run
// of them by their tool_call_id).
@ __chat_qwen4 ( Vec ChatMsg ) msgs ChatOpts o → String {
    : s eff ( __chat_q4_effort o )
    : ~ String out ( string_from `<|im_start|>system\nReasoning effort is set to ` )
    ( string_push_str out eff )
    ( string_push_char out 46 )
    ? > ( json_arr_len . o tools ) 0 { ( __chat_q4_tools o out ) } {}
    ( string_push_str out `<|im_end|>\n` )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        : b user ( _chat_is m `user` )
        ? | | user ( _chat_is m `system` ) ( _chat_is m `developer` ) {
            ( string_push_str out `<|im_start|>` )
            ( string_push_str out ? user `user` `system` )
            ( string_push_char out 10 )
            ( string_push_str out ( __chat_text m ) )
            ( string_push_str out `<|im_end|>\n` )
        } {}
        ? ( _chat_is m `assistant` ) {
            ( string_push_str out `<|im_start|>assistant\n<think>` )
            ? . m has_reasoning {
                : String r ( string_trim . m reasoning )
                ( string_push_str out ( string_data r ) )
            } {}
            ( string_push_str out `</think>` )
            : String c ( string_trim . m content )
            ( string_push_str out ( string_data c ) )
            ( __chat_q4_calls m out )
            ( string_push_str out `<|im_end|>\n` )
        } {}
        ? ( _chat_is m `tool` ) {
            ( string_push_str out `<|im_start|>tool\n` )
            ( string_push_str out ( __chat_text m ) )
            ( string_push_str out `\n<|im_end|>\n` )
        } {}
        = k + k 1
    }
    ( string_push_str out `<|im_start|>assistant\n<think>` )
    ? ( nurl_str_eq eff `off` ) { ( string_push_str out `</think>` ) } {}
    ^ out
}

// Mistral's reasoning effort: its template takes low, high or max and
// refuses any other. An API request is answered instead: no thinking and
// OpenAI's `none` and `minimal` are the least of them, `medium` is high,
// `xhigh` max; `high` when none is given.
@ __chat_mi_effort ChatOpts o → s {
    ? == . o thinking 0 { ^ `low` } {}
    : s e ( string_data . o effort )
    ? | | | ( nurl_str_eq e `low` ) ( nurl_str_eq e `minimal` ) ( nurl_str_eq e `none` ) ( nurl_str_eq e `off` ) { ^ `low` } {}
    ? | ( nurl_str_eq e `max` ) ( nurl_str_eq e `xhigh` ) { ^ `max` } {}
    ^ `high`
}

// The tool list as Mistral's template gives it: each function's name,
// description ("" when it has none) and parameters ({}), in this order.
@ __chat_mi_tools ChatOpts o inout String out → v {
    ( string_push_str out `[AVAILABLE_TOOLS][` )
    : ~ i k 0
    ~ < k ( json_arr_len . o tools ) {
        ?? ( json_arr_get . o tools k ) {
            T t → {
                : Json f ?? ( json_obj_get t `function` ) { T x → x F → t }
                ? > k 0 { ( string_push_str out `, ` ) } {}
                ( string_push_str out `{"type": "function", "function": {"name": ` )
                ?? ( json_obj_get f `name` ) { T v → { ( _chat_pyjson v out ) } F → { ( string_push_str out `""` ) } }
                ( string_push_str out `, "description": ` )
                : ~ b said F
                ?? ( json_obj_get f `description` ) {
                    T v → { ? & ( json_is_str v ) > ( nurl_str_len ( json_str_data v ) ) 0 { ( _chat_pyjson v out ) = said T } {} }
                    F → {}
                }
                ? said {} { ( string_push_str out `""` ) }
                ( string_push_str out `, "parameters": ` )
                = said F
                ?? ( json_obj_get f `parameters` ) {
                    T v → { ? ( json_is_obj v ) { ( _chat_pyjson v out ) = said T } {} }
                    F → {}
                }
                ? said {} { ( string_push_str out `{}` ) }
                ( string_push_str out `}}` )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `][/AVAILABLE_TOOLS]` )
}

@ __chat_mi_result ChatMsg m inout String out → v {
    ( string_push_str out `[TOOL_RESULTS]` )
    ( string_push_str out ( __chat_text m ) )
    ( string_push_str out `[/TOOL_RESULTS]` )
}

// The run of tool results msgs[a … b]: a result says nothing of the call it
// answers, the model pairs them by position — so they go in the order of
// the calls of the assistant's turn before them, those that answer none of
// its ids after.
@ __chat_mi_results ( Vec ChatMsg ) msgs i a i b inout String out → v {
    // (that turn: the last run of assistant messages since other results)
    : ~ i e - a 1
    ~ & >= e 0 ! | ( _chat_is ( vec_at [ChatMsg] msgs e ) `assistant` ) ( _chat_is ( vec_at [ChatMsg] msgs e ) `tool` ) { = e - e 1 }
    : ~ i f e
    ~ & >= f 0 ( _chat_is ( vec_at [ChatMsg] msgs f ) `assistant` ) { = f - f 1 }
    : ( Vec i ) done ( vec_zeroed [i] + - b a 1 )
    : ~ i t + f 1
    ~ <= t e {
        : ChatMsg turn ( vec_at [ChatMsg] msgs t )
        : ~ i c 0
        ~ < c ( vec_len [ToolCall] . turn calls ) {
            : ToolCall tc ( vec_at [ToolCall] . turn calls c )
            : ~ i j a
            ~ & <= j b > ( string_len . tc id ) 0 {
                : ChatMsg r ( vec_at [ChatMsg] msgs j )
                ? & == 0 ( vec_at [i] done - j a ) ( string_eq . r call_id . tc id ) {
                    ( __chat_mi_result r out )
                    : b _d ( vec_set [i] done - j a 1 )
                } {}
                = j + j 1
            }
            = c + c 1
        }
        = t + t 1
    }
    : ~ i j a
    ~ <= j b {
        ? == 0 ( vec_at [i] done - j a ) { ( __chat_mi_result ( vec_at [ChatMsg] msgs j ) out ) } {}
        = j + j 1
    }
}

// Mistral's reasoning models (the tokenizer v15 template): each system
// message in [SYSTEM_PROMPT] tags; before the first user turn the tools and
// [MODEL_SETTINGS] with the effort; a run of user messages one
// [INST]…[/INST], their texts a blank line apart (an image is [IMG], with no
// line before or behind it); a run of assistant ones a turn that ends with
// </s>, each message its reasoning in [THINK] tags and its text, the run's
// calls after them; each tool result in [TOOL_RESULTS] tags, in the order of
// the calls (__chat_mi_results). The model opens its own reasoning: the
// prompt ends with the turn before the reply. The template's bos_token is the
// tokenizer's (it adds it), so it is not written here.
@ __chat_mistral ( Vec ChatMsg ) msgs ChatOpts o → String {
    : ~ String out ( string_new )
    : i n ( vec_len [ChatMsg] msgs )
    : String mopen ( __chat_mark_open )
    : String mclose ( __chat_mark_close )
    : ~ b set F
    : ~ b text F  // the run has text the next message's is set apart from
    : ~ i strip -1  // the assistant message whose trailing spaces go
    : ~ i run 0  // where the run began
    : ~ i k 0
    ~ < k n {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        : s role ( _chat_role m )
        : b first | == k 0 ! ( _chat_is ( vec_at [ChatMsg] msgs - k 1 ) role )
        : b last | == k - n 1 ! ( _chat_is ( vec_at [ChatMsg] msgs + k 1 ) role )
        ? first { = run k = text F } {}
        : b asst ( _chat_is m `assistant` )
        ? | ( _chat_is m `system` ) ( _chat_is m `developer` ) {
            ( string_push_str out `[SYSTEM_PROMPT]` )
            ( string_push_str out ( __chat_text m ) )
            ( string_push_str out `[/SYSTEM_PROMPT]` )
        } {}
        ? & last ( _chat_is m `tool` ) { ( __chat_mi_results msgs run k out ) } {}
        ? ( _chat_is m `user` ) {
            ? set {} {
                = set T
                ? > ( json_arr_len . o tools ) 0 { ( __chat_mi_tools o out ) } {}
                ( string_push_str out `[MODEL_SETTINGS]{"reasoning_effort": "` )
                ( string_push_str out ( __chat_mi_effort o ) )
                ( string_push_str out `"}[/MODEL_SETTINGS]` )
            }
            ? first { ( string_push_str out `[INST]` ) } {}
            ? > ( string_len . m content ) 0 {
                ? & text ! ( string_starts_with . m content ( string_data mopen ) ) { ( string_push_str out `\n\n` ) } {}
                ( string_push_str out ( __chat_text m ) )
                = text ! ( string_ends_with . m content ( string_data mclose ) )
            } {}
            ? last { ( string_push_str out `[/INST]` ) } {}
        } {}
        ? asst {
            // a run without reasoning: its last text loses its trailing spaces
            ? first {
                = strip -1
                : ~ b think F
                : ~ i j k
                ~ & < j n ( _chat_is ( vec_at [ChatMsg] msgs j ) `assistant` ) {
                    : ChatMsg a ( vec_at [ChatMsg] msgs j )
                    ? > ( string_len . a content ) 0 { = strip j } {}
                    ? & . a has_reasoning > ( string_len . a reasoning ) 0 { = think T } {}
                    = j + j 1
                }
                ? think { = strip -1 } {}
            } {}
            ? & . m has_reasoning > ( string_len . m reasoning ) 0 {
                ( string_push_str out `[THINK]` )
                ( string_push_str out ( string_data . m reasoning ) )
                ( string_push_str out `[/THINK]` )
                = text F
            } {}
            : ~ i cl ( string_len . m content )
            ? > cl 0 {
                ? text { ( string_push_str out `\n\n` ) } {}
                ? == k strip { ~ & > cl 0 == ( string_get . m content - cl 1 ) 32 { = cl - cl 1 } } {}
                ( string_push_str out ( string_data ( string_substr . m content 0 cl ) ) )
                = text T
            } {}
            ? last {
                : ~ i j run
                ~ <= j k {
                    : ChatMsg a ( vec_at [ChatMsg] msgs j )
                    : ~ i c 0
                    ~ < c ( vec_len [ToolCall] . a calls ) {
                        : ToolCall tc ( vec_at [ToolCall] . a calls c )
                        ( string_push_str out `[TOOL_CALLS]` )
                        ( string_push_str out ( string_data . tc name ) )
                        ( string_push_str out `[ARGS]` )
                        ( string_push_str out ? > ( string_len . tc args ) 0 ( string_data . tc args ) `{}` )
                        = c + c 1
                    }
                    = j + j 1
                }
                ( string_push_str out `</s>` )
            } {}
        } {}
        = k + k 1
    }
    ^ out
}

// Base model: no invented turns — system + user text, blank-line
// separated, which is what a completion model actually expects.
@ __chat_plain ( Vec ChatMsg ) msgs → String {
    : String out ( string_new )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `assistant` ) {} {
                    ? > ( string_len out ) 0 { ( string_push_str out `\n\n` ) } {}
                    ( string_push_str out ( __chat_text m ) )
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ out
}

// The index of the last user turn, -1 when there is none.
@ __chat_last_user ( Vec ChatMsg ) msgs → i {
    : ~ i last -1
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ? ( _chat_is ( vec_at [ChatMsg] msgs k ) `user` ) { = last k } {}
        = k + k 1
    }
    ^ last
}

// Python's str.split(sep)[0] and [-1]: the text before the FIRST `sep`,
// and after the LAST (the whole text when there is none).
@ __chat_before_first String t s sep → String {
    : i at ( nurl_str_find ( string_data t ) sep )
    ? < at 0 { ^ ( string_clone t ) } {}
    ^ ( string_substr t 0 at )
}

@ __chat_after_last String t s sep → String {
    : i sl ( nurl_str_len sep )
    : ~ String rest ( string_clone t )
    : ~ i at ( nurl_str_find ( string_data rest ) sep )
    ~ >= at 0 {
        = rest ( string_substr rest + at sl - - ( string_len rest ) at sl )
        = at ( nurl_str_find ( string_data rest ) sep )
    }
    ^ rest
}

// Strip only newlines at one end (Python's rstrip('\n') / lstrip('\n')).
@ __chat_rstrip_nl String t → String {
    : ~ i n ( string_len t )
    ~ & > n 0 == ( string_get t - n 1 ) 10 { = n - n 1 }
    ^ ( string_substr t 0 n )
}

@ __chat_lstrip_nl String t → String {
    : i n ( string_len t )
    : ~ i k 0
    ~ & < k n == ( string_get t k ) 10 { = k + k 1 }
    ^ ( string_substr t k - n k )
}

// GLM-5.x, turn by turn, as its template renders text messages: no
// separator between turns; a system or user turn is its tag and its text.
// An assistant turn's reasoning is the part of its text before `</think>`
// (after any `<think>`), its answer the part after the last `</think>`.
//   glm53  GLM-5.2 / 5.3: the prompt opens with the template's default
//          `<|system|>Reasoning Effort: Max`; every assistant turn writes
//          <think>reasoning</think> (empty when it has none) and its
//          stripped answer
//   glm5   GLM-5 / 5.1: reasoning and answer lose their newlines at the
//          seam; only an assistant turn after the last user turn keeps
//          <think>reasoning</think> (and only a non-empty one), an earlier
//          one writes `</think>`
// The generation prompt is `<|assistant|><think>`: both templates reason
// by default.
@ __chat_glm ( Vec ChatMsg ) msgs b glm53 ChatOpts o → String {
    : String out ( string_from `[gMASK]<sop>` )
    ? glm53 {
        // `reasoning_effort if … in ['low', 'high'] else 'max'`, capitalised
        : s eff ( string_data . o effort )
        ( string_push_str out `<|system|>Reasoning Effort: ` )
        ( string_push_str out ? ( nurl_str_eq eff `low` ) `Low` ? ( nurl_str_eq eff `high` ) `High` `Max` )
    } {}
    : i last_user ( __chat_last_user msgs )
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        : ChatMsg m ( vec_at [ChatMsg] msgs k )
        ? ( _chat_is m `system` ) {
            ( string_push_str out `<|system|>` )
            ( string_push_str out ( __chat_text m ) )
        } {}
        ? ( _chat_is m `user` ) {
            ( string_push_str out `<|user|>` )
            ( string_push_str out ( __chat_text m ) )
        } {}
        ? ( _chat_is m `assistant` ) {
            ( string_push_str out `<|assistant|>` )
            : ~ String answer ( string_clone . m content )
            : ~ String reasoning ( string_new )
            // reasoning given apart (m.reasoning_content) is taken as it is,
            // and the text is then all answer; otherwise it is cut out of
            // the text at `</think>`
            : b has_think | . m has_reasoning >= ( nurl_str_find ( __chat_text m ) `</think>` ) 0
            ? . m has_reasoning { = reasoning ( string_clone . m reasoning ) } {}
            ? & has_think ! . m has_reasoning {
                : String head ( __chat_before_first . m content `</think>` )
                ? glm53 {
                    = reasoning ( __chat_after_last head `<think>` )
                    = answer ( __chat_after_last . m content `</think>` )
                } {
                    = reasoning ( __chat_lstrip_nl ( __chat_after_last ( __chat_rstrip_nl head ) `<think>` ) )
                    = answer ( __chat_lstrip_nl ( __chat_after_last . m content `</think>` ) )
                }
            } {}
            ? glm53 {
                ( string_push_str out `<think>` )
                ? has_think { ( string_push_str out ( string_data reasoning ) ) } {}
                ( string_push_str out `</think>` )
            } {
                // (non-empty BEFORE the strip, as the template tests it)
                : String rs ( string_trim reasoning )
                ? & > k last_user > ( string_len reasoning ) 0 {
                    ( string_push_str out `<think>` )
                    ( string_push_str out ( string_data rs ) )
                    ( string_push_str out `</think>` )
                } { ( string_push_str out `</think>` ) }
            }
            : String ans ( string_trim answer )
            ( string_push_str out ( string_data ans ) )
        } {}
        = k + k 1
    }
    // GLM-5's `'</think>' if (enable_thinking is defined and not
    // enable_thinking) else '<think>'` (GLM-5.3's template has no switch)
    ? & ! glm53 == . o thinking 0 { ( string_push_str out `<|assistant|></think>` ) } { ( string_push_str out `<|assistant|><think>` ) }
    ^ out
}

// bailing / Ling 2.0 / LLaDA2: every prompt opens with a SYSTEM turn —
// the (optional) system message, then the template's own literal
// `detailed thinking off` switch — and each turn closes with
// <|role_end|>. The generation prompt is a bare ASSISTANT role tag.
@ __chat_bailing ( Vec ChatMsg ) msgs → String {
    : String out ( string_from `<role>SYSTEM</role>` )
    : ~ i k 0
    : ~ b first_sys T
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? & first_sys ( _chat_is m `system` ) {
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out `\n` )
                } {}
            }
            F → {}
        }
        = first_sys F
        = k + k 1
    }
    ( string_push_str out `detailed thinking off<|role_end|>` )
    = k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `user` ) {
                    ( string_push_str out `<role>HUMAN</role>` )
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out `<|role_end|>` )
                } {}
                ? ( _chat_is m `assistant` ) {
                    ( string_push_str out `<role>ASSISTANT</role>` )
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out `<|role_end|>` )
                } {}
                // messages[0]'s system content is already folded into
                // the opening SYSTEM turn; a later system turn stands
                ? & ( _chat_is m `system` ) > k 0 {
                    ( string_push_str out `<role>SYSTEM</role>` )
                    ( string_push_str out ( __chat_text m ) )
                    ( string_push_str out `<|role_end|>` )
                } {}
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `<role>ASSISTANT</role>` )
    ^ out
}

// ── function calls (OpenAI tools) ────────────────────────────────────
//
// Every template but Qwen4's, Mistral's, Muse Glimmer's and Nemotron's (which
// write tools, calls and results themselves) gets them the same way: the messages are lowered to plain
// system / user / assistant turns first — the tool list into the system
// turn, an assistant turn's calls into its text, a run of tool results into
// one user turn of <tool_response> blocks — and the dialect renders those.
// For ChatML this is the model's own template to the byte (Qwen3.8's
// `tool | tojson`, its call and response layout); for another dialect it is
// the Hermes convention, which instruction-tuned models follow.

// Python's json.dumps (the templates' `tojson`): `, ` and `: ` between
// items, keys in their given order, non-ASCII as itself.
@ _chat_pyjson Json j inout String out → v {
    ? ( json_is_obj j ) {
        ( string_push_char out 123 )
        : ( Vec String ) ks ( json_obj_keys j )
        : ~ i k 0
        ~ < k ( vec_len [String] ks ) {
            ? > k 0 { ( string_push_str out `, ` ) } {}
            : String key ( string_clone ( vec_at [String] ks k ) )
            : String kt ( json_stringify ( json_str_lit ( string_data key ) ) )
            ( string_push_str out ( string_data kt ) )
            ( string_push_str out `: ` )
            ?? ( json_obj_get j ( string_data key ) ) { T v → { ( _chat_pyjson v out ) } F → { ( string_push_str out `null` ) } }
            = k + k 1
        }
        ( string_push_char out 125 )
        ^
    } {}
    ? ( json_is_arr j ) {
        ( string_push_char out 91 )
        : ~ i k 0
        ~ < k ( json_arr_len j ) {
            ? > k 0 { ( string_push_str out `, ` ) } {}
            ?? ( json_arr_get j k ) { T v → { ( _chat_pyjson v out ) } F → {} }
            = k + k 1
        }
        ( string_push_char out 93 )
        ^
    } {}
    : String t ( json_stringify j )
    ( string_push_str out ( string_data t ) )
}

// The tool list as the system turn gives it.
@ __chat_tools_prelude ChatOpts o → String {
    : ~ String out ( string_new )
    : b xml == . o tfmt TOOLS_XML
    ? xml {
        ( string_push_str out `# Tools\n\nYou have access to the following functions:\n\n<tools>` )
    } {
        ( string_push_str out `# Tools\n\nYou may call one or more functions to assist with the user query.\n\nYou are provided with function signatures within <tools></tools> XML tags:\n<tools>` )
    }
    : ~ i k 0
    ~ < k ( json_arr_len . o tools ) {
        ?? ( json_arr_get . o tools k ) {
            T t → {
                ( string_push_char out 10 )
                ( _chat_pyjson t out )
            }
            F → {}
        }
        = k + k 1
    }
    ( string_push_str out `\n</tools>` )
    ? xml {
        ( string_push_str out `\n\nIf you choose to call a function ONLY reply in the following format with NO suffix:\n\n<tool_call>\n<function=example_function_name>\n<parameter=example_parameter_1>\nvalue_1\n</parameter>\n<parameter=example_parameter_2>\nThis is the value for the second parameter\nthat can span\nmultiple lines\n</parameter>\n</function>\n</tool_call>\n\n<IMPORTANT>\nReminder:\n- Function calls MUST follow the specified format: an inner <function=...></function> block must be nested within <tool_call></tool_call> XML tags\n- Required parameters MUST be specified\n- You may provide optional reasoning for your function call in natural language BEFORE the function call, but NOT after\n- If there is no function call available, answer the question like normal with your current knowledge and do not tell the user about function calls\n</IMPORTANT>` )
    } {
        ( string_push_str out `\n\nFor each function call, return a json object with function name and arguments within <tool_call></tool_call> XML tags:\n<tool_call>\n{"name": <function-name>, "arguments": <args-json-object>}\n</tool_call>` )
    }
    // tool_choice beyond auto: said, and (chat_tool_prefill) begun
    ? > ( string_len . o force ) 0 {
        ? ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) {
            ( string_push_str out `\n\nYou MUST call at least one of these functions.` )
        } {
            ( string_push_str out `\n\nYou MUST call the function ` )
            ( string_push_str out ( string_data . o force ) )
            ( string_push_str out `.` )
        }
    } {}
    ^ out
}

// An assistant turn's calls, as its text continues with them.
@ __chat_calls_text ChatMsg m b xml → String {
    : ~ String out ( string_new )
    : b said > ( string_len ( string_trim . m content ) ) 0
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] . m calls ) {
        : ToolCall tc ( vec_at [ToolCall] . m calls k )
        : ~ Json args ( json_obj_new )
        : ~ b parsed F
        ?? ( json_parse ( string_data . tc args ) ) { T a → { = args a = parsed T } F _ → {} }
        ? xml {
            ? == k 0 { ? said { ( string_push_str out `\n\n` ) } {} } { ( string_push_char out 10 ) }
            ( string_push_str out `<tool_call>\n<function=` )
            ( string_push_str out ( string_data . tc name ) )
            ( string_push_str out `>\n` )
            ? ( json_is_obj args ) {
                : ( Vec String ) ks ( json_obj_keys args )
                : ~ i p 0
                ~ < p ( vec_len [String] ks ) {
                    : String key ( string_clone ( vec_at [String] ks p ) )
                    ( string_push_str out `<parameter=` )
                    ( string_push_str out ( string_data key ) )
                    ( string_push_str out `>\n` )
                    ?? ( json_obj_get args ( string_data key ) ) {
                        T v → { ? ( json_is_str v ) { ( string_push_str out ( json_str_data v ) ) } { ( _chat_pyjson v out ) } }
                        F → {}
                    }
                    ( string_push_str out `\n</parameter>\n` )
                    = p + p 1
                }
            } {}
            ( string_push_str out `</function>\n</tool_call>` )
        } {
            ? | > k 0 said { ( string_push_char out 10 ) } {}
            ( string_push_str out `<tool_call>\n{"name": ` )
            ( _chat_pyjson ( json_str_lit ( string_data . tc name ) ) out )
            ( string_push_str out `, "arguments": ` )
            ? parsed { ( _chat_pyjson args out ) } { ( string_push_str out ( string_data . tc args ) ) }
            ( string_push_str out `}\n</tool_call>` )
        }
        = k + k 1
    }
    ^ out
}

@ __chat_copy ChatMsg m → ChatMsg {
    ^ @ ChatMsg { ( string_clone . m role ) ( string_clone . m content ) . m has_reasoning ( string_clone . m reasoning ) ( vec_new [ToolCall] ) ( string_clone . m call_id ) }
}

// Whether the messages need lowering: tools offered, a tool result, or an
// assistant turn with calls.
@ __chat_has_tools ( Vec ChatMsg ) msgs ChatOpts o → b {
    ? > ( json_arr_len . o tools ) 0 { ^ T } {}
    : ~ i k 0
    ~ < k ( vec_len [ChatMsg] msgs ) {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → { ? | ( _chat_is m `tool` ) > ( vec_len [ToolCall] . m calls ) 0 { ^ T } {} }
            F → {}
        }
        = k + k 1
    }
    ^ F
}

@ __chat_lower ( Vec ChatMsg ) msgs ChatOpts o → ( Vec ChatMsg ) {
    : b xml == . o tfmt TOOLS_XML
    : i n ( vec_len [ChatMsg] msgs )
    : ~ ( Vec ChatMsg ) out ( vec_new [ChatMsg] )
    : ~ i k 0
    ? > ( json_arr_len . o tools ) 0 {
        // the leading system turns, one system turn with the tools
        : ~ String sys ( string_new )
        : ~ b more T
        ~ & more < k n {
            ?? ( vec_get [ChatMsg] msgs k ) {
                T m → {
                    ? ( _chat_is m `system` ) {
                        : String t ( string_trim . m content )
                        ? > ( string_len t ) 0 {
                            ? > ( string_len sys ) 0 { ( string_push_char sys 10 ) } {}
                            ( string_push_str sys ( string_data t ) )
                        } {}
                        = k + k 1
                    } { = more F }
                }
                F → { = more F }
            }
        }
        : String pre ( __chat_tools_prelude o )
        : ~ String st ( string_new )
        ? xml {
            ( string_push_str st ( string_data pre ) )
            ? > ( string_len sys ) 0 { ( string_push_str st `\n\n` ) ( string_push_str st ( string_data sys ) ) } {}
        } {
            ? > ( string_len sys ) 0 { ( string_push_str st ( string_data sys ) ) ( string_push_str st `\n\n` ) } {}
            ( string_push_str st ( string_data pre ) )
        }
        ( vec_push [ChatMsg] out ( chat_msg `system` ( string_data st ) ) )
    } {}
    ~ < k n {
        ?? ( vec_get [ChatMsg] msgs k ) {
            T m → {
                ? ( _chat_is m `tool` ) {
                    // a run of results: one user turn
                    : ~ String u ( string_new )
                    : ~ b run T
                    ~ & run < k n {
                        ?? ( vec_get [ChatMsg] msgs k ) {
                            T r → {
                                ? ( _chat_is r `tool` ) {
                                    ? > ( string_len u ) 0 { ( string_push_char u 10 ) } {}
                                    ( string_push_str u `<tool_response>\n` )
                                    ( string_push_str u ( string_data ( string_trim . r content ) ) )
                                    ( string_push_str u `\n</tool_response>` )
                                    = k + k 1
                                } { = run F }
                            }
                            F → { = run F }
                        }
                    }
                    ( vec_push [ChatMsg] out ( chat_msg `user` ( string_data u ) ) )
                } {
                    : ~ ChatMsg c ( __chat_copy m )
                    ? > ( vec_len [ToolCall] . m calls ) 0 {
                        : String tail ( __chat_calls_text m xml )
                        ( string_push_str . c content ( string_data tail ) )
                    } {}
                    ( vec_push [ChatMsg] out c )
                    = k + k 1
                }
            }
            F → { = k + k 1 }
        }
    }
    ^ out
}

// What the generation prompt is continued with so the reply is a call —
// tool_choice `required` or one function — "" otherwise, and when the
// prompt leaves the model reasoning (a call must not cut its thinking
// short). The reply's text then starts after it: a parser of the reply
// reads it with this in front (chat_parse_tools).
@ chat_tool_prefill ChatOpts o String prompt → String {
    : ~ String out ( string_new )
    ? == 0 ( string_len . o force ) { ^ out } {}
    ? == . o tfmt TOOLS_ATEM { ^ ( chat_muse_prefill o ) } {}
    ? == . o tfmt TOOLS_MISTRAL {
        ( string_push_str out `[TOOL_CALLS]` )
        ? ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) { ^ out } {}
        ( string_push_str out ( string_data . o force ) )
        ( string_push_str out `[ARGS]` )
        ^ out
    } {}
    ? ( string_ends_with ( string_trim_end prompt ) `<think>` ) { ^ out } {}
    ( string_push_str out `<tool_call>\n` )
    ? ( nurl_str_eq ( string_data . o force ) ( chat_force_any ) ) { ^ out } {}
    ? == . o tfmt TOOLS_XML {
        ( string_push_str out `<function=` )
        ( string_push_str out ( string_data . o force ) )
        ( string_push_str out `>\n` )
    } {
        ( string_push_str out `{"name": ` )
        ( _chat_pyjson ( json_str_lit ( string_data . o force ) ) out )
        ( string_push_str out `, "arguments": ` )
    }
    ^ out
}

// A reply's text split into its answer and its function calls: `content`
// is the text before the first call (trailing white space dropped),
// `calls` the calls in order, each one's arguments a JSON object's text.
// A parameter of the XML form is a string when the tool's schema says
// string, else the JSON it reads as (a number, an object, …), else its text.
// A block that is neither form stays in the content: nothing is lost.
: ToolParse {
    String content
    ( Vec ToolCall ) calls
}

// The JSON-schema type of `fname`'s parameter `pname` in `tools` ("" when
// the schema does not say).
// The type a parameter's schema gives its value: of several — a list of types,
// anyOf, oneOf — `string` where it is one of them (a value stays the text it
// is), else `boolean` (Python's words for it are no JSON), else the first that
// is not null. Empty when it says none.
@ __chat_schema_type Json sc → String {
    ?? ( json_obj_get sc `type` ) {
        T ty → {
            ? ( json_is_str ty ) { ^ ( string_from ( json_str_data ty ) ) } {}
            ^ ( __chat_one_type ty )
        }
        F → {}
    }
    ?? ( json_obj_get sc `anyOf` ) { T a → { ^ ( __chat_one_type a ) } F → {} }
    ?? ( json_obj_get sc `oneOf` ) { T a → { ^ ( __chat_one_type a ) } F → {} }
    ^ ( string_new )
}

// … of the names or the schemas in `list`.
@ __chat_one_type Json list → String {
    : ~ String one ( string_new )
    ? ( json_is_arr list ) {} { ^ one }
    : ~ i k 0
    ~ < k ( json_arr_len list ) {
        ?? ( json_arr_get list k ) {
            T x → {
                : String n ? ( json_is_str x ) ( string_from ( json_str_data x ) ) ? ( json_is_obj x ) ( __chat_schema_type x ) ( string_new )
                ? != 0 ( nurl_str_eq ( string_data n ) `string` ) { ^ n } {}
                ? | != 0 ( nurl_str_eq ( string_data n ) `boolean` ) & == 0 ( string_len one ) == 0 ( nurl_str_eq ( string_data n ) `null` ) { = one n } {}
            }
            F → {}
        }
        = k + k 1
    }
    ^ one
}

@ _chat_param_type Json tools s fname s pname → String {
    : ~ i k 0
    ~ < k ( json_arr_len tools ) {
        ?? ( json_arr_get tools k ) {
            T t → {
                : Json f ?? ( json_obj_get t `function` ) { T x → x F → t }
                ?? ( json_obj_get f `name` ) {
                    T nv → {
                        ? & ( json_is_str nv ) != 0 ( nurl_str_eq ( json_str_data nv ) fname ) {
                            ?? ( json_obj_get f `parameters` ) {
                                T ps → {
                                    ?? ( json_obj_get ps `properties` ) {
                                        T pr → {
                                            ?? ( json_obj_get pr pname ) {
                                                T pd → {
                                                    ^ ( __chat_schema_type pd )
                                                }
                                                F → {}
                                            }
                                        }
                                        F → {}
                                    }
                                }
                                F → {}
                            }
                        } {}
                    }
                    F → {}
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ ( string_new )
}

// One <tool_call> block's inside as a call; F when it is neither form.
@ __chat_parse_call String blk Json tools → ?ToolCall {
    : String b ( string_trim blk )
    : s bs ( string_data b )
    // (the XML form starts with its tag: a JSON call whose argument holds
    // `<function=` text is still JSON)
    : i fa ? != 0 ( nurl_str_starts bs `<function=` ) 0 -1
    ? >= fa 0 {
        : i fe ( nurl_str_find_from bs + fa 10 `>` )
        ? < fe 0 { ^ @ ?ToolCall { F } } {}
        : String name ( string_trim ( string_substr b + fa 10 - fe + fa 10 ) )
        : Json args ( json_obj_new )
        : ~ i at + fe 1
        : ~ b more T
        ~ more {
            : i pa ( nurl_str_find_from bs at `<parameter=` )
            ? < pa 0 { = more F } {
                : i pe ( nurl_str_find_from bs + pa 11 `>` )
                ? < pe 0 { = more F } {
                    : String key ( string_trim ( string_substr b + pa 11 - pe + pa 11 ) )
                    : ~ i vs + pe 1
                    : ~ i ve ( nurl_str_find_from bs vs `</parameter>` )
                    // (a last parameter the reply never closed runs to </function>)
                    ? < ve 0 { = ve ( nurl_str_find_from bs vs `</function>` ) } {}
                    ? < ve 0 { = ve ( string_len b ) } {}
                    // the template's one newline after the tag and before the close
                    ? & < vs ve == ( string_get b vs ) 10 { = vs + vs 1 } {}
                    : ~ i vend ve
                    ? & > vend vs == ( string_get b - vend 1 ) 10 { = vend - vend 1 } {}
                    : String raw ( string_substr b vs - vend vs )
                    : String ty ( _chat_param_type tools ( string_data name ) ( string_data key ) )
                    : ~ b done F
                    ? ( nurl_str_eq ( string_data ty ) `string` ) {} {
                        ?? ( json_parse ( string_data raw ) ) {
                            T v → {
                                : b _1 ( json_obj_set args ( string_data key ) v )
                                = done T
                            }
                            F _ → {
                                // (Python's words for them, as a template
                                // that writes str(value) has taught the model)
                                : String w ( string_trim raw )
                                : b no != 0 ( nurl_str_eq ( string_data w ) `False` )
                                ? & != 0 ( nurl_str_eq ( string_data ty ) `boolean` ) | no != 0 ( nurl_str_eq ( string_data w ) `True` ) {
                                    : b _3 ( json_obj_set args ( string_data key ) ( json_bool ! no ) )
                                    = done T
                                } {}
                                ? & > ( string_len ty ) 0 != 0 ( nurl_str_eq ( string_data w ) `None` ) {
                                    : b _4 ( json_obj_set args ( string_data key ) ( json_null ) )
                                    = done T
                                } {}
                            }
                        }
                    }
                    ? done {} { : b _2 ( json_obj_set args ( string_data key ) ( json_str_lit ( string_data raw ) ) ) }
                    = at + ve 1
                }
            }
        }
        ? == 0 ( string_len name ) { ^ @ ?ToolCall { F } } {}
        ^ @ ?ToolCall { T @ ToolCall { ( string_new ) name ( json_stringify args ) } }
    } {}
    ?? ( json_parse bs ) {
        T o → {
            ? ( json_is_obj o ) {} { ^ @ ?ToolCall { F } }
            : ~ String name ( string_new )
            ?? ( json_obj_get o `name` ) { T nv → { ? ( json_is_str nv ) { = name ( string_from ( json_str_data nv ) ) } {} } F → {} }
            ? == 0 ( string_len name ) { ^ @ ?ToolCall { F } } {}
            // the arguments: an object (or a string holding one); none,
            // null or blank is {} — anything else is not a call
            : ~ String args ( string_from `{}` )
            : ~ ? Json av ( json_obj_get o `arguments` )
            ? ( opt_is_some [Json] av ) {} { = av ( json_obj_get o `parameters` ) }
            ?? av {
                T a → {
                    ? ( json_is_obj a ) { = args ( json_stringify a ) } {
                        ? ( json_is_str a ) {
                            : String at ( string_trim ( string_from ( json_str_data a ) ) )
                            ? > ( string_len at ) 0 {
                                ?? ( json_parse ( string_data at ) ) {
                                    T ao → { ? ( json_is_obj ao ) { = args ( json_stringify ao ) } { ^ @ ?ToolCall { F } } }
                                    F _ → { ^ @ ?ToolCall { F } }
                                }
                            } {}
                        } { ? ( json_is_null a ) {} { ^ @ ?ToolCall { F } } }
                    }
                }
                F → {}
            }
            ^ @ ?ToolCall { T @ ToolCall { ( string_new ) name args } }
        }
        F _ → {}
    }
    ^ @ ?ToolCall { F }
}

// Where the JSON object starting at `from` (a `{`) ends — the index past
// its closing brace — reading strings so a brace or a `</tool_call>` inside
// one does not count; -1 when it does not close.
@ _chat_json_end ( Slice u ) v i from → i {
    : i n ( slice_len [u] v )
    : ~ i depth 0
    : ~ b instr F
    : ~ b esc F
    : ~ i k from
    ~ < k n {
        : i c ( slice_byte v k )
        ? instr {
            ? esc { = esc F } { ? == c 92 { = esc T } { ? == c 34 { = instr F } {} } }
        } {
            ? == c 34 { = instr T } {}
            ? | == c 123 == c 91 { = depth + depth 1 } {}
            ? | == c 125 == c 93 {
                = depth - depth 1
                ? == depth 0 { ^ + k 1 } {}
            } {}
        }
        = k + k 1
    }
    ^ -1
}

// Mistral's calls, `[TOOL_CALLS]NAME[ARGS]{…}` one after another, into `r`:
// chat_parse_tools' rules — the text before the first is the answer, other
// text joins it, and what is not a call stays in it. Arguments that are no
// JSON object end the reading: where they stop is anyone's guess, and a tag
// after them may be text of theirs — no call is made up from it.
@ __chat_mi_parse String text inout ToolParse r → v {
    : s ts ( string_data text )
    : i n ( string_len text )
    : ( Slice u ) tv ( slice_of_str ts )
    : i open 12  // [TOOL_CALLS]
    : ~ i at ( nurl_str_find ts `[TOOL_CALLS]` )
    : ~ String content ? < at 0 ( string_clone text ) ( string_trim_end ( string_substr text 0 at ) )
    ~ >= at 0 {
        : i ns + at open
        : i as ( nurl_str_find_from ts ns `[ARGS]` )
        : i nx ( nurl_str_find_from ts ns `[TOOL_CALLS]` )
        : ~ i upto ? < nx 0 n nx
        : ~ b ok & >= as 0 < as upto
        : ~ b lost F
        : ~ i je -1
        ? ok {
            : ~ i from + as 6
            ~ & < from n != 0 ( is_space ( slice_byte tv from ) ) { = from + from 1 }
            // (an argument may quote the call's own tags: the object's end,
            // then the next call)
            ? & < from n == ( slice_byte tv from ) 123 { = je ( _chat_json_end tv from ) } {}
            ? >= je 0 {
                ?? ( json_parse ( string_data ( string_substr text from - je from ) ) ) {
                    T args → {
                        : String name ( string_trim ( string_substr text ns - as ns ) )
                        ? > ( string_len name ) 0 {
                            ( vec_push [ToolCall] . r calls @ ToolCall { ( string_new ) name ( json_stringify args ) } )
                        } { = ok F }
                    }
                    F _ → { = lost T }
                }
            } { = lost T }
        } {}
        : ~ i rest at
        ? & ok ! lost { = rest je } {}
        : i next ? lost -1 ( nurl_str_find_from ts ? >= je 0 je ns `[TOOL_CALLS]` )
        = upto ? < next 0 n next
        : String gap ( string_trim ( string_substr text rest - upto rest ) )
        ? > ( string_len gap ) 0 {
            ? > ( string_len content ) 0 { ( string_push_str content `\n\n` ) } {}
            ( string_push_str content ( string_data gap ) )
        } {}
        = at next
    }
    = . r content content
}

// Is a function `name` among the request's tools?
@ chat_tool_offered Json tools s name → b {
    : ~ i k 0
    ~ < k ( json_arr_len tools ) {
        ?? ( json_arr_get tools k ) {
            T t → {
                : Json f ?? ( json_obj_get t `function` ) { T x → x F → t }
                ?? ( json_obj_get f `name` ) {
                    T nv → { ? & ( json_is_str nv ) != 0 ( nurl_str_eq ( json_str_data nv ) name ) { ^ T } {} }
                    F → {}
                }
            }
            F → {}
        }
        = k + k 1
    }
    ^ F
}

// A reply's calls to the request's functions; a call to another becomes text
// behind the rest, its name and its arguments.
@ chat_calls_offered ToolParse tp Json tools → ToolParse {
    : ~ String said ( string_clone . tp content )
    : ~ ( Vec ToolCall ) known ( vec_new [ToolCall] )
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] . tp calls ) {
        : ToolCall c ( vec_at [ToolCall] . tp calls k )
        ? ( chat_tool_offered tools ( string_data . c name ) ) {
            ( vec_push [ToolCall] known @ ToolCall { ( string_clone . c id ) ( string_clone . c name ) ( string_clone . c args ) } )
        } {
            ? > ( string_len said ) 0 { ( string_push_str said `\n\n` ) } {}
            ( string_push_str said ( string_data . c name ) )
            ( string_push_char said 32 )
            ( string_push_str said ( string_data . c args ) )
        }
        = k + k 1
    }
    ^ @ ToolParse { said known }
}

// Which calls of a reply the request asked for: with one function chosen
// (`only`, else ``) the calls to it, with `parallel` F the first.
@ chat_calls_asked ( Vec ToolCall ) calls s only b parallel → ( Vec ToolCall ) {
    : ~ ( Vec ToolCall ) out ( vec_new [ToolCall] )
    : ~ i k 0
    ~ < k ( vec_len [ToolCall] calls ) {
        : ToolCall c ( vec_at [ToolCall] calls k )
        : b asked | == ( nurl_str_len only ) 0 != 0 ( nurl_str_eq ( string_data . c name ) only )
        ? & asked | parallel == ( vec_len [ToolCall] out ) 0 {
            ( vec_push [ToolCall] out @ ToolCall { ( string_clone . c id ) ( string_clone . c name ) ( string_clone . c args ) } )
        } {}
        = k + k 1
    }
    ^ out
}

// The calls of a reply in the dialect `style`.
@ chat_parse_tools i style String text Json tools → ToolParse {
    : s ts ( string_data text )
    : ~ ToolParse r @ ToolParse { ( string_new ) ( vec_new [ToolCall] ) }
    ? == style CHAT_MISTRAL { ( __chat_mi_parse text r ) ^ r } {}
    ? == style CHAT_MUSE { ( chat_muse_parse text tools r ) ^ r } {}
    : i first ( nurl_str_find ts `<tool_call>` )
    ? < first 0 {
        = . r content ( string_clone text )
        ^ r
    } {}
    : ~ String content ( string_trim_end ( string_substr text 0 first ) )
    : ~ i at first
    : i n ( string_len text )
    : ( Slice u ) tv ( slice_of_str ts )
    ~ & >= at 0 < at n {
        : i bs + at 11
        // a JSON call's close is searched past its object (an argument may
        // quote `</tool_call>`)
        : ~ i from bs
        ~ & < from n != 0 ( is_space ( slice_byte tv from ) ) { = from + from 1 }
        ? & < from n == ( slice_byte tv from ) 123 {
            : i je ( _chat_json_end tv from )
            ? >= je 0 { = from je } {}
        } {}
        : ~ i be ( nurl_str_find_from ts from `</tool_call>` )
        : ~ i next -1
        ? < be 0 { = be n } { = next + be 12 }
        : String blk ( string_substr text bs - be bs )
        ?? ( __chat_parse_call blk tools ) {
            T tc → { ( vec_push [ToolCall] . r calls tc ) }
            F → {
                ? > ( string_len content ) 0 { ( string_push_str content `\n\n` ) } {}
                : i stop ? < next 0 n next
                ( string_push_str content ( string_data ( string_substr text at - stop at ) ) )
            }
        }
        ? < next 0 { = at -1 } {
            // white space between calls; any other text after a call joins the content
            : i nx ( nurl_str_find_from ts next `<tool_call>` )
            : i upto ? < nx 0 n nx
            : String gap ( string_trim ( string_substr text next - upto next ) )
            ? > ( string_len gap ) 0 {
                ? > ( string_len content ) 0 { ( string_push_str content `\n\n` ) } {}
                ( string_push_str content ( string_data gap ) )
            } {}
            = at nx
        }
    }
    = . r content content
    ^ r
}

@ chat_render i style ( Vec ChatMsg ) msgs → String {
    ^ ( chat_render_opts style msgs ( chat_opts_none ) )
}

// The same, with the template's switches (see ChatOpts); a style without
// such a switch ignores it, as its template does.
@ chat_render_opts i style ( Vec ChatMsg ) msgs ChatOpts o → String {
    : ChatSpelled sp ( chat_spell_images == style CHAT_MISTRAL ( chat_render_marked style msgs o ) )
    ^ ( string_clone . sp text )
}

// … its images still marked (chat_image_mark), for a caller that has them.
@ chat_render_marked i style ( Vec ChatMsg ) msgs ChatOpts o → String {
    // (these templates write tools and their results themselves)
    ? == style CHAT_QWEN4 { ^ ( __chat_qwen4 msgs o ) } {}
    ? == style CHAT_MISTRAL { ^ ( __chat_mistral msgs o ) } {}
    ? == style CHAT_MUSE { ^ ( chat_muse msgs o ) } {}
    ? == style CHAT_NEMO { ^ ( chat_nemo msgs o ) } {}
    ? ( __chat_has_tools msgs o ) {
        : ( Vec ChatMsg ) low ( __chat_lower msgs o )
        : ChatOpts plain @ ChatOpts { ( string_clone . o effort ) . o thinking ( json_arr_new ) . o tfmt ( string_new ) }
        ^ ( chat_render_marked style low plain )
    } {}
    ? == style CHAT_LLAMA3 { ^ ( __chat_llama3 msgs ) } {}
    ? == style CHAT_CHATML { ^ ( __chat_chatml msgs F ) } {}
    // Qwen3.5 / 3.8 with enable_thinking: the generation prompt opens the
    // <think> block the model then reasons in
    ? == style CHAT_CHATML_NT {
        ? == . o thinking 1 {
            : String out ( __chat_chatml msgs F )
            ( string_push_str out `<think>\n` )
            ^ out
        } {}
        ^ ( __chat_chatml msgs T )
    } {}
    ? == style CHAT_LLAMA2 { ^ ( __chat_llama2 msgs ) } {}
    ? == style CHAT_GEMMA { ^ ( __chat_gemma msgs ) } {}
    ? == style CHAT_GEMMA4 { ^ ( __chat_gemma4 msgs o ) } {}
    ? == style CHAT_PHI3 { ^ ( __chat_phi3 msgs ) } {}
    ? == style CHAT_BAILING { ^ ( __chat_bailing msgs ) } {}
    ? == style CHAT_GLM5 { ^ ( __chat_glm msgs F o ) } {}
    ? == style CHAT_GLM53 { ^ ( __chat_glm msgs T o ) } {}
    ^ ( __chat_plain msgs )
}

// Where a rendered prompt's generation prompt begins — the start of the
// last assistant turn marker — so everything before it is history that the
// next turn's prompt repeats token for token (the marker opens with a
// special token, so the history's tokens do not merge into it). -1 for a
// style without one: all of the prompt is history (Mistral's reply follows
// its last [/INST] directly).
@ chat_history_end i style String prompt → i {
    : ~ s mk ``
    ? | | | == style CHAT_NEMO == style CHAT_CHATML == style CHAT_CHATML_NT == style CHAT_QWEN4 { = mk `<|im_start|>assistant` } {}
    ? == style CHAT_LLAMA3 { = mk `<|start_header_id|>assistant` } {}
    ? == style CHAT_GEMMA { = mk `<start_of_turn>model` } {}
    ? == style CHAT_GEMMA4 { = mk `<|turn>model` } {}
    ? | | == style CHAT_PHI3 == style CHAT_GLM5 == style CHAT_GLM53 { = mk `<|assistant|>` } {}
    ? == style CHAT_BAILING { = mk `<role>ASSISTANT</role>` } {}
    ? == style CHAT_MUSE { = mk `<|start|>assistant` } {}
    ? == 0 ( nurl_str_len mk ) { ^ -1 } {}
    : ~ i last -1
    : ~ i from 0
    : ( Slice u ) pv ( string_bytes prompt )
    : ( Slice u ) mv ( slice_of_str mk )
    : ~ b more T
    ~ more {
        : i at ( slice_find_bytes pv from mv )
        ? < at 0 { = more F } { = last at = from + at 1 }
    }
    ^ last
}

// Some chat models emit their turn terminator as ordinary text rather
// than the EOS id (a finetune whose eos_token_id was left at the base
// value). Treat the dialect's terminator as a stop sequence too.
@ chat_stop_matches i style s piece → b {
    ? | | | == style CHAT_NEMO == style CHAT_CHATML == style CHAT_CHATML_NT == style CHAT_QWEN4 { ^ ? >= ( nurl_str_find piece `<|im_end|>` ) 0 T F } {}
    ? == style CHAT_LLAMA3 { ^ ? >= ( nurl_str_find piece `<|eot_id|>` ) 0 T F } {}
    ? | == style CHAT_LLAMA2 == style CHAT_MISTRAL { ^ ? >= ( nurl_str_find piece `</s>` ) 0 T F } {}
    ? == style CHAT_GEMMA { ^ ? >= ( nurl_str_find piece `<end_of_turn>` ) 0 T F } {}
    ? == style CHAT_GEMMA4 { ^ ? >= ( nurl_str_find piece `<turn|>` ) 0 T F } {}
    ? == style CHAT_PHI3 { ^ ? >= ( nurl_str_find piece `<|end|>` ) 0 T F } {}
    ? == style CHAT_BAILING { ^ ? >= ( nurl_str_find piece `<|role_end|>` ) 0 T F } {}
    // GLM ends its turn by opening the next one
    ? | == style CHAT_GLM5 == style CHAT_GLM53 {
        ^ ? | >= ( nurl_str_find piece `<|user|>` ) 0 >= ( nurl_str_find piece `<|observation|>` ) 0 T F
    } {}
    ^ F
}
