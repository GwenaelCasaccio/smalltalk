"Typage, épique #214, étape 5 : langage des types. (1) Paramètre de type tiré d'une classe passée
 en argument (E class) : on: ZeroDivide do: [:e | …] type e en ZeroDivide (signature
 <E: Exception> on: E class | ExceptionSet do: [:E | any] -> any), un ensemble d'exceptions ou
 une classe inconnue : any. (2) Tuples : un tableau littéral aux éléments de types différents,
 #('Left' -1 0) : (String, Integer, Integer) ; at: d'un indice littéral, first, last ; une variable
 garde l'Array. Syntaxe relue à l'identique"
Object subclass: TlE [
  a [ ^[1] on: StParseError do: [:e | e line] ]
  b [ ^[1] on: ZeroDivide, StParseError do: [:e | e line] ]
  c [ ^[1] on: Error do: [:e | e messageText size] ]
  d [ ^[1] on: Error do: [:e | e line] ]
  f: k [ ^[1] on: k do: [:e | e line] ]
]
Object subclass: TlT [
  a [ #(#('Left' -1 0) #('Right' 1 0)) do: [:t | | dir dx | dir := t at: 1. dx := t at: 2. ^('x' , dir) size + (dx * 2)] ]
  b [ <returns: 'String'> ^#('a' 1) at: 1 ]
  c [ | x | x := #('a' 1). ^(x at: 1) size ]
  d [ ^(#('a' 1) at: 2) , 'x' ]
  e [ ^#('a' 1) last + #($c 'b') first value ]
  f [ ^(#('a' 1) at: 3) ]
  g [ ^#(1 2 3) at: 1 ]
]
Eval [
  (typecheck class: TlE) shellString displayNl.
  (typecheck class: TlT) shellString displayNl.
  #('(String, Integer)' 'Array<(String, Integer | nil)>' '(String, (Integer, Symbol))' 'Array<String>' '(String)' 'Exception class')
    do: [:s | | t | t := TypeParser parse: s. {s. t printString. (TypeParser parse: t printString) printString = t printString} printNl].
  ((TypeParser parse: '(String, Integer)') isTuple) printNl.
  (TypeEnvironment standard isAssignable: (TypeParser parse: '(String, Integer)') to: (TypeParser parse: 'Array<String | Integer>') in: TyContext new) printNl.
  (TypeEnvironment standard isAssignable: (TypeParser parse: '(String, Integer)') to: (TypeParser parse: 'Array<String>') in: TyContext new) printNl.
  (TypeEnvironment standard isAssignable: (TypeParser parse: 'ZeroDivide class') to: (TypeParser parse: 'Exception class') in: TyContext new) printNl
]
