// Turns every ```mermaid fenced code block into `<Mermaid chart="…" />`
// (components/mermaid.tsx), like fumadocs-core's remarkMdxMermaid, and keeps
// the fence as the node's Markdown form: the processed Markdown behind
// /llms.txt, /llms-full.txt and the `.md` twins (lib/source.ts getLLMText)
// still carries the raw diagram source.

interface MdNode {
  type: string;
  lang?: string | null;
  value?: string;
  children?: MdNode[];
  data?: Record<string, unknown>;
  [key: string]: unknown;
}

function fence(lang: string, code: string): string {
  const longest = Math.max(0, ...(code.match(/`+/g) ?? []).map((run) => run.length));
  const ticks = '`'.repeat(Math.max(3, longest + 1));
  return `${ticks}${lang}\n${code}\n${ticks}`;
}

function toMermaid(code: string): MdNode {
  return {
    type: 'mdxJsxFlowElement',
    name: 'Mermaid',
    attributes: [{ type: 'mdxJsxAttribute', name: 'chart', value: code }],
    children: [],
    // Read by fumadocs-core's Markdown stringifier (remark-llms).
    data: { _stringify: { text: fence('mermaid', code) } },
  };
}

export function remarkMermaid() {
  const walk = (node: MdNode) => {
    const children = node.children;
    if (!children) return;
    for (let i = 0; i < children.length; i++) {
      const child = children[i];
      if (child.type === 'code' && child.lang === 'mermaid' && child.value?.trim()) {
        children[i] = toMermaid(child.value.trim());
      } else {
        walk(child);
      }
    }
  };
  return (tree: MdNode) => walk(tree);
}
