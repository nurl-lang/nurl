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
  "mcpServers": { }
}
```

## Tools

| Tool | Does |
|---|---|
| `read_file` | a text file with line numbers, or a window of it (`offset`, `limit`) |
| `write_file` | creates a file (and its directories) or replaces its content |
| `edit_file` | replaces an exact piece of a file's text (once, or every occurrence) |
| `list_dir` | a directory's entries; subdirectories end with `/` |
| `find_files` | paths matching a glob — `*`, `?`, `[a-z]`, `**` for any depth |
| `search` | lines matching a regular expression, under a file or directory (skips `.git` and other dot-directories, `node_modules`, `target`, `deps`, `__pycache__`, binary files) |
| `run_command` | a command line in the system shell — `/bin/sh` on Linux and macOS, `cmd.exe` on Windows — in a directory of its choosing, killed with what it started (its process group on Linux and macOS, its job on Windows) when it outlives its timeout (default 2 minutes) |

Before `write_file`, `edit_file` or `run_command` acts, ncode shows what it is
about to do and asks. `--yes` (`-y`), or `"auto_yes": true` in a config
file, lets them act without asking. When ncode
has no terminal to ask on (stdin is a pipe or a file) and no `--yes`, they are
refused, and the model is told so.

If the project has an `AGENTS.md` (or `NCODE.md`) in the directory ncode starts
in, it is given to the model as the project's instructions.

## MCP servers

ncode starts the MCP servers configured under `mcpServers` — in a config file,
in the project's `.mcp.json` (the same file Claude Code reads), or in a file
named with `--mcp-config FILE` — and offers their tools to the model as
`mcp__<server>__<tool>`:

```json
{
  "mcpServers": {
    "nurl": { "command": "nurl-mcp" },
    "fs":   { "command": "npx", "args": ["-y", "@modelcontextprotocol/server-filesystem", "."] }
  }
}
```

A server is a program ncode starts and talks to over stdin and stdout (the
stdio transport). One that does not start or answer is reported and left out.
`--no-mcp` starts none. Not yet supported: HTTP servers (`"url"`) and an
`"env"` of the server's own.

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
| `/clear` | starts a new conversation |
| `/model [NAME]` | shows or changes the model |
| `/models` | the models the server offers |
| `/tools` | the tools the model can use |
| `/tokens` | tokens used so far |
| `/exit` | leaves (so does Ctrl-D) |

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
    --show-thinking    print the model's reasoning as it streams
    --list-models      print the models the server offers, then exit
    --wizard           set ncode up question by question and save the answers
```

`NO_COLOR` turns colors off; they are off anyway when stdout is not a terminal.

## Testing

`tests/agent_test.sh` runs ncode end to end against `tests/mock_server.nu`, a
scripted OpenAI-compatible server: streamed and whole replies, every built-in
tool, a 503 that is sent again, refused writes, the setup wizard (on a
pseudo-terminal), a tool of an MCP server (`tests/mcp_echo.nu`), an
unreachable server.

## Built on

- the [`openai`](../openai) package: the OpenAI-compatible client
- `stdlib/ext/mcp_stdio.nu`: MCP over stdio
- `stdlib/std/process.nu`: `process_run_shell_ex` (working directory and a
  timeout that kills the process group, or the job on Windows)
