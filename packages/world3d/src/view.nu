// world3d/view.nu — a script's world in the browser, drawn by the same light.
//
// The page asks for one picture after the other. While the camera moves they are
// small and have a few paths a pixel, smoothed over time; once it stands still the
// same picture gets more and more paths. Nothing but pictures leaves the machine.

$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `stdlib/std/thread.nu`
$ `stdlib/std/float.nu`
$ `deps/http/src/http.nu`
$ `deps/image/src/image.nu`
$ `script.nu`

: Viewer {
    Script script
    Scene scene
    Alive alive
    Render still
    Render quick
    Finish smooth  // of the quick pictures
    String at  // what the last picture was asked by
    f level  // the exposure
    i shown
}

@ __viewer Script p → !Viewer String {
    : GpuKit kit ( gk_open_best )
    ? ( gk_ok kit ) {} { ^ @ !Viewer String { F ( string_from `no graphics card, and no C++ compiler to do without one` ) } }
    : ~ Scene sc ( mem_dup . p scene )
    : ~ Alive alive ( script_alive p sc )
    ( alive_loose alive )
    : ~ Look l ( look_new )
    ? < ( script_at p alive sc l 0.0 ) 0 { ^ @ !Viewer String { F ( string_from `the graphics card failed, or has too little memory` ) } } {}
    : i w . . p shot width
    : i h . . p shot height
    : ~ Render a \ ( render_new kit sc w h )
    : ~ Render b \ ( render_new kit sc / + w 1 2 / + h 1 2 )
    = . a max_depth . . p shot depth
    = . b max_depth 5
    : Finish f ( finish_new b )
    ^ @ !Viewer String { T @ Viewer { ( mem_dup p ) sc alive a b f ( string_new ) 0.0 0 } }
}

// The next picture for what the page asks: `q` is `t,fx,fy,fz,tx,ty,tz`, or `t` alone for
// the script's own camera.
@ __next inout Viewer v s q → ?Image {
    : ( Vec ( Slice u ) ) ws ( bytes_split ( slice_of_str q ) 44 )
    : ( Vec f ) n ( vec_new [f] )
    ~ w ws { ( vec_push [f] n ?? ( float_parse_slice w ) { T x → x F _ → 0.0 } ) }
    : f t0 ? > ( vec_len [f] n ) 0 ( vec_at [f] n 0 ) 0.0
    : f t ? > t0 0.0 ( f_min t0 . . v script seconds ) 0.0
    : ~ Look l ( look_new )
    : i cam ( script_at . v script . v alive . v scene l t )
    ? < cam 0 { = . v at ( string_new ) ^ @ ?Image { F } } {}
    ? >= ( vec_len [f] n ) 7 {
        : V3 from ( v3 ( vec_at [f] n 1 ) ( vec_at [f] n 2 ) ( vec_at [f] n 3 ) )
        : V3 to ( v3 ( vec_at [f] n 4 ) ( vec_at [f] n 5 ) ( vec_at [f] n 6 ) )
        ? & ( v3_is_finite from ) ( v3_is_finite to ) {} { ^ @ ?Image { F } }
        ( scene_aim . v scene cam from to )
    } {}
    : b same != 0 ( nurl_str_eq ( string_data . v at ) q )
    : b auto . . . v script shot auto
    = . v shown + . v shown 1
    ? same {} {
        // (both are empty before this is what they show)
        = . v at ( string_new )
        ? & ( render_begin . v still ) ( render_begin . v quick ) {} { ^ @ ?Image { F } }
        = . v at ( string_from q )
        ? ( render_add . v quick . v scene ( pose_all . v scene t ) cam 4 ) {} { ^ @ ?Image { F } }
        ? auto { : f want ( film_exposure . v quick ) = . v level ? == . v shown 1 want + . v level * 0.3 - want . v level = . l exposure + . l exposure . v level } {}
        ^ @ ?Image { T ( finish_image . v smooth . v quick l . v shown ) }
    }
    ? < . . v still samples 8192 {
        ? ( render_add . v still . v scene ( pose_all . v scene t ) cam ? < . . v still samples 32 8 16 ) {} { ^ @ ?Image { F } }
    } {}
    ? auto { = . v level + . v level * 0.3 - ( film_exposure . v still ) . v level = . l exposure + . l exposure . v level } {}
    // the more paths, the less there is to smooth
    = . l smooth ? > . . v still samples 1024 * 0.5 . l smooth . l smooth
    ^ @ ?Image { T ( film_image . v still l ) }
}

