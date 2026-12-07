"Primitive en échec : la méthode est relue dans sa racine (prim-method, posée par send! de
 30-interp et stjit-send! du code compilé : la primitive a pu collecter), son repli s'exécute, la
 pile des racines du runtime reste la même (collectes entre les envois)"
Object subclass: PrimRoots [
  fails [ <primitive: 9999> ^#repli ]
  failsWith: x [ <primitive: 9999> ^x + 1 ]
  works [ ^3 + 4 ]
]
Eval [
  | roots before r p |
  roots := (Lisp globalNamed: 'st-roots') value.
  before := Lisp read: roots + 8.
  p := PrimRoots new.
  r := 0.
  1 to: 3000 do: [:i |
    (p fails == #repli) ifTrue: [r := r + 1].
    r := r + (p failsWith: 0) - 1.
    Array new: 100.
    (i \\ 1000 = 0) ifTrue: [Smalltalk gcAtOnce]].
  r printNl.
  p works printNl.
  ((Lisp read: roots + 8) = before) printNl.
  "primitive d'allocation en échec (taille refusée) : erreur ordinaire du repli"
  ([Array new: -1] on: Error do: [:e | #erreur]) printNl.
  ((Lisp read: roots + 8) = before) printNl.
]
