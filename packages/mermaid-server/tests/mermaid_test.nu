// mermaid_test.nu — unit tests for the parser, the templates, the layout
// and the SVG renderer. Prints one ok/FAIL line per check and exits
// non-zero if anything failed. Run from the package directory, or via
// tests/mermaid_test.sh.

$ `stdlib/core/io.nu`
$ `stdlib/core/string.nu`
$ `stdlib/core/vec.nu`
$ `src/service.nu`

: ~ i g_pass 0
: ~ i g_fail 0

@ check b cond s label → v {
    ? cond {
        ( nurl_print `ok ` )
        ( nurl_println label )
        = g_pass + g_pass 1
    } {
        ( nurl_print `FAIL ` )
        ( nurl_println label )
        = g_fail + g_fail 1
    }
}

@ node_shape MmdGraph g i idx → i {
    ?? ( vec_get [MmdNode] . g nodes idx ) {
        T nd → ^ . nd shape
        F _ → {}
    }
    ^ - 0 1
}

@ node_label_is MmdGraph g i idx s want → b {
    ?? ( vec_get [MmdNode] . g nodes idx ) {
        T nd → ^ != 0 ( nurl_str_eq ( string_data . nd label ) want )
        F _ → {}
    }
    ^ F
}

@ edge_at MmdGraph g i idx → MmdEdge {
    ?? ( vec_get [MmdEdge] . g edges idx ) {
        T e → ^ e
        F _ → {}
    }
    ^ @ MmdEdge { 0 0 ( string_new ) 0 0 0 }
}

// ── Parser ───────────────────────────────────────────────────────────

@ test_parse_basic → v {
    : MmdParseResult r ( mmd_parse `graph TD\n  A[Start] --> B{Ready?}\n  B -->|yes| C([Done])\n` )
    ( check . r ok `parse: a three-node flowchart` )
    : MmdGraph g . r graph
    ( check == . g dir MMD_DIR_TD `parse: direction TD` )
    ( check == ( mmd_node_count g ) 3 `parse: three nodes` )
    ( check == ( mmd_edge_count g ) 2 `parse: two edges` )
    ( check ( node_label_is g 0 `Start` ) `parse: node label from [..]` )
    ( check == ( node_shape g 1 ) MMD_SHAPE_DIAMOND `parse: {..} is a diamond` )
    ( check == ( node_shape g 2 ) MMD_SHAPE_STADIUM `parse: ([..]) is a stadium` )
    : MmdEdge e1 ( edge_at g 1 )
    ( check != 0 ( nurl_str_eq ( string_data . e1 label ) `yes` ) `parse: pipe edge label` )
    ( check == . e1 head MMD_ARROW_POINT `parse: --> is an arrow head` )
}

@ test_parse_shapes → v {
    : MmdParseResult r ( mmd_parse `flowchart LR\n  a((C)) --> b[[S]] --> c[(D)] --> d{{H}} --> e[/P/] --> f[/T\\] --> g>F]\n` )
    ( check . r ok `parse: every shape spelling` )
    : MmdGraph g . r graph
    ( check == . g dir MMD_DIR_LR `parse: direction LR` )
    ( check == ( node_shape g 0 ) MMD_SHAPE_CIRCLE `parse: ((..)) is a circle` )
    ( check == ( node_shape g 1 ) MMD_SHAPE_SUBROUTINE `parse: [[..]] is a subroutine` )
    ( check == ( node_shape g 2 ) MMD_SHAPE_CYLINDER `parse: [(..)] is a cylinder` )
    ( check == ( node_shape g 3 ) MMD_SHAPE_HEXAGON `parse: {{..}} is a hexagon` )
    ( check == ( node_shape g 4 ) MMD_SHAPE_PARALLELOGRAM `parse: [/../] is a parallelogram` )
    ( check == ( node_shape g 5 ) MMD_SHAPE_TRAPEZOID `parse: [/..\\] is a trapezoid` )
    ( check == ( node_shape g 6 ) MMD_SHAPE_FLAG `parse: >..] is a flag` )
}