@ __page → s {
    ^ `<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>world3d</title><style>
html,body{margin:0;height:100%;background:#0b0c0e;color:#d8dade;font:13px/1.4 system-ui,sans-serif;overflow:hidden}
#v{position:fixed;inset:0;margin:auto;max-width:100%;max-height:100%;width:100%;height:100%;object-fit:contain;touch-action:none;cursor:grab}
#b{position:fixed;left:0;right:0;bottom:0;padding:10px 16px;display:flex;gap:14px;align-items:center;background:linear-gradient(transparent,#000a)}
#b input{flex:1}button{background:#23262b;color:inherit;border:1px solid #3a3f47;border-radius:6px;padding:5px 12px;font:inherit;cursor:pointer}button:hover{background:#2f343b}
#n{min-width:150px;text-align:right;font-variant-numeric:tabular-nums;opacity:.8}</style></head><body>
<img id="v" alt="the world" draggable="false"><div id="b"><button id="p">Play</button><input id="t" type="range" min="0" step="0.01" value="0" aria-label="time"><span id="n"></span><button id="r">Script camera</button></div><script>
const S=SETUP,v=document.getElementById('v'),T=document.getElementById('t'),N=document.getElementById('n'),P=document.getElementById('p');
T.max=S.seconds;let from=S.from.slice(),to=S.to.slice(),free=false,playing=false,last=0,keys={};
const sub=(a,b)=>[a[0]-b[0],a[1]-b[1],a[2]-b[2]],add=(a,b,k)=>[a[0]+b[0]*k,a[1]+b[1]*k,a[2]+b[2]*k],len=a=>Math.hypot(...a),cross=(a,b)=>[a[1]*b[2]-a[2]*b[1],a[2]*b[0]-a[0]*b[2],a[0]*b[1]-a[1]*b[0]],unit=a=>{const l=len(a)||1;return[a[0]/l,a[1]/l,a[2]/l]};
function axes(){const z=unit(sub(to,from)),x=unit(cross(z,[0,1,0]));return{z,x,y:cross(x,z)}}
function turn(a,b,own){const d=sub(own?to:from,own?from:to),r=len(d);let h=Math.atan2(d[0],d[2])+a,e=Math.asin(Math.max(-1,Math.min(1,d[1]/r)))+b;e=Math.max(-1.55,Math.min(1.55,e));const q=[r*Math.cos(e)*Math.sin(h),r*Math.sin(e),r*Math.cos(e)*Math.cos(h)];if(own)to=add(from,q,1);else from=add(to,q,1);free=true}
function pan(a,b){const x=axes(),k=len(sub(to,from))*.0012;const m=add(add([0,0,0],x.x,-a*k),x.y,b*k);from=add(from,m,1);to=add(to,m,1);free=true}
const pts=new Map();let pinch=0;
v.onpointerdown=e=>{v.setPointerCapture(e.pointerId);pts.set(e.pointerId,[e.clientX,e.clientY,e.button])};
v.onpointerup=v.onpointercancel=e=>{pts.delete(e.pointerId);pinch=0};
v.onpointermove=e=>{const p=pts.get(e.pointerId);if(!p)return;const a=e.clientX-p[0],b=e.clientY-p[1];p[0]=e.clientX;p[1]=e.clientY;
if(pts.size==2){const[q,r]=[...pts.values()],d=Math.hypot(q[0]-r[0],q[1]-r[1]);if(pinch)zoom(pinch/d);pinch=d;pan(a/2,b/2);return}
if(p[2]==2||e.shiftKey)pan(a,b);else if(p[2]==1||e.altKey)turn(-a*.004,-b*.004,true);else turn(-a*.006,b*.006,false)};
v.oncontextmenu=e=>e.preventDefault();function zoom(k){from=add(to,sub(from,to),k);free=true}
v.onwheel=e=>{e.preventDefault();zoom(Math.exp(e.deltaY*.0012))};
onkeydown=e=>{if(e.target==T)return;keys[e.key.toLowerCase()]=1};onkeyup=e=>{delete keys[e.key.toLowerCase()]};onblur=()=>keys={};
function fly(dt){const x=axes(),k=len(sub(to,from))*.6*dt*(keys.shift?4:1);let m=[0,0,0];if(keys.w)m=add(m,x.z,k);if(keys.s)m=add(m,x.z,-k);if(keys.d)m=add(m,x.x,k);if(keys.a)m=add(m,x.x,-k);if(keys.e)m[1]+=k;if(keys.q)m[1]-=k;if(len(m)){from=add(from,m,1);to=add(to,m,1);free=true}}
P.onclick=()=>{playing=!playing;P.textContent=playing?'Pause':'Play'};document.getElementById('r').onclick=()=>{free=false};
const f=a=>a.map(x=>x.toFixed(5)).join(',');
async function go(){let old=0;for(;;){const now=performance.now(),dt=Math.min(.2,(now-last)/1000);last=now;fly(dt);if(playing){let t=+T.value+dt;if(t>S.seconds)t=0;T.value=t}
const q=(+T.value).toFixed(3)+(free?','+f(from)+','+f(to):'');
try{const r=await fetch('/picture?q='+q);if(!r.ok)throw 0;const u=URL.createObjectURL(await r.blob());await new Promise((y,n)=>{v.onload=y;v.onerror=n;v.src=u});if(old)URL.revokeObjectURL(old);old=u;
N.textContent=r.headers.get('x-paths')+' paths, '+Math.round(performance.now()-now)+' ms';if(!free){const c=(r.headers.get('x-eye')||'').split(',').map(Number);if(c.length==6){from=c.slice(0,3);to=c.slice(3)}}
}catch(e){N.textContent='waiting for world3d';await new Promise(y=>setTimeout(y,700))}
if(+r8()>=8192)await new Promise(y=>setTimeout(y,120));}}
const r8=()=>parseInt(N.textContent)||0;go();
</script></body></html>`
}

