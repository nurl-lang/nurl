#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/api_test.sh — the ollama-compatible HTTP API + chat templates.
#
#    1. GET  /            → "nurllama is running"
#    2. GET  /api/tags    → the local store as ollama's model list
#    3. POST /api/show    → the model's metadata
#    4. POST /api/generate, stream=true  → NDJSON, ONE OBJECT PER TOKEN,
#       arriving as they decode, terminated by done:true with counts
#    5. POST /api/generate, stream=false → one aggregated object whose
#       text EQUALS the concatenation of the streamed pieces (the two
#       paths cannot drift)
#    6. POST /api/chat    → assistant message shape
#    7. errors: unknown model → 404-shaped JSON error; bad JSON → error
#    8. chat templates: each dialect renders exactly (unit-checked via
#       `nurllama chat-template`, a hidden debug command)
#    9. the OpenAI-compatible API: /v1/models, /v1/chat/completions and
#       /v1/completions — object shapes, SSE framing ending in [DONE],
#       usage, finish_reason, a stop sequence spanning two tokens (cut, and
#       never streamed), stream text == non-stream text, refusals in
#       OpenAI's error shape, and the official `openai` client
#
#  Run from the package dir:  ./tests/api_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
REPO_ROOT="$(cd ../.. && pwd)"

if [ -n "${NURL:-}" ]; then :;
elif [ -x "$REPO_ROOT/nurl.sh" ]; then NURL="$REPO_ROOT/nurl.sh"; export NURL_STDLIB="${NURL_STDLIB:-$REPO_ROOT}";
else NURL="nurl"; fi

command -v curl >/dev/null 2>&1 || { echo "SKIP: curl required"; exit 0; }

WORK="$(mktemp -d -t nurllama-api.XXXXXX)"
SRV_PID=""
trap '[ -n "$SRV_PID" ] && kill $SRV_PID 2>/dev/null; rm -rf "$WORK"' EXIT
PASS=0; FAIL=0
ok()  { echo "  PASS $1"; PASS=$((PASS+1)); }
bad() { echo "  FAIL $1"; FAIL=$((FAIL+1)); }

[ -e deps/gguf ] || { mkdir -p deps && ln -s ../../gguf deps/gguf; }
[ -e deps/gpu ]  || { mkdir -p deps && ln -s ../../gpu deps/gpu; }
[ -e deps/http ] || { mkdir -p deps && ln -s ../../http deps/http; }

echo "[1/4] build nurllama"
if ! $NURL src/main.nu "$WORK/nurllama" >/dev/null 2>"$WORK/build.err"; then
    echo "FAIL: could not build nurllama:"; tail -5 "$WORK/build.err"; exit 1
fi
NL="$WORK/nurllama"
export NURLLAMA_HOME="$WORK/store"

