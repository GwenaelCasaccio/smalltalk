Eval [
  | j k |
  jobs printNl.
  j := run background: 'echo hello  world'.
  j printNl.
  j isRunning printNl.
  j output printNl.
  j wait status printNl.
  k := run background: 'sleep 5'.
  k printNl.
  k isRunning printNl.
  (k wait: 10) printNl.
  k printNl.
  k := run background: 'sleep' args: #('9').
  k id printNl.
  k kill.
  k wait status printNl.
  (job at: k id) == k.
  jobs size printNl.
  (job wait: 1) result printNl.
  ((run background: 'cat' stdin: 'piped') | Pipe lines) printNl.
  (run background: 'false') succeeded printNl.
  jobs size printNl.
  job prune size printNl.
  [job at: 99] on: RunError do: [:e | e messageText displayNl].
  [run background: 'nope-prog'] on: FileError do: [:e | e messageText displayNl].
  [run background: ' '] on: RunError do: [:e | e messageText displayNl].
  (run background: 'sleep 3') shellString displayNl.
  jobs shellString displayNl.
  job help displayNl.
]
Eval [
  | j n |
  j := run background: 'echo a'.
  j newOutput printNl.
  j newOutput printNl.
  j follow == j.
  j forget.
  j gone printNl.
  jobs size printNl.
  job prune size printNl.
  jobs size printNl.
  1 to: 25 do: [:i | (run background: 'true') wait].
  Job all size printNl.
  Job all do: [:x | x markReported].
  Job trim.
  Job all size printNl.
  (run tty: 'true') isSilentResult printNl.
  (run line: 'false') isSilentResult printNl.
  3 isSilentResult printNl.
]
