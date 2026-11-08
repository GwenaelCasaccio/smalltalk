Eval [
  | files |
  mkdir named: '/p'. cd to: '/p'.
  Fs write: 'a.txt' with: 'abc'.
  Fs write: 'b.log' with: 'hello'.
  Fs write: 'c.txt' with: 'x'.
  mkdir named: 'dir'.
  (ls | #size) printNl.
  (ls | (Pipe grep: 'txt')) printNl.
  (ls | (Pipe where: [:f | f isDirectory])) printNl.
  ((ls | (Pipe sortBy: [:f | f size negated]) | (Pipe first: 2)) collect: [:f | f name]) printNl.
  (ls | (Pipe each: [:f | f size]) | (Pipe last: 2)) printNl.
  (ls | Pipe count) printNl.
  (ls | [:l | l inject: 0 into: [:a :f | a + f size]]) printNl.
  (sh run: 'echo salut') printNl.
  ((cat file: 'a.txt') | #size) printNl.
  (('one
two
three' | (Pipe grep: 'o')) ) printNl.
  ('one
two' | Pipe lines) printNl.
  ('one
two' | Pipe count) printNl.
  ((3 > 2) | false) printNl.
  ('abc' includesSubstring: 'bc') printNl.
  ('abc' includesSubstring: 'x') printNl.
]
