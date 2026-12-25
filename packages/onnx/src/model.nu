// packages/onnx/src/model.nu — the ONNX schema, over the stdlib codec.
//
// Decodes the subset of the ONNX protobuf needed for feed-forward
// inference: ModelProto → GraphProto → { NodeProto[], TensorProto
// initializers, graph input/output names }. Field numbers are the stable
// ONNX wire layout. Weights (TensorProto.raw_data, little-endian f32) are
// borrowed in place out of the model buffer and read straight into a host
// buffer ready to upload to the GPU.
//
// The wire format is `stdlib/ext/protobuf.nu`, reached through pb.nu — so
// a malformed model is reported rather than decoded past. Reading a field
// stays infallible here because a PReader latches its first error; the
// enclosing loop then stops and the reason reaches onnx_parse_checked.

$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/std/floatbits.nu`
$ `stdlib/std/hashmap.nu`
$ `pb.nu`
$ `stdlib/std/thread.nu`

// ── in-memory graph ───────────────────────────────────────────────
// One attribute. Captures the value forms used by the ops we run:
// f (FLOAT, e.g. alpha/epsilon), i (INT, e.g. group), s (STRING, e.g.
// auto_pad), and ints (INTS, e.g. kernel_shape/strides). `kind` is unused
// (the consumer asks by name + form via node_attr_*).
: OAttr { String name i kind f f i i String s ( Vec i ) ints }

: ONode {
    String op_type
    ( Vec String ) inputs
    ( Vec String ) outputs
    ( Vec OAttr ) attrs
}

// A tensor: name, shape, element count, ONNX data_type, and host data —
// f32 (4-byte) for FLOAT(1) weights, or i64 (8-byte) for INT64(7) shape /
// size / anchor tensors, as bytes. `host` is empty for a graph value
// placeholder. Every field is owned: an OTensor (and the OGraph holding
// it) is released with its owner.
: OTensor {
    String name
    ( Vec i ) dims
    i nelem
    i dtype  // ONNX DataType: 1=FLOAT, 7=INT64
    ( Vec u ) host  // the values, little-endian (empty = no data)
}

: OGraph {
    ( Vec ONode ) nodes
    ( Vec OTensor ) inits
    ( HashMap String i ) init_at  // name → the first of `inits` with it (graph_find_init)
    String input_name
    String output_name
    String output1_name
    // This graph's identity: a fresh number for each graph parsed or made
    // (onnx_empty_graph), shared by its copies. An Engine that ran it keeps
    // its initializers on the device and reuses them the next time it runs
    // the same graph (runtime.nu, agora #526); nothing here changes a
    // graph's initializers once it is made.
    i gid
}

@ __graph_ids_start → ( Locked i ) { ^ ( locked_new [i] 0 ) }

: ( Locked i ) g_graph_ids ( __graph_ids_start )

@ __graph_id_new → i { ^ ( locked_apply [i i] g_graph_ids \ inout i n → i { = n + n 1 ^ n } ) }

// String equality as a bool (nurl_str_eq returns i).
@ streq s a s b → b { ^ != ( nurl_str_eq a b ) 0 }

// ── attribute access ──────────────────────────────────────────────
@ node_attr_f ONode n s name f dflt → f {
    : ( Vec OAttr ) as . n attrs
    : ~ f r dflt
    : ~ i k 0
    ~ < k ( vec_len [OAttr] as ) {
        ?? ( vec_get [OAttr] as k ) {
            T a → ? ( streq ( string_data . a name ) name ) { = r . a f } {} F _ → {}
        }
        = k + k 1
    }
    ^ r
}

@ node_attr_i ONode n s name i dflt → i {
    : ( Vec OAttr ) as . n attrs
    : ~ i r dflt
    : ~ i k 0
    ~ < k ( vec_len [OAttr] as ) {
        ?? ( vec_get [OAttr] as k ) {
            T a → ? ( streq ( string_data . a name ) name ) { = r . a i } {} F _ → {}
        }
        = k + k 1
    }
    ^ r
}

// Find the named attribute and return its OAttr (kind=-1 sentinel if absent).
@ __find_attr ONode n s name → OAttr {
    : ( Vec OAttr ) as . n attrs
    : ~ i k 0
    ~ < k ( vec_len [OAttr] as ) {
        ?? ( vec_get [OAttr] as k ) {
            T a → ? ( streq ( string_data . a name ) name ) { ^ a } {} F _ → {}
        }
        = k + k 1
    }
    ^ @ OAttr { ( string_new ) - 0 1 0.0 0 ( string_new ) ( vec_new [i] ) }
}

// The k-th element of an INTS attribute (dflt if attr/element absent).
@ node_attr_int_at ONode n s name i k i dflt → i {
    : OAttr a ( __find_attr n name )
    ?? ( vec_get [i] . a ints k ) { T v → ^ v F _ → ^ dflt }
}

@ node_attr_ints_len ONode n s name → i {
    : OAttr a ( __find_attr n name )
    ^ ( vec_len [i] . a ints )
}

// A STRING attribute's value (dflt if absent/empty).
@ node_attr_s ONode n s name s dflt → s {
    : OAttr a ( __find_attr n name )
    ? == ( string_len . a s ) 0 { ^ dflt } { ^ ( string_data . a s ) }
}

// ── AttributeProto ────────────────────────────────────────────────
@ __parse_attr inout PReader r → OAttr {
    : ~ String name ( string_new )
    : ~ f fv 0.0
    : ~ i iv 0
    : ~ String sv ( string_new )
    : ( Vec i ) ints ( vec_new [i] )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        : i fld . tag number
        : i wt . tag wire
        ? == fld 1 {  // name
            = name ( pb_string r )
        } ? == fld 2 {  // f (float, wire 5)
            = fv # f ( bits_to_f32 ( pb_i32 r ) )
        } ? == fld 3 {  // i (int, varint)
            = iv ( pb_varint r )
        } ? == fld 4 {  // s (string/bytes)
            = sv ( pb_string r )
        } ? == fld 8 {  // ints: packed or single
            ? == wt 2 {
                : ~ PReader is ( pb_packed r )
                ~ ( pb_more is ) { ( vec_push [i] ints ( pb_varint is ) ) }
                ( pb_absorb r is )
            } { ( vec_push [i] ints ( pb_varint r ) ) }
        } ? == fld 5 {  // t: an embedded TensorProto — a Constant node's payload.
            // INT64 values land in `ints` (that is what the host-side
            // shape-arithmetic pass consumes — Gather indices, Slice
            // starts/ends/axes, Resize size parts). Float constants keep
            // only their element count in `i` — the one float Constant
            // skyseg-class models carry is the EMPTY roi/scales tensor,
            // whose only information is that it is empty.
            : ~ PReader ts ( pb_submsg r )
            : OTensor t ( __parse_tensor ts )
            ( pb_absorb r ts )
            ? == . t dtype 7 {
                : ( Slice u ) hb ( slice_from_vec [u] . t host )
                : ~ i q 0
                ~ & < q . t nelem <= * + q 1 8 ( slice_len [u] hb ) {
                    ( vec_push [i] ints ( slice_u64_le hb * q 8 ) )
                    = q + q 1
                }
            } {}
            = iv . t nelem
        } {
            ( pb_skip r tag )
        }
    }
    ^ @ OAttr { name 0 fv iv sv ints }
}

// ── NodeProto ─────────────────────────────────────────────────────
@ __parse_node inout PReader r → ONode {
    : ( Vec String ) ins ( vec_new [String] )
    : ( Vec String ) outs ( vec_new [String] )
    : ( Vec OAttr ) attrs ( vec_new [OAttr] )
    : ~ String op ( string_new )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        : i fld . tag number
        ? == fld 1 {  // input
            ( vec_push [String] ins ( pb_string r ) )
        } ? == fld 2 {  // output
            ( vec_push [String] outs ( pb_string r ) )
        } ? == fld 4 {  // op_type
            = op ( pb_string r )
        } ? == fld 5 {
            : ~ PReader sub ( pb_submsg r )
            ( vec_push [OAttr] attrs ( __parse_attr sub ) )
            ( pb_absorb r sub )
        } {
            ( pb_skip r tag )
        }
    }
    ^ @ ONode { op ins outs attrs }
}

// ── TensorProto (initializer) ─────────────────────────────────────
@ __parse_tensor inout PReader r → OTensor {
    : ( Vec i ) dims ( vec_new [i] )
    : ~ String name ( string_new )
    : ~ i dtype 0
    // The weight block is BORROWED in place out of the model buffer: the
    // slice stays valid as long as the caller's bytes do, which is why
    // the cursor no longer has to be rewound to re-read it later.
    : ~ ( Slice u ) raw ( slice_empty [u] )
    : ~ b have_raw F
    : ( Vec i ) i64vals ( vec_new [i] )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        : i fld . tag number
        : i wt . tag wire
        ? == fld 1 {  // dims (int64): packed (wire 2) or single varint
            ? == wt 2 {
                : ~ PReader ds ( pb_packed r )
                ~ ( pb_more ds ) { ( vec_push [i] dims ( pb_varint ds ) ) }
                ( pb_absorb r ds )
            } { ( vec_push [i] dims ( pb_varint r ) ) }
        } ? == fld 2 {  // data_type
            = dtype ( pb_varint r )
        } ? == fld 8 {  // name
            = name ( pb_string r )
        } ? == fld 4 {  // float_data (packed f32)
            ? == wt 2 { = raw ( pb_bytes r ) = have_raw T } { ( pb_skip r tag ) }
        } ? == fld 7 {  // int64_data (packed varints — onnxsim writes these)
            ? == wt 2 {
                : ~ PReader ds ( pb_packed r )
                ~ ( pb_more ds ) { ( vec_push [i] i64vals ( pb_varint ds ) ) }
                ( pb_absorb r ds )
            } { ( vec_push [i] i64vals ( pb_varint r ) ) }
        } ? == fld 9 {  // raw_data (LE f32 / int64 bytes)
            ? == wt 2 { = raw ( pb_bytes r ) = have_raw T } { ( pb_skip r tag ) }
        } {
            ( pb_skip r tag )
        }
    }
    : i nelem ( __nelem dims )
    : ~ ( Vec u ) host ( vec_new [u] )
    // int64_data field (no raw block): materialise the varints as the
    // same 8-byte LE host block the raw path produces.
    ? & & ! have_raw > ( vec_len [i] i64vals ) 0 == dtype 7 {
        : i nv ( vec_len [i] i64vals )
        = host ( vec_zeroed [u] * nv 8 )
        : ( Slice u ) h64 ( slice_from_vec [u] host )
        : ~ i q 0
        ~ < q nv {
            ( slice_put_u64_le h64 * q 8 ?? ( vec_get [i] i64vals q ) { T x → x F _ → 0 } )
            = q + q 1
        }
    } {}
    ? & have_raw > ( slice_len [u] raw ) 0 {
        // The values are the block's bytes as they stand (little-endian
        // both sides): one copy, and elements past the end of a short
        // block read as zero.
        : i esz ? == dtype 7 { 8 } { 4 }  // INT64: 8-byte LE values; FLOAT (default): f32
        : ~ i want * nelem esz
        ? < want 0 { = want 0 } {}
        : i have ( slice_len [u] raw )
        : i m ? < have want have want
        = host ( slice_to_vec [u] ( slice_window [u] raw 0 m ) )
        ? < m want { : b _z ( vec_resize_zeroed [u] host want ) } {}
    } {}
    ^ @ OTensor { name dims nelem dtype host }
}

@ __nelem ( Vec i ) dims → i {
    : ~ i p 1
    : ~ i k 0
    ~ < k ( vec_len [i] dims ) {
        ?? ( vec_get [i] dims k ) { T d → = p * p d F _ → {} }
        = k + k 1
    }
    ^ p
}

// ValueInfoProto → its name (field 1).
@ __parse_valueinfo_name inout PReader r → String {
    : ~ String name ( string_new )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        ? == . tag number 1 { = name ( pb_string r ) } { ( pb_skip r tag ) }
    }
    ^ name
}

// ── GraphProto ────────────────────────────────────────────────────
@ __init_place ( HashMap String i ) init_at s name → i {
    ^ ?? ( map_get_with [String i s] init_at name \ s x → i { ^ ( hash_string x ) } \ String a s x → b { ^ ( eq_string ( string_data a ) x ) } ) {
        T k → k
        F _ → -1
    }
}

@ __parse_graph inout PReader r → OGraph {
    : ( Vec ONode ) nodes ( vec_new [ONode] )
    : ( Vec OTensor ) inits ( vec_new [OTensor] )
    : ( HashMap String i ) init_at ( map_new [String i] )
    : ~ String inp ( string_new )
    : ~ String outp ( string_new )
    : ~ String outp1 ( string_new )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        : i fld . tag number
        ? == fld 1 {
            : ~ PReader s ( pb_submsg r )
            ( vec_push [ONode] nodes ( __parse_node s ) )
            ( pb_absorb r s )
        } ? == fld 5 {
            : ~ PReader s ( pb_submsg r )
            : OTensor t ( __parse_tensor s )
            ? < ( __init_place init_at ( string_data . t name ) ) 0 {
                : ?i _old ( map_set [String i] init_at ( string_clone . t name ) ( vec_len [OTensor] inits )
                \ String x → i { ^ ( hash_string ( string_data x ) ) } \ String a String b → b { ^ ( string_eq a b ) } )
            } {}
            ( vec_push [OTensor] inits t )
            ( pb_absorb r s )
        } ? == fld 11 {
            // graph.input often also lists every initializer (older exporters).
            // The real model input is the FIRST entry; keep it, ignore the rest.
            : ~ PReader s ( pb_submsg r )
            : String nm ( __parse_valueinfo_name s )
            ? == ( string_len inp ) 0 { = inp nm } {}
            ( pb_absorb r s )
        } ? == fld 12 {
            // first graph.output is the primary head (detection output0); the
            // second is the segmentation proto (output1) — both are kept so a
            // seg model can return its mask prototypes.
            : ~ PReader s ( pb_submsg r )
            : String onm ( __parse_valueinfo_name s )
            ? == ( string_len outp ) 0 { = outp onm }
            { ? == ( string_len outp1 ) 0 { = outp1 onm } {} }
            ( pb_absorb r s )
        } {
            ( pb_skip r tag )
        }
    }
    ^ @ OGraph { nodes inits init_at inp outp outp1 ( __graph_id_new ) }
}

// ── ModelProto (top level) ────────────────────────────────────────

// An empty graph — what a failed parse returns, and the value every
// caller initialises its own `~ OGraph` binding with.
@ onnx_empty_graph → OGraph {
    ^ @ OGraph { ( vec_new [ONode] ) ( vec_new [OTensor] ) ( map_new [String i] ) ( string_new ) ( string_new ) ( string_new ) ( __graph_id_new ) }
}

// Parse a ModelProto, reporting the first wire-format error instead of
// decoding past it. `bytes` is borrowed for the call only: every weight
// block is copied into its own host buffer before this returns, so the
// caller may free the model buffer as soon as it has the graph.
@ onnx_parse_checked ( Vec u ) bytes → !OGraph ProtoError {
    : ~ OGraph g ( onnx_empty_graph )
    : ~ PReader r ( pb_new bytes )
    ~ ( pb_more r ) {
        : ProtoTag tag ( pb_tag r )
        ? == . tag number 7 {
            : ~ PReader s ( pb_submsg r )
            = g ( __parse_graph s )
            ( pb_absorb r s )
        } { ( pb_skip r tag ) }
    }
    ? ( pb_failed r ) {
        ^ @ !OGraph ProtoError { F ( pb_err r ) }
    } {}
    ^ @ !OGraph ProtoError { T g }
}

// The historical entry point: a malformed model yields an empty graph
// rather than an error. Every existing caller checks the graph it gets
// back (an empty one runs no nodes), so this keeps their contract —
// `onnx_parse_checked` is the one to call when the reason matters.
@ onnx_parse ( Vec u ) bytes → OGraph {
    ?? ( onnx_parse_checked bytes ) {
        T g → ^ g
        F _ → ^ ( onnx_empty_graph )
    }
}

// ── lookups ───────────────────────────────────────────────────────
@ graph_find_init OGraph g s name → i { ^ ( __init_place . g init_at name ) }  // index into inits, -1 if none

// ── Teardown ──────────────────────────────────────────────────────────

// Let go of `g` now rather than at the end of its owner's scope. An OGraph
// owns everything it holds — every node (op string, input / output names,
// attributes), every initializer (name, dims, host data) and the graph's
// names — and releases them with its last owner.
@ graph_free sink OGraph g → v {}
