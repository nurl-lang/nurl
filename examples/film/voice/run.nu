// run.nu: the graph, node by node, each value freed after its last reader.

$ `stdlib/std/time.nu`
$ `tensor.nu`
$ `onnx.nu`
$ `ops.nu`
$ `nn.nu`
$ `stft.nu`

// Work an op is told by its number in this table.
: i N_ADD 1
: i N_SUB 2
: i N_MUL 3
: i N_DIV 4
: i N_LESS 5
: i N_GREATER 6
: i N_GREATER_EQ 7
: i N_EQUAL 8
: i N_AND 9
: i N_SIN 11
: i N_COS 12
: i N_EXP 13
: i N_TANH 14
: i N_SIGMOID 15
: i N_ATAN 16
: i N_SQRT 17
: i N_FLOOR 18
: i N_ROUND 19
: i N_LEAKY 20
: i N_POW 21
: i N_WHERE 22
: i N_CLIP 23
: i N_CAST 24
: i N_SHAPE 25
: i N_RESHAPE 26
: i N_SQUEEZE 27
: i N_UNSQUEEZE 28
: i N_TRANSPOSE 29
: i N_EXPAND 30
: i N_SLICE 31
: i N_GATHER 32
: i N_CONCAT 33
: i N_MEAN 34
: i N_SUM 35
: i N_CUMSUM 36
: i N_RANGE 37
: i N_FILL 38
: i N_NONZERO 39
: i N_SCATTER 40
: i N_PAD 41
: i N_CONV 42
: i N_CONV_T 43
: i N_MATMUL 44
: i N_GEMM 45
: i N_LSTM 46
: i N_SOFTMAX 47
: i N_LAYER_NORM 48
: i N_RESIZE 49
: i N_STFT 50

