# Files: the file manager and the I/O manager

The **I/O manager** runs long file operations (copy, move, delete, trash, scans, searches, archives) as *jobs* in the background, with progress, pause, cancel, questions on conflicts and errors, and undo. The **Files** application is a file manager built on it. Work log and measurements: [journal/fichiers.md](journal/fichiers.md).

## The Files application

Launcher: **Files** (initial Z). It runs in a light vat with the home folder writable: it sees and changes only what its access covers.

### Browsing

- **Places** on the left: Home, the granted roots (or Computer), bookmarks (Ctrl-D adds the shown folder; GTK bookmarks are read too), and on the host the trash and mounted volumes.
- **Location**: a breadcrumb; Ctrl-L edits the path (Tab completes, Enter goes, Escape leaves).
- **Views**: details, list, icons (Alt-1, Alt-2, Alt-3); sort by name, size or time (View menu; again to reverse); hidden files (Alt-H).
- **Keys**: arrows, Page Up / Down, Home / End, Enter opens, Backspace goes up, Space marks (multi-selection), letters jump by name; Ctrl-Left / Ctrl-Right back and forward, Ctrl-Up up, Ctrl-Home home, Ctrl-N a new window, F5 or Ctrl-R refresh.
- The folder is listed in the background (a huge folder never freezes the window) and listed again when it changes on disk (file system events, or polling) and after the jobs that touch it.

### Operations

