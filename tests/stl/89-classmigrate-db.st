"Migrations entre formes, étape 3 : la base objet applique la chaîne des migrations déclarées au
 chargement d'une forme dépassée (après le lot, avant dbMigrateFrom:), sans réécrire l'objet tant
 qu'on ne le modifie pas (upgrade réécrit tout) ; départ par empreinte ; deux images aux migrations
 différentes ; une erreur est une DbError"
Object subclass: MgPerson [ | nom age | ]
Object subclass: MgTemp [ | celsius | ]

Eval [
  | db v h1 r mk redefine person outdated |
  mk := [:cls :pairs | | o mm |
    o := cls new. mm := ObjectMirror on: o.
    pairs do: [:a | mm fieldNamed: a key put: a value].
    o].
  "une nouvelle forme : la classe est remplacée sous son nom (Smalltalk at: pour la nouvelle)"
  redefine := [:name :ivars | Smalltalk removeKey: name. Object subclass: name instanceVariableNames: ivars classVariableNames: '' package: 'tests'. Smalltalk at: name].
  person := [:o | | m | m := ObjectMirror on: o. m fieldNames collect: [:n | m fieldNamed: n]].
  outdated := [:d | (d allOids asArray select: [:oid | (d schema infoAt: (d classIdOf: (d latestRecord: oid))) isOutdated]) size].
  db := ObjectDB open: '/mg'.
  db transaction: [
    db at: #p1 put: (mk value: MgPerson value: {'nom' -> 'Ada'. 'age' -> 36}).
    db at: #t put: (mk value: MgTemp value: {'celsius' -> 20})].
  h1 := MgTemp dbShapeHash.
  "deuxième forme de MgPerson, un objet écrit sous elle"
  redefine value: #MgPerson value: 'name age'.
  db close.
  db := ObjectDB open: '/mg'.
  db transaction: [db at: #p2 put: (mk value: (Smalltalk at: #MgPerson) value: {'name' -> 'Bob'. 'age' -> 40})].
  db close.
  "troisième forme, et les migrations : nom -> name, puis âge -> naissance ; MgTemp par l'empreinte"
  redefine value: #MgPerson value: 'name naissance'.
  (Smalltalk at: #MgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'') to: #(''name'' ''age'') do: [:old :new | new at: ''name'' put: (old at: ''nom'')].
      ShapeMigration from: #(''name'' ''age'') to: #(''name'' ''naissance'') do: [:old :new | new at: ''naissance'' put: 2026 - (old at: ''age'')]} ]'.
  redefine value: #MgTemp value: 'kelvin'.
  (Smalltalk at: #MgTemp) class compile: 'shapeMigrations [
    ^{ShapeMigration from: ''' , h1 , ''' to: #(''kelvin'') do: [:old :new | new at: ''kelvin'' put: (old at: ''celsius'') + 273]} ]'.
  "dbMigrateFrom: passe encore, après les migrations"
  (Smalltalk at: #MgTemp) compile: 'dbMigrateFrom: old [ (old includes: ''celsius'') ifTrue: [kelvin := kelvin + 1] ]'.
  v := ObjectDB read: '/mg'.
  Transcript showCr: {person value: (v at: #p1). person value: (v at: #p2). person value: (v at: #t)} printString.
  v close.
  "lu sans être réécrit : les deux formes de MgPerson et celle de MgTemp restent dépassées"
  db := ObjectDB open: '/mg'.
  Transcript showCr: {person value: (db at: #p1). outdated value: db} printString.
  "modifié : réécrit dans la forme actuelle"
  db transaction: [db touch: (db at: #p2)].
  Transcript showCr: (outdated value: db) printString.
  db close.
  "une autre image, d'autres migrations (sans chemin pour la forme d'origine : rapprochement par nom)"
  (Smalltalk at: #MgPerson) class compile: 'shapeMigrations [ ^#() ]'.
  v := ObjectDB read: '/mg'.
  Transcript showCr: {person value: (v at: #p1). person value: (v at: #p2)} printString.
  v close.
  "une migration qui échoue"
  (Smalltalk at: #MgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'') to: #(''name'' ''naissance'') do: [:old :new | new at: ''naissance'' put: 2026 - (old at: ''nom'')]} ]'.
  v := ObjectDB read: '/mg'.
  r := [v at: #p1. #none] on: DbError do: [:e | (e messageText includesSubstring: 'MgPerson') & (e messageText startsWith: 'db: migration')].
  Transcript showCr: r printString.
  v close.
  "upgrade : tout dans la forme actuelle (migrations reprises)"
  (Smalltalk at: #MgPerson) class compile: 'shapeMigrations [
    ^{ShapeMigration from: #(''nom'' ''age'') to: #(''name'' ''naissance'') do: [:old :new | new at: ''name'' put: (old at: ''nom''). new at: ''naissance'' put: 2026 - (old at: ''age'')]} ]'.
  db := ObjectDB open: '/mg'.
  Transcript showCr: db upgrade printString.
  Transcript showCr: {outdated value: db. person value: (db at: #p1)} printString.
  db close
]
