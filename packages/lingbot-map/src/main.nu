// lingbot-map — streaming 3-D reconstruction from a sequence of frames,
// in pure NURL.
//
//   lingbot-map [options] <frames-dir>
//   lingbot-map [options] <frame.png> <frame.png> ...
//
// Each frame is preprocessed, run through the DINOv2 trunk and the
// streaming aggregator (which keeps a KV cache across frames), and then
// through two heads: the camera head, which gives a pose, and the DPT
// head, which gives a depth map and a per-pixel confidence. Depth plus
// pose plus intrinsics unprojects to world-space points, which is what
// the point cloud is.
//
// Output is a PLY, which every viewer reads — written streaming through
// the `ply` package, whose header is patched with the real vertex count
// at the end rather than holding the whole cloud in memory. Video input
// comes through the `video` package (H.264 and MJPEG in pure NURL, the
// rest via ffmpeg), and `--view` / `lingbot-map view` serve `ply`'s WebGL
// viewer.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/path.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/time.nu`
$ `stdlib/ext/env.nu`
$ `deps/hub/src/store.nu`
$ `deps/hub/src/hf.nu`
$ `deps/hub/src/pull.nu`
$ `deps/hub/src/hub.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `deps/gpukit/src/devops.nu`
$ `deps/ply/src/ply.nu`
$ `deps/ply/src/view.nu`
$ `deps/video/src/video.nu`
$ `deps/recon-kit/src/voxel.nu`
$ `deps/recon-kit/src/sharp.nu`
$ `deps/recon-kit/src/views.nu`
$ `deps/recon-kit/src/scene.nu`
$ `deps/recon-kit/src/mesh.nu`
$ `deps/recon-kit/src/serve.nu`
$ `app.nu`
$ `weights.nu`
$ `devblock.nu`
$ `load.nu`
$ `dino.nu`
$ `aggregator.nu`
$ `camhead.nu`
$ `dpthead.nu`
$ `geom.nu`
$ `preproc.nu`
$ `stdlib/core/slice.nu`

: i LM_SIZE 518
: i LM_PATCH 14
// demo.py's own --conf_threshold default. Confidence is 1+exp(x), so 1.0
// is "no information"; the reference draws everything above 1.5 and so
// does this.
: f LM_CONF 1.5

: Opts {
    String model
    String out
    f conf
    i pixstride
    i maxframes
    i verbose
    i profile
    i ascii
    ( Vec String ) frames  // image files, when it is not a video
    RkViews views
    i bad
    i view
    i port
    String page
    String host
    i tls
    i imgsize  // 0: auto — the largest that fits the device
    i maxviews  // > 0: that many frames spread over the whole capture
    String scene  // keep the views for 3-D objects (recon-kit's scene file)
    f voxel  // 0 off, < 0 auto, else the cell in the cloud's units
}

// `video` and `fps` live outside Opts: they are consumed inside the parser
// itself, which turns either kind of input into `views`.

@ __lm_usage → v {
    ( nurl_print `usage: lingbot-map [options] <frames-dir>\n` )
    ( nurl_print `       lingbot-map [options] <frame.png> <frame.png> ...\n` )
    ( nurl_print `try 'lingbot-map --help' for the options and some examples\n` )
}

@ __lm_help → v {
    ( nurl_print `lingbot-map -- streaming 3-D reconstruction from a sequence of frames.\n` )
    ( nurl_print `Give it frames in order; it writes a world-space point cloud as a PLY.\n` )
    ( nurl_print `\n` )
    ( nurl_print `usage: lingbot-map [options] <frames-dir | video.mp4>\n` )
    ( nurl_print `       lingbot-map [options] <frame.png> <frame.png> ...\n` )
    ( nurl_print `       lingbot-map view <cloud.ply> [--port n] [--host a] [--tls]\n` )
    ( nurl_print `       lingbot-map serve [--host a] [--port n] [--data dir] [--password p]\n` )
    ( nurl_print `       lingbot-map mesh <scene> -o <object.glb> [--box x0 y0 z0 x1 y1 z1] [--res n]\n` )
    ( nurl_print `\n` )
    ( nurl_print `examples:\n` )
    ( nurl_print `  # a folder of frames -> cloud.ply. The checkpoint is downloaded once,\n` )
    ( nurl_print `  # on the first run, and cached under ~/.nurl/models.\n` )
    ( nurl_print `  lingbot-map ~/dev/lingbot-map/example/courthouse\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # a video you shot, sampled at 10 fps (H.264 and MJPEG need nothing;\n` )
    ( nurl_print `  # other codecs use ffmpeg when it is installed)\n` )
    ( nurl_print `  lingbot-map --view walk.mp4\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # the first 30 frames, every pixel, written where you want it\n` )
    ( nurl_print `  lingbot-map --max-frames 30 --pixel-stride 1 --out courthouse.ply \\\n` )
    ( nurl_print `      ~/dev/lingbot-map/example/courthouse\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # a checkpoint you already have, plus per-stage timings\n` )
    ( nurl_print `  lingbot-map --model ~/.nurl/models/lingbot-map/lingbot-map.pt --profile \\\n` )
    ( nurl_print `      ~/dev/lingbot-map/example/courthouse\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # a handful of individual frames\n` )
    ( nurl_print `  lingbot-map shot0.png shot1.png shot2.png\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # reconstruct, then look at it in a browser\n` )
    ( nurl_print `  lingbot-map --view ~/dev/lingbot-map/example/courthouse\n` )
    ( nurl_print `\n` )
    ( nurl_print `  # or look at a cloud you already have\n` )
    ( nurl_print `  lingbot-map view cloud.ply\n` )
    ( nurl_print `\n` )
    ( nurl_print `options:\n` )
    ( nurl_print `  --model <path|ref>  checkpoint to run: a local .pt, or a Hugging Face ref\n` )
    ( nurl_print `                      such as robbyant/lingbot-map/lingbot-map.pt. Default:\n` )
    ( nurl_print `                      $LINGBOT_MAP_MODEL, else ~/.nurl/models/lingbot-map/\n` )
    ( nurl_print `                      lingbot-map.pt, else that ref is fetched (4.6 GB).\n` )
    ( nurl_print `  --out <file.ply>    where to write the cloud (default cloud.ply); -o too\n` )
    ( nurl_print `  --conf <f>          keep pixels whose confidence exceeds this\n` )
    ( nurl_print `                      (default 1.5, the reference's own --conf_threshold)\n` )
    ( nurl_print `  --pixel-stride <n>  take every nth pixel on both axes (default 2)\n` )
    ( nurl_print `  --max-frames <n>    stop after n frames\n` )
    ( nurl_print `  --max-views <n>     n frames spread over the whole capture, the sharpest\n` )
    ( nurl_print `                      of each run, in order (a video: across its length,\n` )
    ( nurl_print `                      unless --fps is given)\n` )
    ( nurl_print `  --stride <n>        use every nth frame (applied after --max-frames)\n` )
    ( nurl_print `  --fps <n>           frames per second to take from a video (default 10)\n` )
    ( nurl_print `  --image-size <n>    input width in pixels, a multiple of 14 (default 518).\n` )
    ( nurl_print `                      Smaller fits longer or portrait sequences in memory:\n` )
    ( nurl_print `                      392 roughly halves the KV cache of a portrait video.\n` )
    ( nurl_print `                      auto: the largest that fits the device's free memory.\n` )
    ( nurl_print `  --voxel <m|auto>    fuse the cloud on a grid of that cell, one averaged\n` )
    ( nurl_print `                      point per cell; auto = two pixels at the median depth\n` )
    ( nurl_print `  --scene <file>      keep the frames' cameras, depths and colours, for\n` )
    ( nurl_print `                      lingbot-map mesh (3-D objects)\n` )
    ( nurl_print `  --frames <dir>      a directory of frames; same as naming it positionally\n` )
    ( nurl_print `  --ascii             write an ASCII PLY instead of binary_little_endian\n` )
    ( nurl_print `  --quiet, -q         no per-frame progress\n` )
    ( nurl_print `  --profile           per-stage frame timings and a per-kernel GPU profile\n` )
    ( nurl_print `  --view              open the viewer on the cloud when it is written\n` )
    ( nurl_print `  --port <n>          viewer port (default 8080)\n` )
    ( nurl_print `  --host <a>          viewer bind address (default 127.0.0.1;\n` )
    ( nurl_print `                      0.0.0.0 = every interface; --addr works too)\n` )
    ( nurl_print `  --tls               viewer HTTPS with a fresh self-signed cert\n` )
    ( nurl_print `  --version           print the version\n` )
    ( nurl_print `  --help, -h          this\n` )
    ( nurl_print `\n` )
    ( nurl_print `The reference's spellings are accepted too: --model_path, --image_folder,\n` )
    ( nurl_print `--conf_threshold, --first_k, --video_path, --fps, --image_size.\n` )
    ( nurl_print `\n` )
    ( nurl_print `Frames are read in name order, and the order is the trajectory: the model\n` )
    ( nurl_print `keeps a cache across frames, so each one is placed relative to the ones\n` )
    ( nurl_print `before it. A shuffled directory reconstructs a different scene.\n` )
    ( nurl_print `\n` )
    ( nurl_print `The cloud is a PLY. MeshLab, CloudCompare, Blender and f3d all open it.\n` )
}

