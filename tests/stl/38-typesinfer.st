"Typage : inférence du résultat des méthodes non annotées (par leurs bytecodes) ; union sur les
 redéfinitions des sous-classes ; au-delà de 4 implémentations : any ; borne par les messages reçus
 (receveur any : classes qui comprennent tous les messages qu'il reçoit, résultats concordants) ;
 rétrécissement de (v := e) notNil et d'une variable d'instance réaffectée ; inférence coupée : any"
Object subclass: TyInfA [
  | flag |
  count [ ^3 ]
  label [ ^'a' ]
  maybe [ ^flag ifTrue: [nil] ifFalse: ['a'] ]
  loop [ | n | n := 0. 1 to: 3 do: [:i | n := n + i]. ^n ]
  me [ ^self ]
  viaSend [ ^self loop + 1 ]
  tyInfOnly [ ^'seul' ]
  tyInfShared [ ^'chaîne' ]
  tyInfSame [ ^4 ]
]
TyInfA subclass: TyInfB [
  count [ ^'x' ]
]
Object subclass: TyInfC [
  tyInfShared [ ^5 ]
  tyInfSame [ ^7 ]
]
Object subclass: TyInfM1 [ tyInfMega [ ^1 ] ]
TyInfM1 subclass: TyInfM2 [ tyInfMega [ ^2 ] ]
TyInfM1 subclass: TyInfM3 [ tyInfMega [ ^3 ] ]
TyInfM1 subclass: TyInfM4 [ tyInfMega [ ^4 ] ]
TyInfM4 subclass: TyInfM5 [ tyInfMega [ ^5 ] ]
Eval [
  | env show r |
  env := TypeEnvironment standard.
  env inferEnabled: true.
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  "résultats inférés"
  #(#count #label #maybe #loop #me #viaSend) do: [:s | (s , ' -> ' , (env inferredResultOf: s in: TyInfA) printString) displayNl].
  "union sur les redéfinitions"
  (env inferredResultOf: #count class: TyInfA subclasses: true) printString displayNl.
  (env inferredResultOf: #count class: TyInfB subclasses: true) printString displayNl.
  "plus de 4 implémentations : any"
  (env inferredResultOf: #tyInfMega class: TyInfM1 subclasses: true) printString displayNl.
  (env inferredResultOf: #tyInfMega class: TyInfM4 subclasses: true) printString displayNl.
  "un envoi à self d'une classe avec sous-classes voit l'union"
  show value: (TypeChecker checkMethod: 'foo [ ^self count + 1 ]' in: TyInfA).
  "un résultat inféré sert au vérificateur"
  show value: (TypeChecker checkMethod: 'foo [ ^self label + 1 ]' in: TyInfB).
  show value: (TypeChecker checkMethod: 'foo [ ^self maybe size ]' in: TyInfB).
  "rétrécissement d'une affectation en condition"
  show value: (TypeChecker checkMethod: 'foo [ | v | [(v := self maybe) notNil] whileTrue: [v size] ]' in: TyInfB).
  "une affectation à une variable d'instance non annotée efface son rétrécissement"
  show value: (TypeChecker checkMethod: 'foo [ flag isNil ifTrue: [flag := Dictionary new. #(1) do: [:x | flag at: x put: 1]]. ^flag ]' in: TyInfA).
  "messages reçus : un seul définisseur, ou des résultats concordants"
  show value: (TypeChecker checkMethod: 'foo: x [ ^x tyInfOnly + 1 ]' in: Object).
  show value: (TypeChecker checkMethod: 'foo: x [ ^x tyInfSame , ''a'' ]' in: Object).
  "résultats discordants : any, rien n'est signalé"
  show value: (TypeChecker checkMethod: 'foo: x [ ^x tyInfShared + 1 ]' in: Object).
  "inférence coupée"
  env inferEnabled: false.
  show value: (TypeChecker checkMethod: 'foo [ ^self label + 1 ]' in: TyInfB).
  env inferEnabled: true.
  show value: (TypeChecker checkMethod: 'foo [ ^self label + 1 ]' in: TyInfB)
]
