# Smalltalk Assistant

The Assistant is an offline learning companion for the Smalltalk desktop.
Tutorial content is in English, independently of the interface language.

Open **≡ → Tutorials** (Tutoriels) or press **Shift-F1**. F1 still shows keyboard shortcuts.
Contextual help selects the vat, database or browser tutorial when invoked from those tools.
The left pane is the table of contents, grouped by topic; type in its search field (Ctrl-F)
to search both explanations and source code. Alt-Left/Alt-Right navigate reading history.
Use the Navigation menu to toggle a favorite or show only favorites.

The bottom-right list selects the active example. **Ctrl-O** opens it in a real Workspace;
**Ctrl-D** checks it. The Examples menu also provides Browse, Inspect, Debug and specialized
vat/database actions when relevant. Running work is interruptible with Ctrl-C.
Reset closes example-owned tools and resources. A page is marked `+` only after every one of
its examples passes; favorites are marked `*`. Favorites and completed pages are saved as
plain data in `$HOME/.st/tutorial-progress`.

## Examples and sessions

Each `TutorialPage` contains `TutorialExample` objects. An example owns exactly one `source`
string: documentation, Workspace actions and regression tests all use it. Its assertion checks
the result, not a second implementation of the example.

`TutorialSession for: example` prepares a dedicated receiver. `evaluate` runs the example,
`check` also verifies its assertion, and `close` releases resources. Preparation registers
cleanup blocks with `onClose:`; they run once, in reverse order, even after errors.
Closing a session prevents further execution. Reset creates a new session.

Opening a documentation page does not execute examples. Running code is always an explicit
action. A tutorial session is **not a security sandbox**: edited Workspace code has the same
permissions as any other Workspace code. Use local temporary variables in examples and register
any vats, database handles and temporary files for cleanup.

## Real Smalltalk tools

`TutorialTools example: example in: desktop` opens the existing tools:
`workspace`, `browse`, `inspect`, `debug`, `vats`, `browseVat` and `database`.
Workspaces keep the exact example source, have their own session receiver and do not record
tutorial drafts in evaluation history. All normal editing, evaluation and debugging commands
remain available. Closing a tutorial Workspace closes its session.

Inspect, Debug, Check and the specialized vat/database actions execute code explicitly.
Browse only navigates to the documented class and method. `reset` closes tools owned by that
example before releasing its resources; unrelated user windows are not affected.

## Contributing

Register a page in the embedded kernel, with stable page/example IDs, English explanations,
prerequisite page IDs and assertions for every example. Keep the executable source only in its
`TutorialExample`. Browse targets point at real classes and selectors.

The SUnit test `TutorialTest>>testPublishedExamples` runs every published source, including its
preparation and cleanup, under the existing deterministic MemFs harness:

```sh
SUNIT_ONLY=tutorial cargo test --release --test smalltalk smalltalk_suites
```

Never run file-system regression tests with the native `st` command.