// Kept in step with nurl.toml by the test suite, which compares the two.
// 0.4.0 shipped saying 0.3.0: the manifest was bumped and this was not,
// and nothing anywhere would have noticed.
@ __lm_version → v { ( nurl_print `lingbot-map ` ) ( nurl_print ( pkg_version ) ) ( nurl_print `\n` ) }

@ __lm_streq s a s b → b { ^ == 0 ( nurl_str_cmp a b ) }

// Anything that looks like an option, so a typo is reported as one
// instead of being taken for a frame and failing later as a missing file.
@ __lm_is_flag s a → b {
    : ( Slice u ) a_b ( slice_of_str a )
    : i n ( slice_len [u] a_b )
    ^ & > n 1 == 45 ( slice_byte a_b 0 )
}

// The options that take a value, in one place: the argument loop needs to
// know before it can tell "--out" from a frame called "--out".
@ __lm_wants s a → b {
    ? | ( __lm_streq a `--model` ) ( __lm_streq a `--model_path` ) { ^ T } {}
    ? | | ( __lm_streq a `--out` ) ( __lm_streq a `-o` ) ( __lm_streq a `--conf` ) { ^ T } {}
    ? | | ( __lm_streq a `--max-views` ) ( __lm_streq a `--scene` ) ( __lm_streq a `--voxel` ) { ^ T } {}
    ? | ( __lm_streq a `--conf_threshold` ) ( __lm_streq a `--pixel-stride` ) { ^ T } {}
    ? | ( __lm_streq a `--max-frames` ) ( __lm_streq a `--first_k` ) { ^ T } {}
    ? | ( __lm_streq a `--frames` ) ( __lm_streq a `--image_folder` ) { ^ T } {}
    ? ( __lm_streq a `--stride` ) { ^ T } {}
    ? | ( __lm_streq a `--port` ) ( __lm_streq a `--page` ) { ^ T } {}
    ? | ( __lm_streq a `--host` ) ( __lm_streq a `--addr` ) { ^ T } {}
    ? | | ( __lm_streq a `--video` ) ( __lm_streq a `--video_path` ) ( __lm_streq a `--fps` ) { ^ T } {}
    ? | ( __lm_streq a `--image-size` ) ( __lm_streq a `--image_size` ) { ^ T } {}
    ^ F
}

// A directory, following symlinks — `nurl_path_type` lstats, so a linked
// frame folder reports as a link rather than as the directory it is.
@ __lm_is_dir s p → b {
    ?? ( dir_list p ) {
        T v → {
            ^ T
        }
        F _e → { ^ F }
    }
}

@ __lm_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

// Case-insensitive suffix test. The reference globs ".jpg,.png,.JPG"; a
// frame folder off a phone or out of a video split is as likely to hold
// .JPEG, and there is no reason for the case to matter.
@ __lm_ext_is s name s ext → b {
    : ( Slice u ) name_b ( slice_of_str name )
    : i n ( slice_len [u] name_b )
    : ( Slice u ) ext_b ( slice_of_str ext )
    : i m ( slice_len [u] ext_b )
    ? <= n m { ^ F } {}
    : ~ i k 0
    ~ < k m {
        ? != ( __lm_lower ( slice_byte name_b + - n m k ) ) ( slice_byte ext_b k ) {
            ^ F
        } {}
        = k + k 1
    }
    ^ T
}

@ __lm_is_frame s name → b {
    ? ( __lm_ext_is name `.png` ) { ^ T } {}
    ? ( __lm_ext_is name `.jpg` ) { ^ T } {}
    ? ( __lm_ext_is name `.jpeg` ) { ^ T } {}
    ^ F
}