@ __triple V3 a → String {
    : ~ String o ( string_new )
    ( string_push_float o . a x ) ( string_push_str o `,` ) ( string_push_float o . a y ) ( string_push_str o `,` ) ( string_push_float o . a z )
    ^ o
}

// Does the browser ask for a page of ours? One of another site may name this machine in a
// picture's address, or have a name of its own lead here: then the browser says so.
// A link that somebody follows to the page itself (`page`) is no harm.
@ __from_us HttpRequest rq s host b page → b {
    : b opened & page ?? ( header_get . rq headers `Sec-Fetch-Dest` ) { T w → != 0 ( nurl_str_eq ( string_data w ) `document` ) F → F }
    ? opened {} { ?? ( header_get . rq headers `Sec-Fetch-Site` ) {
            T w → { ? | != 0 ( nurl_str_eq ( string_data w ) `same-origin` ) != 0 ( nurl_str_eq ( string_data w ) `none` ) {} { ^ F } }
            F → {}
        } }
    ^ ?? ( header_get . rq headers `Host` ) {
        T h → {
            : ( Slice u ) b ( string_bytes h )
            : i n ( slice_len [u] b )
            // without its port
            : ~ i end n
            ~ & > end 0 & >= ( slice_byte b - end 1 ) 48 <= ( slice_byte b - end 1 ) 57 { = end - end 1 }
            = end ? & > end 0 == ( slice_byte b ? > end 0 - end 1 0 ) 58 - end 1 n
            : ( Slice u ) name ( slice_window [u] b 0 end )
            | | ( slice_bytes_eq name ( slice_of_str `localhost` ) ) ( slice_bytes_eq name ( slice_of_str host ) ) ( __is_address name )
        }
        F → F
    }
}