@ test_parse_links → v {
    : MmdParseResult r ( mmd_parse `graph TD\n  A --- B\n  A -.-> C\n  A ==> D\n  A --o E\n  A --x F\n  A <--> G\n  A -- mid --> H\n  A -. dot .-> I\n` )
    ( check . r ok `parse: every link spelling` )
    : MmdGraph g . r graph
    ( check == ( mmd_edge_count g ) 8 `parse: eight links` )
    ( check == . ( edge_at g 0 ) head MMD_ARROW_NONE `parse: --- has no head` )
    ( check == . ( edge_at g 1 ) line MMD_LINE_DOTTED `parse: -.-> is dotted` )
    ( check == . ( edge_at g 2 ) line MMD_LINE_THICK `parse: ==> is thick` )
    ( check == . ( edge_at g 3 ) head MMD_ARROW_CIRCLE `parse: --o is a circle head` )
    ( check == . ( edge_at g 4 ) head MMD_ARROW_CROSS `parse: --x is a cross head` )
    ( check == . ( edge_at g 5 ) tail MMD_ARROW_POINT `parse: <--> has a tail head` )
    : MmdEdge e6 ( edge_at g 6 )
    ( check != 0 ( nurl_str_eq ( string_data . e6 label ) `mid` ) `parse: -- text --> label` )
    : MmdEdge e7 ( edge_at g 7 )
    ( check != 0 ( nurl_str_eq ( string_data . e7 label ) `dot` ) `parse: -. text .-> label` )
    ( check == . e7 line MMD_LINE_DOTTED `parse: -. text .-> stays dotted` )
}

// `A --- B --- C` must not read `B` as an inline link label: only a
// two-character opening run starts one.
@ test_parse_chain_not_label → v {
    : MmdParseResult r ( mmd_parse `graph TD\n  A --- B --- C\n` )
    ( check . r ok `parse: a chain of unlabelled links` )
    : MmdGraph g . r graph
    ( check == ( mmd_node_count g ) 3 `parse: chain keeps three nodes` )
    ( check == ( mmd_edge_count g ) 2 `parse: chain makes two links` )
    ( check == ( string_len . ( edge_at g 0 ) label ) 0 `parse: --- link carries no label` )
}

@ test_parse_groups_and_breaks → v {
    : MmdParseResult r ( mmd_parse `graph TD\n  A & B --> C & D\n  E[one<br/>two] --> A\n` )
    ( check . r ok `parse: & groups and <br/>` )
    : MmdGraph g . r graph
    ( check == ( mmd_edge_count g ) 5 `parse: a 2x2 group is four links` )
    ( check ( node_label_is g 4 `one\ntwo` ) `parse: <br/> becomes a newline` )
}

@ test_parse_errors → v {
    : MmdParseResult r1 ( mmd_parse `sequenceDiagram\n  A ->> B: hi\n` )
    ( check ! . r1 ok `parse: a non-flowchart diagram is rejected` )
    ( check == . r1 line 1 `parse: rejection points at line 1` )

    : MmdParseResult r2 ( mmd_parse `graph TD\n  A[unterminated\n` )
    ( check ! . r2 ok `parse: an unterminated shape is rejected` )
    ( check == . r2 line 2 `parse: unterminated shape points at line 2` )

    : MmdParseResult r3 ( mmd_parse `graph TD\n  subgraph one\n  A --> B\n  end\n` )
    ( check ! . r3 ok `parse: subgraph is rejected, not silently dropped` )

    : MmdParseResult r4 ( mmd_parse `graph TD\n  classDef big fill:#fff\n  A --> B\n` )
    ( check . r4 ok `parse: a styling statement does not fail the parse` )
    ( check == ( vec_len [String] . . r4 graph warnings ) 1 `parse: styling statement warns` )
}

// ── Templates ────────────────────────────────────────────────────────

@ test_templates → v {
    : MmdTemplatesRes r ( mmd_templates_load MMD_TSRC_DIR `.templates` )
    ( check . r ok `templates: the shipped directory loads` )
    : MmdTemplateSet ts . r set
    ( check >= ( mmd_templates_count ts ) 3 `templates: three or more templates` )
    ( check >= ( mmd_templates_find ts `dark` ) 0 `templates: 'dark' resolves` )
    ( check == ( mmd_templates_find ts `nope` ) - 0 1 `templates: an unknown name does not` )
    ( check != 0 ( nurl_str_eq ( string_data . ts default_name ) `default` )
    `templates: default = true picks the default` )
    ( check >= ( mmd_templates_find ts `` ) 0 `templates: an empty name means the default` )

    : MmdTheme th ( mmd_templates_theme ts ( mmd_templates_find ts `default` ) )
    ( check != 0 ( nurl_str_eq ( mmd_theme_str th `canvas.background` `` ) `#ffffff` )
    `templates: a nested key flattens to a dotted name` )
    ( check == ( mmd_theme_int th `layout.rank_gap` 0 ) 74 `templates: an integer key parses` )
    ( check != 0 ( nurl_str_eq ( mmd_theme_var_str th `node` `diamond` `fill` `x` ) `#fef3c7` )
    `templates: a per-shape override wins` )
    ( check != 0 ( nurl_str_eq ( mmd_theme_var_str th `node` `rect` `fill` `x` ) `#eef2ff` )
    `templates: a shape without an override falls back` )
    ( check != 0 ( nurl_str_eq ( mmd_theme_var_str th `node` `rect` `nosuch` `fallback` ) `fallback` )
    `templates: an unknown key reaches the default` )
    ( check != 0 ( nurl_str_eq ( mmd_theme_str th `node.stroke_width` `` ) `1.6` )
    `templates: a float keeps its exact spelling` )
}

