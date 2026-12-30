// The pictures of a shared link (lib/link-preview.ts), drawn at build time by
// next/og: 1200x630 PNGs, in the site's dark colours. A messenger shows them
// about 300 px wide, so the text is large and there is little of it.
//
// next/og (satori) lays out with flexbox only, and an element with more than
// one child has to say `display: flex`.
import { readFile } from 'node:fs/promises';
import { join } from 'node:path';
import type { ReactElement, ReactNode } from 'react';
import { getHighlighter } from 'fumadocs-core/highlight';
import { ImageResponse } from 'next/og';
import { addExample, packages } from '@/lib/home-content';
import { previewSize, type PreviewCard } from '@/lib/link-preview';

const color = {
  background: '#0a1312',
  panel: '#0f1c1b',
  bar: '#142624',
  border: '#24413d',
  text: '#eef7f5',
  muted: '#9dbab5',
  brand: '#14b8a6',
  bright: '#3fe0cc',
};

const codeTheme = 'catppuccin-mocha';

const read = (...path: string[]) => readFile(join(process.cwd(), ...path));
const font = (file: string) => read('node_modules/geist/dist/fonts', file);

const assets = (async () => {
  const [logo, grammar, regular, semibold, mono] = await Promise.all([
    read('public/graphics/nurlfullc.svg'),
    // Read, not imported as lib/nurl-shiki-lang.ts does: the bundler resolves
    // no import from outside webdocs/.
    read('../tooling/vscode-nurl/syntaxes/nurl.tmLanguage.json'),
    font('geist-sans/Geist-Regular.ttf'),
    font('geist-sans/Geist-SemiBold.ttf'),
    font('geist-mono/GeistMono-Regular.ttf'),
  ]);
  return {
    nurl: { ...JSON.parse(grammar.toString()), name: 'nurl' },
    logo: `data:image/svg+xml;base64,${logo.toString('base64')}`,
    fonts: [
      { name: 'Geist', data: regular, weight: 400 as const },
      { name: 'Geist', data: semibold, weight: 600 as const },
      { name: 'Geist Mono', data: mono, weight: 400 as const },
    ],
  };
})();

const layer = { position: 'absolute', top: 0, left: 0, ...previewSize } as const;
const grid = `linear-gradient(to right, ${color.border}66 1px, transparent 1px), linear-gradient(to bottom, ${color.border}66 1px, transparent 1px)`;

function Frame({ children }: { children: ReactNode }) {
  return (
    <div style={{ display: 'flex', position: 'relative', ...previewSize, backgroundColor: color.background, color: color.text, fontFamily: 'Geist' }}>
      <div style={{ ...layer, backgroundImage: grid, backgroundSize: '45px 45px' }} />
      <div style={{ ...layer, backgroundImage: `linear-gradient(100deg, ${color.background} 25%, ${color.background}00 100%)` }} />
      <div style={{ ...layer, backgroundImage: `radial-gradient(circle at 85% 0%, ${color.brand}59, ${color.brand}00 65%)` }} />
      <div style={{ ...layer, top: previewSize.height - 10, height: 10, backgroundImage: `linear-gradient(to right, ${color.brand}, ${color.bright})` }} />
      {children}
    </div>
  );
}

const Logo = ({ src, height }: { src: string; height: number }) => (
  <img src={src} alt="" height={height} width={Math.round((height * 1406.6) / 501.1)} />
);

/** Logo, title, one sentence and the address on the left; a picture on the right. */
function Split({ logo, title, text, address, children }: { logo: string; title: string; text: string; address: string; children: ReactNode }) {
  return (
    <Frame>
      <div style={{ display: 'flex', width: '100%', padding: '58px 56px 62px 64px', alignItems: 'center', justifyContent: 'space-between' }}>
        <div style={{ display: 'flex', flexDirection: 'column', width: 510, height: '100%', justifyContent: 'space-between' }}>
          <Logo src={logo} height={96} />
          <div style={{ display: 'flex', flexDirection: 'column' }}>
            <div style={{ fontSize: 62, fontWeight: 600, lineHeight: 1.08, letterSpacing: -1.5 }}>{title}</div>
            <div style={{ marginTop: 22, fontSize: 32, lineHeight: 1.35, color: color.muted }}>{text}</div>
          </div>
          <div style={{ fontSize: 30, fontWeight: 600, color: color.bright }}>{address}</div>
        </div>
        <div style={{ display: 'flex', flexDirection: 'column', width: 540 }}>{children}</div>
      </div>
    </Frame>
  );
}

const panel = {
  display: 'flex',
  flexDirection: 'column',
  border: `2px solid ${color.border}`,
  borderRadius: 22,
  backgroundColor: color.panel,
  overflow: 'hidden',
} as const;

