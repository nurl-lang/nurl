// onnx.nu: a model file read into a graph.
//
// ONNX is protobuf: ModelProto.graph (7) holds the nodes (1), the weights (5)
// and the names of the inputs (11) and outputs (12). Every name becomes a
// number here, so running the graph looks nothing up.

$ `stdlib/std/mmap.nu`
$ `stdlib/std/floatbits.nu`
$ `tensor.nu`

// ── protobuf ─────────────────────────────────────────────────────────

// A stretch of the mapped file: 0 <= at <= end, `p` has `end` bytes, and the
// mapping outlives every Cur on it (load_model holds it to its last line).
// What the file says is not believed: every length is compared with `end`.
raw : Cur { * u p i at i end }

@ cu_more Cur c → b { ^ < . c at . c end }

// SAFETY: each byte is read behind `at` < `end`.
unsafe @ cu_varint inout Cur c → i {
    : ~ i v 0
    : ~ i shift 0
    ~ < . c at . c end {
        : *u p . c p
        : i x # i . p . c at
        = . c at + . c at 1
        = v | v << & x 127 shift
        ? < x 128 { ^ v } {}
        = shift + shift 7
        ? > shift 63 { ( die `the model file has a broken number` ) } {}
    }
    ( die `the model file ends inside a number` )
    ^ 0
}

// `n` bytes passed over, which the field has to have.
// SAFETY: `at` moves within `end`: no pointer is followed.
unsafe @ cu_pass inout Cur c i n → v {
    ( need & >= n 0 <= n - . c end . c at `the model file ends inside a field` )
    = . c at + . c at n
}

// SAFETY: the four bytes read are the ones cu_pass found to be there.
unsafe @ cu_f32 inout Cur c → f32 {
    : i from . c at
    ( cu_pass c 4 )
    : *u p . c p
    : ~ i bits 0
    : ~ i k 0
    ~ < k 4 {
        = bits | bits << # i . p + from k * 8 k
        = k + k 1
    }
    ^ ( bits_to_f32 bits )
}

// A length-delimited field as a cursor over its bytes.
// SAFETY: cu_pass has checked the length, so the new Cur lies inside this one.
unsafe @ cu_sub inout Cur c → Cur {
    : i n ( cu_varint c )
    : i from . c at
    ( cu_pass c n )
    ^ @ Cur { . c p from + from n }
}

@ cu_skip inout Cur c i wire → v {
    ?? wire {
        0 → { : i _v ( cu_varint c ) }
        1 → ( cu_pass c 8 )
        2 → { : Cur _s ( cu_sub c ) }
        5 → ( cu_pass c 4 )
        _ → ( die `the model file has an unknown wire type` )
    }
}

