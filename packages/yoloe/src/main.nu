// packages/yoloe/src/main.nu — the `yoloe` command: promptable open-vocabulary
// object detection AND instance segmentation, pure NURL on the GPU, with a
// live webcam mode that draws straight to the terminal. Single binary, three
// sub-commands, parsed by the cli package (see `yoloe --help`):
//
//   yoloe detect --model M --classes C --image IMG [--out OUT]
//   yoloe seg    --model M --classes C --image IMG [--out OUT]
//   yoloe cam    --model M --classes C [--device DEV] [--frames N]
//                [--out DIR | CLIP.mp4] [--no-show] [--boxes]
//
// `cam` shows the segmented feed live in the terminal (truecolor half-blocks);
// with no --frames it runs until Ctrl-C, and --out also saves the frames, to
// a directory or as a video.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/bytes.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/signal.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `deps/onnx/src/pb.nu`
$ `deps/onnx/src/model.nu`
$ `deps/onnx/src/runtime.nu`
$ `deps/cli/src/cli.nu`
$ `deps/video/src/video.nu`
$ `deps/video/src/writer.nu`
$ `image.nu`
$ `keep.nu`
$ `decode.nu`
$ `mask.nu`
$ `v4l2.nu`
$ `display.nu`
$ `window.nu`

@ p s m → v { ( nurl_print m ) }

@ pf f x → v { ( nurl_print ( nurl_str_float x ) ) }

@ pn i n → v { ( nurl_print ( nurl_str_int n ) ) }

// ── flags (parsed by the cli package; see main) ───────────────────
// What to draw: --boxes and/or --mask (alias --segment). Neither → both.
// Bit mask: bit0 = draw boxes, bit1 = draw masks, bit2 = --mask was explicit.
@ __ye_wants CliCtx x → i {
    : b fb ( ctx_bool x `boxes` )
    : b fm | ( ctx_bool x `mask` ) ( ctx_bool x `segment` )
    : b wb | fb ! fm
    : b wm | fm ! fb
    ^ + + ? wb { 1 } { 0 } ? wm { 2 } { 0 } ? fm { 4 } { 0 }
}

