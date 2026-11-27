"Commandes de texte du shell : wc, head, tail, sort — sur un fichier, plusieurs, une valeur, et en
 étapes de pipe ; un gros fichier (FileText) n'est pas lu en entier par head et tail."
Eval [
  | lines try nl |
  try := [:blk | [blk value] on: Error do: [:e | e class name , ' : ' , e messageText]].
  nl := String new: 1 withAll: (Character value: 10).
  lines := (1 to: 25) inject: '' into: [:a :i | a , 'ligne ' , i printString , nl].
  Fs write: 'a.txt' with: lines.
  Fs write: 'noms.txt' with: 'zoé
Bob
alice
bob
10 dix
2 deux
-3 moins
alice
'.
  Fs write: 'vide.txt' with: ''.
  '--- wc' displayNl.
  (wc file: 'a.txt') printNl.
  (wc file: 'noms.txt') printNl.
  {wc lines: 'a.txt'. wc words: 'a.txt'. wc chars: 'noms.txt'. wc bytes: 'noms.txt'} printNl.
  (wc file: 'vide.txt') printNl.
  (wc matching: '*.txt') printNl.
  (wc of: #(1 2 3)) printNl.
  (cat file: 'noms.txt' ==> wc) printNl.
  (try value: [wc file: 'absent.txt']) displayNl.
  '--- head' displayNl.
  (head file: 'a.txt') displayNl.
  (head file: 'a.txt' lines: 3) displayNl.
  (head of: #(5 6 7 8) lines: 2) printNl.
  (cat file: 'a.txt' ==> head: 2) displayNl.
  (head file: 'vide.txt') printNl.
  '--- tail' displayNl.
  (tail file: 'a.txt' lines: 3) displayNl.
  (tail of: (1 to: 30) asOrderedCollection) printNl.
  (cat file: 'a.txt' ==> grep: '1' ==> tail: 2) displayNl.
  '--- sort' displayNl.
  (sort file: 'noms.txt') displayNl.
  (sort file: 'noms.txt' options: #(#ignoreCase #unique)) displayNl.
  (sort file: 'noms.txt' options: #(#numeric)) displayNl.
  (sort file: 'noms.txt' options: #(#reverse)) displayNl.
  (sort of: #(3 1 2) options: #(#numeric #reverse)) printNl.
  (cat file: 'a.txt' ==> head: 12 ==> sortLines ==> head: 4) displayNl.
  (try value: [sort file: 'noms.txt' options: #(#zorglub)]) displayNl.
  '--- gros fichier : lu à la demande' displayNl.
  FileText threshold: 100.
  ((cat file: 'a.txt') isKindOf: FileText) printNl.
  (head file: 'a.txt' lines: 2) displayNl.
  (tail file: 'a.txt' lines: 2) displayNl.
  (wc file: 'a.txt') printNl.
  FileText threshold: 1048576.
  '--- aide' displayNl.
  (wc helpText splitLines first) displayNl.
  (sort helpText includesSubstring: '#numeric') printNl
]
