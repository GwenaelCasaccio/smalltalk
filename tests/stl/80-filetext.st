"Gros fichiers : FileText (lecture par morceaux, op READ_AT), cat file:, aperçu, pager, recherche,
 étapes de pipe sans tout charger. Seuil et morceaux réduits pour exercer les bords."
Eval [
  | nl w f r s d t b v long |
  nl := String with: (Character value: 10).
  w := WriteStream on: String new.
  1 to: 300 do: [:i | w nextPutAll: 'ligne ' , i printString; nextPutAll: nl].
  Fs mkdir: '/g'.
  Fs write: '/g/big.txt' with: w contents.
  Fs write: '/g/small.txt' with: 'petit' , nl.
  long := String new: 150 withAll: $x.
  Fs write: '/g/long.txt' with: 'a' , nl , long , nl , 'b'.
  FileText threshold: 1000.
  FileText chunk: 64.

  "--- lecture partielle"
  (Fs read: '/g/big.txt' at: 0 size: 8) printNl.
  (Fs read: '/g/big.txt' at: 99999 size: 8) printNl.
  "--- cat : FileText au-delà du seuil, chaîne sinon ; cat all: toujours une chaîne"
  f := cat file: '/g/big.txt'.
  f printNl.
  (cat file: '/g/small.txt') printNl.
  ((cat all: '/g/big.txt') size = f size) printNl.
  "--- lignes"
  r := f linesFrom: 0 count: 3.
  r printNl.
  r := f linesFrom: (r at: 2) count: 12.
  ((r at: 1) collect: [:l | l]) last printNl.
  (f linesBefore: f size count: 2) printNl.
  (f linesBefore: (f linesFrom: 0 count: 50) last count: 3) first printNl.
  (f lineStartBefore: 15) printNl.
  f lineCount printNl.
  "ligne plus longue qu'un morceau : coupée"
  ((FileText on: '/g/long.txt') linesFrom: 0 count: 4) first collect: [:l | l size].
  (((FileText on: '/g/long.txt') linesFrom: 0 count: 4) first collect: [:l | l size]) printNl.
  (FileText on: '/g/long.txt') lineCount printNl.
  "--- recherche, y compris à cheval sur deux morceaux"
  (f find: 'ligne 150' from: 0) printNl.
  ((f readFrom: (f find: 'ligne 150' from: 0) size: 9)) printNl.
  (f find: 'ligne 9999' from: 0) printNl.
  "--- étapes de pipe"
  (f grep: '^ligne 29') printNl.
  f count printNl.
  (f first: 2) printNl.
  (f last: 2) printNl.
  (f ==> grep: '7$' ==> count) printNl.
  "--- aperçu (blocs, REPL)"
  ((f shellPreview: 3) first collect: [:l | l text]) printNl.
  (f shellPreview: 3) last printNl.

  "--- dans un shell : le bloc garde le FileText, l'aperçu n'en lit que le début"
  s := Screen width: 80 height: 30.
  d := Desktop on: s.
  t := ShellTool openIn: d.
  b := t run: 'cat file: ''/g/big.txt'''.
  t waitIdle.
  b value class printNl.
  (t view rowsOf: b) last printNl.
  ((t blockActions: b) collect: [:a | a key]) printNl.
  "ouvrir dans une fenêtre : le pager"
  t viewResult: b.
  d active title printNl.
  v := d active focusView.
  v lines first printNl.
  d handleEvent: Key pageDown.
  v lines first printNl.
  d handleEvent: Key end.
  v lines last printNl.
  v atEnd printNl.
  d handleEvent: Key up.
  v lines last printNl.
  v lines size printNl. v position printNl.
  d handleEvent: Key home.
  v lines first printNl.
  "recherche : Ctrl-F, Entrée"
  d handleEvent: (Key withCtrl: $f value).
  (Utf8 decode: 'ligne 200') do: [:c | d handleEvent: c].
  d handleEvent: Key enter.
  v lines first printNl.
  d handleEvent: Key escape.
  d handleEvent: (Key withCtrl: $g value).
  d message printNl.
  v lines first printNl.
  d close: d active.
  FileText threshold: 1048576.
  FileText chunk: 65536
]
