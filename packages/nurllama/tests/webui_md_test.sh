#!/usr/bin/env bash
# Copyright (c) 2026 The NURL Project Developers
# SPDX-License-Identifier: MIT OR Apache-2.0
# ============================================================
#  tests/webui_md_test.sh — the web UI's markdown renderer (src/webui.nu),
#  run under node, no server: the page's own script is cut out of the
#  NURL source, so what is checked is what ships.
#
#    headings h1–h6 (and setext), emphasis (bold, italic, both, strike;
#    snake_case left alone), code spans and fenced blocks (with a copy
#    button, the language named, an unclosed fence while streaming),
#    svg blocks (a finished one an image of a data: URL — never markup,
#    a quote in it escaped — one still streaming in code; an xml/html
#    block that is an <svg> too),
#    mermaid blocks (a finished one is a diagram to draw, one still
#    streaming in is code), GFM tables (alignment, a | inside a code span), nested and ordered
#    lists, task lists, block quotes, rules, links (inline, <auto>, bare)
#    — and what must NOT render: javascript: links, raw HTML, a quote
#    breaking out of an attribute.
#
#  Run from the package dir:  ./tests/webui_md_test.sh
# ============================================================
set -u
cd "$(dirname "$0")/.."
command -v node >/dev/null 2>&1 || { echo "  SKIP (needs node)"; exit 0; }
WORK="$(mktemp -d -t nurllama-md.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

python3 - src/webui.nu "$WORK/md.js" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
a = s.index("<script>")  # the page's own script (not the theme boot one)
js = s[a + 8:s.index("</script>", a)]
head = js[:js.index("function g(id)")]
esc = js[js.index("function esc(s)"):js.index("function human(n)")]
md = js[js.index("// ── markdown"):js.index("// ── clipboard")]
open(sys.argv[2], "w", encoding="utf-8").write(head + esc + md + "\nmodule.exports = { md: md, mergeDraft: mergeDraft };\n")
PY

cat > "$WORK/run.js" <<'JS'
const { md, mergeDraft } = require(process.argv[2]);
const BT = String.fromCharCode(96), F = BT + BT + BT;
let pass = 0, fail = 0;
function check(name, src, wants, nots) {
  const h = md(src);
  const miss = (wants || []).filter(w => !h.includes(w)), bad = (nots || []).filter(w => h.includes(w));
  if (!miss.length && !bad.length) { pass++; console.log('  PASS ' + name); return; }
  fail++; console.log('  FAIL ' + name + '\n    html: ' + h + (miss.length ? '\n    missing: ' + JSON.stringify(miss) : '') + (bad.length ? '\n    unwanted: ' + JSON.stringify(bad) : ''));
}
check('headings h1-h6', '# A\n## B ##\n### C\n#### D\n##### E\n###### F\n####### G',
  ['<h1>A</h1>', '<h2>B</h2>', '<h3>C</h3>', '<h4>D</h4>', '<h5>E</h5>', '<h6>F</h6>', '<p>####### G</p>']);
check('setext headings', 'Big\n===\n\nSmall\n---', ['<h1>Big</h1>', '<h2>Small</h2>']);
check('emphasis', '**b** *i* _j_ ***bi*** ~~s~~', ['<strong>b</strong>', '<em>i</em>', '<em>j</em>', '<strong><em>bi</em></strong>', '<del>s</del>']);
check('snake_case is not italic', 'call my_var_name now', ['my_var_name'], ['<em>']);
check('nested emphasis', '*a **b** c*', ['<em>a <strong>b</strong> c</em>']);
check('a lone star stays', '2 * 3 = 6', ['2 * 3 = 6'], ['<em>']);
check('code span keeps its markup literal', 'x ' + BT + '**a** <b>' + BT, ['<code>**a** &lt;b&gt;</code>'], ['<strong>']);
check('fenced code: language, copy button, escaped', F + 'py\nif a < b:\n    pass\n' + F,
  ["<span>py</span>", "class='copybtn'", 'if a &lt; b:\n    pass']);