// Every frame in a directory, appended in NAME order. Order is not a
// nicety here: the aggregator's KV cache makes frame N depend on every
// frame before it, so a shuffled directory listing reconstructs a
// different scene, and a readdir order is the filesystem's.
//
// dir_list rather than fs_glob, because the glob does not descend through
// a symlinked directory and pointing at a linked frame folder is an
// ordinary thing to do. The batch is sorted on its own and only then
// appended, so naming two directories keeps them in the order given.
@ __lm_dir ( Vec String ) into s dir → b {
    : ( Vec String ) hits ( vec_new [String] )
    ?? ( dir_list dir ) {
        F _e → {
            ( nurl_print `lingbot-map: cannot read the directory ` )
            ( nurl_print dir ) ( nurl_print `\n` )
            ^ F
        }
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → {
                        ? ( __lm_is_frame ( string_data nm ) ) {
                            ( vec_push [String] hits ( path_join dir ( string_data nm ) ) )
                        } {}
                    }
                    F → {}
                }
                = k + k 1
            }
        }
    }
    ? == ( vec_len [String] hits ) 0 {
        ( nurl_print `lingbot-map: no .png, .jpg or .jpeg frames in ` )
        ( nurl_print dir ) ( nurl_print `\n` )
        ^ F
    } {}
    ( sort_by [String] hits \ String x String y → i {
        ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
    // A MOVE of the handles: vec_extend documents itself as safe only for
    // trivial element types, so the Strings are pushed across and only the
    // source container is dropped.
    : ~ i g 0
    ~ < g ( vec_len [String] hits ) {
        ?? ( vec_get [String] hits g ) {
            T h → { ( vec_push [String] into h ) }
            F → {}
        }
        = g + g 1
    }
    ^ T
}

@ __lm_parse → Opts {
    : ( Vec String ) fr ( vec_new [String] )
    : ~ s model ``
    : ~ s out `cloud.ply`
    : ~ f conf LM_CONF
    : ~ i pstride 2
    : ~ i maxf 0
    : ~ i fstride 1
    : ~ i verbose 1
    : ~ i profile 0
    : ~ i ascii 0
    : ~ i bad 0
    : ~ i view 0
    : ~ i port 8080
    : ~ s page ``
    : ~ s host `127.0.0.1`
    : ~ i tls 0
    : ~ s video ``
    : ~ i fps 10
    : ~ b fpsgiven F
    : ~ i imgsize LM_SIZE
    : ~ i maxviews 0
    : ~ s scene ``
    : ~ f voxel 0.0
    : i argc ( nurl_argc )
    : ~ i i0 1
    ~ & == bad 0 < i0 argc {
        : s a ( nurl_argv i0 )
        : ~ i take 0
        ? ( __lm_wants a ) {
            ? >= + i0 1 argc {
                ( nurl_print `lingbot-map: ` ) ( nurl_print a )
                ( nurl_print ` needs a value\n` )
                = bad 1
            } { = take 1 }
        } {}
        ? == take 1 {
            : s v ( nurl_argv + i0 1 )
            ? | ( __lm_streq a `--model` ) ( __lm_streq a `--model_path` ) { = model v } {}
            ? | ( __lm_streq a `--out` ) ( __lm_streq a `-o` ) { = out v } {}
            ? ( __lm_streq a `--max-views` ) { = maxviews ( nurl_str_to_int v ) } {}
            ? ( __lm_streq a `--scene` ) { = scene v } {}
            ? ( __lm_streq a `--voxel` ) {
                ? ( __lm_streq v `auto` ) { = voxel -1.0 } {
                    = voxel ( nurl_str_to_float v )
                    ? > voxel 0.0 {} {
                        ( nurl_print `lingbot-map: --voxel wants a cell size or auto, got ` )
                        ( nurl_print v ) ( nurl_print `\n` )
                        = bad 1
                    }
                }
            } {}
            ? | ( __lm_streq a `--conf` ) ( __lm_streq a `--conf_threshold` ) {
                = conf ( nurl_str_to_float v )
            } {}
            ? ( __lm_streq a `--pixel-stride` ) { = pstride ( nurl_str_to_int v ) } {}
            ? | ( __lm_streq a `--max-frames` ) ( __lm_streq a `--first_k` ) {
                = maxf ( nurl_str_to_int v )
            } {}
            ? ( __lm_streq a `--stride` ) { = fstride ( nurl_str_to_int v ) } {}
            ? ( __lm_streq a `--port` ) { = port ( nurl_str_to_int v ) } {}
            ? ( __lm_streq a `--page` ) { = page v } {}
            ? | ( __lm_streq a `--host` ) ( __lm_streq a `--addr` ) { = host v } {}
            ? | ( __lm_streq a `--video` ) ( __lm_streq a `--video_path` ) { = video v } {}
            ? ( __lm_streq a `--fps` ) { = fps ( nurl_str_to_int v ) = fpsgiven T } {}
            ? | ( __lm_streq a `--image-size` ) ( __lm_streq a `--image_size` ) {
                // 0 is auto, and only the word says so: a literal 0 is refused below
                : i n0 ( nurl_str_to_int v )
                = imgsize ? ( __lm_streq v `auto` ) 0 ? == n0 0 -1 n0
            } {}
            ? | ( __lm_streq a `--frames` ) ( __lm_streq a `--image_folder` ) {
                ? ( __lm_dir fr v ) {} { = bad 1 }
            } {}
            = i0 + i0 1
        } {}
        ? & == bad 0 == take 0 {
            : ~ i hit 0
            ? | ( __lm_streq a `--quiet` ) ( __lm_streq a `-q` ) { = verbose 0 = hit 1 } {}
            ? ( __lm_streq a `--profile` ) { = profile 1 = hit 1 } {}
            ? ( __lm_streq a `--ascii` ) { = ascii 1 = hit 1 } {}
            ? ( __lm_streq a `--view` ) { = view 1 = hit 1 } {}
            ? ( __lm_streq a `--tls` ) { = tls 1 = hit 1 } {}
            ? | ( __lm_streq a `--help` ) ( __lm_streq a `-h` ) { = bad 2 = hit 1 } {}
            ? ( __lm_streq a `--version` ) { = bad 3 = hit 1 } {}
            ? == hit 0 {
                ? ( __lm_is_flag a ) {
                    ( nurl_print `lingbot-map: unknown option ` ) ( nurl_print a )
                    ( nurl_print `\n` )
                    = bad 1
                } {
                    // A positional is a directory of frames, a video, or
                    // one frame. Naming the directory is what people try
                    // first; handing over the video is what they film.
                    ? ( __lm_is_dir a ) {
                        ? ( __lm_dir fr a ) {} { = bad 1 }
                    } {
                        ? ( vid_is_video a ) { = video a } {
                            ( vec_push [String] fr ( string_from a ) )
                        }
                    }
                }
            } {}
        } {}
        = i0 + i0 1
    }
    ? < pstride 1 { = pstride 1 } {}
    // The ViT is patchwise: the input width must be whole patches, and
    // demo.py's own default is 518 = 37 x 14. Anything else is a typo or
    // a misunderstanding worth naming, not rounding silently.
    ? & != imgsize 0 | | < imgsize * 4 LM_PATCH > imgsize * 74 LM_PATCH != % imgsize LM_PATCH 0 {
        ( nurl_print `lingbot-map: --image-size must be auto or a multiple of 14 between 56 and 1036 (default 518, smaller = less memory)\n` )
        = bad 1
    } {}

    // A video: its frames come straight out of the decoder, one at a time.
    // With a frame budget and no --fps they are taken across the WHOLE
    // video, the sharpest of three candidates for each, in order, scaled to
    // 1024 px. --fps is a fixed rate, of which --max-frames and --stride take
    // what they take of a directory's frames. Only a codec the video package
    // has no decoder for goes through ffmpeg and a directory of frames.
    : ~ ? RkViews shots @ ?RkViews { F }
    ? & == bad 0 > ( nurl_str_len video ) 0 {
        ? == ( vec_len [String] fr ) 0 {} {
            ( nurl_print `lingbot-map: give a video or frames, not both\n` )
            = bad 1
        }
        ? == bad 0 {
            ? == 1 ( nurl_path_type video ) {} {
                ( nurl_print `lingbot-map: no such video: ` )
                ( nurl_print video ) ( nurl_print `\n` )
                = bad 1
            }
        } {}
        ? == bad 0 {
            : b spread & > maxviews 0 ! fpsgiven
            ? < fps 1 { = fps 1 } {}
            : String fdir ( vid_frames_dir video )
            ?? ( rv_open video @ RkWant { maxviews ? spread 0 fps maxf fstride ? spread 1024 0 } ( string_data fdir ) verbose ) {
                T v → {
                    ? > ( rv_count v ) 0 { = shots @ ?RkViews { T v } } {
                        ( nurl_print `lingbot-map: the video yielded no frames\n` )
                        = bad 1
                    }
                }
                F e → {
                    ( nurl_print `lingbot-map: ` )
                    ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                    = bad 1
                }
            }
        } {}
    } {}

    // --max-frames caps the sequence and --stride then subsamples what is
    // left, which is the order the reference applies its own --first_k and
    // --stride in: thirty frames at a stride of three is ten, not ninety.
    ? & > maxf 0 < maxf ( vec_len [String] fr ) {
        : b _c ( vec_truncate [String] fr maxf )
    } {}
    ? > fstride 1 {
        // Each path is taken out of its slot: every `fstride`th moves to
        // `kept`, the rest are dropped here; `fr` then holds the kept ones.
        : ( Vec String ) kept ( vec_new [String] )
        : ~ i r 0
        ~ < r ( vec_len [String] fr ) {
            ?? ( vec_replace [String] fr r ( string_new ) ) {
                T st → { ? == 0 % r fstride { ( vec_push [String] kept st ) } {} }
                F → {}
            }
            = r + r 1
        }
        ( vec_clear [String] fr )
        ( vec_append [String] fr kept )
    } {}
    // the budget: maxviews frames spread over ALL of them, the sharpest of
    // each run, still in their order — the model is streaming, and the
    // order is the trajectory
    ? & == bad 0 & > maxviews 0 > ( vec_len [String] fr ) maxviews {
        ( sh_pick fr maxviews verbose )
    } {}
    : RkViews views ?? shots { T v → v F → ( rv_files fr ) }
    ^ @ Opts { ( string_from model ) ( string_from out ) conf pstride maxf verbose profile ascii fr views bad view port ( string_from page ) ( string_from host ) tls imgsize maxviews ( string_from scene ) voxel }
}

// ── the checkpoint ──────────────────────────────────────────────────

// A `/`- or `.`- or `~`-led argument is a filename the user meant, so a
// typo in it is a missing file and not a repository to go looking for on
// Hugging Face. Without this, `--model ~/typo.pt` reports whatever the
// network said about a repository named `~`.
@ __lm_looks_local s a → b {
    : ( Slice u ) a_b ( slice_of_str a )
    : i n ( slice_len [u] a_b )
    ? == n 0 { ^ F } {}
    : i c0 ( slice_byte a_b 0 )
    ^ | | == c0 47 == c0 46 == c0 126
}

// `hub_get` passes an existing local path straight through and otherwise
// treats the argument as a Hugging Face ref. Announce the download first,
// because 4.6 GB arriving unannounced looks like a hang.
@ __lm_fetch s ref i verbose i isdefault → !String String {
    ? != 0 ( nurl_path_type ref ) { ^ ( hub_get ref ) } {}
    ? ( __lm_looks_local ref ) {
        : String m ( string_from `no such file: ` )
        ( string_push_str m ref )
        ^ @ !String String { F m }
    } {}
    ? != verbose 0 {
        ( nurl_print `fetching ` ) ( nurl_print ref )
        ? != isdefault 0 { ( nurl_print ` — 4.6 GB` ) } {}
        ( nurl_print `, once. Cached under ` )
        : String root ( hub_store_root )
        ( nurl_print ( string_data root ) ) ( nurl_print `\n` )
    } {}
    ^ ( hub_get ref )
}

// Where the checkpoint comes from when --model did not say: the
// environment, then the conventional spot in the model cache, then
// Hugging Face. The point is that a first run needs frames and nothing
// else.
@ __lm_model s arg i verbose → !String String {
    ? > ( nurl_str_len arg ) 0 { ^ ( __lm_fetch arg verbose 0 ) } {}
    ?? ( env_get `LINGBOT_MAP_MODEL` ) {
        T v → {
            : !String String r ( __lm_fetch ( string_data v ) verbose 0 )
            ^ r
        }
        F → {}
    }
    : String root ( hub_store_root )
    : String p ( path_join ( string_data root ) `lingbot-map/lingbot-map.pt` )
    ? == 1 ( nurl_path_type ( string_data p ) ) { ^ @ !String String { T p } } {}
    ^ ( __lm_fetch `robbyant/lingbot-map/lingbot-map.pt` verbose 1 )
}

// ── one frame ───────────────────────────────────────────────────────

@ __lm_norm ( Slice f ) p i h i w → v {
    : ( Vec f ) mean__v ( vec_zeroed [f] 3 )
    : ( Slice f ) mean ( slice_from_vec [f] mean__v )
    : ( Vec f ) std__v ( vec_zeroed [f] 3 )
    : ( Slice f ) std ( slice_from_vec [f] std__v )
    ( slice_put [f] mean 0 0.485 ) ( slice_put [f] mean 1 0.456 ) ( slice_put [f] mean 2 0.406 )
    ( slice_put [f] std 0 0.229 ) ( slice_put [f] std 1 0.224 ) ( slice_put [f] std 2 0.225 )
    : ~ i c 0
    ~ < c 3 {
        : ~ i j 0
        ~ < j * h w {
            : i o + * c * h w j
            ( slice_put [f] p o / - ( slice_at [f] p o ) ( slice_at [f] mean c ) ( slice_at [f] std c ) )
            = j + j 1
        }
        = c + c 1
    }
}

@ __lm_u8 f v → i {
    : i q # i + * v 255.0 0.5
    ? < q 0 { ^ 0 } {}
    ? > q 255 { ^ 255 } {}
    ^ q
}

// Emit the points of one frame into the PLY writer. `rgb` is the
// un-normalised CHW image, `dep` and `cf` are the head's outputs,
// `kinv` and `c2w` the camera. The writer buffers and flushes itself.
@ __lm_emit PlyW p ( Slice f ) rgb ( Slice f ) dep ( Slice f ) cf ( Slice f ) kinv ( Slice f ) c2w
i h i w f cmin i stride → v {
    : ( Vec f ) wp__v ( vec_zeroed [f] 3 )
    : ( Slice f ) wp ( slice_from_vec [f] wp__v )
    : i plane * h w
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            : i idx + * y w x
            ? > ( slice_at [f] cf idx ) cmin {
                // INTEGER pixel coordinates: the reference builds its
                // grid with np.arange(W), not sample centres
                ( unproject # f x # f y ( slice_at [f] dep idx ) kinv c2w wp )
                ( ply_vertex p ( slice_at [f] wp 0 ) ( slice_at [f] wp 1 ) ( slice_at [f] wp 2 )
                ( __lm_u8 ( slice_at [f] rgb idx ) )
                ( __lm_u8 ( slice_at [f] rgb + plane idx ) )
                ( __lm_u8 ( slice_at [f] rgb + * 2 plane idx ) ) )
            } {}
            = x + x stride
        }
        = y + y stride
    }
}

