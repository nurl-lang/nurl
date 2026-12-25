// packages/map-anything/src/main.nu — the CLI.
//
//   map-anything photos/                 images → cloud.ply
//   map-anything walk.mp4                video (H.264, MJPEG in pure NURL,
//                                        other codecs via ffmpeg)
//   map-anything photos/ --view          open the browser viewer after
//   map-anything view cloud.ply          just view an existing cloud
//   map-anything serve --host 0.0.0.0 --password "$PW"
//                                        the web service: upload in the
//                                        browser, get the cloud back
//                                        (serve.nu)
//
// The whole set of views runs through the model AT ONCE — MapAnything
// is multi-view by construction (global attention over every view plus
// a scale token), not streaming — so memory grows with the number of
// views and --max-views / --stride are the levers.
//
// Reference: https://github.com/facebookresearch/map-anything
// Checkpoint: facebook/map-anything-apache (fetched via hub on first
// use, cached under ~/.nurl/models).

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/float.nu`
$ `stdlib/std/fs.nu`
$ `stdlib/std/sort.nu`
$ `stdlib/std/path.nu`
$ `stdlib/ext/env.nu`
$ `deps/gpukit/src/gpukit.nu`
$ `deps/gpukit/src/dev.nu`
$ `deps/gpukit/src/devops.nu`
$ `deps/hub/src/store.nu`
$ `deps/hub/src/hf.nu`
$ `deps/hub/src/pull.nu`
$ `deps/hub/src/hub.nu`
$ `deps/image/src/core.nu`
$ `deps/image/src/ops.nu`
$ `deps/image/src/image.nu`
$ `deps/ply/src/ply.nu`
$ `deps/ply/src/view.nu`
$ `deps/video/src/video.nu`
$ `weights.nu`
$ `devblock.nu`
$ `load.nu`
$ `interp.nu`
$ `patchembed.nu`
$ `dino.nu`
$ `infoshare.nu`
$ `dpthead.nu`
$ `heads.nu`
$ `geom.nu`
$ `preproc.nu`
$ `sky.nu`
$ `deps/recon-kit/src/voxel.nu`
$ `deps/recon-kit/src/sharp.nu`
$ `deps/recon-kit/src/views.nu`
$ `deps/recon-kit/src/scene.nu`
$ `deps/recon-kit/src/mesh.nu`
$ `deps/recon-kit/src/serve.nu`
$ `app.nu`
$ `stdlib/core/slice.nu`

: s MA_DEFAULT_REF `facebook/map-anything-apache`

// Kept in step with nurl.toml by tests/version_test.sh.
@ __ma_version → v { ( nurl_print `map-anything ` ) ( nurl_print ( pkg_version ) ) ( nurl_print `\n` ) }

@ __ma_usage → v {
    ( nurl_print `map-anything - metric 3-D reconstruction from images, in pure NURL\n` )
    ( nurl_print `a port of Meta's MapAnything (github.com/facebookresearch/map-anything)\n\n` )
    ( nurl_print `usage: map-anything <images-dir | video | frames...> [options]\n` )
    ( nurl_print `       map-anything view <cloud.ply> [--port N] [--host A] [--tls]\n` )
    ( nurl_print `       map-anything mesh <scene> -o object.glb [--box x0 y0 z0 x1 y1 z1] [--res N]\n` )
    ( nurl_print `                          a 3-D object from the views a run kept with --scene\n` )
    ( nurl_print `       map-anything serve [--host A] [--port N] [--data DIR] [--password P]\n` )
    ( nurl_print `                          web service: upload photos/video, get the cloud\n\n` )
    ( nurl_print `options:\n` )
    ( nurl_print `  -o, --out FILE      output PLY (default cloud.ply)\n` )
    ( nurl_print `  --model REF|PATH    checkpoint (default facebook/map-anything-apache)\n` )
    ( nurl_print `  --max-views N       use N views spread over the whole capture, the sharpest\n` )
    ( nurl_print `                      of each run (default 24; 0 = every frame); a video gives\n` )
    ( nurl_print `                      3 candidates per view across its whole length\n` )
    ( nurl_print `  --window N          views per attention window (default 24); longer\n` )
    ( nurl_print `                      runs are Sim3-stitched from overlapping windows\n` )
    ( nurl_print `  --overlap N         views shared between windows (default 6)\n` )
    ( nurl_print `  --stride N          take every Nth input (default 1)\n` )
    ( nurl_print `  --fps N             take N frames a second of a video instead (full size)\n` )
    ( nurl_print `  --pixel-stride N    emit every Nth pixel in x and y (default 1)\n` )
    ( nurl_print `  --conf-pct P        drop the P% least confident pixels (default off)\n` )
    ( nurl_print `  --mask-sky          drop sky pixels via skyseg.onnx (fetched on first use)\n` )
    ( nurl_print `  --mv-check N        keep a pixel only where N other views see the same\n` )
    ( nurl_print `                      surface (multi-view consistency; default 0 = off)\n` )
    ( nurl_print `  --mv-tol T          relative depth agreement for --mv-check (default 0.03;\n` )
    ( nurl_print `                      0 = exactly equal); a window of fewer than N+1 views\n` )
    ( nurl_print `                      asks for all its other views\n` )
    ( nurl_print `  --align N           N sweeps of per-view Sim(3) alignment against the other\n` )
    ( nurl_print `                      views of the window: merges the parallel copies of a\n` )
    ( nurl_print `                      surface the views disagree on (default 0 = off)\n` )
    ( nurl_print `  --scene FILE        keep the views (cameras, depths, masks, colours) for\n` )
    ( nurl_print `                      "map-anything mesh" to make a 3-D object from\n` )
    ( nurl_print `  --voxel M|auto      fuse the cloud on an M-metre grid: one averaged point\n` )
    ( nurl_print `                      per cell; auto = two pixels' footprint at the median\n` )
    ( nurl_print `                      depth (default 0 = a point per pixel)\n` )
    ( nurl_print `  --no-mask-edges     keep depth-discontinuity edge pixels\n` )
    ( nurl_print `  --no-mask           keep even the sky/ambiguous pixels\n` )
    ( nurl_print `  --ascii             text PLY instead of binary\n` )
    ( nurl_print `  --view              serve the browser viewer when done\n` )
    ( nurl_print `  --port N            viewer port (default 8790)\n` )
    ( nurl_print `  --host A            viewer bind address (default 127.0.0.1;\n` )
    ( nurl_print `                      0.0.0.0 = every interface; --addr works too)\n` )
    ( nurl_print `  --tls               viewer HTTPS with a fresh self-signed cert\n` )
    ( nurl_print `  --version           print the version\n` )
    ( nurl_print `  -q, --quiet         only errors\n` )
}

