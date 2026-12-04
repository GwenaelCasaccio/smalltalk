"Hash des classes, étape 5 : synchronisation du code d'un conteneur (VmWorld>>syncClasses:) par les
 empreintes : un aller-retour pour les comparer, seules les classes absentes ou dont la définition
 propre diffère sont envoyées (superclasses d'abord), méthodes en trop retirées, vérification"
Object subclass: CsA [ | x | x [ ^x ] x: v [ x := v ] CsA class >> make [ ^self new x: 1; yourself ] ]
CsA subclass: CsB [ y [ ^2 ] ]
Object subclass: CsSame [ s [ ^'s' ] ]

Eval [
  | w r d |
  w := VmWorld new.
  "--- copie du système : tout est déjà pareil"
  r := w syncClasses: {CsA. CsB. CsSame}.
  r statuses printNl.
  (w hasSameClass: CsA) printNl.
  "localHash : la superclasse par son nom"
  {CsB localHash = CsB localHash. CsA localHash = CsB localHash. CsA localHash size} printNl.

  "--- l'hôte change : méthode ajoutée à CsA, méthode de classe changée, classe nouvelle"
  CsA compile: 'double [ ^x * 2 ]'.
  CsA class compile: 'make [ ^self new x: 7; yourself ]'.
  Deployer new defineClass: 'CsNew' superclass: 'CsB' instVarNames: #('z') classVars: {'Seen' -> nil}.
  (Smalltalk at: #CsNew) compile: 'z [ ^z ifNil: [self y] ]'.
  {w hasSameClass: CsA. w hasSameClass: CsB} printNl.
  "CsB : même définition propre, ancêtre différent (pas envoyée) ; CsNew : absente (envoyée après
   CsB, sa superclasse)"
  r := w syncClasses: {Smalltalk at: #CsNew. CsSame. CsB. CsA}.
  r statuses printNl.
  r isOk printNl.
  (w evaluate: 'CsA make double') printNl.
  (w evaluate: 'CsNew new z') printNl.
  {w hasSameClass: CsA. w hasSameClass: CsB. w hasSameClass: (Smalltalk at: #CsNew)} printNl.
  "déjà à jour : rien n'est envoyé"
  (w syncClasses: {CsA. CsB}) statuses printNl.

  "--- méthode retirée dans l'hôte : retirée dans le conteneur"
  CsA removeSelector: #double.
  CsA class compile: 'other [ ^3 ]'.
  r := w syncClasses: {CsA}.
  r statuses printNl.
  (w evaluate: '{CsA canUnderstand: #double. CsA other}') printNl.
  CsA class removeSelector: #other.
  (w syncClasses: {CsA}) statuses printNl.
  (w evaluate: 'CsA class canUnderstand: #other') printNl.

  "--- variable retirée : le chargeur ne retire pas de variable, la classe reste différente"
  d := [:ivars | Deployer new defineClass: 'CsSame' superclass: 'Object' instVarNames: ivars classVars: #()].
  d value: #('k').
  r := w syncClasses: {CsSame}.
  {r statuses. r isOk} printNl.
  d value: #().
  r := w syncClasses: {CsSame}.
  {r statuses. r messageOf: 'CsSame'. r isOk} printNl.
  r printNl.

  "--- conteneur scellé : chargement refusé"
  w := VmWorld new.
  w sealed: true.
  CsSame compile: 't [ ^1 ]'.
  r := w syncClasses: {CsSame}.
  {r statuses. r messageOf: 'CsSame'} printNl.
  (w syncClasses: #()) statuses printNl.
]
