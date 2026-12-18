# `ncode` — a coding agent for the terminal, on any OpenAI-compatible API

`ncode` lets a language model work in your project: it reads, searches,
writes and edits files, runs commands and scripts, and calls the tools of
any MCP server you give it. It talks to the model through the OpenAI Chat
Completions wire format, so it runs on OpenAI and on every server that copies
it — [nurllama](../nurllama), llama.cpp's server, vLLM, Ollama (`/v1`),
LM Studio, OpenRouter, … — with whatever model you choose. Linux, macOS and
Windows.

It is small on purpose: one binary, written in NURL, no runtime to install.

```sh
nurlpkg install ncode            # → ~/.nurl/bin/ncode

ncode                            # the first time it asks what to use (see Setup), then talks with you
ncode -p "the tests in tests/ fail since the last commit; find out why and fix it"
git diff | ncode -p "review this change"          # piped input goes with the task
```

## Setup

`ncode --wizard` sets ncode up question by question, the way
`nurllama start` does: the server (OpenAI, Ollama, llama.cpp or nurllama,
LM Studio, or any API root), the environment variable that holds the key,
the model (picked from the list the server gives), whether tools ask
before they write or run, whether the model's reasoning is shown, and how
long a command may run. Each question offers the value in force now —
from the config files, the variables and the flags — and Enter keeps it,
so running it again changes only what you answer. The answers are saved
to your config file (below), whose other keys, such as `mcpServers`, are
kept; the session then starts with them. The first time ncode runs on a
terminal with no model set, the wizard starts by itself.

## Where the model is

| Setting | Flag | Environment | Config file key |
|---|---|---|---|
| API root | `--base-url URL` | `NCODE_BASE_URL` | `base_url` |
| Model | `-m`, `--model NAME` | `NCODE_MODEL` | `model` |
| Variable holding the API key | `--api-key-env VAR` | `NCODE_API_KEY_ENV` | `api_key_env` |

The key itself never goes in a file or on the command line: ncode reads it from
the environment variable you name (by default `NCODE_API_KEY`, then
`OPENAI_API_KEY`; none at all for a local server that needs none). For example,
against a nurllama server:

```sh
ncode --base-url https://nurllama.example.com/v1 --api-key-env NURLLAMA_API_TOKEN -m qwen3-14b
```

`ncode --list-models` shows what the server offers.

### Config files

Settings are read in this order, each overriding the one before: the user's
config file, the project's `.ncode.json`, the `NCODE_*` variables, then the
flags. The user's file is `~/.config/ncode/config.json` on Linux and macOS
(`$XDG_CONFIG_HOME/ncode/config.json` when that is set) and
`%APPDATA%\ncode\config.json` on Windows.

The project's `.ncode.json` comes with the checkout, so it cannot set
`base_url`, `api_key_env` or `auto_yes`. A repository could otherwise send
your API key to a server of its choosing, or have commands run without asking.
Such a key is reported and ignored. Set them in your own file, with
`NCODE_*`, or with a flag.

```json
{
  "base_url": "https://api.openai.com/v1",
  "model": "gpt-4.1",
  "api_key_env": "OPENAI_API_KEY",
  "max_tokens": 8192,
  "temperature": 0.2,
  "max_turns": 50,
  "command_timeout_ms": 120000,
  "show_thinking": false,
  "auto_yes": false,
  "context_window": 32768,
  "auto_compress": 80,
  "remote_url": "https://nurllama.example.com",
  "remote_key_env": "NURLLAMA_API_TOKEN",
  "save_sessions": true,
  "mcpServers": { }
}
```

## Tools

