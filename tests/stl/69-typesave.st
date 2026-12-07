"Avertissements de types à la sauvegarde : Browser et MethodList (tous les problèmes marqués ⚠ dans
 le source, détail par Alt-T, message résumé ; marques oubliées dès que le texte change) ; éditeur
 de texte (fichier .st vérifié sans être chargé ; pas pour un plan ni un autre fichier) ; ChangesTool
 (méthodes du changeset vérifiées avant l'application)"
Object subclass: TsP [
  sum [ ^3 ]
]
Eval [
  | d s br src ml ed cl tool showTip |
  showTip := [:view | view tipText isNil ifTrue: ['(pas de bulle)' displayNl] ifFalse: [view tipText displayNl]].
  s := Screen width: 100 height: 30.
  d := Desktop on: s.
  "--- Browser"
  br := Browser openIn: d.
  br selectClass: TsP.
  br selList selectItem: #sum.
  src := br source.
  src text: 'sum [
  | t |
  t := 3 , 4.
  ^t foo: 1
]'.
  br accept.
  d message displayNl.
  src problemRows asSortedCollection asArray printNl.
  src problems size printNl.
  d draw.
  (((s lines detect: [:l | (l indexOfSubstring: 't := 3 , 4') > 0] ifNone: ['']) indexOfSubstring: '⚠') > 0) printNl.
  src row: 2 col: 2.
  src toggleTypeTip.
  showTip value: src.
  src hideTip.
  "le texte change : les marques ne valent plus"
  src row: 0 col: 0.
  src insert: ' '.
  src problemRows isEmpty printNl.
  "une méthode sans problème efface les marques"
  src text: 'sum [ ^3 ]'.
  br accept.
  d message displayNl.
  src problems isEmpty printNl.
  "--- MethodList"
  ml := MethodList openIn: d title: 'm' methods: {TsP compiledMethodAt: #sum}.
  ml source text: 'sum [ ^nil foo ]'.
  ml accept.
  d message displayNl.
  ml source problemRows asArray printNl.
  ml source text: 'sum [ ^3 ]'.
  ml accept.
  d message displayNl.
  "--- éditeur : fichier .st vérifié à l'enregistrement"
  ed := TextEditor openIn: d.
  ed view text: 'Object subclass: TsQ [
  a [ ^3 ]
  b [ ^3 , 4 ]
]
Eval [ 1 foo ]'.
  "la vérification tourne en arrière-plan (ToolJob) : attendre son résultat plutôt que la grâce
   d'une seconde, que la durée de la vérification peut dépasser"
  ToolJob grace: 100000.
  ed writeTo: 'tsq.st'.
  ToolJob grace: 1000.
  d message displayNl.
  ed view problems do: [:p | p printNl].
  ed view problemRows asSortedCollection asArray printNl.
  ed view row: 2 col: 3.
  ed view toggleTypeTip.
  showTip value: ed view.
  ed view hideTip.
  (Smalltalk includesKey: #TsQ) printNl.
  "un fichier qui n'est pas du Smalltalk : rien"
  ed view text: '1 foo'.
  ed writeTo: 'notes.txt'.
  ed view problems size printNl.
  "--- ChangesTool : problèmes avant l'application"
  cl := ChangeList fromCommands: 'Eval [ Changes compile: ''bad [ ^3 , 4 ]'' in: ''TsP'' ]
Eval [ Changes compile: ''good [ ^3 ]'' in: ''TsP'' ]
Eval [ Changes compile: ''x [ ^1 foo ]'' in: ''Inconnue'' ]'.
  (TypeChecker problemsOfChanges: cl) do: [:p | p printNl].
  tool := ChangesTool openIn: d changes: cl title: 'c'.
  tool typeNote displayNl.
  tool text text displayNl.
  (TypeChecker problemsOfChanges: (ChangeList fromCommands: 'Eval [ Changes compile: ''good [ ^3 ]'' in: ''TsP'' ]')) size printNl
]
