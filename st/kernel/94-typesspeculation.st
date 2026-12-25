"Typage, épique #214, étape 8 : les types comme points de départ de l'optimiseur adaptatif. Le
 profil des envois ne connaît que les sites déjà exécutés : un site d'une branche encore froide au
 moment de l'optimisation reste un envoi, et la version optimisée n'est pas refaite quand la
 branche chauffe. TypeSpeculation donne à l'optimiseur (Optimizer typeHints:) les classes des
 receveurs de ces sites d'après la base de faits (TypeFacts, étape 2 : interprétation des
 bytecodes, mêmes numéros de pc que le profil) : une classe sans sous-classe, ou les classes
 concrètes d'une petite hiérarchie (4 au plus, comme un site du profil). Le typage n'étant pas sûr,
 ces sites sont inlinés comme ceux du profil, derrière leurs gardes de classe : une garde qui ne
 passe pas retombe sur l'envoi normal, jamais de désoptimisation de plus. Les sites vus par le
 profil gardent les classes du profil.

   TypeSpeculation install: (TypeFacts package: 'Banque') run; yourself.
   TypeSpeculation uninstall."
Object subclass: TypeSpeculation [
  | facts memo maxClasses |
  TypeSpeculation class >> on: aTypeFacts [ ^self basicNew setFacts: aTypeFacts ]
  TypeSpeculation class >> install: aTypeFacts [ self armSentinel. ^Optimizer typeHints: (self on: aTypeFacts) ]
  "faits à jour (épique #413, étape 6) : une version de sentinel, liée à l'installation des faits,
   dépend de #'*facts*' ; le runtime la défait à toute installation ou tout retrait d'une méthode.
   Déliée : du code a changé depuis le calcul des faits, ils ne prouvent plus rien"
  TypeSpeculation class >> armSentinel [
    [Optimizer mirror
      linkOptimized: (StCompiler compile: 'sentinel [ | t | t := 1. ^t ]' in: TypeSpeculation install: false)
      for: TypeSpeculation >> #sentinel
      dependencies: {#'*facts*'}] on: Error do: [:e | nil]
  ]
  TypeSpeculation class >> isFresh [ ^(TypeSpeculation >> #sentinel) optimizedVersion notNil ]
  sentinel [ | t | t := 1. ^t ]
  TypeSpeculation class >> uninstall [ Optimizer typeHints: nil ]
  setFacts: aTypeFacts [ facts := aTypeFacts. memo := IdentityDictionary new. maxClasses := 4 ]
  facts [ ^facts ]
  "pc d'un envoi de aMethod -> classes possibles de son receveur (les sites sans type utile absents)"
  sitesOf: aMethod [
    ^memo at: aMethod ifAbsent: [| d |
      d := Dictionary new.
      (facts sitesOf: aMethod) keysAndValuesDo: [:pc :t | | cs |
        cs := self classesOf: t.
        cs isNil ifFalse: [d at: pc put: cs]].
      memo at: aMethod put: d]
  ]
  "classe exacte du receveur de l'envoi à pc de aMethod, prouvée par les faits : un seul membre, une
   référence (ni nil, ni protocole, ni métaclasse : la globale qui nomme une classe peut changer sans
   installer de méthode, ni self), une classe sans sous-classe ; nil sinon, ou si du code a changé
   depuis le calcul des faits. Une version qui s'en sert dépend de #'*facts*'"
  exactClassAt: pc in: aMethod [
    | t m c |
    TypeSpeculation isFresh ifFalse: [^nil].
    t := (facts sitesOf: aMethod) at: pc ifAbsent: [^nil].
    (t isAny or: [t isUnknown or: [t isNever]]) ifTrue: [^nil].
    t members size = 1 ifFalse: [^nil].
    m := t members first.
    (m class == TyRef and: [m isProtocol not]) ifFalse: [^nil].
    c := TypeEnvironment standard liveClassNamed: m name.
    (c isNil or: [c subclasses notEmpty or: [m name = 'Boolean']]) ifTrue: [^nil].
    ^c
  ]
  "classes concrètes d'un type (nil : any, protocole, nil, trop de classes, nom inconnu)"
  classesOf: t [
    | r |
    (t isAny or: [t isUnknown or: [t isNever]]) ifTrue: [^nil].
    r := OrderedCollection new.
    t members do: [:m | | cs |
      m isNilType ifFalse: [
        cs := self classesOfMember: m.
        cs isNil ifTrue: [^nil].
        cs do: [:c | (r includes: c) ifFalse: [r add: c]]]].
    (r isEmpty or: [r size > maxClasses]) ifTrue: [^nil].
    ^r asArray
  ]
  classesOfMember: m [
    | c leaves |
    (m isRef and: [m isProtocol not]) ifFalse: [^nil].
    c := TypeEnvironment standard liveClassNamed: m name.
    c isNil ifTrue: [^nil].
    m name = 'Boolean' ifTrue: [^{True. False}].
    leaves := (({c} , c allSubclasses asArray) select: [:k | k subclasses isEmpty]) asArray.
    "la classe elle-même peut avoir des instances (sauf une classe abstraite, qu'on ne sait pas dire) :
     gardée avec ses feuilles"
    (leaves includes: c) ifFalse: [leaves := {c} , leaves].
    leaves size > maxClasses ifTrue: [^nil].
    ^leaves
  ]
]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Array Dictionary Error False IdentityDictionary Object Optimizer OrderedCollection StCompiler True TyRef
  TypeEnvironment"