| Tool | Does |
|---|---|
| `read_file` | a text file with line numbers, or a window of it (`offset`, `limit`); a PNG or JPEG is shown to the model as an image (see Images) |
| `write_file` | creates a file (and its directories) or replaces its content |
| `edit_file` | replaces an exact piece of a file's text (once, or every occurrence) |
| `list_dir` | a directory's entries; subdirectories end with `/` |
| `find_files` | paths matching a glob — `*`, `?`, `[a-z]`, `**` for any depth |
| `search` | lines matching a regular expression, under a file or directory (skips `.git` and other dot-directories, `node_modules`, `target`, `deps`, `__pycache__`, binary files) |
| `run_command` | a command line in the system shell — `/bin/sh` on Linux and macOS, `cmd.exe` on Windows — in a directory of its choosing, killed with what it started (its process group on Linux and macOS, its job on Windows) when it outlives its timeout (default 2 minutes) |

Before `write_file`, `edit_file` or `run_command` acts, ncode shows what it is
about to do and asks. `--yes` (`-y`), or `"auto_yes": true` in a config
file, lets them act without asking. `--dangerously-skip-permissions`
asks for nothing at all: what `--yes` does, and the project's MCP servers
start without being approved (see below) — for a throwaway checkout or a
container, not for a repository you do not trust. It is a flag only; no
config file can set it. When ncode
has no terminal to ask on (stdin is a pipe or a file) and no `--yes`, they are
refused, and the model is told so.

If the project has an `AGENTS.md` (or `NCODE.md`) in the directory ncode starts
in, it is given to the model as the project's instructions.

### The system prompt

ncode's system prompt is a file of yours: on the first start it writes the
built-in one to `system_prompt.md` beside the user's config file
(`~/.config/ncode/system_prompt.md` on Linux and macOS,
`%APPDATA%\ncode\system_prompt.md` on Windows) and says where. Edit it to tune
how ncode works; `{cwd}`, `{os}` and `{shell}` in it become the working
directory, the operating system and the shell `run_command` uses, and the
project's `AGENTS.md` / `NCODE.md` is still added after it. The file is read
whenever a conversation starts, so `/clear` (a new conversation) picks up an edit. An empty file
means the built-in prompt; delete the file to get the built-in of a newer
ncode written out again.

### Leaving

However a session ends — `/exit`, Ctrl-D, Ctrl-C (at the prompt or while the
model answers), the end of a `-p` run, the terminal closed — ncode prints the
command that takes the conversation up again with the same flags:

```
to go on with this conversation: ncode --dangerously-skip-permissions --resume 20261204-192734-04e4
```

It goes to stderr, so the answer of a piped `-p` run stays alone on stdout.
Values are quoted for the shell where they need it (`'…'` on POSIX; `"…"` on
Windows, where a `%` is written for an interactive cmd.exe — the shell ncode
uses there — as `"…"^%"…"`; a value holding a `"` cannot be written safely for
cmd.exe, so then only `ncode --resume ID` is printed, with a note that the
other flags were left out).
The flags carried over are those that say where the model is and how ncode
may act; those of one run only (`-p`, `--image`, `--continue`, `--resume`,
`--remote`) are not. A conversation that was not saved (`--no-save`, nothing
asked yet) gets no line. Stopped in the middle of a turn, ncode keeps what was
asked (it is saved as the request is made); only the unfinished reply is lost.

## MCP servers

ncode starts the MCP servers configured under `mcpServers` — in a config file,
in the project's `.mcp.json` (the same file Claude Code reads), or in a file
named with `--mcp-config FILE` — and offers their tools to the model as
`mcp__<server>__<tool>`:

```json
{
  "mcpServers": {
    "nurl": { "command": "nurl-mcp", "env": { "NURL_HOME": "/opt/nurl" } },
    "fs":   { "command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "."] },
    "docs": { "url": "https://example.com/mcp", "headers": { "Authorization": "Bearer …" } }
  }
}
```

A server is a program ncode starts and talks to over stdin and stdout (the
stdio transport; `env` is added to its environment), or one at a URL (the
Streamable HTTP transport: its session id kept, a reply as JSON or as an
event stream; `headers` go with every request, and a redirect is not
followed). One that does not start or answer is reported, and `/mcp`
lists it as failed. `--no-mcp` starts none from the config files.

