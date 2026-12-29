# Smalltalk Assistant

The Assistant is an offline learning companion for the Smalltalk desktop.
Tutorial content is in English, independently of the interface language.

Open **≡ → Tutorials** (Tutoriels) or press **Shift-F1**. F1 still shows keyboard shortcuts.
Contextual help (Shift-F1) opens the page of the active tool: Workspace and Inspector → tools,
Browser and method lists → reflection, Debugger → exceptions, Transcript → streams, shell → shell,
text editor → files, Plans and Agenda → outlines, Recette → testing, Profile → profiler, vats,
vat processes, Isolation, database and containers tools → their pages (a subclass of a tool uses
its page; the table is `TutorialAssistant class>>contextPages`).
The left pane is the table of contents, in reading order: Getting started, Language, Collections,
Tools, Concurrency, Modules, Persistence, Applications, System, and within a topic the order in
which pages were registered. Each page ends with a link to the next one; type in its search field (Ctrl-F)
to search both explanations and source code. Alt-Left/Alt-Right navigate reading history.
Use the Navigation menu to toggle a favorite or show only favorites.

Under each example the page offers **▶ Run**, **Open in Workspace** and **Browse** links:
Run evaluates and checks the example in place and shows its result (`✓ 42`, or `✗` and the error)
under the code, without opening a Workspace. Class names in the explanations (`Array`,
`TutorialCounter`), methods written `Class>>selector` or `Class class>>selector` (`Object>>#new`)
and messages named after their class (`Dictionary copy`, `Set collect:`) are links to the class
browser, positioned on the method that actually answers (found in the superclasses). A single-word
class name at the start of a sentence stays plain text, since it usually reads as an English word.
Prerequisites are links to their pages. Click a link, or press Tab to move to the next link and
Enter to follow it; past the last link, Tab moves to the next pane.

The bottom-right list selects the active example. **Ctrl-O** opens it in a real Workspace;
**Ctrl-D** checks it (like Run). The Examples menu also provides Browse, Inspect, Debug and specialized
vat/database actions when relevant. Running work is interruptible with Ctrl-C.
Reset closes example-owned tools and resources. A page is marked `+` only after every one of
its examples passes; favorites are marked `*`. Favorites and completed pages are saved as
plain data in `$HOME/.st/tutorial-progress` (`/.st/tutorial-progress` on the web).
The native binary and the web image embed all pages and examples; no checkout or documentation
server is needed. Web preferences and progress use the page's existing OPFS persistence.

## Class reference

The **Reference** topic has one page per class (`ReferencePage`, `st/kernel/99-ztutorials6-reference.st`).

- **Written by hand:** what the class is for, its main messages (one sentence each, class side and instance side), and runnable examples like any other page.
- **Computed when the page is shown:** the superclass chain and the messages the class defines but the page does not describe. A page therefore never lists a message that no longer exists.
- **Linking:** every selector links to its method in the Browser.
- **Classes without a written page:** in a Browser on the live system, Shift-F1 opens the page of the selected class. When nobody has written one, it is built from reflection alone (`ReferencePage class>>forClass:`).

To add a page, use
`ReferencePage on: aClass summary: '…' messages: #(#(#selector 'sentence') #(#class #selector 'sentence')) examples: {…}`
and register it with `TutorialLibrary register:`.

`TutorialTest>>testReferenceMessagesExist` fails when a described message is no longer understood by its class.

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

Register a page in the embedded kernel, with stable page/example IDs, English explanations
(class and method references become links by themselves; an explicit link is written
`[text](cls:Class>>selector)`, `[text](meta:Class>>selector)` or `[text](page:id)`),
prerequisite page IDs and assertions for every example. Keep the executable source only in its
`TutorialExample`. Browse targets point at real classes and selectors.

The SUnit test `TutorialTest>>testPublishedExamples:` runs every published source, including its
preparation and cleanup, under the existing deterministic MemFs harness:

```sh
SUNIT_ONLY=tutorial cargo test --release --test smalltalk smalltalk_suites
```

Never run file-system regression tests with the native `st` command.

## Learning paths

