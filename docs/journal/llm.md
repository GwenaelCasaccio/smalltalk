# Language model client (package Llm)

A generic client for a language model behind a local command (the Claude CLI), `st/kernel/89-llm.st`. It was written as step 5 (#744) of the Apprendre epic (#753) and extracted into its own PR, so that Apprendre (#754) and City Hall (#738, adviser dialogue #728) both use it. User decision (2027-01-02): the Claude CLI is the model, and offline the applications run from a cache of generated content.

## Client, cache, offline mode and journal (2027-01-02)

What was there first:
- Master and the City Hall branch have no language model client.
- The kernel has what one needs: `Job` runs a program without blocking the VM, with separate
  standard output and error, `wait:` with a timeout, and `kill`. `Json` is a bounded JSON parser
  and printer. `Sha256` and `ObjectDB` are there too.
So `LlmClient` is a generic module, `st/kernel/89-llm.st`, package *Llm* (requires *Noyau*, *Types*,
*Système*, *Base objet*). City Hall's adviser dialogue (#728) can use it.

Design:
- The Claude CLI is called as `claude -p --output-format json --max-turns 1 --tools ""
  --strict-mcp-config --no-session-persistence`, with `--model` and `--system-prompt` when the
  request has them.
  - Its JSON answer gives `result` and `total_cost_usd`; `is_error` is refused.
  - The prompt goes on standard input: other users of the machine can read the command line.
  - The model name cannot start with `-`, and only letters, digits, `-`, `.` and `_` are allowed.
- Bounds:
  - prompt: 200,000 characters;
  - answer: 1 to 100,000 characters (cut);
  - read: 1 MB by default, at most 16 MB;
  - timeout: 120 s by default, at most one hour.
  The program is killed (`Job>>kill`) on any failure, in an `ensure:`.
- Cache:
  - by the SHA-256 of the canonical JSON of the request;
  - in memory, at most 500 entries with the oldest forgotten first, or in an ObjectDB under `#llmCache`;
  - `forget:` drops an answer found wrong, so asking again reaches the model.
- Offline mode (user decision: offline works from this cache plus the parametric exercises): only
  the cache answers, and `LlmOffline` otherwise.
- The journal is bounded: 1,000 entries, texts cut to 2,000 characters.
- `LlmReplay` is the fake command: recorded answers in turn, and the requests it received.

Tests (the fake programs of MemFs: cat, sleep, warn, and a missing one; `LlmReplay`):
- `tests/sunit/llm.st`, 27 tests:
  - text and JSON answers;
  - the prompt is never in the arguments;
  - JSON errors;
  - the cache in memory (the oldest forgotten) and in an ObjectDB reopened;
  - the answer bound;
  - a timeout kills the program;
  - the read bound;
  - a failing program, with the first line of its errors;
  - a missing program;
  - the journal (cut, bounded);
  - the replay, offline mode, `forget:`;
  - ten bad requests.
