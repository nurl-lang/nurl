'use client';

// Renders a Mermaid diagram in the browser. lib/remark-mermaid.ts turns each
// ```mermaid fence into <Mermaid chart="…" />. The mermaid package is loaded
// with a dynamic import on first use, so only pages with a diagram fetch it.
// The diagram follows the site theme; on a theme change the old SVG stays in
// place until the new one is ready, so the page does not jump.
import { useEffect, useId, useState } from 'react';
import { useTheme } from 'fumadocs-ui/provider/base';

type MermaidApi = (typeof import('mermaid'))['default'];
type MermaidTheme = 'default' | 'dark';

let mermaidModule: Promise<MermaidApi> | undefined;
// mermaid.initialize() is global, so renders run one at a time.
let renderQueue: Promise<unknown> = Promise.resolve();
// render() first removes any element with its id, so each call gets a new
// one and the SVG on screen stays until its replacement is ready.
let renderSeq = 0;

function renderSvg(id: string, chart: string, theme: MermaidTheme): Promise<string> {
  const svg = renderQueue.then(async () => {
    // A failed import is not cached, so the next diagram retries it.
    mermaidModule ??= import('mermaid').then(
      (mod) => mod.default,
      (err: unknown) => {
        mermaidModule = undefined;
        throw err;
      },
    );
    const mermaid = await mermaidModule;
    mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      theme,
      look: 'classic',
      // Mermaid's default is ELK, a 1.5 MB layout engine; a diagram can
      // still opt into it (`flowchart-elk`, or `layout: elk` in its config).
      layout: 'dagre',
      fontFamily: 'inherit',
      // A failed render throws (shown by the component) and removes its
      // temporary container instead of drawing an error diagram into it.
      suppressErrorRendering: true,
    });
    // parse() throws on a syntax error before render() touches the DOM.
    await mermaid.parse(chart);
    renderSeq += 1;
    const renderId = `${id}-${renderSeq}`;
    try {
      return (await mermaid.render(renderId, chart)).svg;
    } catch (err) {
      document.getElementById(`d${renderId}`)?.remove();
      throw err;
    }
  });
  renderQueue = svg.catch(() => undefined);
  return svg;
}

export function Mermaid({ chart }: { chart: string }) {
  const id = `mermaid-${useId().replace(/[^\w-]/g, '')}`;
  const { resolvedTheme } = useTheme();
  const theme: MermaidTheme = resolvedTheme === 'dark' ? 'dark' : 'default';
  const [rendered, setRendered] = useState<{ svg: string; theme: MermaidTheme }>();
  const [error, setError] = useState<string>();

  useEffect(() => {
    let current = true;
    renderSvg(id, chart, theme).then(
      (result) => {
        if (!current) return;
        setRendered({ svg: result, theme });
        setError(undefined);
      },
      (err: unknown) => {
        if (current) setError(err instanceof Error ? err.message : String(err));
      },
    );
    return () => {
      current = false;
    };
  }, [id, chart, theme]);

  if (error) {
    return (
      <div className="nurl-mermaid nurl-mermaid-error" role="alert">
        <p>Mermaid diagram error: {error}</p>
        <pre>
          <code>{chart}</code>
        </pre>
      </div>
    );
  }

  if (!rendered) {
    return (
      <div className="nurl-mermaid nurl-mermaid-pending" aria-busy="true">
        <pre className="sr-only">{chart}</pre>
      </div>
    );
  }

  return (
    <div
      className="nurl-mermaid"
      data-mermaid-theme={rendered.theme}
      dangerouslySetInnerHTML={{ __html: rendered.svg }}
    />
  );
}
