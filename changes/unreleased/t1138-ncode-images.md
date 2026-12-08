### Added

- **ncode: the model sees images** (AGORA-1138). ncode 0.4.0 sends an
  image as an OpenAI `image_url` part with a data URL, named in a text part
  before it. Images come from `read_file` of a PNG or JPEG, which follows
  the round's tool results in a user message because a tool result cannot
  hold one; from `/image PATH` at the prompt and `--image FILE` on the
  command line; and from the images a `/remote` browser sends. When a
  server refuses a request that holds an image as malformed (400, 415 or
  422), ncode tells the user and replaces every image in the conversation
  with a note that the model was not given it. It then sends the request
  again and sends no further images in that session, so the model never
  answers as if it had seen a picture it was not given.
- **nurllama: a /remote session's browser images reach the agent.** A
  message's file heads mark images (`image: true`), the agent fetches
  their bytes from `GET /remote/:id/files/:fid` with the session's secret
  (only files that session's browser attached), and `context_images` is
  the message's attached text without the images, which the agent sends
  as images instead.