@ __ma_streq s a s b → b { ^ == 0 ( nurl_str_cmp a b ) }

// A plain non-negative decimal: digits with at most one '.', nothing else.
// nurl_str_to_float reads anything else as 0.0, which would turn a missing
// value (`--voxel --mask-sky`) into a silent default.
@ __ma_is_num s a → b {
    : ( Slice u ) bs ( slice_of_str a )
    : i n ( slice_len [u] bs )
    ? == n 0 { ^ F } {}
    : ~ i dots 0
    : ~ i digits 0
    : ~ i k 0
    ~ < k n {
        : i c ( slice_byte bs k )
        ? == c 46 { = dots + dots 1 } {
            ? & >= c 48 <= c 57 { = digits + digits 1 } { ^ F }
        }
        = k + k 1
    }
    ^ & <= dots 1 > digits 0
}

@ __ma_is_flag s a → b {
    ? == ( nurl_str_len a ) 0 { ^ F } {}
    ^ == ( nurl_str_get a 0 ) 45
}

@ __ma_lower i c → i { ^ ? & >= c 65 <= c 90 + c 32 c }

@ __ma_ext_is s name s ext → b {
    : ( Slice u ) name_b ( slice_of_str name )
    : i n ( slice_len [u] name_b )
    : ( Slice u ) ext_b ( slice_of_str ext )
    : i m ( slice_len [u] ext_b )
    ? <= n m { ^ F } {}
    : ~ i k 0
    ~ < k m {
        ? != ( __ma_lower ( slice_byte name_b + - n m k ) ) ( slice_byte ext_b k ) {
            ^ F
        } {}
        = k + k 1
    }
    ^ T
}

@ __ma_is_frame s name → b {
    ? ( __ma_ext_is name `.png` ) { ^ T } {}
    ? ( __ma_ext_is name `.jpg` ) { ^ T } {}
    ? ( __ma_ext_is name `.jpeg` ) { ^ T } {}
    ^ F
}