echo "[2/4] chat templates + style detection (offline)"
"$NL" selftest | grep -q " 0 failed" && ok "selftest (21 checks, incl. style detection from GGUF metadata)" || bad "selftest"
T1=$("$NL" chat-template chatml)
[ "$T1" = '<|im_start|>system
be brief<|im_end|>
<|im_start|>user
hi<|im_end|>
<|im_start|>assistant' ] && ok "ChatML renders exactly" || { bad "ChatML"; printf '%s\n' "$T1"; }
T2=$("$NL" chat-template llama3)
[ "$T2" = '<|start_header_id|>system<|end_header_id|>

be brief<|eot_id|><|start_header_id|>user<|end_header_id|>

hi<|eot_id|><|start_header_id|>assistant<|end_header_id|>' ] && ok "llama3 renders exactly" || { bad "llama3"; printf '%s\n' "$T2"; }
T3=$("$NL" chat-template llama2)
[ "$T3" = '[INST] <<SYS>>
be brief
<</SYS>>

hi [/INST] ' ] && ok "llama2 renders exactly" || { bad "llama2"; printf '%s\n' "$T3"; }
T4=$("$NL" chat-template plain)
[ "$T4" = 'be brief

hi' ] && ok "base model: no invented turns" || { bad "plain"; printf '%s\n' "$T4"; }
# gemma4: a system turn of its own; the generation prompt closes an empty
# thought channel (thinking off, the template's default)
T5=$("$NL" chat-template gemma4)
[ "$T5" = '<|turn>system
be brief<turn|>
<|turn>user
hi<turn|>
<|turn>model
<|channel>thought
<channel|>' ] && ok "gemma4 renders exactly" || { bad "gemma4"; printf '%s\n' "$T5"; }

# A reasoning reply's parser (src/api.nu: _api_take, _api_ready,
# _api_parts), fed token texts by `nurllama think-split OPEN STOP PIECE…`:
# what a stream sends — ["R", reasoning] / ["C", answer] pieces — and what
# one whole reply gives, ["END", has, reasoning, answer, stopped].
ts_case() {   # <label> <expected> <open> <stop> <piece…>
    local label="$1" want="$2"; shift 2
    local got; got=$("$NL" think-split "$@")
    [ "$got" = "$want" ] && ok "think split: $label" || { bad "think split: $label"; printf '    got:\n%s\n    want:\n%s\n' "$got" "$want"; }
}
NLc=$'\n'
ts_case "a </think> split across two tokens is held, then cut" '["R","Let me"]
["R"," think"]
["C","The ans"]
["C","wer."]
["END",true,"Let me think","The answer.",false]' 1 "" "Let me" " think</th" "ink>The ans" "wer."
ts_case "a reply that opens <think> itself, after whitespace" '["R","r1"]
["C","A"]
["END",true,"r1","A",false]' 0 "" "$NLc" "<thi" "nk>r1" "</think>${NLc}${NLc}A"
ts_case "the answer starts at its first visible byte past </think>" '["R","r"]
["C","B"]
["END",true,"r","B",false]' 1 "" "r</think>" "$NLc" "${NLc}B"
ts_case "a stop that starts with the blank lines after </think> still stops" '["R","r"]
["END",true,"r","",true]' 1 "${NLc}${NLc}END" "r</think>" "${NLc}${NLc}EN" "D more"
ts_case "a plain reply's leading blank lines are not its answer" '["C","Hi"]
["END",false,"","Hi",false]' 0 "" "$NLc$NLc" "Hi"

# OpenAI tools (src/chat.nu): the tool list, an assistant turn's calls and
# the tool results, rendered as Qwen3.5/3.8's own template renders them
# (byte for byte against its Jinja; checked by hand with jinja2), and the
# Hermes JSON form for every other template.
TB="$WORK/tools_body.json"
cat > "$TB" <<'JSON'
{"messages":[{"role":"system","content":"S"},{"role":"user","content":"q"},
 {"role":"assistant","content":"","tool_calls":[{"id":"c1","type":"function","function":{"name":"f","arguments":"{\"x\": 1, \"s\": \"a b\"}"}}]},
 {"role":"tool","tool_call_id":"c1","content":"R1"},{"role":"tool","tool_call_id":"c2","content":"R2"}],
 "tools":[{"type":"function","function":{"name":"f","parameters":{"type":"object","properties":{"x":{"type":"integer"}}}}}]}
JSON
TX=$("$NL" chat-template chatml-xml "$TB")
case "$TX" in
*'<tools>
{"type": "function", "function": {"name": "f", "parameters": {"type": "object", "properties": {"x": {"type": "integer"}}}}}
</tools>'*'</IMPORTANT>

S<|im_end|>
<|im_start|>user
q<|im_end|>
<|im_start|>assistant
<tool_call>
<function=f>
<parameter=x>
1
</parameter>
<parameter=s>
a b
</parameter>
</function>
</tool_call><|im_end|>
<|im_start|>user
<tool_response>
R1
</tool_response>
<tool_response>
R2
</tool_response><|im_end|>
<|im_start|>assistant') ok "tools: Qwen3.8's XML layout" ;;
*) bad "tools: Qwen3.8's XML layout"; printf '%s\n' "$TX" ;;
esac
TJ=$("$NL" chat-template chatml "$TB")
case "$TJ" in
'<|im_start|>system
S

# Tools'*'<|im_start|>assistant
<tool_call>
{"name": "f", "arguments": {"x": 1, "s": "a b"}}
</tool_call><|im_end|>'*) ok "tools: the Hermes JSON layout" ;;
*) bad "tools: the Hermes JSON layout"; printf '%s\n' "$TJ" ;;
esac
TF=$(cat <<'JSON'
{"messages":[{"role":"user","content":"q"}],"tool_choice":{"type":"function","function":{"name":"f"}},
 "tools":[{"type":"function","function":{"name":"f"}},{"type":"function","function":{"name":"g"}}]}
JSON
)
printf '%s' "$TF" > "$WORK/tf.json"
TFO=$("$NL" chat-template chatml-xml "$WORK/tf.json")
case "$TFO" in
*'"name": "g"'*) bad "tools: a forced function is the only one offered" ;;
*'You MUST call the function f.'*'<|im_start|>assistant
<tool_call>
<function=f>') ok "tools: a forced function is offered alone and begun" ;;
*) bad "tools: a forced function"; printf '%s\n' "$TFO" ;;
esac
TT="$WORK/tools.json"
printf '%s' '[{"type":"function","function":{"name":"f","parameters":{"type":"object","properties":{"s":{"type":"string"},"n":{"type":"number"},"b":{"type":"boolean"},"o":{"type":["number","boolean","null"]},"p":{"anyOf":[{"type":"null"},{"type":"boolean"}]},"w":{"type":["null","string"]}}}}}]' > "$TT"
tp_case() {   # <label> <expected> <text>
    local got; got=$("$NL" tool-parse "$TT" "$3")
    [ "$got" = "$2" ] && ok "tool parse: $1" || { bad "tool parse: $1"; printf '    got:  %s\n    want: %s\n' "$got" "$2"; }
}
tp_case "XML: Python's words for a boolean and nothing" '{"content":"","calls":[["f","{\"s\":\"None\",\"b\":false,\"n\":null,\"o\":true,\"p\":false,\"w\":\"True\"}"]]}' '<tool_call>
<function=f>
<parameter=s>
None
</parameter>
<parameter=b>
False
</parameter>
<parameter=n>
None
</parameter>
<parameter=o>
True
</parameter>
<parameter=p>
False
</parameter>
<parameter=w>
True
</parameter>
</function>
</tool_call>'
tp_case "XML: schema types, a string stays a string" '{"content":"Let me look.","calls":[["f","{\"s\":\"42\",\"n\":42}"]]}' "Let me look.

<tool_call>
<function=f>
<parameter=s>
42
</parameter>
<parameter=n>
42
</parameter>
</function>
</tool_call>"
tp_case "two calls, JSON form, no content" '{"content":"","calls":[["f","{\"s\":\"x\"}"],["g","{}"]]}' '<tool_call>
{"name": "f", "arguments": {"s": "x"}}
</tool_call>
<tool_call>
{"name": "g", "arguments": {}}
</tool_call>'
tp_case "a block that is not a call stays text" '{"content":"a\n\n<tool_call>junk</tool_call>","calls":[]}' 'a <tool_call>junk</tool_call>'
tp_case "a reply cut inside its call still parses" '{"content":"","calls":[["f","{\"s\":\"multi\\nline\"}"]]}' '<tool_call>
<function=f>
<parameter=s>
multi
line'
tp_case "no call: all content" '{"content":"just text","calls":[]}' 'just text'
tp_case "JSON: a quoted </tool_call> does not end the call" '{"content":"","calls":[["f","{\"s\":\"a </tool_call> b\"}"]]}' '<tool_call>
{"name": "f", "arguments": {"s": "a </tool_call> b"}}
</tool_call>'
tp_case "JSON: quoted <function= text stays JSON" '{"content":"","calls":[["f","{\"s\":\"<function=x>\"}"]]}' '<tool_call>
{"name": "f", "arguments": {"s": "<function=x>"}}
</tool_call>'
tp_case "JSON: blank arguments are {}" '{"content":"","calls":[["g","{}"]]}' '<tool_call>
{"name": "g", "arguments": ""}
</tool_call>'
tp_case "JSON: arguments that are not an object are no call" '{"content":"<tool_call>\n{\"name\": \"g\", \"arguments\": [1]}\n</tool_call>","calls":[]}' '<tool_call>
{"name": "g", "arguments": [1]}
</tool_call>'
ts_case "a plain reply is all answer" '["C","Hello"]
["C"," world"]
["END",false,"","Hello world",false]' 0 "" "Hello" " world"
ts_case "a reply that starts like <think> but is not" '["C","<b>bold"]
["END",false,"","<b>bold",false]' 0 "" "<" "b>bold"
ts_case "a stop sequence ends the answer, not the reasoning" '["R","a. b"]
["C","c"]
["END",true,"a. b","c",true]' 1 "." "a. b" "</think>c. d"
ts_case "a reasoning block that never closes is all reasoning" '["R","only "]
["R","reasoning "]
["R","</thi"]
["END",true,"only reasoning </thi","",false]' 1 "" "only " "reasoning </thi"
ts_case "gemma4: the thought channel is the reasoning" '["R","I see"]
["C","Hi."]
["END",true,"I see","Hi.",false]' gemma4:0 "" "<|channel>" "thought
" "I see" "<channel|>" "Hi."
ts_case "gemma4: <think> is no reasoning of its" '["C","<think>x</think>y"]
["END",false,"","<think>x</think>y",false]' gemma4:0 "" "<think>x</think>y"

echo "[3/4] ollama HTTP API (net-gated: needs a real model)"
if [ "${NURL_NET_TESTS:-0}" != 1 ]; then
    echo "  SKIP (set NURL_NET_TESTS=1 to pull a model and exercise the API)"
    echo "== nurllama api tests: PASS=$PASS FAIL=$FAIL"
    [ "$FAIL" = 0 ]; exit $?
fi

"$NL" pull hf.co/ggml-org/models/tinyllamas/stories260K.gguf >/dev/null || { echo "  SKIP pull failed"; exit 0; }

PORT=$(( (RANDOM % 20000) + 25000 ))
"$NL" serve --port "$PORT" > "$WORK/serve.log" 2>&1 &
SRV_PID=$!
for _ in $(seq 40); do curl -sf "http://127.0.0.1:$PORT/" >/dev/null 2>&1 && break; sleep 0.25; done

curl -s "http://127.0.0.1:$PORT/" | grep -q "nurllama is running" && ok "GET /" || bad "GET /"
curl -s "http://127.0.0.1:$PORT/api/tags" | grep -q '"name":"stories260K"' && ok "GET /api/tags lists the store" || bad "GET /api/tags"
curl -s -X POST "http://127.0.0.1:$PORT/api/show" -d '{"model":"stories260K"}' \
    | grep -q '"general.architecture":"llama"' && ok "POST /api/show returns metadata" || bad "POST /api/show"

GEN='{"model":"stories260K","prompt":"Once upon a time","options":{"num_predict":12,"temperature":0}}'
curl -s -X POST "http://127.0.0.1:$PORT/api/generate" -d "$GEN" > "$WORK/stream.ndjson"
LINES=$(wc -l < "$WORK/stream.ndjson")
[ "$LINES" = 13 ] && ok "stream: 12 token frames + 1 done frame" || bad "stream frame count ($LINES)"
head -1 "$WORK/stream.ndjson" | grep -q '"done":false' && ok "stream: token frames carry done:false" || bad "token frame shape"
tail -1 "$WORK/stream.ndjson" | grep -q '"done":true' && ok "stream: final frame carries done:true" || bad "done frame"
tail -1 "$WORK/stream.ndjson" | grep -q '"eval_count":12' && ok "stream: token counts reported" || bad "counts"

# non-stream text must equal the concatenation of the streamed pieces
STREAM_TEXT=$(python3 - "$WORK/stream.ndjson" <<'PYEOF'
import json, sys
out = []
for line in open(sys.argv[1]):
    o = json.loads(line)
    if not o.get('done'): out.append(o['response'])
print(''.join(out))
PYEOF
)
ONESHOT=$(curl -s -X POST "http://127.0.0.1:$PORT/api/generate" \
    -d '{"model":"stories260K","prompt":"Once upon a time","stream":false,"options":{"num_predict":12,"temperature":0}}' \
    | python3 -c 'import json,sys; print(json.load(sys.stdin)["response"])')
[ "$STREAM_TEXT" = "$ONESHOT" ] && ok "stream text == non-stream text (paths cannot drift)" || {
    bad "stream/non-stream drift"; echo "    stream : $STREAM_TEXT"; echo "    oneshot: $ONESHOT"; }

curl -s -X POST "http://127.0.0.1:$PORT/api/chat" \
    -d '{"model":"stories260K","messages":[{"role":"user","content":"Once upon a time"}],"stream":false,"options":{"num_predict":8,"temperature":0}}' \
    | grep -q '"message":{"role":"assistant"' && ok "POST /api/chat returns an assistant message" || bad "POST /api/chat"

curl -s -X POST "http://127.0.0.1:$PORT/api/generate" -d '{"model":"nope","prompt":"x"}' \
    | grep -q '"error"' && ok "unknown model → JSON error" || bad "unknown-model error"
curl -s -X POST "http://127.0.0.1:$PORT/api/generate" -d 'not json' \
    | grep -q '"error"' && ok "malformed body → JSON error" || bad "bad-JSON error"
curl -s -X POST "http://127.0.0.1:$PORT/api/generate" \
    -d '{"model":"stories260K","prompt":"Once upon a time","stream":false,"options":{"num_predict":40,"temperature":0,"stop":["."]}}' \
    | python3 -c 'import json,sys; o=json.load(sys.stdin); sys.exit(0 if "." not in o["response"] and o["done_reason"]=="stop" else 1)' \
    && ok "ollama options.stop ends the reply before the stop" || bad "ollama options.stop"

echo "[4/4] OpenAI-compatible API (/v1)"
B="http://127.0.0.1:$PORT/v1"
curl -s "$B/models" | python3 -c 'import json,sys; o=json.load(sys.stdin); sys.exit(0 if o["object"]=="list" and any(m["id"]=="stories260K" and m["object"]=="model" for m in o["data"]) else 1)' \
    && ok "GET /v1/models lists the store" || bad "GET /v1/models"
curl -s "$B/models/stories260K" | grep -q '"id":"stories260K"' && ok "GET /v1/models/:id" || bad "GET /v1/models/:id"
[ "$(curl -s -o /dev/null -w '%{http_code}' "$B/models/nope")" = 404 ] && ok "GET /v1/models/:id of an unknown model → 404" || bad "unknown /v1 model"

CHAT='{"model":"stories260K","messages":[{"role":"user","content":"Once upon a time"}],"max_tokens":12,"temperature":0'
curl -s "$B/chat/completions" -d "$CHAT}" > "$WORK/oai_once.json"
python3 - "$WORK/oai_once.json" <<'PYEOF' && ok "chat.completion: shape, finish_reason length, usage" || bad "chat.completion shape"
import json, sys
o = json.load(open(sys.argv[1]))
assert o["object"] == "chat.completion" and o["id"].startswith("chatcmpl-") and o["model"] == "stories260K"
c = o["choices"][0]
assert c["index"] == 0 and c["message"]["role"] == "assistant" and c["message"]["content"]
assert c["finish_reason"] == "length"
u = o["usage"]
assert u["completion_tokens"] == 12 and u["total_tokens"] == u["prompt_tokens"] + 12
PYEOF
curl -sN "$B/chat/completions" -d "$CHAT,\"stream\":true,\"stream_options\":{\"include_usage\":true}}" > "$WORK/oai_stream.sse"
python3 - "$WORK/oai_stream.sse" "$WORK/oai_once.json" <<'PYEOF' && ok "SSE stream: role first, deltas, finish, usage, [DONE]; text == non-stream" || bad "SSE stream"
import json, sys
raw = open(sys.argv[1], encoding="utf-8").read()
events = [e for e in raw.split("\n\n") if e.strip()]
assert all(e.startswith("data: ") for e in events), "not SSE"
assert events[-1] == "data: [DONE]", "no [DONE]"
objs = [json.loads(e[6:]) for e in events[:-1]]
assert all(o["object"] == "chat.completion.chunk" for o in objs)
assert len({o["id"] for o in objs}) == 1, "one id per stream"
assert objs[0]["choices"][0]["delta"].get("role") == "assistant"
assert objs[-1]["choices"] == [] and objs[-1]["usage"]["completion_tokens"] == 12, "usage chunk"
assert objs[-2]["choices"][0]["finish_reason"] == "length"
text = "".join(o["choices"][0]["delta"].get("content") or "" for o in objs if o["choices"])
once = json.load(open(sys.argv[2]))["choices"][0]["message"]["content"]
assert text == once, (text, once)
PYEOF

# A stop sequence that spans two tokens (" girl" + " named"): never sent,
# not even its first half, streaming or not
STOP=',"stop":["l nam"],"max_tokens":30}'
curl -s "$B/completions" -d "{\"model\":\"stories260K\",\"prompt\":\"Once upon a time\",\"temperature\":0$STOP" > "$WORK/stop_once.json"
curl -sN "$B/completions" -d "{\"model\":\"stories260K\",\"prompt\":\"Once upon a time\",\"temperature\":0,\"stream\":true$STOP" > "$WORK/stop_stream.sse"
python3 - "$WORK/stop_once.json" "$WORK/stop_stream.sse" <<'PYEOF' && ok "a stop spanning two tokens: cut, finish_reason stop, stream == non-stream" || bad "stop across tokens"
import json, sys
o = json.load(open(sys.argv[1]))
assert o["object"] == "text_completion"
t = o["choices"][0]["text"]
assert o["choices"][0]["finish_reason"] == "stop" and t.endswith("gir") and "l nam" not in t, t
ev = [e[6:] for e in open(sys.argv[2], encoding="utf-8").read().split("\n\n") if e.strip()]
assert ev[-1] == "[DONE]"
s = "".join(json.loads(e)["choices"][0]["text"] for e in ev[:-1])
assert s == t, (s, t)
PYEOF

# (min_tokens: past where the reply ends by itself. The model does not end one
# in 300 tokens: a bias makes its end likely.)
mt() { curl -s "$B/completions" -d "{\"model\":\"stories260K\",\"prompt\":\"Once upon a time\",\"max_tokens\":60,\"temperature\":0,\"logit_bias\":{\"2\":100}$1}" | python3 -c 'import json,sys; r=json.load(sys.stdin); print(r["usage"]["completion_tokens"], r["choices"][0]["finish_reason"])'; }
[ "$(mt '')" = "0 stop" ] && [ "$(mt ',"min_tokens":25')" = "25 stop" ] && ok "min_tokens: 25 tokens before the end" || bad "min_tokens: $(mt '') and $(mt ',"min_tokens":25')"
[ "$(curl -s "$B/completions" -d '{"model":"stories260K","prompt":"Once","max_tokens":200,"min_tokens":200,"temperature":1e30,"seed":7}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["usage"]["completion_tokens"])')" = 200 ] && ok "min_tokens at any temperature" || bad "min_tokens at a temperature of 1e30"
curl -s "$B/completions" -d '{"model":"stories260K","prompt":"x","max_tokens":4,"min_tokens":5}' | grep -q 'min_tokens is more than max_tokens' && ok "min_tokens above max_tokens is refused" || bad "min_tokens above max_tokens"
curl -s "$B/chat/completions" -d '{"model":"stories260K","messages":[{"role":"user","content":"x"}],"n":2,"max_tokens":4}' \
    | python3 -c 'import json,sys; d=json.load(sys.stdin); sys.exit(0 if [c["index"] for c in d["choices"]] == [0, 1] else 1)' \
    && ok "n = 2 answers with two choices" || bad "n > 1"
# (a real picture, 1×1 PNG: a model that cannot see refuses it — since
# 0.35.0 a picture goes to the vision projector when the model has one)
PNG1=iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8DwHwAFBQIAX8jx0gAAAABJRU5ErkJggg==
curl -s "$B/chat/completions" -d '{"model":"stories260K","messages":[{"role":"user","content":[{"type":"image_url","image_url":{"url":"data:image/png;base64,'"$PNG1"'"}}]}]}' \
    | grep -q 'cannot see images' && ok "an image part to a model that cannot see is refused, not dropped" || bad "image part"
[ "$(curl -s -o /dev/null -w '%{http_code}' "$B/chat/completions" -d '{"model":"nope","messages":[]}')" = 404 ] \
    && ok "unknown model → 404 model_not_found" || bad "unknown model (v1)"

if python3 -c 'import openai' >/dev/null 2>&1; then
    python3 - "$PORT" <<'PYEOF' && ok "the official openai client: models, chat, stream, completions" || bad "openai client"
import sys
from openai import OpenAI
c = OpenAI(base_url="http://127.0.0.1:%s/v1" % sys.argv[1], api_key="none")
assert "stories260K" in [m.id for m in c.models.list()]
r = c.chat.completions.create(model="stories260K", messages=[{"role": "user", "content": "Once upon a time"}], max_tokens=12, temperature=0)
s = c.chat.completions.create(model="stories260K", messages=[{"role": "user", "content": "Once upon a time"}], max_tokens=12, temperature=0, stream=True)
assert "".join((ch.choices[0].delta.content or "") for ch in s if ch.choices) == r.choices[0].message.content
t = c.completions.create(model="stories260K", prompt="Once upon a time", max_tokens=12, temperature=0)
assert t.choices[0].text == r.choices[0].message.content
PYEOF
else
    echo "  SKIP the openai client (pip install openai)"
fi

echo "== nurllama api tests: PASS=$PASS FAIL=$FAIL"
[ "$FAIL" = 0 ]
