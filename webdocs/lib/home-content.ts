// The homepage's prose, shared by the HTML page (app/(home)/page.tsx) and
// its Markdown twin (lib/agents.ts → /index.md), so the lists and examples
// an agent reads are the ones a visitor sees.
import { Bot, Code2, Cpu, GitBranch, Rocket, ShieldCheck } from 'lucide-react';
import { registryUrl, repoUrl, siteUrl } from './shared';

export const tagline =
  'A compiled language without a virtual machine, garbage collector, or interpreter — designed as a target for LLM code generation, with a deterministic compiler, native code through LLVM, and an optional Lean 4 certificate of a program’s memory safety.';

// What a shared link to the homepage says; messengers cut a longer text.
export const sharedTitle = 'NURL — a compiled language for generated code';
export const sharedDescription =
  'Native code through LLVM, without a virtual machine or a garbage collector, and an optional Lean 4 certificate of a program’s memory safety.';

// ── The top of the homepage ────────────────────────────────────────
export const headline = ['Don’t read the code.', 'Read the certificate.'] as const;

export const pitch =
  'NURL is a compiled language for code that AI writes. The compiler refuses memory mistakes, says what to write instead, and can hand you a machine-checked certificate of what your program does with memory, and what it never does.';

// What a visitor hands to their agent. It asks for Game of Life because a
// program of that size gets a certificate with every memory claim proved.
export const starterPrompt =
  'Install NURL from nurl-lang.org, read its docs, and build me Game of Life. Then prove it with nurl --certify, and show me the certificate.';

export const filmCredit = 'Every frame, letter and note of this film was computed by NURL programs, and so was the voice.';

// Real output: the first is what `nurl game.nu` prints (cut at the …), the
// last is from the certificate of examples/gameoflife.nu.
export const steps = [
  {
    title: 'It refuses',
    description: 'A program that uses memory it no longer owns does not build. Neither does one with a dangling view or a data race.',
    file: 'game.nu',
    text: `: i saved ( save scores )\n( nurl_println_int ( vec_at [i] scores 0 ) )`,
  },
  {
    title: 'It explains',
    description: 'The message names the place, the cause and the correct form, so an agent can fix it without guessing.',
    file: 'nurl game.nu',
    text: `game.nu:11:5: error: 'scores' is used after it was moved: at line 10 it was handed to 'save', which takes it over. … hand on a copy and keep the original: ( mem_dup scores ).`,
  },
  {
    title: 'It proves',
    description: 'One command writes a certificate that Lean’s kernel checks. Each claim is marked proved, assumed or open.',
    file: 'nurl --certify gameoflife.nu',
    text: `M.safe  proved  It never reads or writes memory it does not own, on any run.\nM.leak  proved  Everything it allocates it has released when it ends.\nN.cap   proved  It never: … read files; … open network connections; … start other programs; …`,
  },
];

export const addExample = `@ add i a i b → i { ^ + a b }

( add 3 4 )     // → 7`;

export const fizzBuzzExample = `: ~ i i 1
~ <= i 100 {
    ? == 0 % i 15 { ( nurl_print \`FizzBuzz\\n\` ) }
    ? == 0 % i 3  { ( nurl_print \`Fizz\\n\` ) }
    ? == 0 % i 5  { ( nurl_print \`Buzz\\n\` ) }
    { ( nurl_println_int i ) }
    = i + i 1
}`;

export const features = [
  {
    icon: Bot,
    title: 'Regular prefix-arity grammar',
    description: 'Every operator has a fixed arity. There is no infix syntax or precedence table.',
  },
  {
    icon: Code2,
    title: 'Local semantics',
    description: 'A token’s meaning depends on a short span of preceding tokens.',
  },
  {
    icon: ShieldCheck,
    title: 'Single-owner memory',
    description: 'Values are released at scope exit. The compiler rejects use after move, dangling views and data races; raw memory needs an unsafe function. The ownership rules are proven sound in Lean 4 (formal/).',
  },
  {
    icon: GitBranch,
    title: 'Deterministic compiler',
    description: 'Bootstrap compiles the compiler twice and requires identical LLVM IR from both runs.',
  },
  {
    icon: Cpu,
    title: 'LLVM-backed',
    description: 'One code generator serves desktops, servers, WebAssembly, RISC-V, and embedded systems.',
  },
  {
    icon: Rocket,
    title: 'Self-hosting',
    description: 'The compiler is written in NURL and builds itself from source.',
  },
];

