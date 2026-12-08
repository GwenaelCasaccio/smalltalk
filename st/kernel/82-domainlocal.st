"État par domaine (plan « sans globales, primitives explicites », étape 6). Une variable de classe
 d'une classe partagée est vue par tous les domaines : l'hôte et chaque vat léger (ses processus ont
 leur vat, Process>>vat). Un cache, un registre de session... qui ne doit pas passer d'un domaine à
 l'autre se range dans un DomainLocal : une case par domaine, créée au premier usage dans ce domaine
 (payée seulement là où on s'en sert), jamais vue des autres ; la case d'un vat disparaît avec lui
 (référence faible).
     Cache := DomainLocal new.
     Cache value ifNil: [Cache value: self compute]      ou      Cache ifAbsentPut: [self compute]
 Une variable de classe modifiable qui doit vraiment être commune à tous les domaines (registre du
 système, file des Delay...) se déclare : Foo class >> sharedVariables [ ^#(#Var) ] ; le canal
 entre domaines se voit alors dans le code et dans les outils (BindingInventory sharedClassVariables).
 tests/sunit/inventory.st borne le nombre de variables de classe modifiables qui ne sont ni l'un
 ni l'autre (cliquet : il ne peut que baisser)."
Object subclass: DomainLocal [
  | host vats lock |
  DomainLocal class >> new [ ^self basicNew init ]
  init [ vats := OrderedCollection new. lock := Semaphore forMutualExclusion ]
  "le domaine du processus actif : son vat léger, nil pour l'hôte"
  DomainLocal class >> currentDomain [ ^Processor activeProcess vat ]
  value [
    | d |
    d := self class currentDomain.
    d isNil ifTrue: [^host].
    ^lock critical: [(self entryFor: d) ifNil: [nil] ifNotNil: [:e | e value]]
  ]
  value: anObject [
    | d |
    d := self class currentDomain.
    d isNil ifTrue: [^host := anObject].
    ^lock critical: [
      (self entryFor: d)
        ifNil: [vats add: (WeakRef on: d) -> anObject]
        ifNotNil: [:e | e value: anObject].
      anObject]
  ]
  ifAbsentPut: aBlock [ ^self value ifNil: [self value: aBlock value] ]
  "la case du domaine d (les cases des vats morts sont retirées en passant)"
  entryFor: d [
    | found |
    found := nil.
    vats copy do: [:e | | v |
      v := e key value.
      v isNil ifTrue: [vats remove: e ifAbsent: [nil]].
      v == d ifTrue: [found := e]].
    ^found
  ]
  "domaines qui ont une case (l'hôte compté s'il en a une valeur) : outils, tests"
  size [ ^(lock critical: [(vats select: [:e | e key value notNil]) size]) + (host isNil ifTrue: [0] ifFalse: [1]) ]
  printOn: aStream [ aStream nextPutAll: 'a DomainLocal('; print: self value; nextPut: $) ]
]

Behavior extend [
  "variables de classe modifiables partagées par tous les domaines, déclarées (étape 6) : registres
   du système, files communes ; toute autre variable modifiable est une constante ou un DomainLocal"
  sharedVariables [ ^#() ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Behavior Object OrderedCollection Processor Semaphore WeakRef"
