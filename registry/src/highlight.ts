// Server-side syntax highlighting for README code blocks and the file viewer.
//
// The NURL grammar is the playground's own Monarch tokenizer
// (nurlapi/static/index.html, NURL_MONARCH), run here by a small Monarch
// interpreter, and coloured with the playground's Dark+ token colours (a
// Light+ counterpart for the light page theme). So a `.nu` file on the
// registry reads exactly as it does in the playground editor. Keep the rules
// in NURL_MONARCH below in lock-step with the playground's (and with
// tooling/vscode-nurl/syntaxes/nurl.tmLanguage.json, as that comment says).
//
// The other languages are compact Monarch grammars of the same shape: what
// package READMEs and tarballs actually carry (toml, json, sh, yaml, …).
//
// Output is HTML-safe: every run of source text is escaped, and tokens only
// ever become a fixed CSS class name. No markup from the input survives.

type GroupAction = string | { token?: string; next?: string };
type Action =
  | string
  | GroupAction[]
  | { token?: string; next?: string; cases?: Record<string, string> };
type Rule = [RegExp, Action] | [RegExp, Action, string];
export interface Grammar {
  defaultToken?: string;
  tokenizer: Record<string, Rule[]>;
  [list: string]: unknown;
}

function esc(s: string): string {
  return s.replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]!));
}

// ── NURL (verbatim from the playground) ──────────────────────────────
export const NURL_MONARCH: Grammar = {
  defaultToken: "",
  tokenizer: {
    root: [
      // line comments
      [/\/\/.*$/, "comment"],
      // backtick strings
      [/`/, { token: "string.quote", next: "@string" }],
      // import:  $ `...`    ffi:  & `...`
      [/\$(?=\s*`)/, "keyword.control.import"],
      [/&(?=\s*`)/, "keyword.control.ffi"],
      // function definition:  @ <lowercase_ident>
      [/(@)(\s+)([a-z_][\w]*)/, ["keyword.other.func", "white", "entity.name.function"]],
      // dynamic trait object construction:  ( dyn <Trait> …   (grammar v2.3)
      [/(\()(\s*)(\bdyn\b)(\s+)([A-Z][\w]*)/, ["@brackets", "white", "keyword", "white", "type.identifier"]],
      // trait decl `% <Name> …` AND `%Trait` object type (grammar v2.3)
      [/(%)(\s*)([A-Za-z_][\w]*)/, ["keyword.other.trait", "white", "type.identifier"]],
      // enum decl:  : | <Name>
      [/(:)(\s*)(\|)(\s*)([A-Za-z_][\w]*)/, ["keyword", "white", "keyword", "white", "type.identifier"]],
      // struct decl:  : <UpperName> {
      [/(:)(\s+)([A-Z][\w]*)(\s*)(\{)/, ["keyword", "white", "type.identifier", "white", "@brackets"]],
      // numbers — leading `-` only when not preceded by an ident-char
      [/(?<![A-Za-z0-9_])-?\d+\.\d+([eE][+\-]?\d+)?/, "number.float"],
      [/(?<![A-Za-z0-9_])-?\d+/, "number"],
      // boolean constants
      [/\b(T|F)\b/, "constant.language.boolean"],
      // fixed-size primitive types (grammar v1.8) — before the single letters
      [/\b(i8|i16|i32|u16|u32|u64|f32)\b/, "type"],
      // primitive types
      [/\b(i|u|f|b|s|v)\b/, "type"],
      // uppercase-first identifiers → user types
      [/\b[A-Z][\w]*\b/, "type.identifier"],
      // operators
      [/→/, "keyword.operator"],
      [/\^/, "keyword.control.return"],
      [/\?\?/, "keyword.control"],
      [/\?/, "keyword.control"],
      [/~/, "keyword.control"],
      [/;/, "keyword"],
      [/\\/, "keyword"],
      [/\bZ\b/, "keyword"],
      [/(<<|>>)/, "keyword.operator"],
      [/(==|!=|<=|>=)/, "keyword.operator"],
      [/[<>]/, "keyword.operator"],
      [/[+\-*/%]/, "keyword.operator.arithmetic"],
      [/[&|!]/, "keyword.operator.logical"],
      [/[=:]/, "keyword.operator.assign"],
      [/[.#@$]/, "keyword.operator"],
      // brackets & delimiters
      [/[{}()\[\]]/, "@brackets"],
      [/,/, "delimiter"],
      // identifiers (fallback)
      [/[a-zA-Z_]\w*/, "identifier"],
      [/\s+/, "white"],
    ],
    string: [
      [/\\[ntr\\`]/, "string.escape"],
      [/[^\\`]+/, "string"],
      [/`/, { token: "string.quote", next: "@pop" }],
    ],
  },
};