// `view` takes a cloud and the two options that apply to looking at one.
// It shares --port/--page with the main parser but nothing else, so it gets
// its own loop rather than teaching that one about a mode it cannot reach.
@ __lm_view_cmd → i {
    : ~ s cloud ``
    : ~ i port 8080
    : ~ s page ``
    : ~ s host `127.0.0.1`
    : ~ i tls 0
    : ~ i bad 0
    : i argc ( nurl_argc )
    : ~ i i0 2
    ~ & == bad 0 < i0 argc {
        : s a ( nurl_argv i0 )
        : b wants | | | ( __lm_streq a `--port` ) ( __lm_streq a `--page` ) ( __lm_streq a `--host` ) ( __lm_streq a `--addr` )
        ? & wants >= + i0 1 argc {
            ( nurl_print `lingbot-map: ` ) ( nurl_print a )
            ( nurl_print ` needs a value\n` )
            = bad 1
        } {
            ? ( __lm_streq a `--port` ) {
                = port ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = i0 + i0 1
            } {
                ? ( __lm_streq a `--page` ) {
                    = page ( nurl_argv + i0 1 ) = i0 + i0 1
                } {
                    ? | ( __lm_streq a `--host` ) ( __lm_streq a `--addr` ) {
                        = host ( nurl_argv + i0 1 ) = i0 + i0 1
                    } {
                        ? ( __lm_streq a `--tls` ) { = tls 1 } {
                            ? | ( __lm_streq a `--help` ) ( __lm_streq a `-h` ) {
                                ( __lm_help ) ^ 0
                            } {
                                ? ( __lm_is_flag a ) {
                                    ( nurl_print `lingbot-map view: unknown option ` )
                                    ( nurl_print a ) ( nurl_print `\n` )
                                    = bad 1
                                } { = cloud a }
                            }
                        }
                    }
                }
            }
        }
        = i0 + i0 1
    }
    ? != bad 0 { ^ 2 } {}
    ? == ( nurl_str_len cloud ) 0 {
        ( nurl_print `lingbot-map: view needs a cloud to show.\n` )
        ( nurl_print `    lingbot-map view cloud.ply\n` )
        ^ 2
    } {}
    ^ ( vw_serve cloud host port page 0 tls )
}