Every operation is a job: it shows in the jobs panel (the top bar's ` Jobs ` indicator opens it), asks there when a file exists or an error happens, and can be undone.

| Keys | Menu | What |
|---|---|---|
| Enter | Fichier › Open | a folder opens here; a file opens in an internal tool that claims it (the text editor for text), otherwise in the system's application (`xdg-open`, `open`) |
| F2 | Fichier › Rename… | rename the selected item |
| F7 / Shift-F7 | Fichier › Add folder… / Empty file… | a new folder or an empty file, with a free name proposed |
| Ctrl-I | Fichier › Properties | kind, location, size and contents (counted while the dialog is open; closing it stops the count), dates, owner, permissions (editable in octal), link target |
| Delete | Fichier › Trash | move the selection to the trash |
| Shift-Delete | Fichier › Delete forever… | remove for good, after a confirmation (not undoable) |
| Ctrl-C / Ctrl-X / Ctrl-V | Édition › Copier / Couper / Coller | copy or cut the selection, paste into the shown folder; cut items are dimmed until pasted |
| F3 | View › Panes side by side | a second pane; F5 copies and F6 moves the focused pane's selection into the other pane (with one pane, F5 refreshes) |
| Ctrl-Z | Édition › Undo | undo the last operation of the domain (refused, with the reason, if something changed since) |

- **Clipboard.** Copied paths also go to the system's clipboard as text, one a line. Pasting a list of paths copied by another program (absolute paths or `file://` URIs) copies them. A cut is moved only by a window of the same domain; elsewhere it is pasted as a copy.
- **Drag and drop.** Drag the selection onto a folder of the same view to **move** it there; drop it on another pane, window or application to **copy** it. Files dropped from the host system are copied into the shown folder.

### Kinds and applications

The Kind column and the glyph before each name come from the file's **name**, through the host's shared-mime-info (`globs2`); the listing never reads contents. Properties also looks at the first bytes (shared-mime-info's `magic`) when the name says nothing, and shows the MIME type. Without shared-mime-info (macOS, the web page, a light vat that cannot read `/usr/share`), a small built-in table of common extensions is used.

**Fichier › Launch with…** lists the internal tools that claim the file, then the host's applications for its kind (desktop entries, the default first, as `mimeapps.list` and `mimeinfo.cache` say); the chosen one opens the selection. A host application is started directly (never through a shell), one process a file when its `Exec` line takes one file; one that runs in a terminal, or without a graphical session, is refused with a message.

### Archives

The **Archive** menu works on the selection:

| Menu | What |
|---|---|
| Archive › Extract here | each selected archive (`.zip`, `.tar`, `.tar.gz`/`.tgz`, `.gz`) into a new folder next to it, named after it (a free name when taken); a `.gz` alone gives a file |
| Archive › Compress… | the selection into an archive whose name says the format (`.zip`, `.tar`, `.tar.gz`/`.tgz`; `.gz` for a single file) |

Both are jobs: they show in the jobs panel, can be paused or cancelled (a cancelled or failed job leaves nothing behind) and undone. Archives from elsewhere are treated as hostile: an entry with an absolute name, a `..` segment, a backslash, or that goes through a link, a link pointing out of the folder, a hard link or a device is **not written** (the job lists it among its refusals); an archive with more than 10 000 entries, more than 1 GiB once extracted, or a compression ratio above 200 (a zip bomb) **fails** without leaving anything. Only permission bits are kept (no setuid). Zip64, encrypted and multi-disk zips are refused.

### Search

**Ctrl-F** (Go › Search…) searches under the shown folder: a **name** (a glob when it has `*`, `?` or `[`, otherwise a part of the name), **containing** (text in the files), **match case**. Results stream into the view as they are found, named by their path under the folder; the status line says `N items found (searching…)` until the end. Any navigation, or F5, leaves the search; Ctrl-F proposes the last criteria again. A search is a job (`IoSearchJob`): pause or cancel it in the jobs panel. There is no index: the tree is walked, links are not followed, a binary file (a NUL in its first 64 KiB) is not searched for text, and at most 10 000 results are kept.

### The trash

The **Trash** place lists the trashed items with their **origin** and **deletion date** in place of kind and modification time.

| Keys | Menu | What |
|---|---|---|
| | Fichier › Undelete | put the selection back where it was (the folder is made again if needed; a name taken there is a conflict, asked in the jobs panel) |
| Shift-Delete | Fichier › Delete forever… | remove the selection from the trash for good, after a confirmation |
| | Fichier › Wipe the trash… | remove everything in the trash, after a confirmation |

A trash description (`.trashinfo`, or the macOS index `~/.st/trash-macos`) is written by other programs: a broken one (no `[Trash Info]` group, a relative path, a `..` segment, a bad `%` escape, over 16 KiB) gives an item of **unknown origin**, which cannot be restored but can be deleted.

### From the shell

The shell's `cp`, `mv`, `rm` and `trash` run as jobs in the shell's own process (Ctrl-C cancels them; questions are asked at the prompt), and the `io` command reaches the domain's jobs (`io help` lists it all):

| Command | What |
|---|---|
| `io`, `io history` | running and queued jobs (`#id title state percent items speed`), finished ones |
| `io pause: id`, `io resume: id`, `io cancel: id`, `io pauseAll`… | act on one job or all |
| `io undo`, `io undoable` | undo the last operation (refused, with the reason, if something changed since) |
| `io extract: 'a.zip'`, `io extract: 'a.tgz' into: 'dir'` | extract into a new folder; answers it, refused entries are printed |
| `io compress: #('src' 'notes.txt') to: 'out.tar.gz'` | pack into an archive; answers its path |
| `io cleanup: dir` | remove the partial files (`.NAME.iopart`) a power cut left in a tree |

### Jobs, notifications and the window manager

The jobs panel is an ordinary window, opened by the top bar's ` Jobs ` indicator; a finished job is said by a desktop notification (`desktop notify:severity:ms:`) and its questions open as dialogs. When the window-manager epic gives the desktop a tray and a notification area, the indicator is meant to become a tray item and the finished-job messages notifications of that area: both go through `IoDesktopWatcher` and the `Desktop` extension of `94-iojobstool.st` (`watchJobs:`, the indicator), the only places to change; nothing in the jobs or the file manager depends on the top bar.

## For developers: the I/O manager

- `IoManager default` (one per domain): `submit:` a job, `run:`, `waitFor:`, `jobs`, `history`, `undo`, `observe:in:`. A job is created by the submitter's process and runs with its authority (vat, `FileAccess`).
- Jobs (`86-iojob.st`, `86-iojobs.st`): `IoCopyJob from:to:` / `sources:into:`, `IoMoveJob`, `IoRenameJob path:to:`, `IoDeleteJob`, `IoTrashJob`, `IoMkdirJob path:`, `IoNewFileJob path:`, `IoScanJob sources:`, `IoSearchJob`, `IoRestoreJob`, `IoTrashDeleteJob`, `IoExtractJob archive:` / `archive:into:` (`refusals`, `made`; limits `maxEntries:`, `maxBytes:`, `maxRatio:`), `IoCompressJob sources:to:`. Policies `onConflict:` (`#ask #replace #skip #rename`) and `onError:` (`#ask #skip #retry #fail`); with `#ask` an observer that answers questions (the jobs panel, the desktop) is asked, otherwise the job fails.
- An application that opens documents claims them with `Application class >> opensDocument: aPath` and receives `openDocument: aPath`.
- Writing a job kind: subclass `IoTreeJob` (or `IoJob`), implement `work` (and `prepare` / `prescan` if needed), call `checkpoint` between bounded pieces of work, run every system call through `attempt:path:ifSkipped:` so errors become decisions, and record what can be undone (`recordCreated:`, `recordMoved:to:`, `undoKind`).
- Formats and data, usable without a job: `FileKind` (`86-filekinds.st`: `describe:`, `categoryOf:`, the host's MIME database and desktop entries), `Trash` and `TrashInfo` (`86-trash.st`), and the archive codecs (`86-archives.st`: `Inflater`, `Deflater`, `Crc32`, `GzipSource`, `TarReader`, `ZipReader` and their writers, `ArchiveFormat safeName:`). Every parser of outside bytes is bounded and raises only its own error (`FileKindError`, `DesktopEntryError`, `TrashInfoError`, `ArchiveError`); each has a fuzz target ([fuzz.md](fuzz.md)).
- Authority: a job runs with the authority of the process that created it, so a file manager in a light vat reaches only what its `FileAccess` covers; host programs (desktop entries, `xdg-open`) are started through `Platform`, refused where the vat has no programs. Tests drive jobs on `MemFs` (`MemFsControl`: volumes, read-only folders, failures, slow devices) with the virtual clock; see `tests/sunit/fileops.st`, `archives.st` and `filemanager.st`.