check('a tab in fenced code stays a tab (a Makefile copies whole)', F + 'make\nall:\n\tcc -o a a.c\n' + F, ['<code>all:\n\tcc -o a a.c</code>']);
check('a tab that indents a list item is still indentation', '- a\n\t- b', ['<ul><li>a<ul><li>b</li></ul></li></ul>']);
check('a heading after a table is a heading, a pipe in it or not', '| a | b |\n|---|---|\n| 1 | 2 |\n## Options A | B', ['<td>2</td></tr></tbody></table>', '<h2>Options A | B</h2>']);
check('an unclosed fence (streaming) is code', F + 'js\nlet a = 1', ['<code>let a = 1</code>']);
check('a mermaid block is a diagram to draw, its source kept escaped', F + 'mermaid\ngraph LR\n  A[<b>x</b>] --> B\n' + F,
  ["class='codewrap mmwrap'", "data-mm='1'", 'mmtoggle', '<code>graph LR\n  A[&lt;b&gt;x&lt;/b&gt;] --&gt; B</code>'], ['<b>x']);
check('a mermaid block still streaming in is code', F + 'mermaid\ngraph LR\n  A --> B', ['<code>graph LR'], ['mmwrap']);
check('an svg block is an image of a data: URL, never markup (its script cannot run)', F + "svg\n<svg xmlns='http://www.w3.org/2000/svg' width='10' height='10'><script>alert(1)</script><circle r='4'/></svg>\n" + F,
  ["class='codewrap mmwrap svgwrap'", "<img class='svgimg' alt='SVG image' src='data:image/svg+xml;charset=utf-8,%3Csvg", '&#39;', '<code>&lt;svg'], ['<svg', '<script', "src='data:image/svg+xml;charset=utf-8,%3Csvg xmlns='"]);
check('an xml block that is an <svg> (after its <?xml?>) is an image too', F + 'xml\n<?xml version="1.0"?>\n<svg xmlns="http://www.w3.org/2000/svg"/>\n' + F, ['svgwrap', 'svgimg']);
check('an xml block that is no svg is code', F + 'xml\n<note>hi</note>\n' + F, ['<code>&lt;note&gt;'], ['svgwrap']);
check('an svg block still streaming in is code', F + 'svg\n<svg>', ['<code>&lt;svg&gt;'], ['svgwrap']);
check('table with alignment', '| L | R | C |\n|:--|--:|:-:|\n| 1 | 2 | 3 |',
  ["<th style='text-align:left'>L</th>", "<td style='text-align:right'>2</td>", "<td style='text-align:center'>3</td>"]);
check('a | inside a code span stays in its cell', '| a | b |\n|---|---|\n| ' + BT + 'x|y' + BT + ' | z |', ['<td><code>x|y</code></td><td>z</td>']);
check('nested lists', '- a\n  - b\n    1. c\n- d', ['<ul><li>a<ul><li>b<ol><li>c</li></ol></li></ul></li><li>d</li></ul>']);
check('ordered list keeps its start', '3. x\n4. y', ["<ol start='3'><li>x</li><li>y</li></ol>"]);
check('task list', '- [ ] todo\n- [x] done', ["<input type='checkbox' disabled>todo", "<input type='checkbox' disabled checked>done"]);
check('block quote and rule', '> q **x**\n\n---', ['<blockquote><p>q <strong>x</strong></p></blockquote>', '<hr>']);
check('links', '[t](https://a.example/x_(y)) <https://b.example> see https://c.example/p.',
  ["<a href='https://a.example/x_(y)'", "<a href='https://b.example'", "<a href='https://c.example/p'"]);
check('javascript: link is text only', '[x](javascript:alert(1))', ['x'], ['<a', 'javascript']);
check('raw HTML is escaped', '<img src=x onerror=alert(1)> <script>', ['&lt;img src=x onerror=alert(1)&gt;'], ['<img', '<script']);
check('a quote cannot leave the href', '[x](https://a.example/"onmouseover=alert(1))', ['&quot;onmouseover'], ['"onmouseover']);
check('tool call block', '<tool_call>\n{"name":"f"}\n</tool_call>\nafter', ["class='toolcall'", '<p>after</p>']);
// a refused message back in the composer beside what was typed meanwhile
function draft(name, refused, typed, want) {
  const got = mergeDraft(refused, typed);
  if (got === want) { pass++; console.log('  PASS ' + name); } else { fail++; console.log('  FAIL ' + name + '\n    got: ' + JSON.stringify(got)); }
}
draft('refused draft into an empty composer', 'hello', '', 'hello');
draft('refused draft kept beside text typed while it was out', 'hello', 'and more', 'hello\n\nand more');
draft('a composer that already holds the refused draft is left as it is', 'hello', 'hello there', 'hello there');
draft('an empty refused draft leaves the typed text', '', 'typed', 'typed');
console.log('webui_md_test: ' + pass + ' passed, ' + fail + ' failed');
process.exit(fail ? 1 : 0);
JS
node "$WORK/run.js" "$WORK/md.js"