// The run's device memory past the checkpoint, in bytes, before any of
// it is allocated: the aggregator's 24 x (k,v) caches, the workspace's kv
// repack pair, the camera head's 16 trajectory caches, and a frame's peak
// working set. That last one is the DPT head's full-resolution maps (128
// channels at h x w, its cached positional embedding as large again, and
// the narrower ones after) with the aggregator's per-frame buffers. On an
// RTX 4090, 60 courthouse frames at 504 px (141120 pixels) failed in the
// depth head with 8.69 GiB free and ran with 8.79 GiB: 2.8-3.5 KB a pixel
// past the caches. Counted as 4 KiB, with the callers' 256 MiB on top, it
// leaves ~330 MiB to spare there. The point of estimating is that a run
// that cannot fit fails HERE with numbers and levers, instead of as three
// bare "failed" lines from ops that never say why.
@ __lm_device_bytes i nframes i p i hw → i {
    : i rows ( ag_kv_rows nframes p AG_KV_SCALE AG_KV_WINDOW )
    : i aggkv * 48 * rows 4096  // 24 blocks x k+v, [16 heads, rows, 64] f32
    : i wspk * 2 * rows 4096  // lm_ws kpack + vpack, same shape
    : i camkv * 32 * nframes 8192  // 4 passes x 4 blocks x k+v, [16, n, 128] f32
    : i frame * 4096 hw  // one frame's peak working set
    ^ + + + aggkv wspk camkv frame
}

@ __lm_print_gb i bytes → v {
    : i tenths / + bytes 53687091 107374182
    ( nurl_print ( nurl_str_int / tenths 10 ) )
    ( nurl_print `.` )
    ( nurl_print ( nurl_str_int % tenths 10 ) )
    ( nurl_print ` GB` )
}

// The first frame at an input size.
@ __lm_fit ? Image first i size → !Frame String {
    ?? first {
        T im → { ^ ( pp_of im `the first frame` size LM_PATCH ) }
        F → { ^ @ !Frame String { F ( string_new ) } }
    }
}

// --image-size auto: the largest input size (a multiple of 14, from 518
// down) whose run fits what the device has free once the checkpoint is
// resident — a portrait phone video at 518 wants ~19 GB of KV cache, and a
// card shared with another service may not have it. 0 when none fits.
// `mfree` is the run's one reading, taken before its first allocation.
@ __lm_auto_size i mfree ? Image first i nframes i verbose → i {
    : ~ i size LM_SIZE
    ~ >= size 224 {
        ?? ( __lm_fit first size ) {
            F _e → { ^ LM_SIZE }  // undecodable: the run says so itself
            T f → {
                : i p ( ag_ntokens / ( pp_height f ) LM_PATCH / ( pp_width f ) LM_PATCH )
                : i need ( __lm_device_bytes nframes p * ( pp_height f ) ( pp_width f ) )
                ? | <= mfree 0 <= + need 268435456 mfree {
                    ? & != verbose 0 != size LM_SIZE {
                        ( nurl_print `size   auto: ` ) ( nurl_print ( nurl_str_int size ) )
                        ( nurl_print ` px — ` ) ( nurl_print ( nurl_str_int LM_SIZE ) )
                        ( nurl_print ` does not fit the device's free memory\n` )
                    } {}
                    ^ size
                } {}
            }
        }
        = size - size LM_PATCH
    }
    ^ 0
}

