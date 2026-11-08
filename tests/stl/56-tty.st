Eval [
  (run tty: 'echo hello  world') status printNl.
  (run tty: 'echo' args: #('a' 'b')) output printNl.
  (run tty: 'false') status printNl.
  [run tty: 'nope-prog'] on: FileError do: [:e | e messageText displayNl].
  [run tty: '  '] on: RunError do: [:e | e messageText displayNl].
]