// ── Layout ───────────────────────────────────────────────────────────

@ test_layout → v {
    : MmdTemplatesRes tr ( mmd_templates_load MMD_TSRC_DIR `.templates` )
    : MmdTemplateSet ts . tr set
    : MmdTheme th ( mmd_templates_theme ts ( mmd_templates_find ts `default` ) )

    : MmdParseResult r ( mmd_parse `graph TD\n  A --> B --> C --> D\n  A --> D\n` )
    : MmdGraph g . r graph
    : MmdLayout l ( mmd_layout g th )
    ( check == . l ranks 4 `layout: a four-node chain is four layers` )
    : MmdBox a ( mmd_layout_box l 0 )
    : MmdBox d ( mmd_layout_box l 3 )
    ( check < . a y . d y `layout: TD puts the first layer above the last` )
    ( check > . a w 0 `layout: a node has a positive width` )
    ( check <= + . d y . d h . l height `layout: the canvas contains the last node` )
    // A --> D crosses two layer boundaries, so it must be routed.
    ( check == ( mmd_layout_bends l 3 ) 2 `layout: a long link gets one bend per crossed layer` )
    ( check == ( mmd_layout_bends l 0 ) 0 `layout: a neighbouring link is drawn straight` )

    // A cycle must still terminate and rank.
    : MmdParseResult rc ( mmd_parse `graph LR\n  A --> B --> C --> A\n` )
    : MmdLayout lc ( mmd_layout . rc graph th )
    ( check == . lc ranks 3 `layout: a cycle ranks by its back edge` )
    ( check > . lc width . lc height `layout: LR is wider than it is tall` )

}

// ── Renderer ─────────────────────────────────────────────────────────

@ test_render → v {
    : MmdTemplatesRes tr ( mmd_templates_load MMD_TSRC_DIR `.templates` )
    ( mmd_state_init . tr set )

    : MmdRenderRes r ( mmd_render_source `graph TD\n  A["a & b <c>"] --> B{Q}\n  B -.-> A\n` `` )
    ( check . r ok `render: a diagram renders` )
    : String svg . r svg
    ( check ( string_starts_with svg `<svg xmlns=` ) `render: output is an SVG document` )
    ( check ( string_contains svg `viewBox=` ) `render: it carries a viewBox` )
    ( check ( string_contains svg `a &amp; b &lt;c&gt;` ) `render: label text is XML-escaped` )
    ( check ( string_contains svg `stroke-dasharray="5 5"` ) `render: a dotted link is dashed` )
    ( check ( string_contains svg `class="mmd-node mmd-s-diamond"` ) `render: shapes are classed` )
    ( check ( string_contains svg `data-id="A"` ) `render: nodes keep their mermaid id` )
    ( check > . r width 0 `render: reported width is positive` )
    ( check == . r nodes 2 `render: reports the node count` )

    : MmdRenderRes rd ( mmd_render_source `graph TD\n  A --> B\n` `dark` )
    ( check . rd ok `render: a named template renders` )
    ( check ( string_contains . rd svg `#0b1120` ) `render: the named template's colours are used` )

    : MmdRenderRes ru ( mmd_render_source `graph TD\n  A --> B\n` `nope` )
    ( check ! . ru ok `render: an unknown template is an error` )

    : MmdRenderRes re ( mmd_render_source `graph TD\n  A[oops\n` `` )
    ( check ! . re ok `render: a parse error surfaces` )
    ( check == . re line 2 `render: the parse error keeps its line` )

    // A self-link and a lone node must both survive the pipeline.
    : MmdRenderRes rs ( mmd_render_source `graph LR\n  A --> A\n  B\n` `` )
    ( check . rs ok `render: a self-link and a lone node render` )

}

