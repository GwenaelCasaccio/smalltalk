# Écrire des tests en Smalltalk

Le framework de tests fait partie du noyau : il est disponible partout (CLI, shell, bureau).
Un test est une méthode `test…` d'une sous-classe de `TestCase`.

```smalltalk
TestCase subclass: StackTest [
  | stack |
  setUp [ stack := OrderedCollection new ]
  testPush [ stack addLast: 3. self assert: stack size equals: 1 ]
  testEmptyPop [ self should: [stack removeLast] raise: Error ]
]

Eval [ StackTest run report displayNl ]
```

## Cycle d'un test

- Chaque test a sa propre instance : `setUp`, la méthode, puis `tearDown` (toujours, même après un
  échec, une erreur ou un délai dépassé).
- Chaque test tourne dans son propre processus, avec un délai (`defaultTimeoutMs` de la classe,
  5000 ms ; `<timeout: 200>` sur une méthode). Au-delà, le processus est terminé et le test a le
  statut « délai dépassé ».
- La sortie du Transcript est capturée par test (`outcome output`) : elle n'encombre pas le rapport.

## Vérifications

`assert:`, `assert:description:`, `deny:`, `assert:equals:` (« attendu 43, obtenu 42 »),
`should:raise:`, `shouldnt:raise:`, `fail:`, `skip:` (test ignoré).

## Issues

`TestCase run` (ou `TestSuite run`) rend un `TestResult` : `report` (les tests qui ne passent
pas, puis le résumé), `summary`, `isSuccess`, `failures`, `errors`, `skipped`, `problemSuite`
(suite des tests à relancer). Chaque issue (`TestOutcome`) donne son statut, son message, l'endroit
(`StackTest>>testPush ligne 2`, lignes comptées depuis l'en-tête de la méthode) et la pile.

Statuts : réussi, échec (vérification fausse), erreur (exception), ignoré, échec attendu,
réussi alors qu'il devait échouer, délai dépassé.

## Choisir les tests

- `TestSuite all` : tous les tests du système (classes non abstraites).
- `aClass suite`, `TestSuite forClasses: {A. B} named: 'nom'`.
- `suite matching: 'Stack*>>testPush*'` (motif sur `Classe>>sélecteur`), `tagged: #slow`,
  `withoutTag: #slow`, `select: [:test | …]`.

Tags : `<tag: #slow>` sur une méthode, `tags` côté classe pour tous ses tests.

## Classes abstraites

Une classe dont `isAbstract` (côté classe) est vrai n'a pas de tests à elle ; ses sous-classes en
héritent :

```smalltalk
TestCase subclass: CollectionContract [
  CollectionContract class >> isAbstract [ ^self == CollectionContract ]
  testNotEmpty [ self deny: self subject isEmpty ]
]
CollectionContract subclass: ArrayContract [ subject [ ^#(1 2) ] ]
```

## Tests paramétrés

Une méthode `test…:` à un argument avec `<data: #sélecteur>` est lancée une fois par donnée :

```smalltalk
squares [ ^#(#(2 4) #(3 9)) ]
testSquare: pair [ <data: #squares> self assert: pair first squared equals: pair last ]
```

## Échecs attendus

`expectedFailures` (côté classe) liste les sélecteurs de tests qui doivent échouer ; s'ils
réussissent, c'est un échec.

## Isolation

Un test marqué isolé tourne dans un conteneur remis à zéro depuis le système courant : rien de ce
qu'il fait (globales, classes, méthodes, objets) ne reste après lui. Toute une classe :
`isolated` côté classe → `true` ; une méthode : `<tag: #isolated>`. Coût : environ 0,1 s par test.
Dans un conteneur, pas de `Delay` ni de tranches de temps : le délai est la limite de temps du
conteneur.