// ── Other languages ──────────────────────────────────────────────────

// String states for a quote character: escapes, body, closing quote.
function strState(q: string, escapes = true): Rule[] {
  const body = new RegExp(`[^\\\\${q}]+`);
  const rules: Rule[] = [[body, "string"]];
  if (escapes) rules.unshift([/\\./, "string.escape"]);
  else rules.push([/\\/, "string"]);
  rules.push([new RegExp(q), { token: "string", next: "@pop" }]);
  return rules;
}

interface CLikeOpts {
  keywords: string[];
  types?: string[];
  constants?: string[];
  line?: string;          // line-comment regex source, e.g. "\\/\\/" or "#"
  block?: boolean;        // /* … */ comments
  quotes?: string[];      // ' " `
  extra?: Rule[];         // language-specific rules tried first
}

// A C-family grammar: keywords, types, constants, numbers, strings, comments.
function cLike(o: CLikeOpts): Grammar {
  const quotes = o.quotes ?? [`"`, `'`];
  const root: Rule[] = [...(o.extra ?? [])];
  if (o.line) root.push([new RegExp(`${o.line}.*$`), "comment"]);
  if (o.block) root.push([/\/\*/, { token: "comment", next: "@blockComment" }]);
  const states: Record<string, Rule[]> = {};
  quotes.forEach((q, i) => {
    root.push([new RegExp(q === "`" ? "`" : q), { token: "string", next: `@str${i}` }]);
    states[`str${i}`] = strState(q === "`" ? "`" : q);
  });
  root.push(
    [/\b0[xX][0-9a-fA-F_]+\b/, "number"],
    [/\b\d[\d_]*(\.\d[\d_]*)?([eE][+\-]?\d+)?[a-zA-Z]*\b/, "number"],
    [/(?=([A-Za-z_$][\w$]*))\1(?=\s*\()/, {
      cases: { "@keywords": "keyword", "@types": "type", "@constants": "constant.language", "@default": "entity.name.function" },
    }],
    [/[A-Za-z_$][\w$]*/, {
      cases: { "@keywords": "keyword", "@types": "type", "@constants": "constant.language", "@default": "identifier" },
    }],
    [/[{}()\[\]]/, "@brackets"],
    [/[=<>!~?:&|+\-*/^%]+/, "keyword.operator"],
    [/[;,.]/, "delimiter"],
    [/\s+/, "white"],
  );
  if (o.block) states.blockComment = [[/[^*]+/, "comment"], [/\*\//, { token: "comment", next: "@pop" }], [/\*/, "comment"]];
  return { keywords: o.keywords, types: o.types ?? [], constants: o.constants ?? [], tokenizer: { root, ...states } };
}

const JS = cLike({
  keywords: ("async await break case catch class const continue debugger default delete do else export extends " +
    "finally for from function if import in instanceof let new of return static super switch this throw try " +
    "typeof var void while with yield type interface enum implements declare namespace readonly as satisfies").split(" "),
  types: "string number boolean any unknown never object symbol bigint void".split(" "),
  constants: "true false null undefined NaN Infinity".split(" "),
  line: "\\/\\/", block: true, quotes: [`"`, `'`, "`"],
});

const C = cLike({
  keywords: ("auto break case const continue default do else enum extern for goto if inline register restrict " +
    "return sizeof static struct switch typedef union volatile while class namespace template typename public " +
    "private protected virtual override new delete using operator friend constexpr nullptr noexcept").split(" "),
  types: ("void char short int long float double signed unsigned bool size_t ssize_t uint8_t uint16_t uint32_t " +
    "uint64_t int8_t int16_t int32_t int64_t uintptr_t intptr_t FILE").split(" "),
  constants: "true false NULL".split(" "),
  line: "\\/\\/", block: true,
  extra: [[/^\s*#\s*\w+/, "keyword"]],
});

const RUST = cLike({
  keywords: ("as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod " +
    "move mut pub ref return self Self static struct super trait type unsafe use where while").split(" "),
  types: "i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str String Vec Option Result Box".split(" "),
  constants: "true false None Some Ok Err".split(" "),
  line: "\\/\\/", block: true, quotes: [`"`],
});

const GO = cLike({
  keywords: ("break case chan const continue default defer else fallthrough for func go goto if import interface " +
    "map package range return select struct switch type var").split(" "),
  types: "bool byte complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 uintptr".split(" "),
  constants: "true false nil iota".split(" "),
  line: "\\/\\/", block: true, quotes: [`"`, `'`, "`"],
});

const PY = cLike({
  keywords: ("and as assert async await break class continue def del elif else except finally for from global if " +
    "import in is lambda nonlocal not or pass raise return try while with yield match case").split(" "),
  types: "int float str bytes bool list dict set tuple object type".split(" "),
  constants: "True False None self".split(" "),
  line: "#",
  extra: [
    [/"""/, { token: "string", next: "@tdq" }],
    [/'''/, { token: "string", next: "@tsq" }],
    [/@[\w.]+/, "keyword.other.func"],
  ],
});
PY.tokenizer.tdq = [[/"""/, { token: "string", next: "@pop" }], [/[^"]+|"/, "string"]];
PY.tokenizer.tsq = [[/'''/, { token: "string", next: "@pop" }], [/[^']+|'/, "string"]];

const SHELL: Grammar = {
  keywords: ("if then else elif fi case esac for while until do done in function select return exit export local " +
    "readonly declare unset set shift source alias").split(" "),
  tokenizer: {
    root: [
      [/^\s*[$#>](?=\s)/, "keyword.operator"],   // console prompt
      [/(^|\s)#.*$/, "comment"],
      [/"/, { token: "string", next: "@dq" }],
      [/'[^']*'/, "string"],
      [/\$\{[^}]*\}|\$\(|\$[\w@#?$!*-]/, "type.identifier"],
      [/\b\d+\b/, "number"],
      [/(^|(?<=[;|&]\s*))[A-Za-z_][\w-]*(?==)/, "identifier"],
      [/[A-Za-z_][\w.-]*/, { cases: { "@keywords": "keyword", "@default": "" } }],
      [/\s-{1,2}[\w-]+/, ""],
      [/[|&;<>()]+/, "keyword.operator"],
      [/\\./, "string.escape"],
      [/\s+/, "white"],
    ],
    dq: [
      [/\\./, "string.escape"],
      [/\$\{[^}]*\}|\$[\w@#?$!*-]/, "type.identifier"],
      [/[^\\"$]+|\$/, "string"],
      [/"/, { token: "string", next: "@pop" }],
    ],
  },
};

const TOML: Grammar = {
  tokenizer: {
    root: [
      [/#.*$/, "comment"],
      [/^\s*\[\[?[^\]]*\]\]?/, "type.identifier"],
      [/"""/, { token: "string", next: "@tdq" }],
      [/'''/, { token: "string", next: "@tsq" }],
      // `(?=(x+))\1` is an atomic match: a word that is no key fails once
      // and the next rule consumes it whole, instead of being rescanned
      // from each of its characters (quadratic on a long word).
      [/(?=([A-Za-z0-9_.\-]+))\1(?=\s*=)/, "identifier"],
      [/[A-Za-z0-9_.\-]+/, ""],
      [/"(?=(?:[^"\\]|\\.)*"\s*=)/, { token: "identifier", next: "@keyq" }],
      [/"/, { token: "string", next: "@dq" }],
      [/'[^']*'/, "string"],
      [/\b(true|false)\b/, "constant.language.boolean"],
      [/\d{4}-\d{2}-\d{2}([T ][\d:.]+(Z|[+-]\d{2}:\d{2})?)?/, "number"],
      [/[+-]?(0x[0-9a-fA-F_]+|\d[\d_]*(\.\d[\d_]*)?([eE][+-]?\d+)?|inf|nan)\b/, "number"],
      [/[=]/, "keyword.operator"],
      [/[{}\[\]]/, "@brackets"],
      [/[,.]/, "delimiter"],
      [/\s+/, "white"],
    ],
    dq: strState(`"`),
    keyq: [[/[^"\\]+|\\./, "identifier"], [/"/, { token: "identifier", next: "@pop" }]],
    tdq: [[/"""/, { token: "string", next: "@pop" }], [/\\./, "string.escape"], [/[^"\\]+|"/, "string"]],
    tsq: [[/'''/, { token: "string", next: "@pop" }], [/[^']+|'/, "string"]],
  },
};

const INI: Grammar = {
  tokenizer: {
    root: [
      [/^\s*[#;].*$/, "comment"],
      [/^\s*\[[^\]]*\]/, "type.identifier"],
      [/^(\s*)([^=:\s][^=:]*?)(\s*)([=:])/, ["white", "identifier", "white", "keyword.operator"]],
      [/"[^"]*"|'[^']*'/, "string"],
      [/\b\d+(\.\d+)?\b/, "number"],
      [/\b(true|false|yes|no|on|off)\b/, "constant.language.boolean"],
    ],
  },
};

const JSON_G: Grammar = {
  tokenizer: {
    root: [
      [/\/\/.*$/, "comment"],
      [/\/\*/, { token: "comment", next: "@blockComment" }],
      [/"(?=(?:[^"\\]|\\.)*"\s*:)/, { token: "identifier", next: "@key" }],
      [/"/, { token: "string", next: "@str" }],
      [/-?\d+(\.\d+)?([eE][+-]?\d+)?/, "number"],
      [/\b(true|false|null)\b/, "constant.language.boolean"],
      [/[{}\[\]]/, "@brackets"],
      [/[,:]/, "delimiter"],
      [/\s+/, "white"],
    ],
    key: [[/\\./, "identifier"], [/[^"\\]+/, "identifier"], [/"/, { token: "identifier", next: "@pop" }]],
    str: strState(`"`),
    blockComment: [[/[^*]+/, "comment"], [/\*\//, { token: "comment", next: "@pop" }], [/\*/, "comment"]],
  },
};

const YAML: Grammar = {
  tokenizer: {
    root: [
      [/(^|\s)#.*$/, "comment"],
      [/^---$|^\.\.\.$/, "keyword"],
      [/^(\s*-?\s*)([^\s:#'"][^:#]*?)(:)(?=\s|$)/, ["keyword.operator", "identifier", "keyword.operator"]],
      [/^\s*-(?=\s)/, "keyword.operator"],
      [/"/, { token: "string", next: "@dq" }],
      [/'[^']*'/, "string"],
      [/\b(true|false|null|yes|no|on|off)\b/, "constant.language.boolean"],
      [/-?\b\d+(\.\d+)?\b/, "number"],
      [/[&*][\w-]+/, "type.identifier"],
      [/[|>][-+]?\s*$/, "keyword.operator"],
      [/[{}\[\]]/, "@brackets"],
      [/,/, "delimiter"],
    ],
    dq: strState(`"`),
  },
};

const NGINX: Grammar = {
  tokenizer: {
    root: [
      [/#.*$/, "comment"],
      [/"/, { token: "string", next: "@dq" }],
      [/'/, { token: "string", next: "@sq" }],
      [/\$[\w{}]+/, "type.identifier"],
      // a directive: the first word of a statement
      [/(^|(?<=[{};]))(\s*)([A-Za-z_][\w]*)/, ["", "white", "keyword"]],
      [/\b(on|off)\b/, "constant.language.boolean"],
      [/\b\d+(\.\d+)*[kKmMgGsShHdD]?\b/, "number"],
      [/[=~^]+/, "keyword.operator"],
      [/[{}()]/, "@brackets"],
      [/;/, "delimiter"],
      [/\s+/, "white"],
    ],
    dq: strState(`"`),
    sq: strState(`'`),
  },
};

const XML: Grammar = {
  tokenizer: {
    root: [
      [/<!--/, { token: "comment", next: "@comment" }],
      [/<!\[CDATA\[/, { token: "string", next: "@cdata" }],
      [/<[?!][^>]*>/, "keyword"],
      [/(<\/?)([\w:.-]+)/, ["delimiter", { token: "keyword", next: "@tag" }]],
      [/&[#\w]+;/, "string.escape"],
    ],
    tag: [
      [/\s+/, "white"],
      [/[\w:.-]+/, "identifier"],
      [/=/, "keyword.operator"],
      [/"[^"]*"|'[^']*'/, "string"],
      [/\/?>/, { token: "delimiter", next: "@pop" }],
    ],
    comment: [[/-->/, { token: "comment", next: "@pop" }], [/[^-]+|-/, "comment"]],
    cdata: [[/\]\]>/, { token: "string", next: "@pop" }], [/[^\]]+|\]/, "string"]],
  },
};

const CSS: Grammar = {
  tokenizer: {
    root: [
      [/\/\*/, { token: "comment", next: "@comment" }],
      [/@[\w-]+/, "keyword"],
      // a property name (atomic, see TOML), else the word consumed whole
      [/(?=([\w-]+))\1(?=\s*:[^{;]*[;}]|\s*:\s*$)/, "identifier"],
      [/-?\d*\.?\d+(px|em|rem|%|vh|vw|s|ms|deg|fr)?\b/, "number"],
      [/[\w-]+/, ""],
      [/#[0-9a-fA-F]{3,8}\b/, "number"],
      [/"[^"]*"|'[^']*'/, "string"],
      [/[.#][\w-]+/, "type.identifier"],
      [/[{}()\[\]]/, "@brackets"],
      [/[;:,]/, "delimiter"],
    ],
    comment: [[/\*\//, { token: "comment", next: "@pop" }], [/[^*]+|\*/, "comment"]],
  },
};

const SQL: Grammar = {
  keywords: ("select from where and or not insert into values update set delete create table index view drop alter " +
    "add primary key foreign references join left right inner outer on group by order having limit offset as " +
    "distinct union all case when then else end null is in like exists default unique integer text real blob " +
    "begin commit rollback returning conflict do with").split(" "),
  tokenizer: {
    root: [
      [/--.*$/, "comment"],
      [/\/\*/, { token: "comment", next: "@comment" }],
      [/'/, { token: "string", next: "@sq" }],
      [/\b\d+(\.\d+)?\b/, "number"],
      [/[A-Za-z_]\w*/, { cases: { "@keywords": "keyword", "@default": "identifier" } }],
      [/[()]/, "@brackets"],
      [/[=<>!+\-*/%|]+/, "keyword.operator"],
      [/[;,.]/, "delimiter"],
    ],
    sq: [[/''/, "string.escape"], [/[^']+/, "string"], [/'/, { token: "string", next: "@pop" }]],
    comment: [[/\*\//, { token: "comment", next: "@pop" }], [/[^*]+|\*/, "comment"]],
  },
};

const DIFF: Grammar = {
  tokenizer: {
    root: [
      [/^(\+\+\+|---|diff|index) .*$/, "keyword"],
      [/^@@.*$/, "type.identifier"],
      [/^\+.*$/, "string"],
      [/^-.*$/, "invalid"],
    ],
  },
};

const MAKE: Grammar = {
  tokenizer: {
    root: [
      [/#.*$/, "comment"],
      [/^[\w.%/ -]+(?=:(?!=))/, "entity.name.function"],
      [/^[\w.]+(?=\s*[:?+]?=)/, "identifier"],
      [/\$[({][^)}]*[)}]|\$[@<^*?%]/, "type.identifier"],
      [/"[^"]*"|'[^']*'/, "string"],
      [/^\s*(ifeq|ifneq|ifdef|ifndef|else|endif|include|define|endef|export)\b/, "keyword"],
    ],
  },
};

const DOCKERFILE: Grammar = {
  tokenizer: {
    root: [
      [/#.*$/, "comment"],
      [/^\s*(FROM|RUN|CMD|LABEL|EXPOSE|ENV|ADD|COPY|ENTRYPOINT|VOLUME|USER|WORKDIR|ARG|ONBUILD|STOPSIGNAL|HEALTHCHECK|SHELL|AS)\b/i, "keyword"],
      [/"[^"]*"|'[^']*'/, "string"],
      [/\$\{?\w+\}?/, "type.identifier"],
    ],
  },
};

const MARKDOWN: Grammar = {
  tokenizer: {
    root: [
      [/^\s*(```|~~~).*$/, { token: "string", next: "@fence" }],
      [/^#{1,6}\s.*$/, "keyword"],
      [/^\s*([-*+]|\d+\.)\s/, "keyword.operator"],
      [/^\s*>.*$/, "comment"],
      [/`[^`]+`/, "string"],
      [/\*\*[^*]+\*\*|__[^_]+__/, "type"],
      [/!?\[[^\]]*\]\([^)]*\)/, "entity.name.function"],
      [/<\/?[A-Za-z][^>]*>/, "type.identifier"],
    ],
    fence: [[/^\s*(```|~~~)\s*$/, { token: "string", next: "@pop" }], [/.+/, "string"]],
  },
};

const HTTP: Grammar = {
  tokenizer: {
    root: [
      [/^(GET|POST|PUT|DELETE|PATCH|HEAD|OPTIONS|CONNECT|TRACE)\b/, "keyword"],
      [/^HTTP\/[\d.]+/, "keyword"],
      [/^([\w-]+)(:)/, ["identifier", "delimiter"]],
      [/\b\d{3}\b/, "number"],
      [/"[^"]*"/, "string"],
    ],
  },
};

const GRAMMARS: Record<string, Grammar> = {
  nurl: NURL_MONARCH, toml: TOML, json: JSON_G, sh: SHELL, yaml: YAML, nginx: NGINX, js: JS, c: C,
  rust: RUST, go: GO, python: PY, xml: XML, css: CSS, sql: SQL, diff: DIFF, ini: INI, make: MAKE,
  dockerfile: DOCKERFILE, markdown: MARKDOWN, http: HTTP,
};

const ALIASES: Record<string, string> = {
  nu: "nurl", nurl: "nurl",
  toml: "toml",
  json: "json", jsonc: "json", json5: "json", jsonl: "json", ndjson: "json", webmanifest: "json",
  sh: "sh", bash: "sh", zsh: "sh", shell: "sh", console: "sh", shellsession: "sh", ksh: "sh",
  yaml: "yaml", yml: "yaml",
  nginx: "nginx", nginxconf: "nginx",
  js: "js", javascript: "js", mjs: "js", cjs: "js", jsx: "js", ts: "js", typescript: "js", tsx: "js", mts: "js",
  c: "c", h: "c", cpp: "c", cc: "c", cxx: "c", hpp: "c", hh: "c", "c++": "c", objc: "c", m: "c", wgsl: "c",
  glsl: "c", hlsl: "c", metal: "c", cu: "c", cuda: "c", java: "c", cs: "c", csharp: "c", kotlin: "c", kt: "c",
  swift: "c", zig: "c",
  rust: "rust", rs: "rust",
  go: "go", golang: "go",
  python: "python", py: "python", py3: "python",
  xml: "xml", html: "xml", htm: "xml", svg: "xml", xhtml: "xml", plist: "xml", vue: "xml",
  css: "css", scss: "css", less: "css",
  sql: "sql", sqlite: "sql", psql: "sql", postgres: "sql", postgresql: "sql",
  diff: "diff", patch: "diff",
  ini: "ini", cfg: "ini", conf: "ini", properties: "ini", env: "ini", editorconfig: "ini", gitconfig: "ini",
  make: "make", makefile: "make", mk: "make",
  dockerfile: "dockerfile", docker: "dockerfile", containerfile: "dockerfile",
  md: "markdown", markdown: "markdown",
  http: "http",
};

// The grammar for a fence info word or a file extension, or null.
export function languageFor(lang: string): string | null {
  return ALIASES[lang.trim().toLowerCase()] ?? null;
}

// The language of a file, by name then extension. null if unknown.
export function languageForPath(path: string): string | null {
  const base = path.split("/").pop()!.toLowerCase();
  if (base === "makefile" || base === "gnumakefile") return "make";
  if (base === "dockerfile" || base === "containerfile" || base.startsWith("dockerfile.")) return "dockerfile";
  if (base === "nginx.conf") return "nginx";
  if (base === ".gitignore" || base === ".gitattributes" || base === ".npmignore") return "ini";
  if (/^\.?(bash|zsh)rc$|^\.profile$/.test(base)) return "sh";
  const dot = base.lastIndexOf(".");
  if (dot <= 0 && !base.startsWith(".")) return null;
  return languageFor(base.slice(dot + 1));
}

// ── The interpreter ──────────────────────────────────────────────────

interface CRule { re: RegExp; action: Action; next?: string; }
interface Compiled { states: Record<string, CRule[]>; lists: Record<string, Set<string>>; dflt: string; }
const compiled = new Map<Grammar, Compiled>();

function compile(g: Grammar): Compiled {
  let c = compiled.get(g);
  if (c) return c;
  const states: Record<string, CRule[]> = {};
  for (const [name, rules] of Object.entries(g.tokenizer)) {
    states[name] = rules.map(([re, action, next]) => ({
      re: new RegExp(re.source, re.flags.replace(/[gy]/g, "") + "y"),
      action,
      next,
    }));
  }
  const lists: Record<string, Set<string>> = {};
  for (const [k, v] of Object.entries(g)) if (Array.isArray(v)) lists[k] = new Set(v as string[]);
  c = { states, lists, dflt: g.defaultToken ?? "" };
  compiled.set(g, c);
  return c;
}

// Token name → CSS class (the playground theme's colour groups).
function tokenClass(tok: string): string {
  if (!tok || tok === "white" || tok === "source") return "";
  if (tok === "@brackets" || tok.startsWith("delimiter")) return "hd";
  if (tok.startsWith("comment")) return "hc";
  if (tok === "string.escape") return "he";
  if (tok.startsWith("string")) return "hs";
  if (tok.startsWith("number")) return "hn";
  if (tok.startsWith("constant")) return "hb";
  if (tok.startsWith("type")) return "ht";
  if (tok.startsWith("entity.name.function")) return "hf";
  if (tok.startsWith("keyword.other")) return "hb";
  if (tok.startsWith("keyword.operator")) return "ho";
  if (tok.startsWith("keyword")) return "hk";
  if (tok.startsWith("identifier")) return "hi";
  if (tok.startsWith("invalid")) return "hx";
  return "";
}

// Past these sizes code is shown plain: highlighting is CPU a Worker pays
// for on every view.
export const MAX_HIGHLIGHT_BYTES = 128 * 1024;
// A line past this is shown plain: a rule whose match fails part-way
// rescans the rest of the line, so its cost grows with the line's length
// (minified code and data are the only such lines in practice).
const MAX_LINE = 1000;

// Highlight `code` as language `lang` (a key from languageFor), returning
// one HTML string per source line. Unknown language → escaped lines.
export function highlightLines(code: string, lang: string | null): string[] {
  const lines = code.replace(/\r\n?/g, "\n").split("\n");
  const g = lang ? GRAMMARS[lang] : undefined;
  if (!g || code.length > MAX_HIGHLIGHT_BYTES) return lines.map(esc);
  const c = compile(g);
  const stack: string[] = ["root"];
  const out: string[] = [];
  for (const line of lines) {
    if (line.length > MAX_LINE) { out.push(esc(line)); continue; }
    let html = "";
    let runCls = "", run = "";
    const emit = (text: string, cls: string) => {
      if (!text) return;
      if (cls === runCls) { run += text; return; }
      flush();
      runCls = cls; run = text;
    };
    const flush = () => {
      if (run) html += runCls ? `<span class=${runCls}>${esc(run)}</span>` : esc(run);
      run = ""; runCls = "";
    };
    let pos = 0;
    let guard = 0;
    while (pos < line.length && guard++ < 20000) {
      const rules = c.states[stack[stack.length - 1]] ?? c.states.root;
      let matched = false;
      for (const r of rules) {
        r.re.lastIndex = pos;
        const m = r.re.exec(line);
        if (!m) continue;
        let next = r.next;
        const a = r.action;
        if (Array.isArray(a)) {
          let used = 0;
          for (let gi = 1; gi < m.length; gi++) {
            const part = m[gi] ?? "";
            const act = a[gi - 1];
            if (typeof act === "string") emit(part, tokenClass(act));
            else if (act) { emit(part, tokenClass(act.token ?? "")); if (act.next) next = act.next; }
            used += part.length;
          }
          if (used < m[0].length) emit(m[0].slice(used), tokenClass(c.dflt));
        } else if (typeof a === "string") {
          emit(m[0], tokenClass(a));
        } else {
          let tok = a.token ?? "";
          if (a.cases) {
            tok = a.cases["@default"] ?? "";
            for (const [k, v] of Object.entries(a.cases)) {
              if (k !== "@default" && k.startsWith("@") && c.lists[k.slice(1)]?.has(m[0])) { tok = v; break; }
            }
          }
          emit(m[0], tokenClass(tok));
          if (a.next) next = a.next;
        }
        if (next === "@pop") { if (stack.length > 1) stack.pop(); }
        else if (next && next.startsWith("@")) stack.push(next.slice(1));
        if (m[0].length === 0 && !next) continue; // a zero-width match that changes nothing
        pos += m[0].length;
        matched = true;
        break;
      }
      if (!matched) { emit(line[pos], tokenClass(c.dflt)); pos++; }
    }
    if (pos < line.length) emit(line.slice(pos), "");
    flush();
    out.push(html);
    if (stack.length > 64) stack.length = 1; // runaway nesting: start over
  }
  return out;
}

export function highlight(code: string, lang: string | null): string {
  return highlightLines(code, lang).join("\n");
}

// The token colours: the playground's Dark+ theme, and Light+ for the
// light page theme.
export const HIGHLIGHT_CSS =
  `.hc{color:#008000;font-style:italic}.hs{color:#a31515}.he{color:#ee0000}.hn{color:#098658}` +
  `.hb{color:#0000ff}.ht{color:#267f99}.hf{color:#795e26}.hk{color:#af00db}.ho,.hd{color:#000}` +
  `.hi{color:#001080}.hx{color:#c0262d}` +
  `@media (prefers-color-scheme:dark){` +
    `.hc{color:#6a9955}.hs{color:#ce9178}.he{color:#d7ba7d}.hn{color:#b5cea8}.hb{color:#569cd6}` +
    `.ht{color:#4ec9b0}.hf{color:#dcdcaa}.hk{color:#c586c0}.ho,.hd{color:#d4d4d4}.hi{color:#9cdcfe}.hx{color:#f48771}}`;
