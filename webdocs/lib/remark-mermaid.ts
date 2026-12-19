// Turns every ```mermaid fenced code block into `<Mermaid chart="…" />`
// (components/mermaid.tsx), like fumadocs-core's remarkMdxMermaid, and keeps
// the fence as the node's Markdown form: the processed Markdown behind
// /llms-full.txt and the `.md` twins (lib/source.ts getLLMText)
// still carries the raw diagram source.

interface MdNode {
  type: string;
  lang?: string | null;
  meta?: string | null;
  value?: string;
  children?: MdNode[];
  data?: Record<string, unknown>;
  [key: string]: unknown;
}

// The fence as written: info string (language and meta) and source unchanged.
// A backtick fence cannot carry an info string with a backtick in it, so that
// case uses tildes. The fence is longer than any run of its character inside.
function fence(code: MdNode): string {
  const source = code.value ?? '';
  const info = code.meta ? `${code.lang} ${code.meta}` : `${code.lang}`;
  const char = info.includes('`') ? '~' : '`';
  let longest = 0;
  for (const run of source.matchAll(char === '~' ? /~+/g : /`+/g)) longest = Math.max(longest, run[0].length);
  const delimiter = char.repeat(Math.max(3, longest + 1));
  return `${delimiter}${info}\n${source}\n${delimiter}`;
}

function toMermaid(code: MdNode): MdNode {
  return {
    type: 'mdxJsxFlowElement',
    name: 'Mermaid',
    attributes: [{ type: 'mdxJsxAttribute', name: 'chart', value: code.value?.trim() }],
    children: [],
    // Read by fumadocs-core's Markdown stringifier (remark-llms).
    data: { _stringify: { text: fence(code) } },
  };
}

export function remarkMermaid() {
  const walk = (node: MdNode) => {
    const children = node.children;
    if (!children) return;
    for (let i = 0; i < children.length; i++) {
      const child = children[i];
      if (child.type === 'code' && child.lang === 'mermaid' && child.value?.trim()) {
        children[i] = toMermaid(child);
      } else {
        walk(child);
      }
    }
  };
  return (tree: MdNode) => walk(tree);
}
