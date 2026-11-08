Eval [
  | r |
  Fs mkdir: '/g'. Fs mkdir: '/g/sub'. Fs mkdir: '/g/.hid'.
  Fs write: '/g/a.st' with: 'alpha one
Beta two
gamma ONE
'.
  Fs write: '/g/b.txt' with: 'nothing
one more
'.
  Fs write: '/g/sub/c.st' with: 'x
one.two
y
z
one
'.
  Fs write: '/g/.hid/d.st' with: 'one hidden
'.
  Fs write: '/g/bin.dat' with: 'one', (String new: 1 withAll: (Character value: 0)).
  Fs symlink: '/g/a.st' at: '/g/link.st'.
  Fs chdir: '/g'.
  (grep grep: 'one' in: 'a.st') printNl.
  (grep grep: 'one' in: 'a.st' options: #(#ignoreCase)) printNl.
  (grep grep: '^[a-z]' in: 'a.st' options: #(#invert)) printNl.
  (grep grep: 'one' in: 'a.st' options: #(#count)) printNl.
  (grep grep: 'o.e' in: #('a.st' 'b.txt')) size printNl.
  (grep grep: 'one' in: '*.st') size printNl.
  (grep grep: 'one' inAll: '.' options: #(#files)) printNl.
  (grep grep: 'one' inAll: '.' matching: '*.st' options: #(#files)) printNl.
  (grep grep: 'one.two' in: 'sub/c.st' options: #(#fixed #count)) printNl.
  (grep grep: 'e.t' in: 'sub/c.st' options: #(#fixed #count)) printNl.
  (grep grep: 'one' in: 'a.st') first line printNl.
  (grep grep: 'one' in: 'a.st') first from printNl.
  (grep grep: 'one' in: 'a.st') first to printNl.
  r := grep grep: 'y' in: 'sub/c.st' context: 1.
  r do: [:m | m plainString displayNl].
  (r collect: [:m | m isContext]) printNl.
  (grep grep: 'zzz' in: 'a.st') printNl.
  (grep grep: 'one' in: (ls matching: '*.txt')) printNl.
  (grep grep: 'one' in: 'b.txt') first shellString displayNl.
  (grep grep: 'one' in: 'b.txt' context: 1) isGrepResult printNl.
  [grep grep: 'one' in: 'nope.txt'] on: FileError do: [:e | e messageText displayNl].
  [grep grep: 'one' in: 'sub'] on: RunError do: [:e | e messageText displayNl].
  [grep grep: '*one' in: 'a.st'] on: RegexError do: [:e | e messageText displayNl].
  (( grep grep: 'one' inAll: '.' matching: '*.st') | (Pipe grep: 'sub') | Pipe count) printNl.
  ((grep grep: 'one' inAll: '.') | (Pipe grep: 'ONE' ignoringCase: true) | Pipe count) printNl.
  ('abc
abd
xbc' | Pipe lines | (Pipe grep: '^ab')) printNl.
  (grep grep: 'one' in: 'a.st' options: #(#ignoreCase)) | (Pipe writeTo: 'out.txt').
  (Fs read: 'out.txt') printNl.
  grep help displayNl.
]