| Topic | What you will practice |
|---|---|
| Getting started | Send a message and open its implementation |
| Language basics | Precedence, blocks, local variables, conditions and iteration |
| Numbers | Exact integers and fractions, floats, mixed arithmetic, rounding and integer division |
| Exceptions | Handler order, `ensure:`, `resume:` on warnings, `retry`, choosing handled classes |
| Streams | Building text with `WriteStream`, reading with `peek`/`skip:`, `printString` versus `displayString` |
| Processes | `fork`/`forkAt:`, priorities, semaphores and `SharedQueue` |
| Testing | `TestCase`, `setUp`, fluent expectations, matchers, failure reports, the Recette application |
| Types | Type pragmas, `TypeChecker`, strict `nil` and narrowing, the type tools of the desktop |
| Files | `Fs`, relative paths per process, `FileError` codes, `ls`/`mkdir`/`touch`/`find` |
| Shell | Commands as objects, `==>` pipes, background blocks and clickable results |
| Outlines | Building an outline, querying tasks, workflows, `dslString`, the Plans and Agenda applications |
| Containers | `VmWorld` evaluation, copied values, `WorldError`, remote objects through `root` and `FarRef` |
| Capabilities | Views of lightweight vats, granting and revoking a `Capability`, read-only mirrors |
| Reflection | `respondsTo:`, `perform:`, methods and implementors, `instVarAt:`, `become:` |
| Profiler | `Profiler spyOn:`, exact call counts, the Profile window and callgrind |
| Collections | Choosing a type, the shared protocol, and a dedicated tutorial for every general-purpose collection below |
| Objects | Instance state, methods and cascades with `TutorialCounter` |
| Tools | Real Workspace/Browser/Inspector/Debugger and expected exceptions |
| Vats | Lightweight vats, turns, promises and views |
| Promises | Continuations and broken responses |
| Modules | Private classes, linking, reload and canonical/private persistence boundaries |
| Object database | Commit/read/close, rollback and process-local sessions |
| Applications | Launch `TutorialNotes`, actions, shortcuts and application process ownership |

These forty pages contain seventy-nine executable examples. Regression tests run each example
**twice** in the same session, verify browse targets and check that vats stop and owned database
directories disappear after cleanup. The modules reuse named instances on reruns.

File and shell examples prepare a directory with `session prepareDirectory` (`self at: #directory`);
database examples use `prepareDatabase`, which also sets `#databasePath`. Both create a new directory exclusively below `$HOME/.st/tutorial-data`
(`/.st/tutorial-data` on the web). They
never reuse an existing directory and remove only the directory they created. Inspecting the
database uses a separate reader owned by its real database tool.

### Collection tutorials

Open the **Collections** topic, or search for a class name. Start with **Collections: choosing
a type and the common protocol**, then open the dedicated page for the type you need.
Every dedicated page has two executable examples, an expected-result assertion, a real Browse
target, practical guidance and an exercise to try in a Workspace.

| Collection | What you will practice |
|---|---|
| `Array` | Fixed-size slots, 1-based indexing, shallow copies, slices and missing indexes |
| `ByteArray` | Binary values from 0 to 255, checksums and independent slices |
| `String` | Editing copied text, splitting words, UTF-8 bytes versus code points |
| `Symbol` | Interning names, dictionary keys and converting to editable text |
| `Interval` | Ascending/descending ranges, nonzero steps, empty ranges and materialization |
| `OrderedCollection` | Growing sequences, queues, positional insertion and independent storage |
| `SortedCollection` | Maintained order, duplicates, stable ties and custom sort criteria |
| `Dictionary` | Counting by key, absence versus nil and building an independent table |
| `IdentityDictionary` | Equal but distinct keys, identity hashes and mutable key objects |
| `Set` | Value-based uniqueness, membership, removal and unordered iteration |
| `IdentitySet` | Tracking references rather than equal values |
| `PList` | Prepending, shared tails, taking/dropping and retaining old versions |
| `PVector` | Indexed functional replacement, append and removing the last value |
| `PMap` | Versioned bindings, removal, key-preserving transformation and filtering |
| `PSet` | Versioned membership, union, intersection and difference |
| `PSortedMap` | Ordered keys, inclusive key ranges and reverse traversal |
| `PSortedSet` | Sorted uniqueness, inclusive ranges and derived versions |

These are the general-purpose concrete collections of the kernel, not application-specific
lists or internal storage nodes. The overview covers the abstract protocols `Collection`,
`SequenceableCollection`, `ArrayedCollection` and `PCollection`; do not instantiate those bases.
The pages document this image's actual behavior rather than assuming another Smalltalk dialect:
in particular, `Dictionary copy` shares backing storage, `Set collect:` returns an
`OrderedCollection`, `PList copyWith:` prepends, and ordinary `String` indexing is byte-based.
Persistent collections share structure and retain earlier versions; they do not automatically
save to ObjectDB or freeze the objects stored inside them.

The numbers, exceptions, streams and processes pages are embedded from
`st/kernel/99-ztutorials3-language.st`; testing, types, files, shell and outlines from
`st/kernel/99-ztutorials4-tools.st` (with `TutorialStackTest`, whose tests always pass; it is abstract for discovery, so `test all`
and the Recette application do not list it); containers, capabilities, reflection and profiler from
`st/kernel/99-ztutorials5-system.st` (a container example prepares its own `VmWorld` with
`session prepareWorld`, killed by Reset). The collection pages are embedded from `st/kernel/99-ztutorials2-collections.st`. The existing
published-example test discovers them automatically; there is no separate copy of their sources
in the test suite. Rebuild the native binary or web image after changing embedded tutorials.