// One frame's points into the voxel grid (the --voxel path of __lm_emit).
@ __lm_emit_vx inout VxGrid g ( Slice f ) rgb ( Slice f ) dep ( Slice f ) cf ( Slice f ) kinv ( Slice f ) c2w
i h i w f cmin i stride → v {
    : ( Vec f ) wp__v ( vec_zeroed [f] 3 )
    : ( Slice f ) wp ( slice_from_vec [f] wp__v )
    : i plane * h w
    : ~ i y 0
    ~ < y h {
        : ~ i x 0
        ~ < x w {
            : i idx + * y w x
            ? > ( slice_at [f] cf idx ) cmin {
                ( unproject # f x # f y ( slice_at [f] dep idx ) kinv c2w wp )
                ( vx_add g ( slice_at [f] wp 0 ) ( slice_at [f] wp 1 ) ( slice_at [f] wp 2 )
                ( __lm_u8 ( slice_at [f] rgb idx ) )
                ( __lm_u8 ( slice_at [f] rgb + plane idx ) )
                ( __lm_u8 ( slice_at [f] rgb + * 2 plane idx ) ) )
            } {}
            = x + x stride
        }
        = y + y stride
    }
}

@ main → i {
    // `lingbot-map view <cloud.ply>` — look at a cloud that already exists,
    // without a checkpoint, a GPU or a reconstruction. Taken before the
    // options are parsed because a bare filename is a frame everywhere else.
    ? > ( nurl_argc ) 1 {
        ? ( __lm_streq ( nurl_argv 1 ) `view` ) { ^ ( __lm_view_cmd ) } {}
        ? ( __lm_streq ( nurl_argv 1 ) `serve` ) { ^ ( rk_serve ( lm_app ) ) } {}
        ? ( __lm_streq ( nurl_argv 1 ) `mesh` ) { ^ ( ms_main `lingbot-map` ) } {}
    } {}

    : ~ Opts o ( __lm_parse )
    ? == . o bad 2 { ( __lm_help ) ^ 0 } {}
    ? == . o bad 3 { ( __lm_version ) ^ 0 } {}
    ? != . o bad 0 { ( __lm_usage ) ^ 2 } {}
    // for a video the most there can be: its length and rate say so
    : ~ i nframes ( rv_count . o views )
    // Say what is missing. The old behaviour here was to print the usage
    // and leave the reader to spot which line applied to them.
    ? == nframes 0 {
        ( nurl_print `lingbot-map: no frames to reconstruct.\n` )
        ( nurl_print `Point it at a folder of frames, in order:\n` )
        ( nurl_print `    lingbot-map ~/dev/lingbot-map/example/courthouse\n` )
        ( nurl_print `or name the frames yourself:\n` )
        ( nurl_print `    lingbot-map shot0.png shot1.png shot2.png\n` )
        ( nurl_print `'lingbot-map --help' has the rest.\n` )
        ^ 2
    } {}
    // Every frame is checked before the 4.6 GB checkpoint is read. A
    // mistyped path used to cost a full model load and then fail on the
    // first decode.
    : ~ i missing 0
    : ~ i vi 0
    ~ < vi ( vec_len [String] . o frames ) {
        ?? ( vec_get [String] . o frames vi ) {
            T s → {
                ? == 0 ( nurl_path_type ( string_data s ) ) {
                    ? == missing 0 {
                        ( nurl_print `lingbot-map: no such frame: ` )
                        ( nurl_print ( string_data s ) ) ( nurl_print `\n` )
                    } {}
                    = missing + missing 1
                } {}
            }
            F → {}
        }
        = vi + vi 1
    }
    ? != missing 0 {
        ? > missing 1 {
            ( nurl_print `(and ` ) ( nurl_print ( nurl_str_int - missing 1 ) )
            ( nurl_print ` more of the ` ) ( nurl_print ( nurl_str_int nframes ) )
            ( nurl_print ` frames)\n` )
        } {}
        ^ 2
    } {}

    // What is about to be reconstructed, said BEFORE the checkpoint is
    // resolved: on a first run that line is the last thing printed for as
    // long as 4.6 GB takes to arrive, so it had better be there.
    ? != . o verbose 0 {
        ( nurl_print `frames ` ) ( nurl_print ( nurl_str_int nframes ) )
        ( nurl_print ` -> ` ) ( nurl_print ( string_data . o out ) ) ( nurl_print `\n` )
    } {}

    // Resolved before the GPU is touched: a checkpoint that is missing or
    // still downloading has nothing to do with the device, and failing in
    // that order is what a reader expects.
    : ~ String model ( string_new )
    ?? ( __lm_model ( string_data . o model ) . o verbose ) {
        F e → {
            ( nurl_print `lingbot-map: no checkpoint: ` )
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ( nurl_print `Fetch it once with:\n` )
            ( nurl_print `    hub pull robbyant/lingbot-map/lingbot-map.pt\n` )
            ( nurl_print `or download lingbot-map.pt from\n` )
            ( nurl_print `    https://huggingface.co/robbyant/lingbot-map\n` )
            ( nurl_print `and name it with --model <path>.\n` )
            ^ 1
        }
        T p → { = model p }
    }

    // Set by any frame that fails, and returned. A reconstruction that
    // half-ran and exited 0 is worse than one that failed loudly: the
    // caller writes the cloud into a pipeline and never learns.
    : ~ i rc 0
    : ~ i serve 0
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} {
        ( nurl_print `lingbot-map: no GPU backend — no CUDA device is visible, and this\n` )
        ( nurl_print `build has no CPU fallback compiled in.\n` )
        ^ 1
    }
    // Every gkd_* launch syncs the device by default, which is right for
    // one-shot compute and wrong for a model: a frame is thousands of
    // launches, and the stream already serialises them. Downloads sync
    // implicitly, and the frame's only reads are the three downloads at
    // the end, so one sync per frame is all the ordering this needs.
    ( gk_autosync F )
    ? != . o profile 0 {
        ( nurl_print `backend ` ) ( nurl_print ( gk_backend kit ) )
        ( nurl_print ` ` ) ( nurl_print ( gk_device_name kit ) ) ( nurl_print `\n` )
        ( gk_prof kit T )
    } {}

    : i t_start ( monotonic_ns )
    ? != . o verbose 0 {
        ( nurl_print `model  ` ) ( nurl_print ( string_data model ) ) ( nurl_print `\n` )
    } {}
    : !Lw String lo ( lw_open ( string_data model ) )
    ?? lo {
        F e → {
            ( nurl_print `lingbot-map: cannot read the checkpoint ` )
            ( nurl_print ( string_data model ) ) ( nurl_print `\n` )
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ( nurl_print `It should be lingbot-map.pt (or -long / -stage1) from\n` )
            ( nurl_print `    https://huggingface.co/robbyant/lingbot-map\n` )
            ( gk_close kit ) ^ 1
        }
        T lw → {
            : Agg a ( ag_load lw kit )
            : CamHead chd ( ch_load lw kit )
            : Dpt dp ( dp_load lw kit )
            ? ( lw_ok lw ) {} {
                ( nurl_print ( string_data ( lw_error lw ) ) ) ( nurl_print `\n` ) ^ 1
            }
            // the input size, and from it the frame's size (every frame of
            // a capture comes out the same size): the scene file wants it
            : ~ ? Image first @ ?Image { F }
            ?? ( rv_peek . o views ) { T f0 → { = first f0 } F _ → {} }
            // free memory read once, before any of the run's own buffers:
            // the auto size and the first-frame check both weigh the same
            // estimate (which counts every cache, the camera's too) against it
            : i mfree0 ( gk_mem_free kit )
            : ~ i isz . o imgsize
            ? == isz 0 {
                = isz ( __lm_auto_size mfree0 first nframes . o verbose )
                ? == isz 0 {
                    ( nurl_print `lingbot-map: no input size down to 224 px fits the device's free memory\n` )
                    ( gk_close kit ) ^ 1
                } {}
            } {}
            : ~ i fh 1
            : ~ i fw 1
            ?? ( __lm_fit first isz ) { T f0 → { = fh ( pp_height f0 ) = fw ( pp_width f0 ) } F _e → {} }
            : b keepscene > ( string_len . o scene ) 0
            : ~ ScW sw ?? ( sc_create ? keepscene ( string_data . o scene ) `/dev/null` fh fw ) {
                T x → x
                F e → {
                    ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                    ( gk_close kit ) ^ 1
                }
            }
            : ( Vec f ) sim__v ( vec_zeroed [f] 13 )
            : ( Slice f ) sim ( slice_from_vec [f] sim__v )
            : ( Vec f ) k4__v ( vec_zeroed [f] 4 )
            : ( Slice f ) k4 ( slice_from_vec [f] k4__v )
            // --voxel: each point accumulates into its cell; auto is sized
            // on the first frame (two pixels' footprint at its median depth)
            : ~ f vox . o voxel
            : ~ VxGrid vg ( vx_new ? > vox 0.0 vox 1.0 )
            : !PlyW String po ( ply_create ( string_data . o out ) . o ascii `lingbot-map, pure NURL` )
            ?? po {
                F e → {
                    ( nurl_print ( string_data e ) ) ( nurl_print `\n` ) ^ 1
                }
                T ply → {
                    : ChWs cws ( ch_ws_new kit nframes )
                    : ( Vec i ) taps__v ( vec_zeroed [i] 4 )
                    : ( Slice i ) taps ( slice_from_vec [i] taps__v )
                    ( ag_default_taps taps )
                    : ~ i p 0
                    : ~ i dn 0
                    : ~ i gh 0
                    : ~ i gw 0
                    : ~ i failed 0
                    : ~ i fi 0
                    : ~ b coming T
                    ~ & == failed 0 coming {
                        : i t_frame0 ( monotonic_ns )
                        : ~ ? Image shot @ ?Image { F }
                        ?? ( rv_next . o views ) {
                            T got → { = shot got }
                            F e → {
                                ( nurl_print `lingbot-map: ` )
                                ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                                = failed 1
                            }
                        }
                        ? ?? shot { T _ → F F → T } { = coming F } {}
                        : String name ( rv_name . o views )
                        : i dev0 ( gk_prof_total kit )
                        ? & == failed 0 coming {
                            : !Frame String fro ?? shot { T im → ( pp_of im ( string_data name ) isz LM_PATCH ) F → @ !Frame String { F ( string_new ) } }
                            ?? fro {
                                F e → {
                                    ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                                    = failed 1
                                }
                                T f → {
                                    : i h ( pp_height f )
                                    : i w ( pp_width f )
                                    ? == fi 0 {
                                        = gh / h LM_PATCH
                                        = gw / w LM_PATCH
                                        = p ( ag_ntokens gh gw )
                                        = dn ( dn_tokens gh gw )
                                        // Fit, or say why not — BEFORE the
                                        // first allocation. A portrait frame
                                        // carries 1375 tokens against a
                                        // landscape frame's 783, and past the
                                        // 72-frame window the caches want
                                        // ~1.75x the memory; on a card where
                                        // that cannot fit, every op downstream
                                        // fails without a word about memory.
                                        : i need ( __lm_device_bytes nframes p * h w )
                                        : i mfree mfree0
                                        ? & > mfree 0 > + need 268435456 mfree {
                                            ( nurl_print `lingbot-map: this run does not fit on the device.\n` )
                                            ( nurl_print `  frames        ` )
                                            ( nurl_print ( nurl_str_int nframes ) )
                                            ( nurl_print ` of ` )
                                            ( nurl_print ( nurl_str_int w ) )
                                            ( nurl_print `x` )
                                            ( nurl_print ( nurl_str_int h ) )
                                            ( nurl_print ` = ` )
                                            ( nurl_print ( nurl_str_int p ) )
                                            ( nurl_print ` tokens each\n  device needs  ` )
                                            ( __lm_print_gb need )
                                            ( nurl_print `\n  device free   ` )
                                            ( __lm_print_gb mfree )
                                            ( nurl_print ` of ` )
                                            ( __lm_print_gb ( gk_mem_total kit ) )
                                            ( nurl_print `\nWays to fit:\n` )
                                            ( nurl_print `  --image-size 392   fewer tokens per frame (392 = 28 patches)\n` )
                                            ( nurl_print `  --stride 2         half the frames\n` )
                                            ( nurl_print `  --max-frames N     reconstruct a shorter stretch\n` )
                                            = failed 1
                                        } {
                                            ( ag_kv_alloc kit a nframes p AG_KV_SCALE AG_KV_WINDOW )
                                        }
                                    } {}
                                    // the RGB has to be kept before the
                                    // normalisation eats it in place
                                    : ( Vec f ) rgbv ( vec_zeroed [f] * 3 * h w )
                                    : ( Slice f ) rgb ( slice_from_vec [f] rgbv )
                                    : ( Slice f ) src ( pp_data f )
                                    : ~ i j 0
                                    ~ < j * 3 * h w { ( slice_put [f] rgb j ( slice_at [f] src j ) ) = j + j 1 }
                                    ( __lm_norm src h w )

                                    : i big ? > p dn p dn
                                    // sized for what the cache can actually
                                    // hold, not for nframes x p: eviction caps
                                    // it, and at 300 frames the difference is
                                    // 4x on kpack/vpack/kt and on the attention
                                    // matrix, which is the term that would not
                                    // fit at all
                                    : LmWs ws ( lm_ws_new kit big 1024 16 4096
                                    ( ag_kv_rows nframes p AG_KV_SCALE AG_KV_WINDOW ) 64 )
                                    : GkBuf dtok ( gk_dbuf_new kit * dn 1024 GK_F32 )
                                    : GkBuf tok ( gk_dbuf_new kit * p 1024 GK_F32 )
                                    : GkBuf out ( gk_dbuf_new kit * 4 * p 2048 GK_F32 )
                                    // a phase boundary is only a boundary when it is
                                    // being timed; without --profile the host runs
                                    // ahead and the stages overlap as they should
                                    ? != . o profile 0 { : b _sy0 ( gk_sync kit ) } {}
                                    : i t_prep ( monotonic_ns )
                                    ? == failed 0 {
                                        ? ( ag_forward_one kit a ws dtok tok src
                                        h w gh gw fi 1 AG_KV_SCALE AG_KV_WINDOW -1 taps out ) {} {
                                            ( nurl_print `lingbot-map: aggregator failed\n` )
                                            = failed 1
                                        }
                                    } {}

                                    ? != . o profile 0 { : b _sy1 ( gk_sync kit ) } {}
                                    : i t_agg ( monotonic_ns )
                                    : GkBuf camtok ( lm_view out * 3 * p 2048 2048 )
                                    : GkBuf pose ( gk_dbuf_new kit 9 GK_F32 )
                                    ? == failed 0 {
                                        ? ( ch_forward kit chd cws camtok fi pose ) {} {
                                            ( nurl_print `lingbot-map: camera head failed\n` )
                                            = failed 1
                                        }
                                    } {}
                                    ? != . o profile 0 { : b _sy2 ( gk_sync kit ) } {}
                                    : i t_cam ( monotonic_ns )
                                    : GkBuf depth ( gk_dbuf_new kit * h w GK_F32 )
                                    : GkBuf conf ( gk_dbuf_new kit * h w GK_F32 )
                                    ? == failed 0 {
                                        ? ( dp_forward kit dp out gh gw h w 0 depth conf ) {} {
                                            ( nurl_print `lingbot-map: depth head failed\n` )
                                            = failed 1
                                        }
                                    } {}

                                    ? != . o profile 0 { : b _sy3 ( gk_sync kit ) } {}
                                    : i t_dpt ( monotonic_ns )
                                    ? == failed 0 {
                                        : ( Vec f ) pv ( vec_zeroed [f] 9 )
                                        : ( Vec f ) dv ( vec_zeroed [f] * h w )
                                        : ( Vec f ) cv ( vec_zeroed [f] * h w )
                                        : b okd & & ( gk_dbuf_download kit pose pv )
                                        ( gk_dbuf_download kit depth dv )
                                        ( gk_dbuf_download kit conf cv )
                                        ? okd {} {
                                            ( nurl_print `lingbot-map: download failed\n` )
                                            = failed 1
                                        }
                                        : i t_dl ( monotonic_ns )
                                        ? == failed 0 {
                                            : ( Slice f ) pe ( slice_from_vec [f] pv )
                                            : ( Vec f ) kk__v ( vec_zeroed [f] 16 )
                                            : ( Slice f ) kk ( slice_from_vec [f] kk__v )
                                            : ( Vec f ) ki__v ( vec_zeroed [f] 16 )
                                            : ( Slice f ) ki ( slice_from_vec [f] ki__v )
                                            : ( Vec f ) c2w__v ( vec_zeroed [f] 16 )
                                            : ( Slice f ) c2w ( slice_from_vec [f] c2w__v )
                                            ( pose_enc_to_intri pe h w kk )
                                            ( intri_inverse kk ki )
                                            ( pose_enc_to_c2w pe c2w )
                                            : ( Slice f ) dsl ( slice_from_vec [f] dv )
                                            : ( Slice f ) csl ( slice_from_vec [f] cv )
                                            ? < vox 0.0 {
                                                // auto, on this first frame
                                                : ( Vec f ) zs ( vec_new [f] )
                                                : ~ i zk 0
                                                ~ < zk * h w {
                                                    ? > ( slice_at [f] csl zk ) . o conf { ( vec_push [f] zs ( slice_at [f] dsl zk ) ) } {}
                                                    = zk + zk 1
                                                }
                                                ? == ( vec_len [f] zs ) 0 { = vox 0.0 } {
                                                    ( sort_by [f] zs \ f a f b → i { ^ ? < a b -1 ? > a b 1 0 } )
                                                    : f zmed ?? ( vec_get [f] zs / ( vec_len [f] zs ) 2 ) { T z → z F → 1.0 }
                                                    : f fx0 ( slice_at [f] kk 0 )
                                                    = vox / * 2.0 zmed ? > fx0 1.0 fx0 1.0
                                                    = vg ( vx_new vox )
                                                }
                                                ? != . o verbose 0 {
                                                    ( nurl_print `voxel  auto: ` )
                                                    ( nurl_print ? > vox 0.0 ( nurl_str_float vox ) `off (no confident depth in the first frame)` )
                                                    ( nurl_print `\n` )
                                                } {}
                                            } {}
                                            ? > vox 0.0 {
                                                ( __lm_emit_vx vg rgb dsl csl ki c2w h w . o conf . o pixstride )
                                            } {
                                                ( __lm_emit ply rgb dsl csl ki c2w h w . o conf . o pixstride )
                                            }
                                            ? keepscene {
                                                // the camera as recon-kit's similarity: s = 1,
                                                // R and t of camera→world; the pinhole; the
                                                // confident pixels as the mask
                                                ( slice_put [f] sim 0 1.0 )
                                                : ~ i q 0
                                                ~ < q 3 {
                                                    ( slice_put [f] sim + 1 * q 3 ( slice_at [f] c2w * q 4 ) )
                                                    ( slice_put [f] sim + + 1 * q 3 1 ( slice_at [f] c2w + * q 4 1 ) )
                                                    ( slice_put [f] sim + + 1 * q 3 2 ( slice_at [f] c2w + * q 4 2 ) )
                                                    ( slice_put [f] sim + 10 q ( slice_at [f] c2w + * q 4 3 ) )
                                                    = q + q 1
                                                }
                                                ( slice_put [f] k4 0 ( slice_at [f] kk 0 ) )
                                                ( slice_put [f] k4 1 ( slice_at [f] kk 4 ) )
                                                ( slice_put [f] k4 2 ( slice_at [f] kk 2 ) )
                                                ( slice_put [f] k4 3 ( slice_at [f] kk 5 ) )
                                                : ( Vec u ) mk ( vec_zeroed [u] * h w )
                                                : ~ i mq 0
                                                ~ < mq * h w {
                                                    ? > ( slice_at [f] csl mq ) . o conf { : b _ms ( vec_set [u] mk mq 1 ) } {}
                                                    = mq + mq 1
                                                }
                                                ? & == h fh == w fw {
                                                    ? ( sc_view sw sim k4 dsl 0 ( slice_from_vec [u] mk ) 0 rgb ) {} {
                                                        ( nurl_print `lingbot-map: cannot write the scene file\n` )
                                                        = failed 1
                                                    }
                                                } {}
                                            } {}
                                            ? != . o profile 0 {
                                                ( nurl_print `   prep ` )
                                                ( nurl_print ( nurl_str_int / - t_prep t_frame0 1000000 ) )
                                                ( nurl_print ` ms  aggregator ` )
                                                ( nurl_print ( nurl_str_int / - t_agg t_prep 1000000 ) )
                                                ( nurl_print ` ms  camera ` )
                                                ( nurl_print ( nurl_str_int / - t_cam t_agg 1000000 ) )
                                                ( nurl_print ` ms  depth ` )
                                                ( nurl_print ( nurl_str_int / - t_dpt t_cam 1000000 ) )
                                                ( nurl_print ` ms  download ` )
                                                ( nurl_print ( nurl_str_int / - t_dl t_dpt 1000000 ) )
                                                ( nurl_print ` ms  cloud ` )
                                                ( nurl_print ( nurl_str_int / - ( monotonic_ns ) t_dl 1000000 ) )
                                                ( nurl_print ` ms  [device ` )
                                                ( nurl_print ( nurl_str_int / - ( gk_prof_total kit ) dev0 1000000 ) )
                                                ( nurl_print ` ms]\n` )
                                            } {}
                                            ? != . o verbose 0 {
                                                ( nurl_print `frame ` )
                                                ( nurl_print ( nurl_str_int + fi 1 ) )
                                                ( nurl_print `/` )
                                                ( nurl_print ( nurl_str_int nframes ) )
                                                ( nurl_print `  ` )
                                                ( nurl_print ( nurl_str_int ( ply_count ply ) ) )
                                                ( nurl_print ` points  ` )
                                                ( nurl_print ( nurl_str_int
                                                / - ( monotonic_ns ) t_frame0 1000000 ) )
                                                ( nurl_print ` ms  ` )
                                                ( nurl_print ( string_data name ) )
                                                ( nurl_print `\n` )
                                            } {}
                                        } {}
                                    } {}

                                }
                            }
                        } {}
                        ? coming { = fi + fi 1 } {}
                    }
                    : String trouble ( rv_trouble . o views )
                    ? > ( string_len trouble ) 0 { ( nurl_print `lingbot-map: in the video, ` ) ( nurl_print ( string_data trouble ) ) ( nurl_print `\n` ) } {}
                    ? & == failed 0 == fi 0 {
                        ( nurl_print `lingbot-map: the video yielded no frames\n` )
                        = failed 1
                    } {}
                    ? > vox 0.0 {
                        : i cells ( vx_write vg ply )
                        ? != . o verbose 0 {
                            ( nurl_print `voxel  ` ) ( nurl_print ( nurl_str_int cells ) )
                            ( nurl_print ` cells\n` )
                        } {}
                    } {}
                    ? keepscene {
                        ? ( sc_finish sw ) {} {
                            ( nurl_print `lingbot-map: cannot finish the scene file\n` )
                            = failed 1
                        }
                    } {}
                    : i total ( ply_count ply )
                    ? ( ply_finish ply ) {} {
                        ( nurl_print `lingbot-map: cannot finish the PLY\n` )
                        = failed 1
                    }
                    ? == failed 0 {
                        ( nurl_print `wrote ` ) ( nurl_print ( nurl_str_int total ) )
                        ( nurl_print ` points to ` ) ( nurl_print ( string_data . o out ) )
                        ( nurl_print `  (` ) ( nurl_print ( nurl_str_int fi ) )
                        ( nurl_print ` frames, ` )
                        ( nurl_print ( nurl_str_int
                        / - ( monotonic_ns ) t_start 1000000 ) )
                        ( nurl_print ` ms)\n` )
                    } {}
                    ? != . o profile 0 { ( gk_prof_report kit ) } {}
                    // demo.py ends in its viewer; --view ends in this one.
                    // After the GPU work, so the reconstruction is not
                    // holding 17 GB of VRAM while someone looks at it.
                    ? & == failed 0 != . o view 0 { = serve 1 } {}
                    ? != failed 0 { = rc 1 } {}
                }
            }
        }
    }
    ( gk_close kit )
    ? != serve 0 {
        ( nurl_print `\n` )
        : i vrc ( vw_serve ( string_data . o out ) ( string_data . o host ) . o port ( string_data . o page ) 0 . o tls )
        ? != vrc 0 { = rc vrc } {}
    } {}

    ^ rc
}
