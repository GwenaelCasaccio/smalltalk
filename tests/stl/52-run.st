Eval [
  env all printNl.
  (env at: 'A' put: 'x y') printNl.
  (env at: 'A') printNl.
  env remove: 'HOME'.
  (env at: 'HOME') printNl.
  (env at: 'HOME' ifAbsent: ['none']) printNl.
  (env expand: 'a $A b ${A}c $NOPE. $') printNl.
  (run split: 'echo "a b" ''c d'' e\ f  ""') printNl.
  (run split: '   ') printNl.
  [run split: 'echo "oops'] on: RunError do: [:e | e messageText displayNl].
  [run line: ''] on: RunError do: [:e | e messageText displayNl].
  (run line: 'echo a   b') output printNl.
  (run command: 'echo' args: #('a   b' 'c')) output printNl.
  (run command: 'cat' args: #() stdin: 'in') output printNl.
  (run line: 'false') succeeded printNl.
  (run line: 'false') status printNl.
  [(run line: 'false') check] on: RunError do: [:e | e messageText displayNl].
  (run line: 'true') check succeeded printNl.
  (run line: 'printenv A') output printNl.
  [run line: 'nope'] on: FileError do: [:e | e messageText displayNl].
  (run which: 'tool') printNl.
  Fs mkdir: '/bin'. Fs mkdir: '/usr'. Fs write: '/usr/tool' with: ''.
  env at: 'PATH' put: '/bin::/usr'.
  (run which: 'tool') printNl.
  (run which: 'nothing') printNl.
  (run which: '/usr/tool') printNl.
  ((run line: 'echo one') | (Pipe grep: 'on')) printNl.
  ('x
y' | (Pipe exec: 'cat') | #output) printNl.
  (ls | (Pipe exec: 'cat')) output printNl.
  (run line: 'echo hi') shellString printNl.
]
