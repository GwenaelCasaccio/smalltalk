"Index des sélecteurs du vérificateur de types tenu à jour à chaque changement de la structure du code
 (Smalltalk classGeneration) : ajout et retrait de sélecteurs, sous-classes, classe retirée, source
 chargé ; le remplacement d'une méthode ne compte pas ; même résultat, ordre compris, qu'un index
 reconstruit de zéro"
Eval [
  | env g same |
  env := TypeEnvironment live.
  same := [:sels | sels allSatisfy: [:s | (env definersOf: s) asArray = (TypeEnvironment live definersOf: s) asArray]].
  Transcript showCr: (env definersOf: #tixProbe) printString.
  g := Smalltalk classGeneration.
  Object subclass: #TixA.
  TixA compile: 'tixProbe ^1'.
  TixA class compile: 'tixProbe ^2'.
  Transcript showCr: (Smalltalk classGeneration > g) printString.
  Transcript showCr: (env definersOf: #tixProbe) printString.
  TixA subclass: #TixC.
  TixC compile: 'tixProbe ^3'.
  Object subclass: #TixB.
  TixB compile: 'tixProbe ^4'.
  TixB compile: 'tixOther ^5'.
  Transcript showCr: (env definersOf: #tixProbe) printString.
  Transcript showCr: (env subclassesOf: TixA) printString.
  Transcript showCr: (env classesUnderstandingAll: #(#tixProbe #tixOther)) printString.
  "remplacer une méthode : ni la génération ni les définisseurs ne changent"
  g := Smalltalk classGeneration.
  TixC compile: 'tixProbe ^6'.
  Transcript showCr: (Smalltalk classGeneration = g) printString.
  TixA removeSelector: #tixProbe.
  Transcript showCr: (env definersOf: #tixProbe) printString.
  Smalltalk loadSource: 'TixB subclass: TixD [ tixProbe [ ^7 ] tixThird [ ^8 ] ]'.
  Transcript showCr: (env definersOf: #tixThird) printString.
  Transcript showCr: (env subclassesOf: TixB) printString.
  Smalltalk removeKey: #TixB.
  Transcript showCr: (env definersOf: #tixProbe) printString.
  Transcript showCr: (env definersOf: #tixOther) printString.
  Transcript showCr: (same value: #(#tixProbe #tixOther #tixThird #printOn: #new #yourself #at:put: #do:)) printString
]
