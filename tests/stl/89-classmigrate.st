"Migrations entre formes, étape 2 : déclarations, chemin le plus court entre la forme enregistrée et
 l'actuelle, champs de même nom recopiés, départ par empreinte, pas de chemin, erreurs"
Object subclass: Personne [
  | name naissance |
  Personne class >> shapeMigrations [
    ^{ShapeMigration from: #('nom' 'age') to: #('name' 'age') do: [:old :new | new at: 'name' put: (old at: 'nom')].
      ShapeMigration from: #('name' 'age') to: #('name' 'naissance') do: [:old :new | new at: 'naissance' put: 2026 - (old at: 'age')].
      ShapeMigration from: '0123456789abcdef0123456789abcdef' to: #('nom' 'age') do: [:old :new | new at: 'age' put: 0].
      "un détour plus long, jamais pris"
      ShapeMigration from: #('nom' 'age') to: #('x') do: nil.
      ShapeMigration from: #('x') to: #('name' 'naissance') do: [:old :new | new at: 'name' put: 'détour']}
  ]
]
Eval [
  | m r |
  m := ShapeMigrator for: Personne.
  Transcript showCr: m target printString.
  "déjà la forme actuelle : rien à faire"
  Transcript showCr: {(m pathFrom: #('name' 'naissance') hash: nil) size. m migrate: #('Ana' 1990) names: #('name' 'naissance') hash: nil} printString.
  "deux étapes ; le détour n'est pas pris"
  Transcript showCr: (m pathFrom: #('nom' 'age') hash: nil) size printString.
  Transcript showCr: (m migrate: #('Ana' 30) names: #('nom' 'age') hash: nil) printString.
  Transcript showCr: (m migrate: #('Bob' 40) names: #(#name #age) hash: nil) printString.
  "départ par l'empreinte de la forme notée par le sérialiseur (noms inconnus des déclarations)"
  Transcript showCr: (m migrate: #('Cy') names: #('nom') hash: '0123456789abcdef0123456789abcdef') printString.
  "pas de chemin"
  Transcript showCr: {m migrate: #(1) names: #('autre') hash: nil. m canMigrate: #('autre') hash: nil} printString.
  "une erreur dans un bloc"
  r := [m migrate: #('Ana' 'trente') names: #('nom' 'age') hash: nil. #none] on: MigrationError do: [:e |
    {e class name. e targetClass name. e migration to. (e messageText includesSubstring: 'failed')}].
  Transcript showCr: r printString.
  "un champ absent de la forme"
  r := [(ShapeMigrator for: Personne migrations: {ShapeMigration from: #('a') to: #('name' 'naissance') do: [:old :new | new at: 'zz' put: 1]})
      migrate: #(1) names: #('a') hash: nil] on: MigrationError do: [:e | e messageText].
  Transcript showCr: r printString.
  "déclarations refusées"
  r := [ShapeMigration from: 'abc' to: #('a') do: nil] on: MigrationError do: [:e | e messageText].
  Transcript showCr: r printString.
  r := [ShapeMigration from: #('a') to: #('b') do: [:x | x]] on: MigrationError do: [:e | e messageText].
  Transcript showCr: r printString.
  Transcript showCr: Object shapeMigrations printString.
  Transcript showCr: (ShapeRecord names: #('a' 'b') values: {1. 'x'}) printString
]
