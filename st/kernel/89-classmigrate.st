"Migrations entre formes (plan de l'historique des classes, étape 2).

 Une classe déclare comment passer d'une ancienne forme de ses instances à la suivante :
   Personne class >> shapeMigrations [
     ^{ShapeMigration from: #('nom' 'age') to: #('name' 'age') do: [:old :new | new at: 'name' put: (old at: 'nom')].
       ShapeMigration from: #('name' 'age') to: #('name' 'naissance') do: [:old :new | new at: 'naissance' put: 2026 - (old at: 'age')]}
   ]
 Une forme est désignée par la liste de tous les champs des instances, hérités compris, dans l'ordre
 (lisible, et ce que les sérialiseurs gardent déjà) ; la forme de départ d'une migration peut aussi
 l'être par son empreinte (String de 32 chiffres hexadécimaux, celle que le sérialiseur a notée).
 Avant le bloc, les champs de même nom sont recopiés ; le bloc reçoit l'ancien enregistrement (old)
 et le nouveau (new), des ShapeRecord (at:, at:ifAbsent:, at:put:, includes:, fieldNames).

 ShapeMigrator cherche un chemin de migrations de la forme enregistrée à la forme actuelle (en
 largeur : le plus court ; les formes intermédiaires sont celles des déclarations, sans historique)
 et l'applique : il rend les valeurs dans l'ordre des champs actuels, ou nil s'il n'y a pas de
 chemin (le sérialiseur garde alors son rapprochement par nom). Une erreur dans un bloc devient une
 MigrationError (classe, étape, message). Les migrations sont dans le code de l'image qui lit : deux
 images peuvent lire les mêmes données chacune avec les siennes."

Error subclass: MigrationError [
  | targetClass migration |
  targetClass [ ^targetClass ]
  targetClass: aClass [ targetClass := aClass ]
  migration [ ^migration ]
  migration: aMigration [ migration := aMigration ]
]

"enregistrement d'une forme : valeurs sous les noms de ses champs"
Object subclass: ShapeRecord [
  | names values |
  ShapeRecord class >> names: anArray values: vals [ ^self new setNames: anArray values: vals ]
  setNames: anArray values: vals [ names := anArray. values := vals ]
  fieldNames [ ^names ]
  values [ ^values ]
  includes: aName [ ^names includes: aName asString ]
  at: aName ifAbsent: aBlock [ | i | i := names indexOf: aName asString. ^i = 0 ifTrue: [aBlock value] ifFalse: [values at: i] ]
  at: aName [ ^self at: aName ifAbsent: [MigrationError signal: 'no field ' , aName asString , ' in this shape'] ]
  at: aName put: x [
    | i |
    i := names indexOf: aName asString.
    i = 0 ifTrue: [^MigrationError signal: 'no field ' , aName asString , ' in this shape'].
    ^values at: i put: x
  ]
  keysAndValuesDo: aBlock [ 1 to: names size do: [:i | aBlock value: (names at: i) value: (values at: i)] ]
  printOn: aStream [
    aStream nextPutAll: 'ShapeRecord('.
    self keysAndValuesDo: [:k :v | aStream nextPutAll: k; nextPutAll: ': '; print: v; space].
    aStream nextPut: $)
  ]
]

