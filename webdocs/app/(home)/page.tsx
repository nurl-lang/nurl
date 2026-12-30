import Link from 'next/link';
import type { ReactNode } from 'react';
import type { Metadata } from 'next';
import { ArrowRight, ArrowUpRight, Code2, FileCheck2, GitBranch, Package, Rocket, Terminal } from 'lucide-react';
import { CopyButton } from '@/components/copy-button';
import { Pill } from '@/components/version-badges';
import { benchmarkStats } from '@/lib/benchmark-stats.generated';
import { contributors } from '@/lib/contributors.generated';
import targetFacts from '@/site-facts.json';
import { formalFacts, nurlVersion, releaseFacts } from '@/lib/release-facts.generated';
import { openGraph, previewCards, previewCardUrl } from '@/lib/link-preview';
import { gitConfig, registryUrl, repoUrl } from '@/lib/shared';
import {
  addExample,
  buildFromSource,
  certifyClaims,
  certifyCommands,
  features,
  filmCredit,
  fizzBuzzExample,
  headline,
  installCommands,
  packageUrl,
  packages,
  pitch,
  projects,
  sharedDescription,
  sharedTitle,
  sponsors,
  starterPrompt,
  steps,
  tagline,
} from '@/lib/home-content';

export const metadata: Metadata = {
  description: tagline,
  alternates: {
    canonical: '/',
    types: { 'text/markdown': '/index.md', 'text/plain': '/llms.txt' },
  },
  openGraph: openGraph({
    title: sharedTitle,
    description: sharedDescription,
    path: '/',
    image: previewCardUrl('home'),
    alt: previewCards.home,
  }),
};

function SponsorLogo({ sponsor, className }: { sponsor: (typeof sponsors)[number]; className: string }) {
  return (
    <a href={sponsor.href} target="_blank" rel="sponsored noreferrer" aria-label={sponsor.name} className="inline-flex transition-opacity hover:opacity-80">
      <img src={sponsor.logo} alt={sponsor.name} className={`${className} w-auto dark:hidden`} />
      <img src={sponsor.logoDark} alt={sponsor.name} className={`${className} hidden w-auto dark:block`} />
    </a>
  );
}

function ExternalLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <a href={href} target="_blank" rel="noreferrer" className="nurl-link">
      {children}
    </a>
  );
}

function InternalLink({ href, children }: { href: string; children: ReactNode }) {
  return (
    <Link href={href} className="nurl-link">
      {children}
    </Link>
  );
}

function SectionHeading({ eyebrow, title, children }: { eyebrow: string; title: ReactNode; children?: ReactNode }) {
  return (
    <header className="max-w-3xl">
      <p className="nurl-eyebrow">{eyebrow}</p>
      <h2 className="mt-3 text-3xl font-semibold tracking-tight text-balance sm:text-4xl">{title}</h2>
      {children && <p className="mt-4 text-base leading-relaxed text-pretty text-fd-muted-foreground sm:text-lg">{children}</p>}
    </header>
  );
}

// A terminal-style command block with a title bar and a copy button.
function CommandBlock({ title, note, children, copy, wrap }: { title: ReactNode; note?: ReactNode; children: string; copy?: string; wrap?: boolean }) {
  return (
    <div className="nurl-terminal">
      <div className="flex items-center gap-3 border-b px-4 py-2">
        <span className="flex gap-1.5" aria-hidden>
          <span className="size-2.5 rounded-full bg-fd-foreground/15" />
          <span className="size-2.5 rounded-full bg-fd-foreground/15" />
          <span className="size-2.5 rounded-full bg-fd-foreground/15" />
        </span>
        <span className="text-sm font-medium text-fd-foreground">{title}</span>
        {note && <span className="hidden truncate text-xs text-fd-muted-foreground sm:inline">{note}</span>}
        <span className="ml-auto">
          <CopyButton text={copy ?? children} />
        </span>
      </div>
      <pre className={`px-4 py-3.5 text-sm leading-relaxed ${wrap ? '!whitespace-pre-wrap' : ''}`}><code>{children}</code></pre>
    </div>
  );
}

