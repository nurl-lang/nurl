// fluid3d/tests/shot.nu — a scene as pathtrace draws it, into a file.

$ `deps/scene3d/src/scene3d.nu`
$ `deps/pathtrace/src/pathtrace.nu`
$ `deps/image/src/image.nu`

@ shot GpuKit kit inout Scene sc V3 eye V3 at f yfov i w i h i spp f stops s path → b {
    : i cam ( scene_camera sc ( camera_new `eye` yfov ) )
    : ~ SceneNode nd ( scene_node_new `eye` -1 ( camera_at cam ) )
    = . nd trs F
    = . nd m ( aff_look eye at ( v3 0.0 1.0 0.0 ) )
    : i n ( scene_node sc nd )
    : ~ Render r ?? ( render_new kit sc w h ) { T v → v F e → { ( nurl_println ( string_data e ) ) ^ F } }
    ? ( render_add r sc ( pose_at sc -1 0.0 ) n spp ) {} { ^ F }
    : ~ Look lk ( look_new )
    = . lk exposure ? > stops -50.0 stops ( film_exposure r )
    ^ ( image_save_png path ( film_image r lk ) )
}
