"Shell du bureau : dans un résultat de ls, seul le nom d'un fichier est souligné (avant : le
 soulignement continuait jusqu'au bout de la ligne)"
Eval [
  | s d t i y x ul |
  Fs mkdir: '/u'.
  Fs write: '/u/a.txt' with: 'x'.
  Fs chdir: '/u'.
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  t := ShellTool openIn: d.
  t run: 'ls'.
  t waitIdle.
  d draw.
  i := (1 to: s lines size) detect: [:k | (s lines at: k) includesSubstring: 'a.txt'].
  y := i - 1.
  "colonne (pas l'octet : le cadre ║ fait trois octets)"
  x := Utf8 columnsOf: ((s lines at: i) copyFrom: 1 to: ((s lines at: i) indexOfSubstring: 'a.txt') - 1).
  ul := [:col | ((s attrAtX: col y: y) bitAnd: Attr underline) ~= 0].
  "le nom souligné, rien après lui"
  {ul value: x. ul value: x + 4} printNl.
  ((x + 5 to: x + 30) anySatisfy: [:col | ul value: col]) printNl
]