`/mcp` lists the servers, with their status and tools. `/mcp add NAME
COMMAND ARGS…` and `/mcp add NAME URL` add one while the session runs:
it is saved to your own config file (`mcpServers` in the config
directory's `ncode/config.json`) and started at once, and its tools are
the model's from the next turn. `/mcp remove NAME` stops one and takes
it out of that file; one a project's file or `--mcp-config` names is
only stopped, for this session. A `/remote` browser has the same in its
*MCP servers…* dialog: there ncode asks first, as before a tool runs
(at the terminal and in the browser), unless tools run unasked
(`--yes`); a no adds nothing.

A tool's name for the model is at most 64 characters, as the API allows. A
name that would be longer, or that two servers would share (server `a` with
tool `b__c`, server `a__b` with tool `c`), is cut and numbered (`…_2`);
`/tools` lists the names in use.

**A project's own servers start only once you approve them.** The servers in
the project's `.mcp.json` or `.ncode.json` are commands a repository brings
with it, so ncode shows each one and asks: yes for this session, always for
this project, or no. "Always" is kept in your config file under
`approved_mcp`, per project directory and with the exact command: if the
command changes, ncode asks again. Without a terminal to ask on, a project
server that is not approved does not start. Servers in your own config file,
and in a file you name with `--config` or `--mcp-config`, are yours and start
without asking.

## Interactive commands

| Command | Does |
|---|---|
| `/help` | lists these |
| `/clear` | starts a new conversation (the one before stays saved: `--sessions`) |
| `/model [NAME]` | shows or changes the model |
| `/models` | the models the server offers |
| `/tools` | the tools the model can use |
| `/mcp [add NAME COMMAND ARGS… \| add NAME URL \| remove NAME]` | the MCP servers; an added one is saved to your config file and started (see MCP servers) |
| `/tokens` | how full the context is (of the model's, when it is known), the tokens of all requests, and how often the conversation was compressed |
| `/compress [FOCUS]` | replaces the conversation with the model's summary of it; `FOCUS` says what the summary should keep most of |
| `/image [PATH]` | attaches a PNG or JPEG to your next message; with no path, lists the ones attached |
| `/remote [off]` | the session in a browser: prints a link; the browser that opens it follows the session and can write to ncode and answer its questions (see below); `off` closes it |
| `/thinking [enable\|disable]` | shows or hides the model's reasoning for the rest of the session (with no argument, says which); `show_thinking` in a config file, or `--show-thinking`, sets where it starts |
| `/exit` | leaves (so does Ctrl-D) |

## The context

A conversation that fills `auto_compress` % (default 80) of the model's
context is compressed before the next request: the model summarizes it
(goals, decisions, files, commands and what they showed, what is left)
and the summary, under the system prompt, replaces it. In the middle of
a task the model is told to carry on from there. `/compress` does it when
you want, and when the server refuses a request as longer than its
context, ncode compresses and asks again. How full the context is counts
what was added since the last reply too (tool results, your next
message), estimated at four bytes a token. A summary request that does
not fit either is sent again smaller: the long messages cut, then less
and less of the oldest turns; the conversation stays as it is until a
summary comes. The summary requests' tokens count in `/tokens`.

The model's context comes from `context_window` in a config file, or from
what the server's `/models` says of the model (`context_length` — which
nurllama gives for its loaded model — `max_model_len` or
`context_window`). Without either, ncode compresses only when the server
refuses. `"auto_compress": 0` turns off compressing as the context
fills; `/compress` and a server's refusal still compress.

## Saved conversations

Each conversation is saved as it goes — after every round of tool calls
and every reply — so one cut short (a closed terminal, a killed process)
is not lost. `--continue` (`-c`) takes up the newest one held in this
directory; `--resume ID` takes up any one, from wherever; `--sessions`
lists this directory's, newest first:

```
$ ncode --sessions
20261204-190425-e751  2026-12-04 19:05  4 msgs  make out/a.txt
ncode --resume ID takes one up again; ncode --continue the newest
```

A conversation taken up again shows its last request and the answer, and
the model has all of it (a compressed one, its summary). Taken up in
another directory, ncode says where it was held: the tools work in the
directory you are in. With `-p`, the one task is the conversation's next
turn. `/clear` starts a new conversation; the one before stays saved.

They are kept in the config directory, under `ncode/sessions/`
(`~/.config/ncode/sessions/` on Linux and macOS, `%APPDATA%\ncode\sessions\`
on Windows): `ID.json`, the messages, and `ID.meta.json`, the directory,
the model, the first request as a title, and the `/remote` session if one
was on. Both are written whole, readable by you only. `--no-save` keeps
one conversation in memory only; `"save_sessions": false` in your config
file saves none (a project's `.ncode.json` cannot set it).

## Images

A model that sees images (a vision model, on a server that takes OpenAI
`image_url` parts — nurllama with the model's mmproj, among others) gets
them from three places:

- `read_file` of a `.png`, `.jpg` or `.jpeg` file that is one: its result
  says so, and the image follows the round's tool results in a user
  message (a tool result cannot hold an image);
- `/image PATH` at the prompt, or `--image FILE` (again for more), which
  attach it to your next message;
- the images a `/remote` browser sends with a message.

Each is sent as a data URL, after a text part that names it
(`[image: NAME]`). An image may be 20 MiB at most.

A server that refuses a request with an image in it as malformed (400,
415 or 422) is taken not to take images: ncode says so, every image in the
conversation is replaced by a note telling the model it was not given that
image's pixels and cannot see it, and the request is sent again. For the
rest of the session no image is sent; `read_file` of one and `/image` say
why. The model is never left to answer as if it had seen an image it was
not given.

## Remote: the session in a browser

`/remote` (or starting with `--remote`) opens the session on a
[nurllama](../nurllama) server and prints a link:

```
› /remote
remote: open this link in your browser to follow this session there and write to it:
  https://nurllama.example.com/?pair=3f9c…
```

The browser that opens it takes the session — it shows under *Remote
sessions* in nurllama's web UI, for that browser only. There you follow
the session as it happens (your turns, the replies as they stream, every
tool call and its output) and write to ncode: what you send is its next
turn, taken as soon as it is free. When a tool wants to write or run
something, the question is asked at the terminal **and** in the browser;
the first answer counts. Files attached in the browser go with the
message (a text file's contents reach the model; an image is fetched
from the server with the session's secret and goes to the model as an
image, see Images). The browser's meter
shows how full the context is. You can keep typing at the terminal: a line
half typed when the browser speaks waits for you at the next prompt.
`/remote off` closes the session.

While ncode works the browser shows what it is doing — waiting for the model,
the model answering, running a call (`running run_command(make)`),
compressing the conversation — and, when the server is the one running the
model, what the model is doing (reading the prompt, n of N tokens, writing).
Its **Stop** ends the turn: ncode makes none of the calls left, says
`(stopped from the browser)` on both sides, and takes the next message. The
request being answered is marked with the session (`X-Ncode-Remote`), so a
nurllama server running it stops it at once; another server's reply is
dropped as it begins.

The server is `remote_url` (config file, `NCODE_REMOTE_URL`,
`--remote-url`); without one, the API root without its `/v1` — so a
nurllama `base_url` needs nothing more. Its bearer token comes from the
variable `remote_key_env` names, by default the API key. A project's
`.ncode.json` can set neither. The link is the only key to the session:
whoever opens it takes it. `remote_url` must be https, or plain http to
this machine (`localhost`, `127.x`, `[::1]`): the token, the session's
secret and the conversation do not cross a network unencrypted, and a
redirect is not followed. When the server cannot be told the session is
closed, `/remote off` says so and tries again the next time.

When the server cannot be reached, ncode says so once and keeps trying;
it says so again when the server answers. At the prompt each such line
takes the place of the one before, and a link that keeps dropping is
reported at most once a minute. Nothing is lost meanwhile: what the
browser should see is sent when the server is back. A session survives
the server's restart (a nurllama that keeps its sessions).

A saved conversation that had `/remote` on takes its session up with it
(`--continue`, `--resume`): the same link, the same browser. After ncode
was killed the session is still open; after it ended, ncode reopens it
(nurllama's `POST /remote/ID/reopen`). A server that no longer has it gets
a new session, and the conversation so far is shown in it.

## Flags

```
-p, --prompt TEXT      run this one task, then exit (so do words after the flags)
    --base-url URL     the API root
-m, --model NAME       the model
    --api-key-env VAR  the environment variable that holds the API key
    --config FILE      a config file to read after the usual ones
    --mcp-config FILE  read MCP servers from this file (as .mcp.json)
    --no-mcp           start no MCP servers
    --max-turns N      model round trips for one request (default 50)
    --max-tokens N     most tokens in one reply
    --temperature X    sampling temperature
-y, --yes              let tools write files and run commands without asking
    --dangerously-skip-permissions
                       ask for nothing: --yes, and the project's MCP servers start unapproved
    --show-thinking    print the model's reasoning as it streams
    --image FILE       attach a PNG or JPEG to the first message (again for more)
    --remote           start with /remote on (see Remote, above)
    --remote-url URL   the nurllama server /remote uses (NCODE_REMOTE_URL)
-c, --continue         take up the newest conversation saved in this directory
    --resume ID        take up a saved conversation (see Saved conversations)
    --sessions         list the conversations saved in this directory, then exit
    --no-save          do not save this conversation
    --list-models      print the models the server offers, then exit
    --wizard           set ncode up question by question and save the answers
```

## The transcript

The model's reasoning, when shown, is printed dim above its answer; when
hidden, a `thinking…` line stands in for it and is wiped once the answer
starts. Each tool call is one line, `● name(what)`, with the main argument
(the command, the path, the pattern; paths under the working directory
relative to it), and its result one line under it: the first line of
output and how many follow (`run_command` shows its exit code only when it
is not 0).

`NO_COLOR` turns colors off; they are off anyway when stdout is not a terminal.

## Testing

`tests/agent_test.sh` runs ncode end to end against `tests/mock_server.nu`, a
scripted OpenAI-compatible server: streamed and whole replies, every built-in
tool, a 503 that is sent again, refused writes, the setup wizard (on a
pseudo-terminal), `/thinking` and real color escapes on a terminal, a tool of an MCP server (`tests/mcp_echo.nu`), an
unreachable server, and the context compressed (when the server refuses
a request as too long, when the model's `context_length` is nearly full,
and by `/compress`, with `/tokens`), and a conversation saved and taken up
again (`--sessions`, `--continue`, `--resume`, `--no-save`), and images
(`read_file` of a PNG, `--image`, and a server that refuses them), and the
system prompt file (made on the first start, an edit reaching the model, an
empty file falling back to the built-in), and leaving (the command printed,
quoted, taking the conversation up again; none under `--no-save`; SIGINT and
SIGTERM in the middle of a turn).
`tests/stop_test.sh` stops a `/remote` turn from the browser while the
model holds the request (what ncode is doing shown first; the reply's calls
not run). `tests/remote_test.sh` runs `/remote` on a
pseudo-terminal against a nurllama relay (built from `../nurllama`, or
`NCODE_TEST_NURLLAMA=…`) with curl as the browser: the link, a message
from the browser, questions answered on either side, the events, an
image the browser sends (fetched with the session's secret only), closing,
and a conversation taken up again with its session (after ncode was
killed, and after it ended).

## Built on

- the [`openai`](../openai) package: the OpenAI-compatible client
- `stdlib/ext/mcp_conn.nu`: an MCP server over stdio or Streamable HTTP
- `stdlib/std/process.nu`: `process_run_shell_ex` (working directory and a
  timeout that kills the process group, or the job on Windows)
