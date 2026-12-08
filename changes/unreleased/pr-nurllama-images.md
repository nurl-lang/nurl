### Added

- **nurllama: Qwen3.5 and Qwen4 see images.** The server loads a model's
  vision projector (`mmproj-*.gguf`, a Qwen3-VL merger tower) with the
  model. It takes the one named by `NURLLAMA_MMPROJ`, or one beside the
  model file, or one hub has cached from the model's repository. The tower
  runs on a GPU that the model does not use when one has room, and on the
  model's own GPU otherwise. Its token rows match HF transformers' to
  about 1e-5. An image's tokens take M-RoPE positions as llama.cpp gives
  them, and Qwen4's sparse-attention pooled keys turn with them. Images
  arrive as OpenAI `image_url` parts with `data:` URLs, as ollama's
  `images`, and as PNG or JPEG attachments in the web chat. A cached
  prompt prefix with images in it is reused across turns, and the last 16
  images read are kept so that they are not run through the tower again.
  `nurllama vision-embed` writes an image's rows, and
  `tests/vision_test.sh` checks them against transformers.
