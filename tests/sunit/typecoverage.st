"Cliquet de la couverture des types (épique #214, étape 3, docs/types.md) : part des méthodes dont la
 signature est déclarée (pragmas, déclarations à part, en remontant) et des variables d'instance
 déclarées, pour les paquets de base. Une couverture ne peut que monter : quand elle monte, relever
 le plancher ici ; la baisser demande une raison écrite dans le journal (docs/journal/types.md)."
TestCase subclass: TypeCoverageTest [
  Coverage := nil.
  TypeCoverageTest class >> defaultTimeoutMs [ ^120000 ]
  TypeCoverageTest class >> coverage [
    ^Coverage ifNil: [Coverage := TypeCoverage packages: (self floors collect: [:f | f at: 1])]
  ]
  "{paquet. méthodes %. variables %} (2026-12-16 : signatures et variables tirées des faits, relues ;
   2026-12-17 : paquets à setters, types extraits par inférence et validés, 99-xtypesextracted.st;
   2026-12-31: the files packages of epic #573 at their measured coverage, to keep it from dropping)"
  TypeCoverageTest class >> floors [
    ^#(#('Noyau-Collections' 69 52) #('Noyau-Dates' 75 20) #('Noyau-Exceptions' 53 13) #('Noyau-Flux' 82 0)
       #('Noyau-Nombres' 81 17) #('Noyau-Objets' 55 0) #('Noyau-Texte' 88 100)
       #('Agenda' 58 66) #('Tableur' 57 81) #('Discussion' 40 52) #('Bureau-Composants' 59 57) #('Données-Registre' 32 51)
       #('Système-Fichiers' 5 0) #('Outils-Fichiers' 2 0))
  ]
  testMethodsAboveFloor [
    self class floors do: [:f |
      self assert: ((self class coverage methodPercentOf: (f at: 1)) >= (f at: 2))
        description: (f at: 1) , ' : méthodes déclarées sous le plancher ' , (f at: 2) printString , ' %']
  ]
  testIvarsAboveFloor [
    self class floors do: [:f |
      self assert: ((self class coverage ivarPercentOf: (f at: 1)) >= (f at: 3))
        description: (f at: 1) , ' : variables déclarées sous le plancher ' , (f at: 3) printString , ' %']
  ]
  "le rapport nomme chaque paquet mesuré, et le total"
  testReport [
    | r |
    r := self class coverage report.
    self class floors do: [:f | self assert: (r includesSubstring: (f at: 1) , ' : méthodes ')].
    self assert: (r includesSubstring: 'total : méthodes ')
  ]
]
