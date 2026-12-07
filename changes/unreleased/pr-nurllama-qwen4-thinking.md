### Fixed

- **nurllama: Qwen4's reasoning comes back as reasoning, not as the answer.**
  Qwen4's chat template was taken for plain ChatML, so the model was never
  told its reasoning effort and its generation prompt did not open the
  `<think>` block the model reasons in. The model then reasoned without an
  opening tag, and the web chat and both APIs returned the reasoning and
  the answer as one text. Qwen4 now has a dialect of its own, rendered as
  its template renders it:
  - the opening system turn `Reasoning effort is set to E.`, where E comes
    from `reasoning_effort` (xhigh, high, low, off; OpenAI's `none` is off,
    `minimal` is low, anything else is high) or from `enable_thinking`
    (false is off), and is high by default;
  - assistant turns written as `<think>reasoning</think>answer`;
  - tools, calls and tool results in the template's own layout and `tool`
    turns;
  - a generation prompt that opens `<think>`, or `<think></think>` when the
    effort is off.

  The web chat's thinking switch turns the effort off or sets it to high.
  `tests/qwen4_chat_test.sh` renders 13 conversations byte-identical to HF
  transformers' `apply_chat_template` with Qwen4's own template.