export const projects = [
  {
    title: 'The compiler itself',
    description: 'A self-hosting compiler that produces identical LLVM IR in two compilation rounds.',
    href: `${repoUrl}/blob/main/compiler/nurlc.nu`,
  },
  {
    title: 'A Game Boy emulator',
    description: 'A Game Boy (DMG) emulator, compiled to WebAssembly for the browser.',
    href: 'https://play.nurl-lang.org/gameboydemo',
  },
  {
    title: 'The playground backend',
    description: 'The server of the playground, the build service, and the MCP endpoint.',
    href: `${repoUrl}/tree/main/nurlapi`,
  },
  {
    title: 'Examples',
    description: 'Examples include Game of Life, HTTP/2, MCP servers, agents, and embedded targets.',
    href: `${repoUrl}/tree/main/examples`,
  },
];

// Spotlight packages on the homepage; each links to its registry page
// (`${registryUrl}/packages/<name>`).
export const packages = [
  { name: 'nurllama', blurb: 'Run language models locally from GGUF files' },
  { name: 'whisper', blurb: 'Speech recognition on the GPU or the CPU' },
  { name: 'onnx', blurb: 'Run ONNX models, GPU-accelerated' },
  { name: 'tensor', blurb: 'The n-dimensional array under the ML stack' },
  { name: 'grad', blurb: 'Reverse-mode automatic differentiation' },
  { name: 'yoloe', blurb: 'Open-vocabulary detection and segmentation' },
  { name: 'nwasm', blurb: 'A WebAssembly runtime in pure NURL' },
  { name: 'image', blurb: 'Image codecs and raster ops, no native libraries' },
  { name: 'nq', blurb: 'A tiny jq-like JSON query tool' },
];

export const packageUrl = (name: string) => `${registryUrl}/packages/${name}`;

// One-line installers, per OS (tools/get-nurl.sh, tools/get-nurl.ps1).
// install.sh covers Linux (x86_64, arm64) and FreeBSD (x86_64); there is no
// macOS archive yet, so macOS builds from source.
export const installCommands = [
  {
    os: 'Linux',
    note: 'x86_64 and arm64 · FreeBSD x86_64 too',
    shell: 'sh',
    command: `curl -fsSL ${siteUrl}/install.sh | sh`,
  },
  {
    os: 'Windows',
    note: 'x86_64 · PowerShell',
    shell: 'PowerShell',
    command: `irm ${siteUrl}/install.ps1 | iex`,
  },
];

export const buildFromSource = {
  linux: `git clone ${repoUrl}\ncd nurl && ./build.sh`,
  windows: `git clone ${repoUrl}\ncd nurl; .\\build.bat`,
};

// Program certificates: `nurl --certify` (docs/dev/CERTIFICATE.md,
// formal/CLAIM.md). Keep the wording to what a certificate states.
export const certifyCommands = `# build prog, then write its certificate to prog.cert/
nurl --certify prog.nu prog
# check the certificate again, no compiler needed
nurl verify prog.cert --binary prog`;

export const certifyLead =
  'NURL’s compiler can hand you a proof along with the binary. `nurl --certify` builds the program as usual, then writes a certificate: Lean 4 theorems about this one program’s term in the memory model of formal/, checked by the Lean kernel. `nurl verify` checks it again, and every assumption it rests on — such as the translation of the program, LLVM and the linker — is a row of its trust ledger.';

export const certifyClaims = [
  {
    id: 'M.safe',
    title: 'Memory safety',
    description: 'No run of the program reads or writes memory it does not own: no use after free, no double free, no dangling view, no out-of-bounds access.',
  },
  {
    id: 'M.leak',
    title: 'No leaks',
    description: 'A run that finishes has released every allocation and every counted block (Arcs, locks, atomics, channels), except what the program’s globals hold.',
  },
  {
    id: 'M.race',
    title: 'No data races',
    description: 'For a threaded program, over every interleaving of its threads on any run in which every thread it spawns starts: no data race. Its memory-safety and leak claims cover the same runs.',
  },
  {
    id: 'N.cap',
    title: 'What it does — and never does',
    description: 'The functions any run can enter, and what they may do outside memory: files, network, processes, environment, clock, randomness. Whatever is not listed, the program does not do.',
  },
];


// Project sponsors, shown on the homepage (hero + sponsor section) and in its
// Markdown twin. Logos are the sponsor's official brand assets, unmodified:
// `logo` for light backgrounds, `logoDark` for dark ones.
export const sponsors = [
  {
    name: 'CodeRabbit',
    href: 'https://www.coderabbit.ai',
    logo: '/graphics/sponsors/coderabbit.svg',
    logoDark: '/graphics/sponsors/coderabbit-white.svg',
  },
];