@ op_number s kind → i {
    : [s names [s |
    `Add` `Sub` `Mul` `Div` `Less` `Greater` `GreaterOrEqual` `Equal` `And` ``
    `Sin` `Cos` `Exp` `Tanh` `Sigmoid` `Atan` `Sqrt` `Floor` `Round` `LeakyRelu`
    `Pow` `Where` `Clip` `Cast` `Shape` `Reshape` `Squeeze` `Unsqueeze` `Transpose` `Expand`
    `Slice` `Gather` `Concat` `ReduceMean` `ReduceSum` `CumSum` `Range` `ConstantOfShape` `NonZero` `ScatterND`
    `Pad` `Conv` `ConvTranspose` `MatMul` `Gemm` `LSTM` `Softmax` `LayerNormalization` `Resize` `STFT`]
    ( need != 0 ( strlen kind ) `a node without an operation` )
    : ~ i k 0
    ~ < k . names length {
        ? == 0 ( nurl_str_cmp . names k kind ) { ^ + k 1 } {}
        = k + k 1
    }
    ( nurl_eprintln kind )
    ( die `this operation is not known` )
    ^ 0
}

// SAFETY: `g` came from load_model: `nodes` has `nnode` addresses of Nodes.
raw @ number_ops * Graph g → v {
    : *i nodes . g nodes
    : ~ i k 0
    ~ < k . g nnode {
        : *Node n # *Node . nodes k
        ( need != 0 # i . n kind `a node without an operation` )
        = . n op ( op_number . n kind )
        = k + k 1
    }
}

// The node's first output; an LSTM puts its three in `res` itself.
// SAFETY: `args` and `res` are run_graph's arrays of 8: a live tensor's address,
// or 0. An input an operation needs goes through `arg`; one is passed on as
// null only where the op_ function says it may be.
raw @ run_node * Node n * i args * i res → *Ten {
    : *Ten a ( arg args 0 )
    : i op . n op
    ? <= op N_AND { ^ ( op_binary op a ( arg args 1 ) ) } {}
    ? <= op N_LEAKY { ^ ( op_unary - op 10 a . n alpha ) } {}
    ?? op {
        N_POW → ^ ( op_pow a ( arg args 1 ) )
        N_WHERE → ^ ( op_where a ( arg args 1 ) ( arg args 2 ) )
        N_CLIP → ^ ( op_clip a # *Ten . args 1 # *Ten . args 2 )
        N_CAST → ^ ( op_cast a . n to )
        N_SHAPE → ^ ( op_shape a )
        N_RESHAPE → ^ ( op_reshape a ( arg args 1 ) )
        N_SQUEEZE → ^ ( op_squeeze a ( arg args 1 ) )
        N_UNSQUEEZE → ^ ( op_unsqueeze a ( arg args 1 ) )
        N_TRANSPOSE → ^ ( op_transpose a . n nperm . n perm )
        N_EXPAND → ^ ( op_expand a ( arg args 1 ) )
        N_SLICE → ^ ( op_slice a ( arg args 1 ) ( arg args 2 ) # *Ten . args 3 # *Ten . args 4 )
        N_GATHER → ^ ( op_gather a ( arg args 1 ) ? == . n has_axis 1 . n axis 0 )
        N_CONCAT → ^ ( op_concat args . n nin . n axis )
        N_MEAN → ^ ( op_reduce a ( arg args 1 ) T . n keep )
        N_SUM → ^ ( op_reduce a ( arg args 1 ) F . n keep )
        N_CUMSUM → ^ ( op_cumsum a ( arg args 1 ) )
        N_RANGE → ^ ( op_range a ( arg args 1 ) ( arg args 2 ) )
        N_FILL → ^ ( op_fill a . n value . n valdt )
        N_NONZERO → ^ ( op_nonzero a )
        N_SCATTER → ^ ( op_scatter a ( arg args 1 ) ( arg args 2 ) )
        N_PAD → ^ ( op_pad_reflect a ( arg args 1 ) )
        N_CONV → ^ ( op_conv a ( arg args 1 ) # *Ten . args 2 n )
        N_CONV_T → ^ ( op_conv_transpose a ( arg args 1 ) # *Ten . args 2 n )
        N_MATMUL → ^ ( op_matmul a ( arg args 1 ) )
        N_GEMM → ^ ( op_gemm a ( arg args 1 ) ( arg args 2 ) n )
        N_LSTM → {
            ( need == . args 4 0 `an LSTM with a length for each sequence` )
            ( op_lstm a ( arg args 1 ) ( arg args 2 ) ( arg args 3 ) ( arg args 5 ) ( arg args 6 ) n res )
            ^ # *Ten . res 0
        }
        N_SOFTMAX → ^ ( op_softmax a . n axis )
        N_LAYER_NORM → ^ ( op_layer_norm a ( arg args 1 ) ( arg args 2 ) n )
        N_RESIZE → ^ ( op_resize a ( arg args 2 ) n )
        N_STFT → ^ ( op_stft a ( arg args 1 ) ( arg args 2 ) )
        _ → ( die `this operation is not known` )
    }
    ^ # *Ten 0
}

// One utterance: the tensors of `waveform` and of `durations` in out[0], out[1].
// SAFETY: `g` has been through number_ops, the inputs are live tensors and stay
// the caller's, `out` has 2 words, and `seen` changes no shape. A value has one
// maker (read_graph) and is dropped after the last of its `left` readers; the
// caller is one more reader of the two in `out`, and drops them.
raw @ run_graph * Graph g * Ten ids * Ten style * Ten speed * i out ( @ v i * Node * i ) seen → v {
    : i nval . g nval
    : *i vals ( words nval )
    : *i left ( words nval )
    : *i init . g vals
    : *i uses . g uses
    : ~ i k 0
    ~ < k nval { = . vals k . init k = . left k . uses k = k + k 1 }
    = . vals . g in_ids # i ids
    = . vals . g in_style # i style
    = . vals . g in_speed # i speed
    // What the caller holds is not ours to free.
    = . left . g in_ids + 1 . left . g in_ids
    = . left . g in_style + 1 . left . g in_style
    = . left . g in_speed + 1 . left . g in_speed
    = . left . g out_wave + 1 . left . g out_wave
    = . left . g out_dur + 1 . left . g out_dur
    : *i args ( words 8 )
    : *i res ( words 8 )
    : *i nodes . g nodes
    = k 0
    ~ < k . g nnode {
        : *Node n # *Node . nodes k
        : *i in . n in
        : *i outs . n out
        : ~ i j 0
        ~ < j 8 {
            = . args j ? < j . n nin . vals . in j 0
            = . res j 0
            ? & < j . n nin & != . in j 0 == . args j 0 { ( die `a value is read before it is made` ) } {}
            = j + j 1
        }
        : *Ten t ( run_node n args res )
        = . res 0 # i t
        ( seen k n res )
        = j 0
        ~ < j 8 {
            ? != . res j 0 {
                // (an output the node does not name goes at once)
                : i id ? < j . n nout . outs j 0
                ? | == id 0 == . left id 0 { ( ten_drop # *Ten . res j ) } { = . vals id . res j }
            } {}
            = j + j 1
        }
        = j 0
        ~ < j . n nin {
            : i id . in j
            = . left id - . left id 1
            ? & & != id 0 == . left id 0 == . init id 0 {
                ( ten_drop # *Ten . vals id )
                = . vals id 0
            } {}
            = j + j 1
        }
        = k + k 1
    }
    = . out 0 . vals . g out_wave
    = . out 1 . vals . g out_dur
    ( drop_words vals )
    ( drop_words left )
    ( drop_words args )
    ( drop_words res )
}