// ── MCP ──────────────────────────────────────────────────────────────

@ json_text_of Json result → s {
    ?? ( json_obj_get result `content` ) {
        T arr → {
            ?? ( json_arr_get arr 0 ) {
                T first → {
                    ?? ( json_obj_get first `text` ) {
                        T t → ^ ( json_str_data t )
                        F _ → {}
                    }
                }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ ``
}

// Drive the MCP surface the way a client does: through the server, not
// through a private tool table. The dispatcher, the envelope shapes and
// the panic isolation are ext/mcp_server.nu's and are pinned by
// compiler/tests/mcp_server_contract.nu; what belongs here is that THIS
// server registers the right tools and that they answer.
// One tools/call through the server, returning the tool result.
@ __mmt_call McpServer srv s tool Json args → Json {
    : Json req ( json_obj_new )
    ( json_obj_set req `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set req `id` ( json_int 1 ) )
    ( json_obj_set req `method` ( json_str_lit `tools/call` ) )
    : Json params ( json_obj_new )
    ( json_obj_set params `name` ( json_str_lit tool ) )
    ( json_obj_set params `arguments` ( json_clone args ) )
    ( json_obj_set req `params` params )
    : ~ Json out ( json_obj_new )
    ?? ( mcp_server_envelope srv req ) {
        T env → {
            ?? ( json_obj_get env `result` ) {
                T res → { = out ( json_clone res ) }
                F _ → {}
            }
        }
        F _ → {}
    }
    ^ out
}

@ test_mcp → v {
    : MmdTemplatesRes tr ( mmd_templates_load MMD_TSRC_DIR `.templates` )
    ( mmd_state_init . tr set )

    : McpServer srv ( mmd_mcp_server )
    ( check == ( mcp_server_tool_count srv ) 3 `mcp: three tools are advertised` )
    ( check ( mcp_server_has_tool srv `mermaid_render` ) `mcp: mermaid_render is registered` )
    ( check ( mcp_server_has_tool srv `mermaid_validate` ) `mcp: mermaid_validate is registered` )
    ( check ( mcp_server_has_tool srv `mermaid_templates` ) `mcp: mermaid_templates is registered` )

    : Json args ( json_obj_new )
    ( json_obj_set args `source` ( json_str_lit `graph TD\n A --> B\n` ) )
    : Json res ( __mmt_call srv `mermaid_render` args )
    ( check ! ( json_as_bool
    ?? ( json_obj_get res `isError` ) { T v → v F _ → ( json_bool F ) } )
    `mcp: mermaid_render succeeds` )
    ( check != 0 ( nurl_str_starts ( json_text_of res ) `<svg` ) `mcp: mermaid_render returns SVG` )

    : Json vres ( __mmt_call srv `mermaid_validate` args )
    ( check != 0 ( nurl_str_starts ( json_text_of vres ) `ok: 2 nodes` ) `mcp: mermaid_validate counts nodes` )

    : Json empty ( json_obj_new )
    : Json tres ( __mmt_call srv `mermaid_templates` empty )
    : String tlist ( string_from ( json_text_of tres ) )
    ( check ( string_contains tlist `dark` ) `mcp: mermaid_templates lists them` )

    : Json ures ( __mmt_call srv `no_such_tool` empty )
    ( check ( json_as_bool
    ?? ( json_obj_get ures `isError` ) { T v → v F _ → ( json_bool F ) } )
    `mcp: an unknown tool is an error` )

    // The hand-rolled dispatch this replaced implemented neither
    // server/discover (mandatory since 2026-07-28) nor the version
    // gate; a modern client's first request got -32601.
    : Json dreq ( json_obj_new )
    ( json_obj_set dreq `jsonrpc` ( json_str_lit `2.0` ) )
    ( json_obj_set dreq `id` ( json_int 1 ) )
    ( json_obj_set dreq `method` ( json_str_lit `server/discover` ) )
    ?? ( mcp_server_envelope srv dreq ) {
        T env → {
            ( check ?? ( json_obj_get env `result` ) { T _ → T F _ → F }
            `mcp: server/discover answers` )
        }
        F _ → { ( check F `mcp: server/discover answers` ) }
    }

}

// `before`, then `n` ids `<name>0 & <name>1 & …`, then `after`.
@ ids String out s before s name i n s after → v {
    ( string_push_str out before )
    : ~ i k 0
    ~ < k n {
        ? > k 0 { ( string_push_str out ` & ` ) } {}
        ( string_push_str out name )
        ( string_push_int out k )
        = k + k 1
    }
    ( string_push_str out after )
}

@ refused String src s message s label → v {
    : MmdParseResult r ( mmd_parse ( string_data src ) )
    ( check & ! . r ok ( string_eq . r message ( string_from message ) ) label )
    ( check >= 20000 ( mmd_edge_count . r graph ) label )
}

@ test_limits → v {
    : String links ( string_new )
    ( ids links `graph TD\n` `a` 142 ` --> ` )
    ( ids links `` `b` 142 `\n` )
    ( refused links `the diagram has more than 20000 links` `limits: links` )

    : String fits ( string_new )
    ( ids fits `graph TD\n` `a` 100 ` --> ` )
    ( ids fits `` `b` 200 `\n` )
    : MmdParseResult r ( mmd_parse ( string_data fits ) )
    ( check & . r ok == ( mmd_edge_count . r graph ) 20000 `limits: 20 000 links are drawn` )

    : String nodes ( string_new )
    ( ids nodes `graph TD\n` `a` 20001 `\n` )
    ( refused nodes `the diagram has more than 20000 nodes` `limits: nodes` )

    : String label ( string_repeat ( string_from `x` ) 50000 )
    : String text ( string_new )
    ( ids text `graph TD\n` `a` 10 ` -->|` )
    ( string_push_str text ( string_data label ) )
    ( ids text `| ` `b` 10 `\n` )
    ( refused text `the diagram has more than 4194304 bytes of link labels` `limits: labels` )
}

// n0 --> n1 --> … --> n<n>, and a link from n0 to every node of it.
@ skipping i n → String {
    : String out ( string_from `graph TD\n` )
    : ~ i k 0
    ~ < k n {
        ( string_push_str out `n` )
        ( string_push_int out k )
        ( string_push_str out ` --> n` )
        ( string_push_int out + k 1 )
        ( string_push_str out `\nn0 --> n` )
        ( string_push_int out + k 1 )
        ( string_push_str out `\n` )
        = k + k 1
    }
    ^ out
}

@ bends_of i n → i {
    : MmdParseResult r ( mmd_parse ( string_data ( skipping n ) ) )
    : MmdLayout l ( mmd_layout . r graph ( mmd_theme_new `t` ) )
    : i got ( vec_len [MmdPt] . l route )
    ^ ? > ( vec_len [String] . . r graph warnings ) 0 - 0 got got
}

@ test_bends → v {
    // (the link to node k passes k - 1 layers)
    ( check == ( bends_of 100 ) 4950 `layout: every layer a link passes has a bend` )
    : i many ( bends_of 600 )
    ( check & < many 0 >= many - 0 MMD_MAX_BENDS `layout: past the most bends a link is straight, with a warning` )
}

// A cycle as long as a diagram may be, and back again.
@ test_deep → v {
    : String src ( string_from `graph TD\n` )
    : ~ i k 0
    ~ < k 19999 {
        ( string_push_str src `n` )
        ( string_push_int src k )
        ( string_push_str src ` --> n` )
        ( string_push_int src + k 1 )
        ( string_push_str src `\n` )
        = k + k 1
    }
    ( string_push_str src `n19999 --> n0\n` )
    : MmdParseResult r ( mmd_parse ( string_data src ) )
    : MmdLayout l ( mmd_layout . r graph ( mmd_theme_new `t` ) )
    ( check & . r ok == . l ranks 20000 `layout: a cycle of 20 000 nodes` )
}

@ main → i {
    ( test_parse_basic )
    ( test_parse_shapes )
    ( test_parse_links )
    ( test_parse_chain_not_label )
    ( test_parse_groups_and_breaks )
    ( test_parse_errors )
    ( test_templates )
    ( test_layout )
    ( test_render )
    ( test_mcp )
    ( test_limits )
    ( test_bends )
    ( test_deep )
    : String sum ( string_with_cap 48 )
    ( string_push_int sum g_pass )
    ( string_push_str sum ` passed, ` )
    ( string_push_int sum g_fail )
    ( string_push_str sum ` failed` )
    ( nurl_println ( string_data sum ) )
    ^ ? > g_fail 0 1 0
}
