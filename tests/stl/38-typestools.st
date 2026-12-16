"Typage, épique #258, étape 8 : outils. Déclarations tirées de la base de faits (TypeDeclarer, action
 du Browser « Déclarer depuis les faits »), couverture des types des paquets testés (Recette),
 contrats depuis le débogueur (classe du cadre, appelant redémarré) ; initiales des nouvelles
 entrées uniques dans leur menu"
Object subclass: DcAcct [
  | total |
  dcDeposit: n [ total := n + 1. ^total ]
  dcPartial: n [ <returns: 'Integer'> ^n ]
  dcFrame [ ^{thisContext. thisContext sender} ]
]
Object subclass: DcUse [
  dcGo [ ^(DcAcct new dcDeposit: 3) + (DcAcct new dcPartial: 4) ]
  dcCall [ ^DcAcct new dcFrame ]
]
Object subclass: DbkAcct [
  | sum |
  dbkPut: n [ sum := n. ^n ]
]
Object subclass: DbkUse [
  dbkGo [ ^DbkAcct new dbkPut: 5 ]
]
Eval [
  | f d frames t initialsOk n |
  f := TypeFacts on: {DcAcct. DcUse}.
  f run.
  d := TypeDeclarer facts: f.
  (d declaredSourceOf: DcAcct >> #dcDeposit:) displayNl.
  (d declaredSourceOf: DcAcct >> #dcPartial:) displayNl.
  (d classTypesSourceOf: DcAcct) displayNl.
  (d declareClass: DcAcct) printNl.
  (DcAcct >> #dcDeposit:) sourceString displayNl.
  (DcAcct class >> #classTypes) sourceString displayNl.
  (TypeChecker checkClass: DcAcct) size printNl.
  "rien de plus à déclarer"
  f := TypeFacts on: {DcAcct. DcUse}.
  f run.
  ((TypeDeclarer facts: f) declareClass: DcAcct) printNl.

  "Recette : paquets des tests (X-Tests couvre aussi X)"
  (TestRunnerTool packagesOfTests: {(Smalltalk at: #TestCase) new}) printNl.
  DcAcct category: 'Dc'.
  DcUse category: 'Dc-Tests'.
  (TestRunnerTool packagesOfTests: {DcUse new}) printNl.
  (TestRunnerTool typeCoverageOf: {DcUse new}) displayNl.

  "débogueur : classe du cadre, appelant redémarré"
  frames := DcUse new dcCall.
  t := Debugger contractsTargetOf: (frames at: 1).
  (t at: 1) printNl.
  ((t at: 2) == (frames at: 2)) printNl.
  (Debugger contractsTargetOf: nil) printNl.

  "initiales des nouvelles entrées uniques dans leur menu"
  initialsOk := [:app :sel | | a |
    a := app actions at: sel.
    n := 0.
    app actions do: [:x |
      (x category = a category and: [x label notEmpty and: [x label first asLowercase = a label first asLowercase]]) ifTrue: [n := n + 1]].
    n = 1].
  (initialsOk value: Browser value: #declareFromFacts) printNl.
  (initialsOk value: TestRunnerTool value: #typeCoverage) printNl.
  (initialsOk value: Debugger value: #contractsRestart) printNl.

  "--- bureau : Browser (méthode choisie puis classe), Recette"
  DbkAcct category: 'Dbk'. DbkUse category: 'Dbk'.
  [| dk b scr w |
    ToolJob grace: 100000.
    scr := Screen width: 160 height: 40.
    dk := Desktop on: scr.
    b := Browser openIn: dk.
    ((b menuEntries collect: [:e | e key]) includes: 'Déclarer depuis les faits') printNl.
    b selectClass: DbkAcct.
    b selList selectItem: #dbkPut:.
    b declareFromFacts.
    dk message displayNl.
    (DbkAcct sourceCodeAt: #dbkPut:) displayNl.
    b selList selectItem: nil.
    b declareFromFacts.
    dk message displayNl.
    (DbkAcct class sourceCodeAt: #classTypes) displayNl.
    w := TestRunnerTool openIn: dk.
    w showTypeCoverage.
    dk windows last title displayNl.
    ToolJob grace: 1000] on: Error do: [:e | ('erreur : ' , e messageText) displayNl].
]
