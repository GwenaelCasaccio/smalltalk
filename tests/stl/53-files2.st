Eval [
  (Glob match: 'a*c' name: 'abbc') printNl.
  (Glob match: 'a*c' name: 'abbd') printNl.
  (Glob match: '*' name: '') printNl.
  (Glob match: 'a?c' name: 'abc') printNl.
  (Glob match: 'a?c' name: 'ac') printNl.
  (Glob match: '[a-c]x' name: 'bx') printNl.
  (Glob match: '[a-c]x' name: 'dx') printNl.
  (Glob match: '[!a-c]x' name: 'dx') printNl.
  (Glob match: '*.st' name: 'x.st') printNl.
  (Glob match: '[abc' name: '[abc') printNl.
  1000 humanSize printNl.
  1536 humanSize printNl.
  5242880 humanSize printNl.
  mkdir named: '/w'. cd to: '/w'. mkdir named: 'src'.
  Fs write: 'src/a.st' with: 'aaa'.
  Fs write: 'src/b.st' with: 'bb'.
  Fs write: 'src/c.txt' with: 'c'.
  Fs write: 'src/.hid.st' with: 'h'.
  Fs write: '.dot' with: 'd'.
  Fs write: 'top.st' with: 'top'.
  (ls matching: 'src/*.st') printNl.
  (ls matching: '*.st') printNl.
  (ls matching: '.*') printNl.
  (Glob expand: '/w/src/?.*') printNl.
  mkdir named: 'dst'.
  (cp matching: 'src/*.st' to: 'dst') printNl.
  (mv matching: 'dst/b*' to: '/') printNl.
  (ls of: 'dst') printNl.
  (rm matching: 'src/*.txt') printNl.
  [cp matching: '*.st' to: 'top.st'] on: FileError do: [:e | e messageText displayNl].
  (du of: '/w') printNl.
  (du human: 'src') printNl.
  df displayNl.
  (ln target: 'top.st' link: 'lnk') printNl.
  (ln read: 'lnk') printNl.
  (ln target: 'missing' link: 'dangling') isLink printNl.
  (ls of: '.') printNl.
  (cat file: 'lnk') printNl.
  (stat file: 'top.st') mode printNl.
  (chmod path: 'top.st' to: '755') modeString printNl.
  (chmod path: 'top.st' to: 'go-x') modeString printNl.
  (chmod path: 'top.st' to: 'u+x,g=w') modeString printNl.
  (chmod path: 'top.st' to: 'a+r') modeString printNl.
  (chmod path: 'top.st' to: 384) modeString printNl.
  (stat file: 'top.st') owner printNl.
  (stat file: 'top.st') group printNl.
  (touch file: 'top.st') modified > 1000.
  (stat file: 'top.st') shellString displayNl.
  (stat file: 'lnk') shellString displayNl.
  [chmod path: 'top.st' to: 'u?x'] on: Error do: [:e | e messageText displayNl].
  [stat file: 'nope'] on: FileError do: [:e | e messageText displayNl].
]