function Bar({ name, children }: { name: string; children?: ReactNode }) {
  return (
    <div style={{ display: 'flex', alignItems: 'center', height: 60, padding: '0 22px', backgroundColor: color.bar, borderBottom: `2px solid ${color.border}` }}>
      {[0, 1, 2].map((dot) => (
        <div key={dot} style={{ width: 14, height: 14, marginRight: 9, borderRadius: 7, backgroundColor: '#355a55' }} />
      ))}
      <div style={{ marginLeft: 10, flexGrow: 1, fontSize: 24, color: color.muted }}>{name}</div>
      {children}
    </div>
  );
}

/** NURL source, coloured by the grammar the docs pages use. */
async function Code({ source, size }: { source: string; size: number }) {
  const highlighter = await getHighlighter('js', { langs: [(await assets).nurl], themes: [codeTheme] });
  const lines = highlighter.codeToTokensBase(source, { lang: 'nurl', theme: codeTheme });
  return (
    <div style={{ display: 'flex', flexDirection: 'column', padding: '26px 28px', fontFamily: 'Geist Mono', fontSize: size, lineHeight: 1.55 }}>
      {lines.map((line, i) => (
        <div key={i} style={{ display: 'flex', whiteSpace: 'pre', minHeight: Math.round(size * (line.length ? 1.55 : 0.9)) }}>
          {line.map((token, j) => (
            <span key={j} style={{ color: token.color }}>{token.content}</span>
          ))}
        </div>
      ))}
    </div>
  );
}

const playgroundProgram = `@ main → i {
  ( nurl_print \`Hello, world!\\n\` )
  ^ 0
}`;

// The packages of the homepage that the registry's picture has room for.
const spotlight = ['nurllama', 'whisper', 'nwasm', 'nq'];

async function cardContent(card: PreviewCard, logo: string): Promise<ReactElement> {
  switch (card) {
    case 'home':
      return (
        <Split logo={logo} title="A compiled language for generated code" text="Native through LLVM. No VM, no garbage collector." address="nurl-lang.org">
          <div style={panel}>
            <Bar name="add.nu" />
            {await Code({ source: addExample, size: 27 })}
          </div>
        </Split>
      );
    case 'playground':
      return (
        <Split logo={logo} title="Playground" text="Write NURL and run it in the browser." address="play.nurl-lang.org">
          <div style={panel}>
            <Bar name="main.nu">
              <div style={{ display: 'flex', alignItems: 'center', height: 38, padding: '0 20px', borderRadius: 10, backgroundColor: color.brand, color: '#04211d', fontSize: 22, fontWeight: 600 }}>Run</div>
            </Bar>
            {await Code({ source: playgroundProgram, size: 24 })}
            <div style={{ display: 'flex', flexDirection: 'column', padding: '20px 28px 26px', borderTop: `2px solid ${color.border}`, backgroundColor: color.background }}>
              <div style={{ fontSize: 22, color: color.muted }}>Output</div>
              <div style={{ marginTop: 8, fontFamily: 'Geist Mono', fontSize: 28, color: color.bright }}>Hello, world!</div>
            </div>
          </div>
        </Split>
      );
    case 'registry':
      return (
        <Split logo={logo} title="Package registry" text="Libraries and tools for the NURL language." address="reg.nurl-lang.org">
          {packages.filter(({ name }) => spotlight.includes(name)).map(({ name, blurb }) => (
            <div key={name} style={{ ...panel, marginTop: 9, marginBottom: 9, padding: '15px 26px 18px' }}>
              <div style={{ fontSize: 32, fontWeight: 600, color: color.bright }}>{name}</div>
              <div style={{ marginTop: 4, fontSize: 22, color: color.muted }}>{blurb}</div>
            </div>
          ))}
        </Split>
      );
  }
}

const respond = async (content: ReactElement) => new ImageResponse(content, { ...previewSize, fonts: (await assets).fonts });

export async function previewCardImage(card: PreviewCard) {
  return respond(await cardContent(card, (await assets).logo));
}

export async function docsCardImage(title: string, description: string) {
  const { logo } = await assets;
  return respond(
    <Frame>
      <div style={{ display: 'flex', flexDirection: 'column', width: '100%', padding: '60px 64px 62px', justifyContent: 'space-between' }}>
        <Logo src={logo} height={96} />
        <div style={{ display: 'flex', flexDirection: 'column' }}>
          <div style={{ fontSize: 80, fontWeight: 600, lineHeight: 1.08, letterSpacing: -2.5 }}>{title}</div>
          <div style={{ marginTop: 24, fontSize: 36, lineHeight: 1.35, color: color.muted }}>{description}</div>
        </div>
        <div style={{ fontSize: 30, fontWeight: 600, color: color.bright }}>nurl-lang.org/docs</div>
      </div>
    </Frame>,
  );
}