// Every frame in a directory, appended in NAME order (the reference
// sorts its listing; view 0 is the world frame, so order matters).
@ __ma_dir ( Vec String ) into s dir → b {
    : ( Vec String ) hits ( vec_new [String] )
    ?? ( dir_list dir ) {
        F _e → {
            ( nurl_print `map-anything: cannot read the directory ` )
            ( nurl_print dir ) ( nurl_print `\n` )
            ^ F
        }
        T names → {
            : ~ i k 0
            ~ < k ( vec_len [String] names ) {
                ?? ( vec_get [String] names k ) {
                    T nm → {
                        ? ( __ma_is_frame ( string_data nm ) ) {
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
        ( nurl_print `map-anything: no .png, .jpg or .jpeg frames in ` )
        ( nurl_print dir ) ( nurl_print `\n` )
        ^ F
    } {}
    ( sort_by [String] hits \ String x String y → i {
        ^ ( nurl_str_cmp ( string_data x ) ( string_data y ) ) } )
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

@ __ma_is_dir s p → b { ^ == 2 ( nurl_path_type p ) }

// ImageNet normalisation, in place over CHW planes.
@ __ma_norm ( Slice f ) p i n → v {
    : ( Vec f ) mean__v ( vec_zeroed [f] 3 )
    : ( Slice f ) mean ( slice_from_vec [f] mean__v )
    : ( Vec f ) std__v ( vec_zeroed [f] 3 )
    : ( Slice f ) std ( slice_from_vec [f] std__v )
    ( slice_put [f] mean 0 0.485 ) ( slice_put [f] mean 1 0.456 ) ( slice_put [f] mean 2 0.406 )
    ( slice_put [f] std 0 0.229 ) ( slice_put [f] std 1 0.224 ) ( slice_put [f] std 2 0.225 )
    : ~ i c 0
    ~ < c 3 {
        : ~ i j 0
        ~ < j n {
            : i o + * c n j
            ( slice_put [f] p o / - ( slice_at [f] p o ) ( slice_at [f] mean c ) ( slice_at [f] std c ) )
            = j + j 1
        }
        = c + c 1
    }
}

@ __ma_u8 f v → i {
    : i q # i + * v 255.0 0.5
    ? < q 0 { ^ 0 } {}
    ? > q 255 { ^ 255 } {}
    ^ q
}

// The checkpoint: an explicit path/ref, $MAP_ANYTHING_MODEL, or the
// default repo. A repo resolves to its snapshot directory; the file we
// want inside it is model.safetensors.
@ __ma_model s arg i verbose → !String String {
    : ~ String ref ( string_new )
    ? > ( nurl_str_len arg ) 0 { ( string_push_str ref arg ) } {
        ?? ( env_get `MAP_ANYTHING_MODEL` ) {
            T v → {
                ( string_push_str ref ( string_data v ) )
            }
            F → { ( string_push_str ref MA_DEFAULT_REF ) }
        }
    }
    ? & != 0 ( nurl_path_type ( string_data ref ) ) != verbose 0 {} {
        ? != verbose 0 {
            ( nurl_print `model   ` )
            ( nurl_print ( string_data ref ) )
            ( nurl_print ` (fetching if not cached; ~4.9 GB)\n` )
        } {}
    }
    : !String String r ( hub_get ( string_data ref ) )
    ?? r {
        F e → ^ @ !String String { F e }
        T p → {
            ? ( __ma_is_dir ( string_data p ) ) {
                : String mp ( path_join ( string_data p ) `model.safetensors` )
                ^ @ !String String { T mp }
            } {}
            ^ @ !String String { T p }
        }
    }
}

: Opts {
    String model
    String out
    String video
    i view
    i port
    i ascii
    i verbose
    i maxviews
    i stride
    i fps
    i pstride
    f confpct
    i maskedges
    i masksky
    i window
    i overlap
    i domask
    i mvneed  // multi-view check: other views that must agree (0 = off)
    f mvtol  // ...within this relative z-depth difference
    f voxel  // fuse on a grid of this many metres (0 = every pixel)
    i align  // view-alignment sweeps per window (0 = the heads' poses as they are)
    String scene  // --scene FILE: keep the views (cameras, depths, masks, colours) for `mesh`
    RkViews views
    i bad  // 0 run, 1 error, 2 help, 3 view-subcommand
    String viewfile
    String vhost
    i vtls
}

@ __ma_parse → Opts {
    : ~ s model ``
    : ~ s out `cloud.ply`
    : ~ s video ``
    : ~ i view 0
    : ~ i port 8790
    : ~ i ascii 0
    : ~ i verbose 1
    : ~ i maxviews 24
    : ~ i stride 1
    : ~ i fps 1
    : ~ b fpsgiven F  // --fps chooses the old fixed-rate extraction
    : ~ i pstride 1
    : ~ f confpct -1.0
    : ~ i maskedges 1
    : ~ i masksky 0
    : ~ i window 24
    : ~ i overlap 6
    : ~ i domask 1
    : ~ i mvneed 0
    : ~ f mvtol 0.03
    : ~ f voxel 0.0
    : ~ i align 0
    : ~ s scene ``
    : ~ i bad 0
    : ~ s viewfile ``
    : ~ s vhost `127.0.0.1`
    : ~ i vtls 0
    : ( Vec String ) fr ( vec_new [String] )
    : i argc ( nurl_argc )
    ? < argc 2 { = bad 2 } {}
    // `view` subcommand
    ? & > argc 2 ( __ma_streq ( nurl_argv 1 ) `view` ) {
        = bad 3
        = viewfile ( nurl_argv 2 )
        : ~ i k 3
        ~ < k argc {
            : s va ( nurl_argv k )
            ? & ( __ma_streq va `--port` ) < + k 1 argc {
                = port ( nurl_str_to_int ( nurl_argv + k 1 ) )
                = k + k 1
            } {}
            ? & | ( __ma_streq va `--host` ) ( __ma_streq va `--addr` ) < + k 1 argc {
                = vhost ( nurl_argv + k 1 )
                = k + k 1
            } {}
            ? ( __ma_streq va `--tls` ) { = vtls 1 } {}
            = k + k 1
        }
    } {}
    : ~ i i0 1
    ~ & == bad 0 < i0 argc {
        : s a ( nurl_argv i0 )
        : ~ i take 0
        ? & ( __ma_streq a `--model` ) < + i0 1 argc { = model ( nurl_argv + i0 1 ) = take 1 } {}
        ? & | ( __ma_streq a `-o` ) ( __ma_streq a `--out` ) < + i0 1 argc { = out ( nurl_argv + i0 1 ) = take 1 } {}
        ? & | ( __ma_streq a `--max-views` ) ( __ma_streq a `--max-frames` ) < + i0 1 argc { = maxviews ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--window` ) < + i0 1 argc { = window ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--overlap` ) < + i0 1 argc { = overlap ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--stride` ) < + i0 1 argc { = stride ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--fps` ) < + i0 1 argc { = fps ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = fpsgiven T = take 1 } {}
        ? & ( __ma_streq a `--pixel-stride` ) < + i0 1 argc { = pstride ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--conf-pct` ) < + i0 1 argc { = confpct ( nurl_str_to_float ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--mv-check` ) < + i0 1 argc { = mvneed ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--mv-tol` ) < + i0 1 argc {
            ? ( __ma_is_num ( nurl_argv + i0 1 ) ) { = mvtol ( nurl_str_to_float ( nurl_argv + i0 1 ) ) } {
                ( nurl_print `map-anything: --mv-tol wants a non-negative number, got ` )
                ( nurl_print ( nurl_argv + i0 1 ) ) ( nurl_print `\n` )
                = bad 1
            }
            = take 1
        } {}
        ? & ( __ma_streq a `--voxel` ) < + i0 1 argc {
            // `auto`: the pixel footprint at the median depth (see below)
            : s vv ( nurl_argv + i0 1 )
            ? ( __ma_streq vv `auto` ) { = voxel -1.0 } {
                ? ( __ma_is_num vv ) { = voxel ( nurl_str_to_float vv ) } {
                    ( nurl_print `map-anything: --voxel wants metres or auto, got ` )
                    ( nurl_print vv ) ( nurl_print `\n` )
                    = bad 1
                }
            }
            = take 1
        } {}
        ? & ( __ma_streq a `--scene` ) < + i0 1 argc { = scene ( nurl_argv + i0 1 ) = take 1 } {}
        ? & ( __ma_streq a `--align` ) < + i0 1 argc { = align ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & ( __ma_streq a `--port` ) < + i0 1 argc { = port ( nurl_str_to_int ( nurl_argv + i0 1 ) ) = take 1 } {}
        ? & | ( __ma_streq a `--host` ) ( __ma_streq a `--addr` ) < + i0 1 argc { = vhost ( nurl_argv + i0 1 ) = take 1 } {}
        ? == take 1 { = i0 + i0 1 } {
            : ~ i hit 0
            ? ( __ma_streq a `--no-mask-edges` ) { = maskedges 0 = hit 1 } {}
            ? ( __ma_streq a `--mask-sky` ) { = masksky 1 = hit 1 } {}
            ? ( __ma_streq a `--no-mask` ) { = domask 0 = hit 1 } {}
            ? ( __ma_streq a `--ascii` ) { = ascii 1 = hit 1 } {}
            ? ( __ma_streq a `--view` ) { = view 1 = hit 1 } {}
            ? ( __ma_streq a `--tls` ) { = vtls 1 = hit 1 } {}
            ? | ( __ma_streq a `--quiet` ) ( __ma_streq a `-q` ) { = verbose 0 = hit 1 } {}
            ? | ( __ma_streq a `--help` ) ( __ma_streq a `-h` ) { = bad 2 = hit 1 } {}
            ? ( __ma_streq a `--version` ) { ( __ma_version ) = bad 4 = hit 1 } {}
            ? == hit 0 {
                ? ( __ma_is_flag a ) {
                    ( nurl_print `map-anything: unknown option ` )
                    ( nurl_print a ) ( nurl_print `\n` )
                    = bad 1
                } {
                    ? ( __ma_is_dir a ) {
                        ? ( __ma_dir fr a ) {} { = bad 1 }
                    } {
                        ? ( vid_is_video a ) { = video a } {
                            ( vec_push [String] fr ( string_from a ) )
                        }
                    }
                }
            } {}
        }
        = i0 + i0 1
    }
    ? < pstride 1 { = pstride 1 } {}
    ? < stride 1 { = stride 1 } {}
    // A video: its frames come straight out of the decoder. With a view
    // budget and no --fps they are taken across the WHOLE video, the
    // sharpest of three candidates for each view, scaled to 1024 px — twice
    // what the model reads. --fps, or --max-views 0, is a fixed rate at full
    // size. Only a codec the video package has no decoder for goes through
    // ffmpeg and a directory of frames.
    : ~ ? RkViews shots @ ?RkViews { F }
    ? & == bad 0 > ( nurl_str_len video ) 0 {
        ? == ( vec_len [String] fr ) 0 {} {
            ( nurl_print `map-anything: give a video or frames, not both\n` )
            = bad 1
        }
        ? == bad 0 {
            : b spread & > maxviews 0 ! fpsgiven
            ? < fps 1 { = fps 1 } {}
            : String fdir ( vid_frames_dir video )
            ?? ( rv_open video @ RkWant { maxviews ? spread 0 fps 0 stride ? spread 1024 0 } ( string_data fdir ) verbose ) {
                T v → { = shots @ ?RkViews { T v } }
                F e → {
                    ( nurl_print `map-anything: ` )
                    ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                    = bad 1
                }
            }
        } {}
    } {}
    // stride, then the cap — subsample first so the cap keeps coverage
    ? & == bad 0 > stride 1 {
        // Each path is taken out of its slot: every `stride`th moves to
        // `kept`, the rest are dropped here; `fr` then holds the kept ones.
        : ( Vec String ) kept ( vec_new [String] )
        : ~ i r 0
        ~ < r ( vec_len [String] fr ) {
            ?? ( vec_replace [String] fr r ( string_new ) ) {
                T st → { ? == 0 % r stride { ( vec_push [String] kept st ) } {} }
                F → {}
            }
            = r + r 1
        }
        ( vec_clear [String] fr )
        ( vec_append [String] fr kept )
    } {}
    // the cap: maxviews views spread over ALL the frames, the sharpest of
    // each run (not the first maxviews, which for a video is its opening)
    ? & == bad 0 & > maxviews 0 > ( vec_len [String] fr ) maxviews {
        ( sh_pick fr maxviews verbose )
    } {}
    : RkViews views ?? shots { T v → v F → ( rv_files fr ) }
    ? & == bad 0 == ( rv_count views ) 0 { = bad 2 } {}
    ^ @ Opts { ( string_from model ) ( string_from out ) ( string_from video ) view port ascii verbose maxviews stride fps
        pstride confpct maskedges masksky window overlap domask mvneed mvtol voxel align ( string_from scene ) views bad ( string_from viewfile ) ( string_from vhost ) vtls }
}

// ── main ────────────────────────────────────────────────────────────

@ main → i {
    ? & > ( nurl_argc ) 1 ( __ma_streq ( nurl_argv 1 ) `serve` ) { ^ ( rk_serve ( ma_app ) ) } {}
    ? & > ( nurl_argc ) 1 ( __ma_streq ( nurl_argv 1 ) `mesh` ) { ^ ( ms_main `map-anything` ) } {}
    : ~ Opts o ( __ma_parse )
    ? == . o bad 2 {
        ( __ma_usage )
        ^ ? < ( nurl_argc ) 2 1 0
    } {}
    ? == . o bad 4 { ^ 0 } {}
    ? == . o bad 1 { ^ 1 } {}
    ? == . o bad 3 {
        ^ ( vw_serve ( string_data . o viewfile ) ( string_data . o vhost ) . o port `` 0 . o vtls )
    } {}

    // the checkpoint
    : ~ s mpath ``
    : ~ String mhold ( string_new )
    ?? ( __ma_model ( string_data . o model ) . o verbose ) {
        F e → {
            ( nurl_print `map-anything: ` )
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ^ 1
        }
        T p → {
            = mhold p
            = mpath ( string_data mhold )
        }
    }

    // decode + shared target size
    : ( Vec Image ) imgs ( vec_new [Image] )
    : ~ f aspect_sum 0.0
    : ~ b coming T
    ~ coming {
        ?? ( rv_next . o views ) {
            F e → {
                ( nurl_print `map-anything: ` )
                ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                ^ 1
            }
            T got → {
                ?? got {
                    F → { = coming F }
                    T im → {
                        = aspect_sum + aspect_sum / # f . im width # f . im height
                        ( vec_push [Image] imgs ( pp_rgb im ) )
                    }
                }
            }
        }
    }
    : String trouble ( rv_trouble . o views )
    ? > ( string_len trouble ) 0 { ( nurl_print `map-anything: in the video, ` ) ( nurl_print ( string_data trouble ) ) ( nurl_print `\n` ) } {}
    : i nv ( vec_len [Image] imgs )
    : ~ i k 0
    ? == nv 0 {
        ( nurl_print `map-anything: the video yielded no frames\n` )
        ^ 1
    } {}
    : i target ( pp_pick_target / aspect_sum # f nv )
    : i w ( pp_target_w target )
    : i h ( pp_target_h target )
    : i gh / h 14
    : i gw / w 14
    : i np * gh gw
    ? != . o verbose 0 {
        ( nurl_print `views   ` ) ( nurl_print ( nurl_str_int nv ) )
        ( nurl_print ` @ ` ) ( nurl_print ( nurl_str_int w ) )
        ( nurl_print `x` ) ( nurl_print ( nurl_str_int h ) )
        ( nurl_print ` (` ) ( nurl_print ( nurl_str_int gw ) )
        ( nurl_print `x` ) ( nurl_print ( nurl_str_int gh ) )
        ( nurl_print ` patches)\n` )
    } {}

    // fit every view; keep the [0,1] pixels for colours
    : ( Vec Frame ) framev ( vec_new [Frame] )
    = k 0
    ~ < k nv {
        ?? ( vec_get [Image] imgs k ) {
            F → {}
            T im → {
                ?? ( pp_fit im w h ) {
                    F e → {
                        ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                        ^ 1
                    }
                    T fr → { ( vec_push [Frame] framev fr ) }
                }
            }
        }
        = k + k 1
    }

    // the model, the device
    : Lw lw ?? ( lw_open mpath ) {
        F e → {
            ( nurl_print `map-anything: ` )
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ^ 1
        }
        T got → got
    }
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} {
        ( nurl_print `map-anything: no compute device (CUDA or CPU backend)\n` )
        ^ 1
    }
    ? != . o verbose 0 {
        ( nurl_print `device  ` )
        ( nurl_print ( gk_device_name kit ) )
        ( nurl_print `\n` )
    } {}
    : Dino dn ( dn_load lw kit )
    : InfoShare ish ( is_load lw kit )
    : Dpt dp ( dp_load lw kit )
    : PoseH ph ( ph_load lw kit )
    : ScaleH sh ( sh_load lw kit )
    ? ( lw_ok lw ) {} {
        : String le ( lw_error lw )
        ( nurl_print ( string_data le ) ) ( nurl_print `\n` )
        ^ 1
    }

    : i tpv + np 1
    // Window geometry. Global attention is quadratic in the sequence, so
    // past --window views the run goes WINDOWED: overlapping windows are
    // reconstructed independently and stitched with a closed-form Sim(3)
    // fitted on the overlap views' pixels — the same pixels exist in
    // both windows, so the correspondences are exact, not matched.
    : ~ i win . o window
    ? <= win 0 { = win 24 } {}
    ? > win nv { = win nv } {}
    : ~ i ov . o overlap
    ? < ov 2 { = ov 2 } {}
    ? > ov / win 2 { = ov / win 2 } {}
    : i step - win ov
    ? & != . o verbose 0 > nv win {
        ( nurl_print `windows ` )
        ( nurl_print ( nurl_str_int win ) )
        ( nurl_print ` views each, overlap ` )
        ( nurl_print ( nurl_str_int ov ) )
        ( nurl_print ` (Sim3-stitched)\n` )
    } {}

    : i nmax ( is_tokens win np )
    : MaWs ws ( ma_ws_new kit nmax DN_DIM DN_HEADS DN_SWH )
    : GkBuf xbuf ( gk_dbuf_new kit * nmax IS_DIM GK_F32 )
    : GkBuf h0b ( gk_dbuf_new kit * nmax IS_DIM GK_F32 )
    : GkBuf i7b ( gk_dbuf_new kit * nmax IS_DIM GK_F32 )
    : GkBuf i11b ( gk_dbuf_new kit * nmax IS_DIM GK_F32 )
    : GkBuf finb ( gk_dbuf_new kit * nmax IS_DIM GK_F32 )
    : GkBuf tok ( gk_dbuf_new kit * tpv DN_DIM GK_F32 )
    : ( Vec f ) norm__v ( vec_zeroed [f] * 3 * h w )
    : ( Slice f ) norm ( slice_from_vec [f] norm__v )

    // sky segmentation, when asked for: the LingBot demo's skyseg.onnx,
    // fetched through hub and run through the onnx package
    : ~ Sky sky @ Sky { ( onnx_empty_graph ) @ ?Engine { F } F }
    ? != . o masksky 0 {
        ?? ( hub_get `https://huggingface.co/JianyuanWang/skyseg/resolve/main/skyseg.onnx` ) {
            F e → {
                ( nurl_print `map-anything: skyseg fetch failed: ` )
                ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
                ^ 1
            }
            T p → {
                = sky ( sky_open ( string_data p ) )
                ? . sky ok {} {
                    ( nurl_print `map-anything: cannot load skyseg.onnx\n` )
                    ^ 1
                }
            }
        }
    } {}

    : PlyW ply ?? ( ply_create ( string_data . o out ) . o ascii `map-anything, pure NURL (github.com/facebookresearch/map-anything port)` ) {
        F e → {
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ^ 1
        }
        T p → p
    }
    : i hw * h w
    : GkBuf rays ( gk_dbuf_new kit * 3 hw GK_F32 )
    : GkBuf depth ( gk_dbuf_new kit hw GK_F32 )
    : GkBuf conf ( gk_dbuf_new kit hw GK_F32 )
    : GkBuf mlog ( gk_dbuf_new kit hw GK_F32 )
    : ( Vec f ) rays_h__v ( vec_zeroed [f] * 3 hw )
    : ( Slice f ) rays_h ( slice_from_vec [f] rays_h__v )
    : ( Vec f ) depth_h__v ( vec_zeroed [f] hw )
    : ( Slice f ) depth_h ( slice_from_vec [f] depth_h__v )
    : ( Vec f ) conf_h__v ( vec_zeroed [f] hw )
    : ( Slice f ) conf_h ( slice_from_vec [f] conf_h__v )
    : ( Vec f ) mlog_h__v ( vec_zeroed [f] hw )
    : ( Slice f ) mlog_h ( slice_from_vec [f] mlog_h__v )
    : ( Vec f ) pose__v ( vec_zeroed [f] 7 )
    : ( Slice f ) pose ( slice_from_vec [f] pose__v )
    : ( Vec f ) pts__v ( vec_zeroed [f] * 3 hw )
    : ( Slice f ) pts ( slice_from_vec [f] pts__v )
    : ( Vec f ) depthz__v ( vec_zeroed [f] hw )
    : ( Slice f ) depthz ( slice_from_vec [f] depthz__v )
    : ( Vec u ) mask__v ( vec_zeroed [u] hw )
    : ( Slice u ) mask ( slice_from_vec [u] mask__v )
    // the stitch: the previous window's last `ov` views in GLOBAL
    // coordinates, and pair buffers for the Sim(3) fit
    : ( Vec f ) prev_pts__v ( vec_zeroed [f] * 3 * ov hw )
    : ( Slice f ) prev_pts ( slice_from_vec [f] prev_pts__v )
    : ( Vec u ) prev_mask__v ( vec_zeroed [u] * ov hw )
    : ( Slice u ) prev_mask ( slice_from_vec [u] prev_mask__v )
    : ( Vec f ) pair_x__v ( vec_zeroed [f] * 3 * ov hw )
    : ( Slice f ) pair_x ( slice_from_vec [f] pair_x__v )
    : ( Vec f ) pair_y__v ( vec_zeroed [f] * 3 * ov hw )
    : ( Slice f ) pair_y ( slice_from_vec [f] pair_y__v )
    // the window's views, kept until every view of it is known, so the
    // multi-view check can test each against all the others
    : ( Vec f ) wpts__v ( vec_zeroed [f] * 3 * win hw )
    : ( Slice f ) wpts ( slice_from_vec [f] wpts__v )
    // Only what an enabled step reads is filled: the depths and the
    // cameras for --align, --mv-check and --voxel auto, the camera-frame
    // points for --align alone (the largest buffer).
    : b keepscene > ( string_len . o scene ) 0
    : b geo | | | > . o align 0 > . o mvneed 0 < . o voxel 0.0 keepscene
    : ( Vec f ) wdz__v ( vec_zeroed [f] ? geo * win hw 0 )
    : ( Slice f ) wdz ( slice_from_vec [f] wdz__v )
    : ( Vec u ) wmask__v ( vec_zeroed [u] * win hw )
    : ( Slice u ) wmask ( slice_from_vec [u] wmask__v )
    : ( Vec f ) wposes__v ( vec_zeroed [f] * 7 win )
    : ( Slice f ) wposes ( slice_from_vec [f] wposes__v )
    : ( Vec f ) wcam__v ( vec_zeroed [f] ? > . o align 0 * 3 * win hw 0 )
    : ( Slice f ) wcam ( slice_from_vec [f] wcam__v )
    : ( Vec f ) wsims__v ( vec_zeroed [f] * 13 win )
    : ( Slice f ) wsims ( slice_from_vec [f] wsims__v )
    : ~ i aligned 0
    // --scene: the emitted views, written as they are emitted
    : ~ ScW sw ?? ( sc_create ? keepscene ( string_data . o scene ) `/dev/null` h w ) {
        T x → x
        F e → {
            ( nurl_print ( string_data e ) ) ( nurl_print `\n` )
            ^ 1
        }
    }
    : ( Vec f ) fsim__v ( vec_zeroed [f] 13 )
    : ( Slice f ) fsim ( slice_from_vec [f] fsim__v )
    : ( Vec f ) vsim__v ( vec_zeroed [f] 13 )
    : ( Slice f ) vsim ( slice_from_vec [f] vsim__v )
    : ( Vec f ) vk__v ( vec_zeroed [f] 4 )
    : ( Slice f ) vk ( slice_from_vec [f] vk__v )
    : ( Vec f ) wks__v ( vec_zeroed [f] * 4 win )
    : ( Slice f ) wks ( slice_from_vec [f] wks__v )
    : ( Vec f ) k4__v ( vec_zeroed [f] 4 )
    : ( Slice f ) k4 ( slice_from_vec [f] k4__v )
    : ~ i mvdropped 0
    : ~ f vox . o voxel  // < 0: auto, resolved once window 0 is known
    // --voxel: each point accumulates into its cell as it is emitted
    : ~ VxGrid vg ( vx_new ? > vox 0.0 vox 1.0 )
    : ( Vec f ) xf__v ( vec_zeroed [f] 13 )
    : ( Slice f ) xf ( slice_from_vec [f] xf__v )
    ( slice_put [f] xf 0 1.0 )
    ( slice_put [f] xf 1 1.0 )
    ( slice_put [f] xf 5 1.0 )
    ( slice_put [f] xf 9 1.0 )

    : ~ i total 0
    : ~ i wbase 0
    : ~ i windex 0
    : ~ b more T
    ~ more {
        : i count ? > - nv wbase win win - nv wbase
        : i n ( is_tokens count np )
        : GkBuf x ( ma_view xbuf 0 * n IS_DIM )
        : GkBuf h0 ( ma_view h0b 0 * n IS_DIM )
        : GkBuf i7 ( ma_view i7b 0 * n IS_DIM )
        : GkBuf i11 ( ma_view i11b 0 * n IS_DIM )
        : GkBuf fin ( ma_view finb 0 * n IS_DIM )

        // encoder over this window's views, placed into the sequence
        = k 0
        ~ < k count {
            : ( Slice f ) src ( slice_from_vec [f] ( pp_data ( vec_at [Frame] framev + wbase k ) ) )
            : ~ i j 0
            ~ < j * 3 * h w { ( slice_put [f] norm j ( slice_at [f] src j ) ) = j + j 1 }
            ( __ma_norm norm * h w )
            ? ( dn_forward kit dn ws norm h w gh gw tok ) {} {
                ( nurl_print `map-anything: encoder failed\n` )
                ^ 1
            }
            ? ( is_place kit x k tpv tok np ) {} {
                ( nurl_print `map-anything: sequence assembly failed\n` )
                ^ 1
            }
            ? != . o verbose 0 {
                ( nurl_print `encode  view ` )
                ( nurl_print ( nurl_str_int + + wbase k 1 ) )
                ( nurl_print `/` )
                ( nurl_print ( nurl_str_int nv ) )
                ( nurl_print `\r` )
            } {}
            = k + k 1
        }
        ? != . o verbose 0 { ( nurl_print `\n` ) } {}

        // fusion norm → hook-0 snapshot → view marks → 16 blocks
        ? ( is_fuse_input kit ish x count np ) {} { ( nurl_print `fusion failed\n` ) ^ 1 }
        ? ( gkd_map kit `copy` `x` h0 x ) {} { ^ 1 }
        ? ( is_mark_input kit ish x count np ) {} { ( nurl_print `marking failed\n` ) ^ 1 }
        ? ( is_forward kit ish ws x count np i7 i11 fin ) {} {
            ( nurl_print `map-anything: info sharing failed\n` )
            ^ 1
        }

        // this window's metric scale (window 0's sets the global frame;
        // later windows' differences are absorbed by the stitch)
        : f scale ( sh_forward kit sh fin * count tpv )
        ? > scale 0.0 {} { ( nurl_print `scale head failed\n` ) ^ 1 }
        ? & != . o verbose 0 == windex 0 {
            ( nurl_print `scale   ` )
            ( nurl_print ( nurl_str_float scale ) )
            ( nurl_print ` (metric)\n` )
        } {}

        : i emit_from ? > windex 0 ov 0
        : ~ i npairs 0
        : ~ i v 0
        ~ < v count {
            : i voff * v tpv
            ? ( dp_forward kit dp h0 i7 i11 fin voff gh gw h w rays depth conf mlog ) {} {
                ( nurl_print `map-anything: dense head failed\n` )
                ^ 1
            }
            ? ( ph_forward kit ph fin voff np pose ) {} {
                ( nurl_print `map-anything: pose head failed\n` )
                ^ 1
            }
            ? ( gk_dbuf_download kit rays rays_h__v ) {} { ^ 1 }
            ? ( gk_dbuf_download kit depth depth_h__v ) {} { ^ 1 }
            ? ( gk_dbuf_download kit conf conf_h__v ) {} { ^ 1 }
            ? ( gk_dbuf_download kit mlog mlog_h__v ) {} { ^ 1 }
            : ~ i j 0

            ( gm_world_points rays_h depth_h pose scale hw pts depthz )
            ? != . o domask 0 { ( gm_nonambig mlog_h hw mask ) } {
                = j 0
                ~ < j hw { ( slice_put [u] mask j # u 1 ) = j + j 1 }
            }
            ? != . o masksky 0 {
                : ( Slice f ) skpx ( slice_from_vec [f] ( pp_data ( vec_at [Frame] framev + wbase v ) ) )
                ? ( sky_mask sky skpx w h mask ) {} {
                    ( nurl_print `map-anything: sky segmentation failed\n` )
                    ^ 1
                }
            } {}
            ? >= . o confpct 0.0 { ( gm_conf_percentile conf_h hw . o confpct mask ) } {}
            ? & != . o maskedges 0 != . o domask 0 {
                ( gm_edge_mask pts depthz h w mask )
            } {}
            // into the window's slot v
            : i wb * v hw
            = j 0
            ~ < j hw {
                ( slice_put [f] wpts * + wb j 3 ( slice_at [f] pts * j 3 ) )
                ( slice_put [f] wpts + * + wb j 3 1 ( slice_at [f] pts + * j 3 1 ) )
                ( slice_put [f] wpts + * + wb j 3 2 ( slice_at [f] pts + * j 3 2 ) )
                ? geo { ( slice_put [f] wdz + wb j ( slice_at [f] depthz j ) ) } {}
                // the camera-frame point, which alignment moves rigidly
                ? > . o align 0 {
                    : f dsc * scale ( slice_at [f] depth_h j )
                    ( slice_put [f] wcam * + wb j 3 * dsc ( slice_at [f] rays_h j ) )
                    ( slice_put [f] wcam + * + wb j 3 1 * dsc ( slice_at [f] rays_h + hw j ) )
                    ( slice_put [f] wcam + * + wb j 3 2 * dsc ( slice_at [f] rays_h + * 2 hw j ) )
                } {}
                ( slice_put [u] wmask + wb j ( slice_at [u] mask j ) )
                = j + j 1
            }
            ? geo {
                = j 0
                ~ < j 7 { ( slice_put [f] wposes + * v 7 j ( slice_at [f] pose j ) ) = j + j 1 }
                ( gm_fit_pinhole rays_h h w k4 )
                = j 0
                ~ < j 4 { ( slice_put [f] wks + * v 4 j ( slice_at [f] k4 j ) ) = j + j 1 }
            } {}
            = v + v 1
        }

        // --voxel auto: twice the spacing of neighbouring pixels at the
        // median depth of the first window — coarse enough to merge the
        // copies the other views add
        ? & == windex 0 < vox 0.0 {
            // a sample of the valid depths; the stride must not divide the
            // width, or it would see the same few columns in every row
            : ~ i zst 7
            ~ == 0 % w zst { = zst + zst 2 }
            : ( Vec f ) zs ( vec_new [f] )
            : ~ i zk 0
            ~ < zk * count hw {
                ? != # i ( slice_at [u] wmask zk ) 0 { ( vec_push [f] zs ( slice_at [f] wdz zk ) ) } {}
                = zk + zk zst
            }
            // too few valid pixels to land on the lattice: take them all
            ? == ( vec_len [f] zs ) 0 {
                = zk 0
                ~ < zk * count hw {
                    ? != # i ( slice_at [u] wmask zk ) 0 { ( vec_push [f] zs ( slice_at [f] wdz zk ) ) } {}
                    = zk + zk 1
                }
            } {}
            ? == ( vec_len [f] zs ) 0 {
                // no depth anywhere in the window: nothing to size a grid by
                = vox 0.0
                ? != . o verbose 0 { ( nurl_print `voxel   auto: no valid depth in the first window, fusion off\n` ) } {}
            } {
                ( sort_by [f] zs \ f a f b → i { ^ ? < a b -1 ? > a b 1 0 } )
                : f zmed ?? ( vec_get [f] zs / ( vec_len [f] zs ) 2 ) { T z → z F → 1.0 }
                : f fx0 ( slice_at [f] wks 0 )
                // two pixels: a phone still orbits the result, and what one
                // view resolves on its own survives
                = vox / * 2.0 zmed ? > fx0 1.0 fx0 1.0
                = vg ( vx_new vox )
                ? != . o verbose 0 {
                    ( nurl_print `voxel   auto: ` )
                    ( nurl_print ( nurl_str_float * vox 1000.0 ) )
                    ( nurl_print ` mm (median depth ` )
                    ( nurl_print ( nurl_str_float zmed ) )
                    ( nurl_print ` m)\n` )
                } {}
            }
        } {}
        ? geo { ( gm_sims_from_poses wposes scale count wsims ) } {}
        ? > . o align 0 {
            = aligned + aligned ( gm_align_views wcam wpts wdz wmask wsims wks count h w . o align 0.08 )
        } {}
        ? > . o mvneed 0 {
            = mvdropped + mvdropped ( gm_mv_check wpts wdz wmask wsims wks count h w . o mvneed . o mvtol )
        } {}

        = v 0
        ~ < v count {
            : i wb * v hw
            : ~ i j 0
            ~ < j hw {
                ( slice_put [f] pts * j 3 ( slice_at [f] wpts * + wb j 3 ) )
                ( slice_put [f] pts + * j 3 1 ( slice_at [f] wpts + * + wb j 3 1 ) )
                ( slice_put [f] pts + * j 3 2 ( slice_at [f] wpts + * + wb j 3 2 ) )
                ( slice_put [u] mask j ( slice_at [u] wmask + wb j ) )
                = j + j 1
            }

            // From here on `mask` is the CONSISTENCY-FILTERED mask, and both
            // the stitch pairs below and the tail saved for the next window
            // use it, deliberately: a pixel the check rejected is one the
            // views disagree on, the worst kind of evidence for a Sim(3)
            // fit. With the default tolerance the overlap keeps ~85 % of its
            // pixels; should too few survive, the fit fails, says so, and the
            // previous transform carries on (the coordinates are the aligned
            // ones either way).
            // overlap views: collect exact pixel pairs (this window's
            // LOCAL point, previous window's GLOBAL point)
            ? & > windex 0 < v ov {
                : i sbase * v hw
                = j 0
                ~ < j hw {
                    ? & != # i ( slice_at [u] mask j ) 0 != # i ( slice_at [u] prev_mask + sbase j ) 0 {
                        ( slice_put [f] pair_x * npairs 3 ( slice_at [f] pts * j 3 ) )
                        ( slice_put [f] pair_x + * npairs 3 1 ( slice_at [f] pts + * j 3 1 ) )
                        ( slice_put [f] pair_x + * npairs 3 2 ( slice_at [f] pts + * j 3 2 ) )
                        ( slice_put [f] pair_y * npairs 3 ( slice_at [f] prev_pts * + sbase j 3 ) )
                        ( slice_put [f] pair_y + * npairs 3 1 ( slice_at [f] prev_pts + * + sbase j 3 1 ) )
                        ( slice_put [f] pair_y + * npairs 3 2 ( slice_at [f] prev_pts + * + sbase j 3 2 ) )
                        = npairs + npairs 1
                    } {}
                    = j + j 4
                }
            } {}
            // the stitch, once the overlap has been seen
            ? & > windex 0 == v ov {
                ? ( gm_sim3_fit pair_x pair_y npairs xf ) {} {
                    ( nurl_print `map-anything: window stitch failed (` )
                    ( nurl_print ( nurl_str_int npairs ) )
                    ( nurl_print ` pairs); keeping the previous transform\n` )
                }
            } {}

            ? >= v emit_from {
                ? > windex 0 { ( gm_sim3_apply pts hw xf ) } {}
                ? keepscene {
                    // the view's camera in the PLY's frame: the stitch ∘ its own
                    : ~ i e 0
                    ~ < e 13 { ( slice_put [f] vsim e ( slice_at [f] wsims + * v 13 e ) ) = e + e 1 }
                    = e 0
                    ~ < e 4 { ( slice_put [f] vk e ( slice_at [f] wks + * v 4 e ) ) = e + e 1 }
                    ? > windex 0 { ( gm_sim_compose xf vsim fsim ) } {
                        = e 0
                        ~ < e 13 { ( slice_put [f] fsim e ( slice_at [f] vsim e ) ) = e + e 1 }
                    }
                    : ( Slice f ) vrgb ( slice_from_vec [f] ( pp_data ( vec_at [Frame] framev + wbase v ) ) )
                    ? ( sc_view sw fsim vk wdz wb mask 0 vrgb ) {} {
                        ( nurl_print `map-anything: cannot write the scene file\n` )
                        ^ 1
                    }
                } {}
                : ( Slice f ) rgb ( slice_from_vec [f] ( pp_data ( vec_at [Frame] framev + wbase v ) ) )
                : ~ i y 0
                ~ < y h {
                    : ~ i px 0
                    ~ < px w {
                        : i idx + * y w px
                        ? != # i ( slice_at [u] mask idx ) 0 {
                            : i cr ( __ma_u8 ( slice_at [f] rgb idx ) )
                            : i cg ( __ma_u8 ( slice_at [f] rgb + hw idx ) )
                            : i cb ( __ma_u8 ( slice_at [f] rgb + * 2 hw idx ) )
                            ? > vox 0.0 {
                                ( vx_add vg ( slice_at [f] pts * idx 3 ) ( slice_at [f] pts + * idx 3 1 ) ( slice_at [f] pts + * idx 3 2 ) cr cg cb )
                            } {
                                ( ply_vertex ply ( slice_at [f] pts * idx 3 ) ( slice_at [f] pts + * idx 3 1 ) ( slice_at [f] pts + * idx 3 2 ) cr cg cb )
                            }
                            = total + total 1
                        } {}
                        = px + px . o pstride
                    }
                    = y + y . o pstride
                }
                // stash the window's tail (in GLOBAL coordinates) for the
                // next window's stitch
                ? >= v - count ov {
                    : i slot - v - count ov
                    = j 0
                    ~ < j hw {
                        ( slice_put [f] prev_pts * + * slot hw j 3 ( slice_at [f] pts * j 3 ) )
                        ( slice_put [f] prev_pts + * + * slot hw j 3 1 ( slice_at [f] pts + * j 3 1 ) )
                        ( slice_put [f] prev_pts + * + * slot hw j 3 2 ( slice_at [f] pts + * j 3 2 ) )
                        ( slice_put [u] prev_mask + * slot hw j ( slice_at [u] mask j ) )
                        = j + j 1
                    }
                } {}
                ? != . o verbose 0 {
                    ( nurl_print `points  view ` )
                    ( nurl_print ( nurl_str_int + + wbase v 1 ) )
                    ( nurl_print `/` )
                    ( nurl_print ( nurl_str_int nv ) )
                    ( nurl_print `  total ` )
                    ( nurl_print ( nurl_str_int total ) )
                    ( nurl_print `\r` )
                } {}
            } {}
            = v + v 1
        }
        ? != . o verbose 0 { ( nurl_print `\n` ) } {}
        ? >= + wbase count nv { = more F } {
            = wbase + wbase step
            = windex + windex 1
        }
    }
    ? > vox 0.0 {
        : i fused ( vx_write vg ply )
        ? > . vg skipped 0 {
            ( nurl_print `voxel   skipped ` )
            ( nurl_print ( nurl_str_int . vg skipped ) )
            ( nurl_print ` points whose cell index is out of range\n` )
        } {}
        ? != . o verbose 0 {
            ( nurl_print `voxel   ` )
            ( nurl_print ( nurl_str_float vox ) )
            ( nurl_print ` m grid: ` )
            ( nurl_print ( nurl_str_int total ) )
            ( nurl_print ` points fused into ` )
            ( nurl_print ( nurl_str_int fused ) )
            ( nurl_print `\n` )
        } {}
        = total fused
    } {}
    ? keepscene {
        ? ( sc_finish sw ) {} {
            ( nurl_print `map-anything: cannot finish the scene file\n` )
            ^ 1
        }
        ? != . o verbose 0 {
            ( nurl_print `scene   ` ) ( nurl_print ( string_data . o scene ) )
            ( nurl_print ` (` ) ( nurl_print ( nurl_str_int . sw n ) ) ( nurl_print ` views)\n` )
        } {}
    } {}
    ? ( ply_finish ply ) {} {
        ( nurl_print `map-anything: cannot finish the PLY\n` )
        ^ 1
    }
    ? != . o verbose 0 {
        ( nurl_print `wrote   ` )
        ( nurl_print ( string_data . o out ) )
        ( nurl_print ` (` )
        ( nurl_print ( nurl_str_int total ) )
        ( nurl_print ` points)\n` )
        ? > . o align 0 {
            ( nurl_print `align   ` )
            ( nurl_print ( nurl_str_int aligned ) )
            ( nurl_print ` view corrections applied\n` )
        } {}
        ? > . o mvneed 0 {
            ( nurl_print `mvcheck dropped ` )
            ( nurl_print ( nurl_str_int mvdropped ) )
            ( nurl_print ` pixels with too few agreeing views\n` )
        } {}
    } {}
    ? != . o view 0 {
        ^ ( vw_serve ( string_data . o out ) ( string_data . o vhost ) . o port `` 0 . o vtls )
    } {}
    ^ 0
}
