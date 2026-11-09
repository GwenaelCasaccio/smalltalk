Object subclass: Point3 [
  | x y z |
  Count := 0.
  x [ ^x ]
  x: ax y: ay z: az [
    "commentaire conservé"
    x := ax. y := ay. z := az
  ]
  sum [ ^x + y + z ]
  Point3 class >> origin [ ^self new x: 0 y: 0 z: 0 ]
]

Point3 subclass: Point4 [
  | w |
  w [ ^w ]
]

Eval [
  | p m r |
  "--- classes"
  Behavior printNl.
  Class superclass printNl.
  Metaclass superclass printNl.
  Point3 class isMeta printNl.
  Point3 isMeta printNl.
  Point3 class instanceClass printNl.

  "--- sélecteurs et méthodes"
  Point3 selectors printNl.
  Point3 class selectors printNl.
  (Point3 includesSelector: #sum) printNl.
  (Point4 includesSelector: #sum) printNl.
  (Point4 whichClassIncludesSelector: #sum) printNl.
  (Point3 compiledMethodAt: #sum) printNl.
  (Point3 compiledMethodAt: #sum) numArgs printNl.
  (Point3 compiledMethodAt: #x:y:z:) numArgs printNl.
  (Point3 compiledMethodAt: #nope ifAbsent: ['absent']) printNl.

  "--- source"
  Transcript showCr: (Point3 sourceCodeAt: #sum).
  Transcript showCr: (Point3 sourceCodeAt: #x:y:z:).
  Transcript showCr: (Point3 class sourceCodeAt: #origin).
  Transcript showCr: (Object sourceCodeAt: #isString).

  "--- variables"
  Point3 instVarNames printNl.
  Point4 instVarNames printNl.
  Point4 allInstVarNames printNl.
  Point3 classVarNames printNl.
  Point3 subclasses printNl.
  Point4 subclasses printNl.
  Point3 allSubclasses printNl.
  ((Smalltalk allClasses includes: Point3) and: [(Smalltalk allClasses includes: Point3 class) not]) printNl.

  "--- instVarAt:"
  p := Point3 origin.
  p instSize printNl.
  (p instVarAt: 1) printNl.
  p instVarAt: 2 put: 5.
  p sum printNl.
  3 instSize printNl.
  'abc' instSize printNl.
  r := [p instVarAt: 4] on: IndexOutOfRange do: [:e | e messageText].
  r printNl.

  "--- compile: / removeSelector:"
  m := Point3 compile: 'double
  ^self sum * 2'.
  m printNl.
  p double printNl.
  m := Point3 compile: 'triple [ ^self sum * 3 ]'.
  p triple printNl.
  Transcript showCr: m source.
  Point3 class compile: 'unit [ ^self new x: 1 y: 1 z: 1 ]'.
  Point3 unit sum printNl.
  "redéfinition : le cache de méthodes est vidé"
  Point3 compile: 'sum [ ^0 ]'.
  p sum printNl.
  r := [Point3 compile: 'bad [ ^ ]'] on: CompileError do: [:e | e messageText].
  r printNl.
  r := [Point3 compile: 'bad [ ^undefinedThing foo ]'. 'ok'] on: CompileError do: [:e | e messageText].
  r printNl.
  (Point3 compile: 'oops [' ifFail: [:e | e line]) printNl.
  Point3 removeSelector: #triple.
  (p respondsTo: #triple) printNl.
  (Point3 includesSelector: #double) printNl.
  r := [Point3 removeSelector: #triple] on: Error do: [:e | e messageText].
  r printNl.

  "--- implementors / senders"
  ((Smalltalk implementorsOf: #double) collect: [:e | e printString]) asArray printNl.
  ((Smalltalk sendersOf: #sum) collect: [:e | e printString]) asArray printNl
]
