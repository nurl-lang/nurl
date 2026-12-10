### Added

- **The canvas and audio examples are certified whole** (AGORA-1187). The host's calls `canvas_open`, `canvas_present`, `canvas_sleep`, `canvas_should_close`, `canvas_close`, `canvas_mouse_x`, `canvas_mouse_y` and `canvas_mouse_btn`, and the audio calls `audio_level`, `audio_bin`, `audio_bin_count`, `audio_peak_bin`, `audio_centroid`, `audio_freq_of`, `audio_sample_rate`, `audio_is_silent`, `audio_ready`, `audio_out_open` and `audio_out_push`, are now A2 constructs. The translator (`__intrinsic_`) and `C.Elab.intrP` (`intrHostP`) handle them rule for rule:
  - a numeric call reads its numbers and answers a number the model does not track;
  - `canvas_open` may panic before anything changes, then makes a fresh `Vec` of numbers;
  - `canvas_present` and `audio_out_push` read the `Vec` they are lent for the call.

  Each call has an `assumed` row in `B.summaryTable` (now 46 proved rows and 23 assumed, 69 in all). Before, these programs' `main` was an assumed function and every other function of theirs only `conditional`.
- Over `examples/`, the own functions proved went from 40 (8.3 %) to 89 (18.4 %), and by lines from 7.2 % to 19.2 %. Seven programs now have every function proved, with no assumed function: audio_sparkles, audio_sparcles2, doomfire, pixels_demo, primordial_canvas, sand and starfield. No function's status got worse by this change. Six closures of `async_http_server`, `h2c_server` and `static_server` that hand back an `HttpResponse` went from open to unsupported by main's own change: nurlc's core IR now copies that result with `nurl_strdup`, which the translator reads only for text, and the LLVM IR makes no such call. The compiler, the runtime and the programs' binaries are unchanged.