export default function HomePage() {
  return (
    <main className="nurl-home flex flex-1 flex-col">
      {/* ── Hero ─────────────────────────────────────────────────────────── */}
      <section className="nurl-hero relative isolate overflow-hidden border-b px-6 pt-12 pb-16 sm:pt-16 sm:pb-20">
        <div className="mx-auto grid max-w-6xl grid-cols-1 items-center gap-12 lg:grid-cols-[minmax(0,1.25fr)_minmax(0,1fr)] lg:gap-16">
          <div className="min-w-0 text-center lg:text-left">
            <div className="flex flex-wrap items-center justify-center gap-4 lg:justify-start">
              <img src="/graphics/nurlfullc.svg" alt="NURL" className="h-10 w-auto sm:h-12" />
              <Pill href={`${repoUrl}/blob/${gitConfig.branch}/CHANGELOG.md`}>{nurlVersion}</Pill>
            </div>
            <h1 className="mt-8 text-4xl font-semibold tracking-tight text-balance sm:text-5xl xl:text-6xl">
              {headline[0]} <span className="text-fd-primary">{headline[1]}</span>
            </h1>
            <p className="mx-auto mt-6 max-w-xl text-lg leading-relaxed text-pretty text-fd-muted-foreground lg:mx-0">
              {pitch}
            </p>
            <div className="mx-auto mt-8 max-w-xl text-left lg:mx-0">
              <CommandBlock title="Paste this to your AI" note="Claude Code, Cursor or any coding agent" copy={starterPrompt} wrap>{starterPrompt}</CommandBlock>
            </div>
            <div className="mt-6 flex w-full flex-wrap justify-center gap-3 lg:justify-start">
              <a href="https://play.nurl-lang.org" target="_blank" rel="noreferrer" className="nurl-btn nurl-btn-primary">
                Try it in the browser <ArrowUpRight className="size-4" />
              </a>
              <Link href="/docs" className="nurl-btn nurl-btn-secondary">
                Read the docs <ArrowRight className="size-4" />
              </Link>
            </div>
          </div>
          <figure id="film" className="mx-auto w-full max-w-[21rem] scroll-mt-20">
            <video controls playsInline preload="none" poster="/film/prove-it.jpg" className="aspect-[9/16] w-full rounded-3xl border bg-black shadow-2xl" aria-label="Prove it: a 77-second film about NURL, with an English narrator and burned-in captions">
              <source src="/film/prove-it.mp4" type="video/mp4" />
              <track kind="captions" src="/film/prove-it.vtt" srcLang="en" label="English" />
            </video>
            <figcaption className="mt-4 text-center text-sm text-fd-muted-foreground">
              {filmCredit} <ExternalLink href={`${repoUrl}/tree/${gitConfig.branch}/examples/film`}>Its source →</ExternalLink>
            </figcaption>
          </figure>
        </div>
      </section>

      {/* ── What happens to a mistake ────────────────────────────────────── */}
      <section id="how" className="nurl-section">
        <SectionHeading eyebrow="How it works" title="It refuses, it explains, it proves">
          An agent writes more code than anyone reads. NURL moves the checking into the compiler, and what the compiler found out into a document you can read.
        </SectionHeading>
        <div className="mt-10 grid grid-cols-1 gap-4 lg:grid-cols-3">
          {steps.map(({ title, description, file, text }) => (
            <article key={title} className="nurl-card flex min-w-0 flex-col">
              <h3 className="text-lg font-semibold">{title}</h3>
              <p className="mt-2 text-sm leading-relaxed text-fd-muted-foreground">{description}</p>
              <p className="mt-5 text-xs font-medium text-fd-muted-foreground">{file}</p>
              <pre className="mt-1 grow overflow-x-auto rounded-md bg-fd-muted px-3 py-2.5 text-xs leading-relaxed whitespace-pre-wrap"><code>{text}</code></pre>
            </article>
          ))}
        </div>
      </section>

      {/* ── In numbers ───────────────────────────────────────────────────── */}
      <section id="facts" className="nurl-band text-center">
        <div className="mx-auto flex max-w-4xl flex-col items-center">
          <p className="max-w-2xl text-base leading-relaxed text-pretty text-fd-muted-foreground sm:text-lg">{tagline}</p>
          <div className="mt-8 w-full max-w-3xl overflow-hidden rounded-2xl border bg-fd-card/80 shadow-sm backdrop-blur">
            <div className="grid grid-cols-2 text-center sm:grid-cols-5">
              {releaseFacts.map(([value, label], index) => (
                <div key={label} className={`min-w-0 px-2 py-4 sm:px-3 ${index === releaseFacts.length - 1 ? 'col-span-2 sm:col-span-1' : ''} nurl-fact`}>
                  <strong className="block text-xl leading-tight font-semibold text-fd-foreground tabular-nums">{value}</strong>
                  <span className="mt-1 block break-words text-xs leading-tight text-fd-muted-foreground">{label}</span>
                </div>
              ))}
            </div>
            <div className="border-t">
              <Link href="/docs/formal-verification" className="flex items-center justify-center gap-1.5 px-3 pt-3 text-xs font-medium tracking-wide text-fd-muted-foreground uppercase transition-colors hover:text-fd-primary">
                <FileCheck2 className="size-3.5 shrink-0 text-fd-primary" />
                Formal proof · Lean 4
              </Link>
              <div className="grid grid-cols-3 text-center">
                {formalFacts.map(([value, label]) => (
                  <div key={label} className="min-w-0 px-2 py-3 sm:px-3 nurl-proof-fact">
                    <strong className="block text-xl leading-tight font-semibold text-fd-foreground tabular-nums">{value}</strong>
                    <span className="mt-1 block break-words text-xs leading-tight text-fd-muted-foreground">{label}</span>
                  </div>
                ))}
              </div>
              <p className="px-3 pb-3 text-xs text-fd-muted-foreground">No <code>sorry</code>, standard axioms only — the Lean kernel re-checks every declaration in CI.</p>
            </div>
          </div>
          <div className="mt-8 flex flex-wrap items-center justify-center gap-3 text-sm text-fd-muted-foreground">
            <span>Contributors</span>
            {contributors.map(({ name, login }) => (
              <a key={login} href={`https://github.com/${login}`} target="_blank" rel="noreferrer" className="flex items-center gap-2 font-medium text-fd-foreground hover:text-fd-primary">
                <img src={`https://github.com/${login}.png?size=80`} alt="" className="size-8 rounded-full border" />
                {name}
              </a>
            ))}
            <ExternalLink href={`${repoUrl}/blob/${gitConfig.branch}/CONTRIBUTING.md`}>Join them →</ExternalLink>
          </div>
          <div className="mt-5 flex flex-wrap items-center justify-center gap-3 text-sm text-fd-muted-foreground">
            <span>Sponsored by</span>
            {sponsors.map((sponsor) => <SponsorLogo key={sponsor.name} sponsor={sponsor} className="h-6" />)}
          </div>
        </div>
      </section>

      {/* ── Why ──────────────────────────────────────────────────────────── */}
      <section id="why" className="nurl-section">
        <SectionHeading eyebrow="Why NURL" title="Built for generated code">
          Every operator has a fixed number of operands, so there is no precedence to get wrong, and the compiler’s messages say what to write instead.
        </SectionHeading>
        <div className="mt-10 grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          {features.map(({ icon: Icon, title, description }) => (
            <article key={title} className="nurl-card">
              <span className="nurl-icon"><Icon className="size-5" /></span>
              <h3 className="mt-4 font-semibold">{title}</h3>
              <p className="mt-2 text-sm leading-relaxed text-fd-muted-foreground">{description}</p>
            </article>
          ))}
        </div>
      </section>

      {/* ── Certificates ─────────────────────────────────────────────────── */}
      <section id="certify" className="nurl-band">
        <div className="mx-auto grid max-w-6xl grid-cols-1 gap-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.1fr)] lg:items-start">
          <div>
            <SectionHeading eyebrow="Proof-carrying programs" title="A binary, and its Lean 4 certificate">
              The compiler can hand you a proof along with the program. <code>nurl --certify</code> builds it as usual, then writes a certificate: Lean 4 theorems about <em>this</em> program’s term in NURL’s memory model, checked by the Lean kernel.
            </SectionHeading>
            <div className="mt-8">
              <CommandBlock title="Certify and verify" copy={'nurl --certify prog.nu prog\nnurl verify prog.cert --binary prog'}>{certifyCommands}</CommandBlock>
            </div>
            <p className="mt-5 text-sm leading-relaxed text-fd-muted-foreground">
              <code>nurl verify</code> checks a certificate again without the compiler, and every assumption a claim rests on — the translation from the compiler’s core IR, LLVM and the linker, the capability table — is a row of its trust ledger. A program the translation does not cover is reported as unsupported, never as proved.
            </p>
            <div className="mt-5 flex flex-wrap gap-x-5 gap-y-2 text-sm">
              <InternalLink href="/docs/formal-verification">Formal verification →</InternalLink>
              <ExternalLink href={`${repoUrl}/blob/main/docs/dev/CERTIFICATE.md`}>Certificate format →</ExternalLink>
              <ExternalLink href={`${repoUrl}/blob/main/formal/CLAIM.md`}>The claim →</ExternalLink>
            </div>
          </div>
          <div className="grid gap-4 sm:grid-cols-2">
            {certifyClaims.map(({ id, title, description }) => (
              <article key={id} className="nurl-card">
                <code className="nurl-claim-id">{id}</code>
                <h3 className="mt-3 font-semibold">{title}</h3>
                <p className="mt-2 text-sm leading-relaxed text-fd-muted-foreground">{description}</p>
              </article>
            ))}
          </div>
        </div>
      </section>

      {/* ── Syntax ───────────────────────────────────────────────────────── */}
      <section id="syntax" className="nurl-section">
        <SectionHeading eyebrow="Syntax" title="Prefix notation, end to end">
          NURL uses <code>OP ARG1 ARG2 …</code>. There is no operator precedence or infix syntax.
        </SectionHeading>
        <div className="mt-10 grid gap-4 lg:grid-cols-2">
          <article className="nurl-code-card">
            <p className="border-b px-4 py-2.5 text-sm font-medium">Add two integers</p>
            <pre className="p-4 text-sm leading-relaxed"><code>{addExample}</code></pre>
          </article>
          <article className="nurl-code-card">
            <p className="border-b px-4 py-2.5 text-sm font-medium">FizzBuzz</p>
            <pre className="p-4 text-sm leading-relaxed"><code>{fizzBuzzExample}</code></pre>
          </article>
        </div>
        <p className="mt-6 text-sm text-fd-muted-foreground">See the <InternalLink href="/docs/cheat-sheet">cheat sheet</InternalLink> for the whole syntax: generics, traits, pattern matching, errors, and channels.</p>
      </section>

      {/* ── Get started ──────────────────────────────────────────────────── */}
      <section id="start" className="nurl-band">
        <div className="mx-auto max-w-6xl">
          <SectionHeading eyebrow="Get started" title="Install in one command">
            Prebuilt toolchains bring <code>nurl</code>, <code>nurlc</code>, <code>nurlpkg</code>, <code>nurlfmt</code>, and the standard library — no system compiler needed on Linux or Windows.
          </SectionHeading>
          <div className="mt-10 grid grid-cols-1 gap-4 md:grid-cols-2">
            {installCommands.map(({ os, note, command }) => (
              <div key={os}>
                <CommandBlock title={os} note={note}>{command}</CommandBlock>
                <p className="mt-2 px-1 text-xs text-fd-muted-foreground sm:hidden">{note}</p>
              </div>
            ))}
          </div>
          <p className="mt-4 text-sm text-fd-muted-foreground">
            macOS has no prebuilt archive: build from source. Versions, paths, and uninstalling are in the <InternalLink href="/docs/install">install guide</InternalLink>.
          </p>
          <div className="mt-10 grid gap-4 md:grid-cols-3">
            <article className="nurl-card">
              <span className="nurl-icon"><Rocket className="size-5" /></span>
              <h3 className="mt-4 font-semibold">Try it in the browser</h3>
              <p className="mt-2 text-sm text-fd-muted-foreground">Write, build, and run NURL in your browser — no install.</p>
              <p className="mt-3 text-sm"><ExternalLink href="https://play.nurl-lang.org">Open the Playground →</ExternalLink></p>
            </article>
            <article className="nurl-card">
              <span className="nurl-icon"><Code2 className="size-5" /></span>
              <h3 className="mt-4 font-semibold">Build from source</h3>
              <p className="mt-3 text-xs font-medium text-fd-muted-foreground">Linux, macOS, FreeBSD</p>
              <pre className="mt-1 rounded-md bg-fd-muted px-3 py-2 text-xs"><code>{buildFromSource.linux}</code></pre>
              <p className="mt-3 text-xs font-medium text-fd-muted-foreground">Windows (PowerShell)</p>
              <pre className="mt-1 rounded-md bg-fd-muted px-3 py-2 text-xs"><code>{buildFromSource.windows}</code></pre>
              <p className="mt-3 text-sm"><ExternalLink href={repoUrl}>View the repository →</ExternalLink></p>
            </article>
            <article className="nurl-card">
              <span className="nurl-icon"><GitBranch className="size-5" /></span>
              <h3 className="mt-4 font-semibold">Editor support</h3>
              <p className="mt-2 text-sm text-fd-muted-foreground">The VS Code extension also works in Cursor and Windsurf, with diagnostics, completion, and formatting.</p>
              <p className="mt-3 text-sm"><InternalLink href="/docs/editor-and-tooling">Editor guide →</InternalLink></p>
            </article>
          </div>
        </div>
      </section>

      {/* ── Benchmarks ───────────────────────────────────────────────────── */}
      <section id="bench" className="nurl-section">
        <SectionHeading eyebrow="Benchmarks" title="Measured runtime performance">
          {benchmarkStats.benchmarks} verified benchmarks compare NURL with C, Rust, Node, and Python. Each implementation must produce the same output before timing.
        </SectionHeading>
        <div className="mt-8 flex flex-wrap items-center gap-x-5 gap-y-2 rounded-xl border bg-fd-card px-4 py-3 text-sm text-fd-muted-foreground">
          <span>{benchmarkStats.languages} languages</span>
          <span>{benchmarkStats.host}</span>
          <span>Measured {benchmarkStats.generated}</span>
          <ExternalLink href={`${repoUrl}/tree/main/bench`}>Benchmark sources →</ExternalLink>
          {benchmarkStats.runUrl && <ExternalLink href={benchmarkStats.runUrl}>CI run →</ExternalLink>}
        </div>
        <div className="mt-4 overflow-x-auto rounded-xl border bg-fd-card">
          <table className="w-full min-w-[640px] text-left text-sm">
            <caption className="sr-only">Benchmark runtime in milliseconds; lower is better.</caption>
            <thead className="border-b bg-fd-muted/60 text-xs text-fd-muted-foreground">
              <tr>
                <th scope="col" className="px-4 py-3 font-medium">Benchmark</th>
                {benchmarkStats.columns.map((label, index) => (
                  <th key={label} scope="col" className={`px-3 py-3 text-center font-medium ${index === 0 ? 'text-fd-primary' : ''}`}>{label}</th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y">
              {benchmarkStats.rows.map((row) => (
                <tr key={row.name} className="transition-colors hover:bg-fd-muted/40">
                  <td className="px-4 py-3"><code className="font-medium">{row.name}</code><span className="mt-1 block text-xs text-fd-muted-foreground">{row.blurb}</span></td>
                  {row.values.map((value, index) => {
                    const isNurl = index === 0;
                    const nurlWin = isNurl && row.nurlWins;
                    return <td key={benchmarkStats.columns[index]} className={`px-3 py-3 text-center tabular-nums ${nurlWin ? 'bg-fd-primary/10 font-semibold text-fd-primary' : isNurl ? 'font-medium' : ''}`}>{value}</td>;
                  })}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="mt-3 text-xs text-fd-muted-foreground">Median wall-clock time for the full process. Lower is better. NURL is highlighted only when its displayed time is lower than every other displayed time.</p>
      </section>

      {/* ── Targets ──────────────────────────────────────────────────────── */}
      <section id="targets" className="nurl-band">
        <div className="mx-auto max-w-6xl">
          <SectionHeading eyebrow="Targets" title="One LLVM pipeline across targets">
            The compiler emits target-agnostic LLVM IR for desktop, server, browser, unikernel, and embedded targets.
          </SectionHeading>
          <div className="mt-10 flex flex-wrap gap-2.5">
            {targetFacts.targets.map((target) => (
              <span key={target} className="rounded-full border bg-fd-card px-4 py-2 text-sm font-medium">{target}</span>
            ))}
          </div>
          <div className="mt-10 grid gap-6 text-sm leading-relaxed text-fd-muted-foreground md:grid-cols-3">
            <p><strong className="block text-fd-foreground">Embedded hardware</strong> A static RISC-V Linux binary runs on boards such as the Milk-V Duo, and the ESP32 library drives GPIO and the serial port through memory-mapped registers.</p>
            <p><strong className="block text-fd-foreground">Browser builds</strong> The playground compiles to wasm32-wasi, runs the program in your tab, and cross-compiles native binaries for download.</p>
            <p><strong className="block text-fd-foreground">Bootable programs</strong> The unikernel path links NURL programs without a host OS for x64, ARM64, and RISC-V targets.</p>
          </div>
        </div>
      </section>

      {/* ── Standard library ─────────────────────────────────────────────── */}
      <section id="stdlib" className="nurl-section">
        <SectionHeading eyebrow="Standard library" title={<>{releaseFacts[2][0]} modules, included with the toolchain</>}>
          The standard library is plain NURL source: core types, general-purpose modules, and higher-level ones such as HTTP and data formats.
        </SectionHeading>
        <div className="mt-10 grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          {[
            ['Network', 'TCP, UDP, Post-Quantum TLS 1.3, QUIC, HTTP/1.1, HTTP/2, HTTP/3, WebSocket, MQTT, SMTP, and peer-to-peer networking.'],
            ['Data', 'JSON, Protobuf, Zstandard, TOML, YAML, XML, MessagePack, CBOR, CSV, and SQLite.'],
            ['Concurrency', 'Threads, mutexes, channels, atomics, and a stackful M:N async runtime.'],
            ['Core', 'Collections, arbitrary-precision numbers, regex, crypto, compression, UUIDs, paths, and processes.'],
            ['AI and MCP', 'An Anthropic API client, and MCP clients and servers.'],
            ['Tooling', 'A benchmark harness, structured logging, tracing, a documentation generator, and a simulated network for tests.'],
          ].map(([title, description]) => (
            <article key={title} className="nurl-card">
              <h3 className="font-semibold">{title}</h3>
              <p className="mt-2 text-sm leading-relaxed text-fd-muted-foreground">{description}</p>
            </article>
          ))}
        </div>
        <p className="mt-6 text-sm"><InternalLink href="/docs/standard-library">Browse the standard library →</InternalLink></p>
      </section>

      {/* ── Packages ─────────────────────────────────────────────────────── */}
      <section id="packages" className="nurl-band">
        <div className="mx-auto max-w-6xl">
          <SectionHeading eyebrow="Packages" title="Packages from the registry">
            The registry supports semver ranges, reproducible lockfiles, and signed tarballs verified by <code>nurlpkg</code> before unpacking.
          </SectionHeading>
          <div className="mt-10 grid grid-cols-1 gap-4 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
            <div className="flex flex-col gap-4">
              <CommandBlock title={<span className="inline-flex items-center gap-2"><Package className="size-4 text-fd-primary" />nurlpkg</span>} copy="nurlpkg install nq">{`nurlpkg search whisper
nurlpkg install nq
nurlpkg add tensor
nurlpkg publish`}</CommandBlock>
              <p className="text-sm"><ExternalLink href={registryUrl}>Browse the registry →</ExternalLink></p>
            </div>
            <div className="grid grid-cols-1 gap-3 sm:grid-cols-2 xl:grid-cols-3">
              {packages.map(({ name, blurb }) => (
                <a key={name} href={packageUrl(name)} target="_blank" rel="noreferrer" className="nurl-card nurl-card-link group !p-4">
                  <span className="flex items-center justify-between gap-2">
                    <code className="font-mono text-sm font-semibold text-fd-foreground group-hover:text-fd-primary">{name}</code>
                    <ArrowUpRight className="size-4 shrink-0 text-fd-muted-foreground transition-transform group-hover:-translate-y-0.5 group-hover:translate-x-0.5 group-hover:text-fd-primary" />
                  </span>
                  <span className="mt-1.5 block text-xs leading-snug text-fd-muted-foreground">{blurb}</span>
                </a>
              ))}
            </div>
          </div>
        </div>
      </section>

      {/* ── Projects ─────────────────────────────────────────────────────── */}
      <section id="projects" className="nurl-section">
        <SectionHeading eyebrow="Projects" title="Built with NURL" />
        <div className="mt-10 grid grid-cols-1 gap-4 md:grid-cols-2">
          {projects.map(({ title, description, href }) => (
            <a key={title} href={href} target="_blank" rel="noreferrer" className="nurl-card nurl-card-link group">
              <span className="flex items-center justify-between gap-2">
                <h3 className="font-semibold group-hover:text-fd-primary">{title}</h3>
                <ArrowUpRight className="size-4 shrink-0 text-fd-muted-foreground transition-transform group-hover:-translate-y-0.5 group-hover:translate-x-0.5 group-hover:text-fd-primary" />
              </span>
              <p className="mt-2 text-sm leading-relaxed text-fd-muted-foreground">{description}</p>
            </a>
          ))}
        </div>
      </section>

      {/* ── MCP ──────────────────────────────────────────────────────────── */}
      <section id="mcp" className="nurl-band">
        <div className="mx-auto grid max-w-6xl grid-cols-1 gap-8 lg:grid-cols-2 lg:items-center">
          <SectionHeading eyebrow="MCP server" title="NURL tools for agents">
            Connect an MCP client to build, run, and cross-compile NURL without a local toolchain.
          </SectionHeading>
          <div>
            <CommandBlock title={<span className="inline-flex items-center gap-2"><Terminal className="size-4 text-fd-primary" />Claude Code</span>}>claude mcp add --transport http nurl https://play.nurl-lang.org/mcp</CommandBlock>
            <p className="mt-4 text-sm"><InternalLink href="/docs/playground-ai">Read the MCP setup guide →</InternalLink></p>
          </div>
        </div>
      </section>

      {/* ── References ───────────────────────────────────────────────────── */}
      <section id="resources" className="nurl-section">
        <SectionHeading eyebrow="References" title="Source, specification, and release history" />
        <div className="mt-10 grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          <article className="nurl-card"><h3 className="font-semibold">Documentation</h3><p className="mt-2 text-sm text-fd-muted-foreground">Guides for installing, writing, and running NURL.</p><p className="mt-3 text-sm"><InternalLink href="/docs">Read the docs →</InternalLink></p></article>
          <article className="nurl-card"><h3 className="font-semibold">README</h3><p className="mt-2 text-sm text-fd-muted-foreground">A repository overview of the language, runtime, and build pipeline.</p><p className="mt-3 text-sm"><ExternalLink href={`${repoUrl}#readme`}>Open README →</ExternalLink></p></article>
          <article className="nurl-card"><h3 className="font-semibold">Formal grammar</h3><p className="mt-2 text-sm text-fd-muted-foreground">The grammar in EBNF.</p><p className="mt-3 text-sm"><ExternalLink href={`${repoUrl}/tree/main/spec`}>Open grammar →</ExternalLink></p></article>
          <article className="nurl-card"><h3 className="font-semibold">Formal proof (Lean 4)</h3><p className="mt-2 text-sm text-fd-muted-foreground">A Lean 4 proof that NURL’s ownership rules are sound: no memory error, no leak, no data race in a program the rules accept. It also holds the verified checker behind program certificates.</p><p className="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-sm"><InternalLink href="/docs/formal-verification">Interactive explorer →</InternalLink><ExternalLink href={`${repoUrl}/tree/main/formal`}>GitHub source →</ExternalLink></p></article>
          <article className="nurl-card"><h3 className="font-semibold">Changelog</h3><p className="mt-2 text-sm text-fd-muted-foreground">A release-by-release record of changes.</p><p className="mt-3 text-sm"><ExternalLink href={`${repoUrl}/blob/main/CHANGELOG.md`}>Read changelog →</ExternalLink></p></article>
          <article className="nurl-card"><h3 className="font-semibold">Roadmap</h3><p className="mt-2 text-sm text-fd-muted-foreground">The open work.</p><p className="mt-3 text-sm"><ExternalLink href={`${repoUrl}/blob/main/ROADMAP.md`}>Read roadmap →</ExternalLink></p></article>
        </div>
      </section>

      {/* ── Sponsors ─────────────────────────────────────────────────────── */}
      <section id="sponsors" className="nurl-band text-center">
        <div className="mx-auto max-w-6xl">
          <p className="nurl-eyebrow justify-center">Sponsors</p>
          <h2 className="mt-3 text-3xl font-semibold tracking-tight sm:text-4xl">Supported by</h2>
          <p className="mx-auto mt-4 max-w-2xl text-fd-muted-foreground">NURL is open source. Thank you to the sponsors who support its development.</p>
          <div className="mt-10 flex flex-wrap items-center justify-center gap-10">
            {sponsors.map((sponsor) => <SponsorLogo key={sponsor.name} sponsor={sponsor} className="h-12 sm:h-14" />)}
          </div>
        </div>
      </section>

      <footer className="border-t px-6 py-10 text-center text-sm text-fd-muted-foreground">
        <img src="/graphics/nurlfullc.svg" alt="NURL" className="mx-auto mb-6 h-7 w-auto opacity-80" />
        <div className="flex flex-wrap justify-center gap-x-5 gap-y-2">
          <Link href="/docs" className="hover:text-fd-foreground">Documentation</Link>
          <a href={repoUrl} target="_blank" rel="noreferrer" className="hover:text-fd-foreground">GitHub</a>
          <a href="https://play.nurl-lang.org" target="_blank" rel="noreferrer" className="hover:text-fd-foreground">Playground</a>
          <a href={registryUrl} target="_blank" rel="noreferrer" className="hover:text-fd-foreground">Package registry</a>
          <a href={`${repoUrl}/blob/main/CHANGELOG.md`} target="_blank" rel="noreferrer" className="hover:text-fd-foreground">Changelog</a>
          <a href={`${repoUrl}/blob/main/ROADMAP.md`} target="_blank" rel="noreferrer" className="hover:text-fd-foreground">Roadmap</a>
        </div>
        <p className="mt-4">Dual-licensed MIT / Apache-2.0</p>
      </footer>
    </main>
  );
}