// An address in numbers, which no name server gives out: 192.168.0.7 or [::1].
@ __is_address ( Slice u ) t → b {
    : i n ( slice_len [u] t )
    ? == n 0 { ^ F } {}
    ? == ( slice_byte t 0 ) 91 { ^ T } {}
    : ~ i k 0
    ~ < k n { : i c ( slice_byte t k ) ? | == c 46 & >= c 48 <= c 57 {} { ^ F } = k + k 1 }
    ^ T
}

// Serve the script's world on `host` and `port` until interrupted.
@ view_serve Script p s host i port → i {
    : Viewer v0 ?? ( __viewer p ) { T v → v F why → { ( nurl_eprintln ( string_data why ) ) ^ 1 } }
    : ~ String setup ( string_from `{"seconds":` )
    ( string_push_float setup . p seconds )
    ( string_push_str setup `,"from":[` ) ( string_push_str setup ( string_data ( __triple . p from ) ) ) ( string_push_str setup `],"to":[` ) ( string_push_str setup ( string_data ( __triple . p to ) ) ) ( string_push_str setup `]}` )
    : ( Slice u ) page ( slice_of_str ( __page ) )
    : i at ( slice_find_bytes page 0 ( slice_of_str `SETUP` ) )
    : ~ String html ( string_new )
    ( string_push_window html page 0 at )
    ( string_push_str html ( string_data setup ) )
    ( string_push_window html page + at 5 - ( slice_len [u] page ) + at 5 )
    : GpuKit kit ( GpuKit_share . . v0 still kit )
    : String here ( string_from host )
    : ( Locked Viewer ) held ( locked_new [Viewer] v0 )
    : HttpApp a ( http_app_new )
    ( http_app_get a `/` \ HttpRequest rq Params _p → HttpResponse {
        ? ( __from_us rq ( string_data here ) T ) {} { ^ ( response_text 403 `not from here` ) }
        : HttpResponse r ( response_new 200 )
        ( response_set_header r `Content-Type` `text/html; charset=utf-8` )
        ( response_set_header r `Cache-Control` `no-store` )
        ( response_set_body_str r ( string_data html ) )
        ^ r
    } )
    ( http_app_get a `/picture` \ HttpRequest rq Params _p → HttpResponse {
        ? ( __from_us rq ( string_data here ) F ) {} { ^ ( response_text 403 `not from here` ) }
        : String q ?? ( query_value ( slice_of_str ( string_data . rq query ) ) `q` ) { T x → ( string_from_slice x 0 ( slice_len [u] x ) ) F → ( string_from `0` ) }
        : b _b ( gk_bind_thread kit )
        : ~ i paths 0
        : ~ String eye ( string_new )
        : ~ ( Vec u ) jpeg ( vec_new [u] )
        ( locked_update [Viewer] held \ inout Viewer v → v {
            ?? ( __next v ( string_data q ) ) {
                T im → { ? > ( image_width im ) 0 { = jpeg ( jpeg_encode im 93 ) } {} }
                F → {}
            }
            = paths ? > . . v still samples 0 . . v still samples . . v quick samples
            : SceneNode n ( vec_at [SceneNode] . . v scene nodes . . v script camera )
            : V3 from . . n m t
            = eye ( __triple from )
            ( string_push_str eye `,` )
            ( string_push_str eye ( string_data ( __triple ( v3_mad from . . n m z - 0.0 ( f_max 0.5 ( v3_dist . . v script from . . v script to ) ) ) ) ) )
        } )
        ? == ( vec_len [u] jpeg ) 0 { ^ ( response_text 500 `no picture` ) } {}
        : HttpResponse r ( response_new 200 )
        ( response_set_header r `Content-Type` `image/jpeg` )
        ( response_set_header r `Cache-Control` `no-store` )
        ( response_set_header r `X-Paths` ( nurl_str_int paths ) )
        ( response_set_header r `X-Eye` ( string_data eye ) )
        ( response_set_body_bytes r jpeg )
        ^ r
    } )
    ( http_app_quiet a )
    ( http_app_workers a 2 )
    ( nurl_print `http://` ) ( nurl_print host ) ( nurl_print `:` ) ( nurl_println ( nurl_str_int port ) )
    ( nurl_println `drag to go round, wheel to come closer, right button or shift to move, W A S D Q E to fly` )
    ^ ( http_app_listen a host port )
}