// SAFETY: the bytes at … end are the Cur's own; the copy belongs to the caller.
unsafe @ cu_str Cur c → s { ^ ( nurl_strdup_n # s ( uat . c p . c at ) - . c end . c at ) }

// ── the graph ────────────────────────────────────────────────────────

// `in` and `out` have 8 words, of which `nin` and `nout` count; `perm`, where
// it is given, has 16, of which `nperm` count.
: Node {
    i op i nin * i in i nout * i out s kind
    i axis i has_axis i group i stride i pad0 i pad1 i dil i outpad
    i to i transa i transb i hidden i keep i linear
    f alpha f beta f eps f value i valdt
    i nperm * i perm
}

// The arrays have NAMES words. Every value's number is below `nval`, and
// `waveform` and `durations` are made by a node. Lives as long as the program.
: Graph {
    i nnode * i nodes  // addresses of Nodes
    i nval * i vals  // the tensor of each value, 0 where there is none
    * i uses  // how often a value is read
    i in_ids i in_style i in_speed i out_wave i out_dur
}

// ── names ────────────────────────────────────────────────────────────

: i NAMES 16384

// Open addressing: `slot` holds numbers from 1, and is never more than half
// full. `text` and `len` say where a name lies in the bytes at `base`.
raw : Names { * i slot * i text * i len i n * u base }

// SAFETY: `t` is read_graph's table and `c` a Cur over the bytes at its `base`,
// so names are read inside the file. Numbers stay below NAMES / 2, which
// leaves a free slot for the search to end on and room in every array.
raw @ name_id * Names t Cur c → i {
    : *u p . t base
    : i n - . c end . c at
    : ~ i h 5381
    : ~ i k . c at
    ~ < k . c end { = h & + * h 33 # i . p k 1152921504606846975 = k + k 1 }
    : *i slot . t slot
    : *i text . t text
    : *i len . t len
    : ~ i at % h NAMES
    ~ != . slot at 0 {
        : i id . slot at
        ? & == . len id n == # i 0 # i ( memcmp # s ( uat p . text id ) # s ( uat p . c at ) n ) { ^ id } {}
        = at % + at 1 NAMES
    }
    : i id + . t n 1
    ? >= id / NAMES 2 { ( die `the graph has too many values` ) } {}
    = . t n id
    = . slot at id
    = . text id . c at
    = . len id n
    ^ id
}

// ── tensors ──────────────────────────────────────────────────────────

// TensorProto: dims 1, type 2, name 8, raw_data 9. int32 is widened to i64.
// SAFETY: `body` is a Cur, whose bytes are there. No more than MAXD dimensions
// are written to `dims`; ten_new checks them, and the data has to be exactly
// the shape's size before it is copied. The caller drops the tensor.
raw @ read_tensor Cur body inout Cur name → *Ten {
    : ~ Cur c body
    : *i dims ( words MAXD )
    : ~ i nd 0
    : ~ i dt 0
    : ~ Cur data @ Cur { . c p 0 0 }
    ~ ( cu_more c ) {
        : i tag ( cu_varint c )
        : i field >> tag 3
        ? == field 1 {
            ? == & tag 7 2 {
                : ~ Cur ds ( cu_sub c )
                ~ ( cu_more ds ) {
                    ( need < nd MAXD `a weight of more than 8 dimensions` )
                    = . dims nd ( cu_varint ds )
                    = nd + nd 1
                }
            } {
                ( need < nd MAXD `a weight of more than 8 dimensions` )
                = . dims nd ( cu_varint c )
                = nd + nd 1
            }
        } ? == field 2 {
            = dt ( cu_varint c )
        } ? == field 8 {
            = name ( cu_sub c )
        } ? == field 9 {
            = data ( cu_sub c )
        } { ( cu_skip c & tag 7 ) }
    }
    ( need | | == dt F32 == dt I64 == dt 6 `a weight of an unknown type` )
    : *Ten t ( ten_new ? == dt F32 F32 I64 nd dims )
    : *u from ( uat . c p . data at )
    : i have - . data end . data at
    ? == dt 6 {
        ( need == have * 4 . t n `a weight whose data is not where it was expected` )
        : *i to ( ti t )
        : ~ i k 0
        ~ < k . t n {
            : i lo | # i . from * 4 k << # i . from + * 4 k 1 8
            : i hi | # i . from + * 4 k 2 << # i . from + * 4 k 3 8
            : i v | lo << hi 16
            = . to k ? >= v 2147483648 - v 4294967296 v
            = k + k 1
        }
    } {
        ( need == have * ( dt_size dt ) . t n `a weight whose data is not where it was expected` )
        ( copy_bytes . t p from have )
    }
    ( drop_words dims )
    ^ t
}

// ── nodes ────────────────────────────────────────────────────────────

// SAFETY: memcmp reads `n` bytes: the Cur has as many, and so has `word`.
unsafe @ cur_is Cur c s word → b {
    : i n ( strlen word )
    ? != n - . c end . c at { ^ F } {}
    ^ == 0 # i ( memcmp # s ( uat . c p . c at ) word n )
}

// AttributeProto: name 1, f 2, i 3, s 4, t 5, ints 8.
// SAFETY: `n` is the Node read_node is filling. `ints` has 16 words and each
// write is behind `ni` < 16; it goes to the Node as `perm` or is let go here.
raw @ read_attr Cur body * Node n → v {
    : ~ Cur c body
    : ~ Cur name @ Cur { . c p 0 0 }
    : ~ Cur text @ Cur { . c p 0 0 }
    : ~ f fv 0.0
    : ~ i iv 0
    : *i ints ( words 16 )
    : ~ i ni 0
    ~ ( cu_more c ) {
        : i tag ( cu_varint c )
        : i field >> tag 3
        ? == field 1 {
            = name ( cu_sub c )
        } ? == field 2 {
            = fv # f ( cu_f32 c )
        } ? == field 3 {
            = iv ( cu_varint c )
        } ? == field 4 {
            = text ( cu_sub c )
        } ? == field 5 {
            : ~ Cur _nm name
            : *Ten t ( read_tensor ( cu_sub c ) _nm )
            ( need == . t n 1 `a constant of more than one value` )
            = . n valdt . t dt
            ? == . t dt F32 { : *f32 p ( tf t ) = . n value # f . p 0 } { : *i p ( ti t ) = . n value # f . p 0 }
            ( ten_drop t )
        } ? == field 8 {
            ? == & tag 7 2 {
                : ~ Cur is ( cu_sub c )
                ~ ( cu_more is ) { ( need < ni 16 `a long attribute` ) = . ints ni ( cu_varint is ) = ni + ni 1 }
            } { ( need < ni 16 `a long attribute` ) = . ints ni ( cu_varint c ) = ni + ni 1 }
        } { ( cu_skip c & tag 7 ) }
    }
    ? ( cur_is name `axis` ) { = . n axis iv = . n has_axis 1 } {}
    ? ( cur_is name `group` ) { = . n group iv } {}
    ? ( cur_is name `to` ) { = . n to iv } {}
    ? ( cur_is name `transA` ) { = . n transa iv } {}
    ? ( cur_is name `transB` ) { = . n transb iv } {}
    ? ( cur_is name `hidden_size` ) { = . n hidden iv } {}
    ? ( cur_is name `keepdims` ) { = . n keep iv } {}
    ? ( cur_is name `alpha` ) { = . n alpha fv } {}
    ? ( cur_is name `beta` ) { = . n beta fv } {}
    ? ( cur_is name `epsilon` ) { = . n eps fv } {}
    ? ( cur_is name `strides` ) { ( need == ni 1 `only 1-D convolutions are known` ) = . n stride . ints 0 } {}
    ? ( cur_is name `dilations` ) { ( need == ni 1 `only 1-D convolutions are known` ) = . n dil . ints 0 } {}
    ? ( cur_is name `output_padding` ) { = . n outpad . ints 0 } {}
    ? ( cur_is name `pads` ) { ( need == ni 2 `only 1-D convolutions are known` ) = . n pad0 . ints 0 = . n pad1 . ints 1 } {}
    ? ( cur_is name `perm` ) {
        ( need == 0 # i . n perm `a node with two orders of its axes` )
        = . n nperm ni
        = . n perm ints
        ^
    } {}
    ? ( cur_is name `mode` ) { = . n linear ? ( cur_is text `linear` ) 1 0 } {}
    ? ( cur_is name `direction` ) { ( need ( cur_is text `bidirectional` ) `an LSTM that is not bidirectional` ) } {}
    ( drop_words ints )
}

// NodeProto: inputs 1, outputs 2, op 4, attributes 5.
// SAFETY: `names` is read_graph's table over the same bytes as `body`. `in` and
// `out` have 8 words, and each write is behind a count below 8.
raw @ read_node Cur body * Names names → *Node {
    : ~ Cur c body
    : *Node n # *Node ( nurl_zalloc Z Node )
    : *i in ( words 8 )
    : *i out ( words 8 )
    = . n in in
    = . n out out
    = . n group 1
    = . n stride 1
    = . n dil 1
    = . n keep 1
    = . n axis -1
    = . n alpha 1.0
    = . n beta 1.0
    = . n eps 0.00001
    = . n valdt F32
    ~ ( cu_more c ) {
        : i tag ( cu_varint c )
        : i field >> tag 3
        ? == field 1 {
            ( need < . n nin 8 `a node with more than 8 inputs` )
            : Cur x ( cu_sub c )
            = . in . n nin ? ( cu_more x ) ( name_id names x ) 0
            = . n nin + . n nin 1
        } ? == field 2 {
            ( need < . n nout 8 `a node with more than 8 outputs` )
            : Cur x ( cu_sub c )
            = . out . n nout ? ( cu_more x ) ( name_id names x ) 0
            = . n nout + . n nout 1
        } ? == field 4 {
            ( need == 0 # i . n kind `a node with two operations` )
            = . n kind ( cu_str ( cu_sub c ) )
        } ? == field 5 {
            ( read_attr ( cu_sub c ) n )
        } { ( cu_skip c & tag 7 ) }
    }
    ^ n
}

// SAFETY: `names` is read_graph's table: each entry 1 … n lies in the bytes at
// `base`, and memcmp reads `word`'s length of both.
raw @ word_id * Names names s word → i {
    // A name the program knows, looked up as if it stood in the file.
    : *i slot . names slot
    : *i text . names text
    : *i len . names len
    : i n ( strlen word )
    : ~ i id 1
    ~ <= id . names n {
        ? & == . len id n == 0 # i ( memcmp # s ( uat . names base . text id ) word n ) { ^ id } {}
        = id + id 1
    }
    ( nurl_eprintln word )
    ( die `the model has no value of this name` )
    ^ 0
}

// Every value is made once: by the caller, by a weight or by a node. A second
// maker would leave a tensor that nobody drops, or drop one still in use.
// SAFETY: `made` has NAMES words and `id` came from name_id, or is 0 for an
// output that is left out.
raw @ make_once * i made i id → v {
    ? == id 0 { ^ } {}
    ( need == . made id 0 `the graph makes a value twice` )
    = . made id 1
}

// SAFETY: every array has NAMES words; a node is stored behind `nn` < NAMES and
// a value's number is below NAMES / 2 (name_id). The table of names points
// into the file and is let go here; the Graph points at none of it.
unsafe @ read_graph Cur body → *Graph {
    : *Graph g # *Graph ( nurl_zalloc Z Graph )
    : *Names names # *Names ( nurl_zalloc Z Names )
    = . names base . body p
    = . names slot ( words NAMES )
    = . names text ( words NAMES )
    = . names len ( words NAMES )
    : *i nodes ( words NAMES )
    : *i vals ( words NAMES )
    : *i uses ( words NAMES )
    : ~ i nn 0
    : ~ Cur c body
    ~ ( cu_more c ) {
        : i tag ( cu_varint c )
        : i field >> tag 3
        ? == field 1 {
            ( need < nn NAMES `the graph has too many nodes` )
            : *Node n ( read_node ( cu_sub c ) names )
            = . nodes nn # i n
            = nn + nn 1
            : *i in . n in
            : ~ i k 0
            ~ < k . n nin { = . uses . in k + . uses . in k 1 = k + k 1 }
        } ? == field 5 {
            : ~ Cur name @ Cur { . c p 0 0 }
            : *Ten t ( read_tensor ( cu_sub c ) name )
            : i id ( name_id names name )
            ( need == . vals id 0 `the graph has two weights of one name` )
            = . vals id # i t
        } { ( cu_skip c & tag 7 ) }
    }
    = . g nnode nn
    = . g nodes nodes
    = . g nval + . names n 1
    = . g vals vals
    = . g uses uses
    = . g in_ids ( word_id names `input_ids` )
    = . g in_style ( word_id names `style` )
    = . g in_speed ( word_id names `speed` )
    = . g out_wave ( word_id names `waveform` )
    = . g out_dur ( word_id names `durations` )
    : *i made ( words NAMES )
    ( make_once made . g in_ids )
    ( make_once made . g in_style )
    ( make_once made . g in_speed )
    : ~ i v 1
    ~ < v . g nval { ? != . vals v 0 { ( make_once made v ) } {} = v + v 1 }
    ( need & == . made . g out_wave 0 == . made . g out_dur 0 `the graph's results are not the work of a node` )
    : ~ i q 0
    ~ < q nn {
        : *Node n # *Node . nodes q
        : *i outs . n out
        : ~ i k 0
        ~ < k . n nout { ( make_once made . outs k ) = k + k 1 }
        = q + q 1
    }
    ( need & == . made . g out_wave 1 == . made . g out_dur 1 `the graph's results are not the work of a node` )
    ( drop_words made )
    ( drop_words . names slot )
    ( drop_words . names text )
    ( drop_words . names len )
    ( nurl_free # s names )
    ^ g
}

// SAFETY: `m` is the mapping every Cur below reads, and lives to the end of its
// arm, after read_graph has returned. As with any mapping, a file that another
// process cuts short meanwhile ends the program (SIGBUS).
unsafe @ load_model s path → *Graph {
    ?? ( file_map_stream path ) {
        T m → {
            : ~ Cur c @ Cur { ( mapped_ptr m ) 0 ( mapped_len m ) }
            ~ ( cu_more c ) {
                : i tag ( cu_varint c )
                ? == >> tag 3 7 { ^ ( read_graph ( cu_sub c ) ) } {}
                ( cu_skip c & tag 7 )
            }
            ( die `the file holds no graph` )
        }
        F _ → ( die `the model file cannot be read` )
    }
    ^ # *Graph 0
}
