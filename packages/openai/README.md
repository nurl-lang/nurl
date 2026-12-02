# `openai` — a client for OpenAI-compatible chat APIs

Talks to any server that speaks the OpenAI Chat Completions wire format:
OpenAI itself and the servers that copy it — [nurllama](../nurllama),
llama.cpp's server, vLLM, Ollama (`/v1`), LM Studio, OpenRouter, … The base
URL, the key and the model are yours; nothing here is tied to one provider.

```nurl
$ `deps/openai/src/openai.nu`

@ main → i {
    : OpenAI c ( openai_new `http://localhost:11434/v1` `` )
    : ( Vec Json ) msgs ( vec_new [Json] )
    ( vec_push [Json] msgs ( openai_msg `user` `Say hello in three words.` ) )
    : Json req ( openai_request `qwen3:4b` msgs ( vec_new [Json] ) )
    ?? ( openai_chat c req ) {
        T r → { ( nurl_print ( openai_content r ) ) ( nurl_print `\n` ) }
        F e → { ( nurl_print ( string_data ( openai_err_text e ) ) ) ( nurl_print `\n` ) }
    }
    ^ 0
}
```

## API

### Client and requests

| Call | Gives |
|---|---|
| `( openai_new s base_url s api_key )` | `OpenAI` — `base_url` is the API root (`…/v1`); an empty key sends no `Authorization` |
| `( openai_with_timeout OpenAI c i ms )` | the client with another timeout: the longest wait for the server's next bytes — the start of the reply, or a stream's next piece (default 10 min). It does not limit the whole request, which goes on while the server keeps sending. |
| `( openai_with_retries OpenAI c i n )` | the client sending a request that failed for a passing reason up to `n` more times (default 2, 0 = never): no connection, or the server's 408, 429 or 5xx. The waits double from half a second. A timeout is not tried again. |
| `( openai_request s model ( Vec Json ) messages ( Vec Json ) tools )` | a request body; set any other field on it with `json_obj_set` (`max_tokens`, `temperature`, `tool_choice`, …) |
| `( openai_chat OpenAI c Json req )` | `! Json OpenAIErr` — the reply |
| `( openai_chat_stream OpenAI c Json req )` | `! OpenAIStream OpenAIErr` — the reply as it is written |
| `( openai_models OpenAI c )` | `! ( Vec String ) OpenAIErr` — the model ids |

### Messages and tools

| Call | Gives |
|---|---|
| `( openai_msg s role s content )` | `{role, content}` |
| `( openai_msg_tool s call_id s content )` | a tool's result for the call `call_id` |
| `( openai_msg_from_reply Json r )` | the reply's assistant message (content and tool calls), to append to the conversation |
| `( openai_tool s name s description Json parameters )` | a function tool; `parameters` is a JSON Schema object (taken) |

### Reading a reply

All are views into the reply: `""` / `0` when absent.

| Call | Gives |
|---|---|
| `( openai_content Json r )` | the answer text |
| `( openai_reasoning Json r )` | the reasoning (`reasoning_content`, or `reasoning`) |
| `( openai_finish_reason Json r )` | `stop`, `length`, `tool_calls`, … |
| `( openai_tool_calls Json r )` | the tool calls (copies) |
| `( openai_call_id / openai_call_name / openai_call_args Json tc )` | one call's id, name and arguments (a JSON text) |
| `( openai_prompt_tokens / openai_completion_tokens Json r )` | usage |

### Streaming

<!-- doctest-prelude
$ `deps/openai/src/openai.nu`
-->
```nurl params="OpenAI c Json req"
: ~ OpenAIStream st ?? ( openai_chat_stream c req ) {
    T v → v
    F e → {
        ( nurl_print ( string_data ( openai_err_text e ) ) )
        ^
    }
}
~ ( openai_stream_next st ) {
    ( nurl_print ( openai_stream_text st ) )      // this piece of the answer
}
? ( openai_stream_failed st ) { ( nurl_print ( openai_stream_error st ) ) } {}
: Json r ( openai_stream_reply st )               // the whole reply, assembled
( nurl_print ( openai_finish_reason r ) )          // stop, length, tool_calls, …
```

`openai_stream_thought` is the piece's reasoning. `openai_stream_reply`
assembles the pieces — content, reasoning, tool calls, finish reason, usage —
into the shape `openai_chat` returns, so the same readers serve both. A
server that answers a stream request with a whole JSON reply is read as a
stream of one piece.

### Errors

`OpenAIErr { kind status message }`: `OAITransport` (no reply: `message` says
why), `OAIStatus` (the server answered `status`; its own error message in
`message`), `OAIJson` (the reply was not JSON). `( openai_err_text e )`
renders one line.
