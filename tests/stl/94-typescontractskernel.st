"Typage, épique #214, étape 7 : contrats à l'exécution sur les sept paquets de base déclarés
 (étape 3) d'un coup, en mode #log, pendant un travail ordinaire (chaînes, nombres, collections,
 flux, dates, exceptions) : aucune violation (la première trouvée, Behavior>>primInstall:selector:
 déclarée -> self alors qu'elle rend la méthode, a été corrigée) ; tout remis ensuite"
Eval [ | classes n r |
  TypeContracts mode: #log.
  TypeContracts clearViolations.
  classes := OrderedCollection new.
  #('Noyau-Texte' 'Noyau-Dates' 'Noyau-Flux' 'Noyau-Nombres' 'Noyau-Collections' 'Noyau-Objets' 'Noyau-Exceptions')
    do: [:p | classes addAll: (TypecheckCommand classesOfPackage: p)].
  n := TypeContracts enableClasses: classes.
  (n > 800) printNl.
  r := OrderedCollection new.
  r add: ('abc' , 'def'); add: 'hello world foo' substrings asArray; add: 'Hello' asUppercase; add: ('a:b' indexOf: $:).
  r add: 100 factorial printString size; add: (3/4 + 0.5); add: (2 raisedTo: 70); add: (17 \\ 5); add: 1.5e3 printString; add: (1000 printString: 16).
  r add: (Date year: 2026 month: 12 day: 16) printString.
  r add: ((ReadStream on: #(1 2 3)) next: 2); add: (WriteStream on: String new) contents.
  r add: ((OrderedCollection new add: 3; add: 1; add: 2; yourself) asSortedCollection asArray).
  r add: ((Dictionary new at: 1 put: 2; yourself) at: 1); add: (Set withAll: #(1 2 2 3)) size.
  r add: (#(1 2 3) inject: 0 into: [:a :b | a + b]); add: ((1 to: 5) collect: [:i | i * i]) asArray.
  r add: ([1/0] on: ZeroDivide do: [:e | e class name]); add: ([nil foo] on: MessageNotUnderstood do: [:e | e return: 7]).
  r add: (#(3 1 2) asSortedCollection: [:a :b | a >= b]) asArray; add: ('b' < 'a').
  r do: [:x | x printNl].
  TypeContracts disableAll.
  TypeContracts guardedMethods size printNl.
  TypeContracts violations size printNl.
  TypeContracts violations asSet asArray do: [:v | v displayNl].
  TypeContracts mode: #signal
]
