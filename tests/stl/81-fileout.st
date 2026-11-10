"Persistance : fileOut d'une classe et journal des changements"
Object subclass: Pt2 [
  | x y |
  Count := 0.
  x [ ^x ]
  x: v [ x := v ]
  Pt2 class >> origin [ ^self new x: 0 ]
]

Eval [
  | text |
  Pt2 fileOutString displayNl.

  "forme Smalltalk-80 (sans crochets) : le source est conservé sous la forme GNU"
  Pt2 compile: 'double
  ^x * 2'.
  (Pt2 sourceCodeAt: #double) displayNl.
  (Pt2 new x: 21) double printNl.

  Fs mkdir: '/t'.
  Fs chdir: '/t'.
  Pt2 fileOut printNl.
  ((Fs read: '/t/Pt2.st') = Pt2 fileOutString) printNl.

  "journal des changements"
  ChangeLog path: '/t/changes.st'.
  ChangeLog enabled: true.
  Pt2 compile: 'triple [ ^x * 3 ]'.
  Pt2 class compile: 'unit [ ^self new x: 1 ]'.
  Pt2 removeSelector: #double.
  (Object subclass: #Pt3) instanceVariableNames: 'a b'.
  ChangeLog contents displayNl.
  ChangeLog enabled: false.
  Pt2 compile: 'quad [ ^x * 4 ]'.
  (ChangeLog contents includesSubstring: 'quad') printNl.
  ChangeLog clear.
  ChangeLog contents printNl.
  ChangeLog startupText printNl
]