// Read the prompt vocabulary from a text file (one class per line); the line
// count is the class count nc. Must match the names the model was exported
// with (tools/export.py) — swap both to detect a different vocabulary.
@ read_names s path → ( Vec String ) {
    : ( Vec String ) out ( vec_new [String] )
    ?? ( read_file_bytes path ) {
        T buf → {
            : i n ( vec_len [u] buf )
            : ~ ( Vec u ) cur ( vec_new [u] )
            : ~ i k 0
            ~ < k n {
                : i b ?? ( vec_get [u] buf k ) { T x → # i x F _ → 0 }
                ? == b 10 { ? > ( vec_len [u] cur ) 0 { ( vec_push [String] out ( bytes_to_str cur ) ) = cur ( vec_new [u] ) } {} }
                { ? != b 13 { ( vec_push [u] cur # u b ) } {} }
                = k + k 1
            }
            ? > ( vec_len [u] cur ) 0 { ( vec_push [String] out ( bytes_to_str cur ) ) } {}
        } F _ → {}
    }
    ^ out
}

@ name_at ( Vec String ) names i i → s { ?? ( vec_get [String] names i ) { T s → ^ ( string_data s ) F _ → ^ `?` } }

@ shape4 i a i b i c i d → ( Vec i ) { : ( Vec i ) v ( vec_new [i] )
    ( vec_push [i] v a ) ( vec_push [i] v b ) ( vec_push [i] v c ) ( vec_push [i] v d ) ^ v }

// A small palette so distinct instances get distinct mask/box colours.
@ __pal i ch → ( Vec i ) {
    : ( Vec i ) v ( vec_new [i] )
    ? == ch 0 { ( vec_push [i] v 255 ) ( vec_push [i] v 60 ) ( vec_push [i] v 60 ) ( vec_push [i] v 255 ) ( vec_push [i] v 220 ) ( vec_push [i] v 60 ) }
    { ? == ch 1 { ( vec_push [i] v 70 ) ( vec_push [i] v 200 ) ( vec_push [i] v 90 ) ( vec_push [i] v 200 ) ( vec_push [i] v 60 ) ( vec_push [i] v 220 ) }
        { ( vec_push [i] v 70 ) ( vec_push [i] v 90 ) ( vec_push [i] v 230 ) ( vec_push [i] v 60 ) ( vec_push [i] v 220 ) ( vec_push [i] v 220 ) } }
    ^ v
}

@ pal_r i k → i { ^ ?? ( vec_get [i] ( __pal 0 ) % k 6 ) { T x → x F _ → 255 } }

@ pal_g i k → i { ^ ?? ( vec_get [i] ( __pal 1 ) % k 6 ) { T x → x F _ → 60 } }

@ pal_b i k → i { ^ ?? ( vec_get [i] ( __pal 2 ) % k 6 ) { T x → x F _ → 60 } }

// frame path: <dir>/frameNNNNN.ppm
// Run the network on one image, drawing boxes (and, when `want_masks`, the
// per-object segmentation mask) onto `im`. When `verbose`, prints one line per
// detection. Returns the detection count.
@ process_frame Image im OGraph g Engine e ( Vec String ) names i nc b want_boxes b want_masks b verbose → i {
    : Letterbox lb ( letterbox im 640 )
    : GpuHost host ( img_to_nchw_norm . lb img )
    : RTensor out ( rt_run_host e g host ( shape4 1 3 640 640 ) )
    : GpuHost o ( rt_download e out )
    : ~ b masks want_masks
    : ~ GpuHost proto ( gpu_host_none )
    ? masks {
        : RTensor proto_t ( rt_output1 e )
        ? == . proto_t nelem 0 { = masks F } { = proto ( rt_download e proto_t ) }
    } {}
    : i na 8400
    : i MH ( mask_dim )
    : i MW ( mask_dim )
    : ( Vec Detection ) raw ( yolo_decode o na nc 0.25 )
    : ( Vec Detection ) dets ( yolo_nms raw 0.5 )
    : f scale . lb scale
    : i nd ( vec_len [Detection] dets )
    : ~ i k 0
    ~ < k nd {
        ?? ( vec_get [Detection] dets k ) {
            T d → {
                : i ocx # i / - . d cx # f . lb padx scale
                : i ocy # i / - . d cy # f . lb pady scale
                : i ow # i / . d w scale
                : i oh # i / . d h scale
                : i x0 - ocx / ow 2
                : i y0 - ocy / oh 2
                ? masks {
                    : ( Vec f ) coeff ( mask_coeffs o na nc . d ai )
                    : ( Vec f ) L ( mask_logits proto coeff MH MW )
                    ( mask_overlay im L lb 640 x0 y0 ow oh ( pal_r k ) ( pal_g k ) ( pal_b k ) 128 )
                } {}
                ? want_boxes { ( img_draw_rect im x0 y0 + x0 ow + y0 oh ( pal_r k ) ( pal_g k ) ( pal_b k ) ) } {}
                ? verbose {
                    ( p `  ` ) ( p ( name_at names . d cls ) ) ( p ` ` ) ( pf . d score )
                    ( p `  box[x=` ) ( pn x0 ) ( p ` y=` ) ( pn y0 ) ( p ` w=` ) ( pn ow ) ( p ` h=` ) ( pn oh ) ( p `]\n` )
                } {}
            } F _ → {}
        }
        = k + k 1
    }
    ^ nd
}

@ load_model s path → ?OGraph {
    ?? ( read_file_bytes path ) { T mb → { ^ @ ?OGraph { T ( onnx_parse mb ) } } F _ → { ^ @ ?OGraph { F } } }
}

// ── still-image modes (detect / seg) ──────────────────────────────
@ run_still b want_boxes b want_masks String mp String np String ip String op i gpu → i {
    ? == ( string_len mp ) 0 { ( p `missing --model <model.onnx>\n` ) ^ 1 } {}
    ? == ( string_len ip ) 0 { ( p `missing --image <img>\n` ) ^ 1 } {}
    : OGraph g ?? ( load_model ( string_data mp ) ) { T m → m F _ → { ( p `cannot read model: ` ) ( p ( string_data mp ) ) ( p `\n` ) ^ 1 } }
    : ( Vec String ) names ( read_names ( string_data np ) )
    : i nc ( vec_len [String] names )
    ? == nc 0 { ( p `missing/empty --classes <classes.txt>\n` ) ^ 1 } {}
    ( p `prompts: ` ) ( pn nc ) ( p ` classes\n` )
    ?? ( img_load ( string_data ip ) ) {
        T im → {
            ( p `image ` ) ( pn ( img_w im ) ) ( p `x` ) ( pn ( img_h im ) ) ( p `\n` )
            : Engine e ( rt_open gpu )
            ? ! ( rt_ok e ) { ( p `GPU ` ) ( pn gpu ) ( p ` init / kernel compile failed (try --gpu 0)\n` ) ^ 1 } {}
            ( p `device: ` ) ( p ( rt_name e ) ) ( p `\n` )
            ( p `detections:\n` )
            : i nd ( process_frame im g e names nc want_boxes want_masks T )
            ? == nd 0 { ( p `  (none above threshold)\n` ) } {}
            ( rt_close e )
            ? > ( string_len op ) 0 {
                ? ( img_save ( string_data op ) im ) { ( p `wrote ` ) ( p ( string_data op ) ) ( p `\n` ) } { ( p `write failed\n` ) }
            } {}
            ^ 0
        }
        F _ → { ( p `cannot read image ` ) ( p ( string_data ip ) ) ( p `: ` ) ( p ( image_error ) ) ( p `\n` ) ^ 1 }
    }
}

// ── webcam mode (cam): live terminal display and/or save frames ───
@ run_cam String mp String np String dev i nframes String od i mode b want_boxes b want_masks i gpu → i {
    ? == ( string_len mp ) 0 { ( p `missing --model <model.onnx>\n` ) ^ 1 } {}
    : OGraph g ?? ( load_model ( string_data mp ) ) { T m → m F _ → { ( p `cannot read model: ` ) ( p ( string_data mp ) ) ( p `\n` ) ^ 1 } }
    : ( Vec String ) names ( read_names ( string_data np ) )
    : i nc ( vec_len [String] names )
    ? == nc 0 { ( p `missing/empty --classes <classes.txt>\n` ) ^ 1 } {}
    : b save > ( string_len od ) 0

    ? ! ( cam_here ) { ( p `cam needs Linux: cameras are read through Video4Linux2\n` ) ^ 1 } {}
    : Camera cam ( cam_open ( string_data dev ) 640 480 4 )
    ? ! ( cam_ok cam ) {
        ( p `cannot open webcam ` ) ( p ( string_data dev ) ) ( p `\n` )
        ( p `  is a camera plugged in? try another device (e.g. --device /dev/video1),\n` )
        ( p `  and check access:  ls -l ` ) ( p ( string_data dev ) ) ( p `\n` )
        ^ 1
    } {}
    : i cw ( cam_w cam )
    : i ch ( cam_h cam )

    : ~ % Keep keep ?? ( keep_open ( string_data od ) cw ch ) {
        T k → k
        F why → {
            ( p ( string_data why ) ) ( p `\n` )
            ( cam_close cam )
            ^ 1
        }
    }

    : Engine e ( rt_open gpu )
    ? ! ( rt_ok e ) { ( p `GPU ` ) ( pn gpu ) ( p ` init / kernel compile failed (try --gpu 0)\n` ) ( cam_close cam ) ^ 1 } {}

    // display mode: 2=window, 1=terminal, 0=none. A window that fails to open
    // (no display) falls back to the terminal.
    : ~ i disp mode
    : ~ Win win ( win_none cw ch )
    ? == disp 2 {
        = win ( win_open cw ch `yoloe — live segmentation (Escape or a click to quit)` )
        ? ! ( win_ok win ) { ( p `no window — falling back to the terminal (use --no-show to disable)\n` ) = disp 1 } {
            ( p `webcam ` ) ( p ( string_data dev ) ) ( p ` ` ) ( pn cw ) ( p `x` ) ( pn ch )
            ( p ` in a window on ` ) ( p ( rt_name e ) ) ( p ` — Escape, a click or the close button quits\n` )
        }
    } {}
    ? == disp 1 { ( term_enter ) } {}
    ? == disp 0 {
        ( p `webcam ` ) ( p ( string_data dev ) ) ( p ` ` ) ( pn cw ) ( p `x` ) ( pn ch )
        ( p ` on ` ) ( p ( rt_name e ) ) ( p `\n` )
    } {}

    // Ctrl-C ends the loop, not the program: a video still wants its end
    : i ctrl_c ( signal_constant `SIGINT` )
    ? save { : i _on ( signal_install ctrl_c \ i _sig → v {} ) } {}
    : ~ i f 0
    : ~ i fails 0
    : ~ i since 0
    // (without its pipe a signal cannot end the wait for a frame)
    : ~ b lost & save < ( signal_pipe_fd ) 0  // not everything was kept
    : ~ b stop lost
    ? lost { ( p `cannot watch for Ctrl-C, so nothing is recorded\n` ) } {}
    ~ & ! | stop & save ( signal_pending ctrl_c ) | < nframes 0 < f nframes {
        : ( Vec u ) rgb ( vec_new [u] )
        : ~ i z 0
        ~ < z * * cw ch 3 { ( vec_push [u] rgb 0 ) = z + z 1 }
        // a camera that stalls does not hold up Ctrl-C
        : b ready ( cam_wait cam ( signal_pipe_fd ) )
        // (before the detection, which takes one time for this frame and
        // another for the next)
        : i now ( monotonic_ns )
        ? ! ready { = stop T } {}
        ? && ready ( cam_grab cam rgb ) {
            = fails 0
            : Image im ( image_of cw ch 3 rgb )
            : i nd ( process_frame im g e names nc want_boxes want_masks F )
            ? == disp 2 {
                ( win_show win im )
                ? ( win_should_close win ) { = stop T } {}
            } {}
            ? == disp 1 {
                ( img_show im )
                ( p `frame ` ) ( pn f ) ( p ` · ` ) ( pn nd ) ( p ` objects · ` ) ( p ( string_data dev ) ) ( p ` · Ctrl-C to quit    \n` )
            } {}
            ? save {
                ? == since 0 { = since now } {}
                ?? ( keep_frame keep im f / - now since 1000000 ) {
                    T where → { ? == disp 0 { ( p `frame ` ) ( pn f ) ( p `: ` ) ( pn nd ) ( p ` objects -> ` ) ( p ( string_data where ) ) ( p `\n` ) } {} }
                    F why → { ( p `frame ` ) ( pn f ) ( p `: ` ) ( p ( string_data why ) ) ( p `\n` ) = stop T = lost T }
                }
            } {}
        } {
            = fails + fails 1
            ? > fails 30 { ( p `webcam stopped delivering frames\n` ) = stop T } {}
        }
        = f + f 1
    }
    ? == disp 2 { ( win_close win ) } {}
    ? == disp 1 { ( term_leave ) } {}
    ( rt_close e )
    ( cam_close cam )
    ? save { ( signal_clear ctrl_c ) } {}
    ?? ( keep_done keep ) {
        T said → { ? > ( string_len said ) 0 { ( p ( string_data said ) ) ( p `\n` ) } {} }
        F why → { ( p ( string_data why ) ) ( p `\n` ) ^ 1 }
    }
    ^ ? lost 1 0
}

@ __ye_cmd_still CliCtx x b is_detect → i {
    : String mp ( ctx_str x `model` )
    : String np ( ctx_str x `classes` )
    : i gpu ( ctx_int x `gpu` )
    : i w ( __ye_wants x )
    : i wb1 & w 1
    : i wm2 & w 2
    : i fm4 & w 4
    : b want_boxes == wb1 1
    : b want_masks == wm2 2
    : b fm == fm4 4
    // `detect` is boxes-only unless the user explicitly asked for a mask.
    : b dmask & want_masks ! & is_detect ! fm
    : String ip ( ctx_str x `image` )
    : String op ( ctx_str x `out` )
    : i rc ( run_still want_boxes dmask mp np ip op gpu )
    ^ rc
}

@ __ye_cmd_cam CliCtx x → i {
    : String mp ( ctx_str x `model` )
    : String np ( ctx_str x `classes` )
    : i gpu ( ctx_int x `gpu` )
    : i w ( __ye_wants x )
    : i wb1 & w 1
    : i wm2 & w 2
    : b want_boxes == wb1 1
    : b want_masks == wm2 2
    : String dev ( ctx_str x `device` )
    : i nframes ( ctx_int x `frames` )
    : String od ( ctx_str x `out` )
    // display mode: --no-show → 0; --terminal → 1; --window → 2;
    // default → window if $DISPLAY is set, else terminal.
    : ~ i mode ? > ( string_len ( env_var_or `DISPLAY` `` ) ) 0 2 1
    ? ( ctx_bool x `terminal` ) { = mode 1 } {}
    ? ( ctx_bool x `window` ) { = mode 2 } {}
    ? ( ctx_bool x `no-show` ) { = mode 0 } {}
    : i rc ( run_cam mp np dev nframes od mode want_boxes want_masks gpu )
    ^ rc
}

@ main → i {
    : Cli c ( cli_new `yoloe` `promptable open-vocabulary detection & instance segmentation (pure NURL, GPU)` ( pkg_version ) )
    ( cli_flag_str c `model` 109 `MODEL.onnx` `YOLOE-seg export from tools/export.py (~45 MB, not bundled)` `` `` )
    ( cli_flag_str c `classes` 99 `FILE` `vocabulary, one prompt word per line` `` `` )
    ( cli_flag_str c `image` 105 `IMG` `detect/seg input (PNG, JPEG or PPM)` `` `` )
    ( cli_flag_str c `out` 111 `PATH` `detect/seg: output image; cam: a video (.mp4, .mov) or a dir for frames` `` `` )
    ( cli_flag_str c `device` 100 `DEV` `cam: webcam device` `/dev/video0` `` )
    ( cli_flag_int c `frames` 0 `N` `cam: stop after N frames (-1 = until Ctrl-C)` -1 `` )
    ( cli_flag_int c `gpu` 0 `N` `CUDA device ordinal to run on` 0 `` )
    ( cli_flag_bool c `boxes` 98 `draw bounding boxes` )
    ( cli_flag_bool c `mask` 0 `draw the segmentation masks (neither flag = draw both)` )
    ( cli_flag_bool c `segment` 0 `alias for --mask` )
    ( cli_flag_bool c `window` 119 `cam: show in a real GUI window` )
    ( cli_flag_bool c `terminal` 116 `cam: show in the terminal (truecolor half-blocks)` )
    ( cli_flag_bool c `no-show` 0 `cam: no display (default: window if $DISPLAY, else terminal)` )
    ( cli_cmd c `detect` `draw boxes for the prompted classes` \ CliCtx x → i { ^ ( __ye_cmd_still x T ) } )
    ( cli_cmd c `seg` `boxes + a per-object segmentation mask` \ CliCtx x → i { ^ ( __ye_cmd_still x F ) } )
    ( cli_cmd c `cam` `LIVE segmentation from a webcam` \ CliCtx x → i { ^ ( __ye_cmd_cam x ) } )
    : i rc ( cli_run c )
    ^ rc
}
