"Typage, épique #279, étape 5 : écrire les déclarations (TypeExtraction). Propositions validées,
 écrites comme une déclaration à part (texte d'une sous-classe de TypeDeclarations, relu et chargé)
 ou dans le code (pragmas, classTypes) ; le code produit est le même par les deux compilateurs ;
 commande du shell, entrée du Browser (aperçu puis confirmation), initiale unique dans son menu."
Object subclass: ExBox [
  | label count |
  exLabel: s [ label := s ]
  exCount: n [ count := n ]
  exTwice: n [ ^n * 2 ]
  exShout: s [ ^s asUppercase ]
  ExBox class >> exMake: s [ ^self new exLabel: s; yourself ]
]
Object subclass: ExUse [
  run [
    | b |
    b := ExBox exMake: 'a'.
    b exCount: 3; exTwice: 4; exShout: 'x'.
    ^b
  ]
]
"hors de l'ensemble : contredit la proposition de exShout:"
Object subclass: ExOther [ other [ ^ExBox new exShout: 7 ] ]
Eval [
  | x src e info m n dk b initials |
  x := TypeExtraction classes: {ExBox. ExUse}.
  x run.
  "le rapport sans sa durée (horloge du processus : change avec le code exécuté)"
  {x proposals accepted size. x proposals rejected size} printNl.
  (x proposals rejected collect: [:r | (r at: 1) , ' ; ' , (r at: 2)]) asArray printNl.
  src := x declarationsSourceNamed: 'ExTypes'.
  src displayNl.
  "relu : syntaxe, puis chargé et appliqué à un environnement neuf"
  (StParser new parseProgram: src) notNil printNl.
  (StLoader evaluate: src) first printNl.
  e := TypeEnvironment live.
  (Smalltalk at: #ExTypes) new declareIn: e.
  info := e classInfo: 'ExBox'.
  (info declaredSigFor: #exTwice: meta: false) printNl.
  ((e classInfo: 'ExBox') declaredSigFor: #exMake: meta: true) printNl.
  (e declaredIvarType: 'label' in: ExBox) printNl.
  (info declaredSigFor: #exShout: meta: false) printNl.
  "rendue inerte : l'environnement standard ne la reprend pas pour la suite"
  (Smalltalk at: #ExTypes) compile: 'declareIn: env [ ^self ]'.
  TypeEnvironment resetStandard.

  "dans le code : les deux compilateurs donnent les mêmes octets"
  n := x writeToCode.
  n printNl.
  (ExBox sourceCodeAt: #exTwice:) displayNl.
  (ExBox class sourceCodeAt: #classTypes) displayNl.
  m := StCompiler compile: (ExBox sourceCodeAt: #exTwice:) in: ExBox install: false.
  ((m instVarAt: 5) = ((ExBox >> #exTwice:) instVarAt: 5)) printNl.
  ((ExBox sourceCodeAt: #exShout:) includesSubstring: '<') printNl.
  (TypeChecker checkClass: ExBox) size printNl.

  "shell"
  ((TypecheckCommand new extract: 'Sans-paquet') includesSubstring: 'TypeDeclarations subclass: SansPaquetTypes') printNl.
  (TypecheckCommand declarationsNameOf: 'Bureau-Composants') printNl.
  (TypecheckCommand declarationsNameOf: 'Données-Registre') printNl.
  "st typecheck --extract (même méthode que la CLI) : sur la sortie, puis dans un fichier"
  [| out code |
    out := WriteStream on: String new.
    code := TypecheckCommand run: #('--extract' '--class' 'ExUse') on: out.
    {code. (out contents includesSubstring: 'TypeDeclarations subclass: ExtractedTypes')} printNl.
    out := WriteStream on: String new.
    code := TypecheckCommand run: #('--extract' '--class' 'ExUse' '--output' 'extypes.st') on: out.
    {code. ((Fs read: 'extypes.st') includesSubstring: 'declareIn: env')} printNl]
      on: Error do: [:err | ('erreur : ' , err messageText) displayNl].

  "initiale unique dans le menu Types du Browser"
  initials := 0.
  Browser actions do: [:a | (a category = 'Types' and: [a label notEmpty and: [a label first = $E]]) ifTrue: [initials := initials + 1]].
  initials printNl.

  "bureau : le Browser sur une catégorie, aperçu puis Oui"
  ExBox category: 'ExCat'. ExUse category: 'ExCat'.
  ExBox class compile: 'classTypes [ ]'.
  ExBox compile: 'exTwice: n [ ^n * 2 ]'.
  TypeEnvironment standard forgetAnnotationsOf: ExBox.
  [| scr w |
    ToolJob grace: 100000.
    scr := Screen width: 160 height: 40.
    dk := Desktop on: scr.
    b := Browser openIn: dk.
    ((b menuEntries collect: [:a | a key]) includes: 'Extraire les types…') printNl.
    b selectCategoryNamed: 'ExCat'.
    b extractTypes.
    dk windows last title displayNl.
    "la question (invite du bureau, o/n) suit l'aperçu : attendue, bornée"
    1 to: 200 do: [:i | dk overlay isNil ifTrue: [(Delay forMilliseconds: 10) wait]].
    (dk overlay notNil and: [dk overlay isConfirm]) printNl.
    dk handleEvent: $o value.
    1 to: 200 do: [:i | ((ExBox sourceCodeAt: #exTwice:) includesSubstring: '<arg') ifFalse: [(Delay forMilliseconds: 10) wait]].
    dk message displayNl.
    ((ExBox sourceCodeAt: #exTwice:) includesSubstring: '<arg') printNl.
    ToolJob grace: 1000] on: Error do: [:err | ('erreur : ' , err messageText) displayNl]
]
