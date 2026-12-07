# Reference for nurllama's chat styles (GLM-5.x, gemma4, Qwen4): HF
# transformers' apply_chat_template with the model's own Jinja template.
#
# usage: chat_ref.py <tokenizer-dir> <template.jinja> <messages.json>
#   <messages.json> is a message list, or a request body
#   {"messages": [...], "reasoning_effort": ..., "chat_template_kwargs": {...},
#    "tools": [...]} whose switches and tools go to the template as its
#   variables (as vLLM passes them; a tool call's OpenAI `arguments` text is
#   read into the dict a template iterates). Prints the prompt plus the
#   generation prompt, exactly, with no newline added.
import json
import sys

from transformers import AutoTokenizer, PreTrainedTokenizerFast

try:
    tok = AutoTokenizer.from_pretrained(sys.argv[1])
except ValueError:
    # (a tokenizer class this transformers does not know: the template
    # needs no more than the tokenizer.json)
    tok = PreTrainedTokenizerFast(tokenizer_file=sys.argv[1] + "/tokenizer.json")
tpl = open(sys.argv[2], encoding="utf-8").read()
body = json.load(open(sys.argv[3], encoding="utf-8"))
kwargs = {}
if isinstance(body, dict):
    msgs = body["messages"]
    if "reasoning_effort" in body:
        kwargs["reasoning_effort"] = body["reasoning_effort"]
    if "tools" in body:
        kwargs["tools"] = body["tools"]
    kwargs.update(body.get("chat_template_kwargs", {}))
else:
    msgs = body
for m in msgs:
    for tc in m.get("tool_calls") or []:
        fn = tc.get("function", {})
        if isinstance(fn.get("arguments"), str):
            fn["arguments"] = json.loads(fn["arguments"])
out = tok.apply_chat_template(msgs, tokenize=False, add_generation_prompt=True, chat_template=tpl, **kwargs)
sys.stdout.buffer.write(out.encode("utf-8"))