Object subclass: ShapeMigration [
  | from to block |
  "from : Array des noms des champs (ou empreinte de la forme de départ) ; to : Array des noms"
  ShapeMigration class >> from: aShape to: names do: aBlock [ ^self new setFrom: aShape to: names do: aBlock ]
  ShapeMigration class >> isHash: x [ ^x isString and: [x isSymbol not and: [x size = 32 and: [x allSatisfy: [:c | c isDigit or: [c between: $a and: $f]]]]] ]
  ShapeMigration class >> namesOf: anArray [
    ((anArray isKindOf: Array) and: [anArray allSatisfy: [:n | n isString]])
      ifFalse: [^MigrationError signal: 'a shape is an Array of field names'].
    ^(anArray collect: [:n | n asString]) asArray
  ]
  setFrom: aShape to: names do: aBlock [
    from := (ShapeMigration isHash: aShape) ifTrue: [aShape] ifFalse: [ShapeMigration namesOf: aShape].
    to := ShapeMigration namesOf: names.
    (aBlock isNil or: [aBlock numArgs = 2]) ifFalse: [^MigrationError signal: 'a migration block takes two arguments (old new)'].
    block := aBlock
  ]
  from [ ^from ]
  to [ ^to ]
  block [ ^block ]
  "part-elle de cette forme (noms des champs, et empreinte si elle est connue) ?"
  startsAt: names hash: aHash [ ^from isString ifTrue: [from = aHash] ifFalse: [from = names] ]
  "nouvel enregistrement de la forme to : champs de même nom recopiés, puis le bloc"
  apply: aRecord [
    | new |
    new := ShapeRecord names: to values: (to collect: [:n | aRecord at: n ifAbsent: [nil]]).
    block isNil ifFalse: [block value: aRecord value: new].
    ^new
  ]
  printOn: aStream [
    aStream nextPutAll: 'ShapeMigration('.
    from isString ifTrue: [aStream nextPutAll: (from copyFrom: 1 to: 8)] ifFalse: [aStream print: from].
    aStream nextPutAll: ' -> '; print: to; nextPut: $)
  ]
]

Object subclass: ShapeMigrator [
  | targetClass migrations target |
  ShapeMigrator class >> for: aClass [ ^self new setClass: aClass migrations: aClass shapeMigrations ]
  ShapeMigrator class >> for: aClass migrations: anArray [ ^self new setClass: aClass migrations: anArray ]
  "vers une autre forme que celle des instances (registre de données : les champs déclarés)"
  ShapeMigrator class >> for: aClass target: names [ ^(self for: aClass) setTarget: names ]
  setClass: aClass migrations: anArray [
    targetClass := aClass.
    migrations := anArray asArray.
    target := (aClass allInstVarNames collect: [:n | n asString]) asArray
  ]
  setTarget: names [ target := (names collect: [:n | n asString]) asArray ]
  target [ ^target ]
  migrations [ ^migrations ]
  "migrations à appliquer pour aller de la forme (noms, empreinte ou nil) à la forme actuelle : #()
   si c'est déjà elle, nil s'il n'y a pas de chemin"
  pathFrom: names hash: aHash [
    | start queue seen |
    start := (names collect: [:n | n asString]) asArray.
    start = target ifTrue: [^#()].
    queue := OrderedCollection new.
    seen := Set new.
    migrations do: [:m | (m startsAt: start hash: aHash) ifTrue: [queue add: {m to. {m}}]].
    [queue isEmpty] whileFalse: [| item key |
      item := queue removeFirst.
      key := self keyOf: (item at: 1).
      (seen includes: key) ifFalse: [
        seen add: key.
        (item at: 1) = target ifTrue: [^item at: 2].
        migrations do: [:m |
          (m from isString not and: [m from = (item at: 1)]) ifTrue: [queue add: {m to. (item at: 2) , {m}}]]]].
    ^nil
  ]
  keyOf: names [ ^names inject: '' into: [:a :n | a , n , ' '] ]
  "y a-t-il un chemin ?"
  canMigrate: names hash: aHash [ ^(self pathFrom: names hash: aHash) notNil ]
  "valeurs (dans l'ordre des champs actuels) obtenues des valeurs vals enregistrées sous les noms
   names (forme d'empreinte aHash, ou nil) ; nil s'il n'y a pas de chemin"
  migrate: vals names: names hash: aHash [
    | path rec |
    path := self pathFrom: names hash: aHash.
    path isNil ifTrue: [^nil].
    rec := ShapeRecord names: (names collect: [:n | n asString]) asArray values: vals asArray copy.
    path do: [:m |
      rec := [m apply: rec] on: Error do: [:e |
        (e isKindOf: MigrationError) ifTrue: [e targetClass isNil ifTrue: [e targetClass: targetClass]. e migration isNil ifTrue: [e migration: m]. e pass].
        ^MigrationError new targetClass: targetClass; migration: m;
          signal: 'migration of ' , targetClass name asString , ' ' , m printString , ' failed: ' , e messageText]].
    ^target collect: [:n | rec at: n ifAbsent: [nil]]
  ]
]

Behavior extend [
  "migrations entre les formes successives des instances (ShapeMigration) ; aucune par défaut"
  shapeMigrations [ ^#() ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Behavior Error Object OrderedCollection Set"
