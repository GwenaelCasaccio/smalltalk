"Typage : un temporaire sans type écrit prend le type (élargi) de sa première affectation non nil ;
 une affectation d'un autre type est signalée ; nil reste permis (le type admet nil) ; une valeur any
 ne fixe ni ne contredit rien ; <var:> garde la priorité"
Eval [
  | show |
  show := [:problems | problems isEmpty ifTrue: ['(aucun)' displayNl] ifFalse: [problems do: [:p | p printString displayNl]]].
  "réaffecté avec un autre type"
  show value: (TypeChecker checkMethod: 'foo [ | t | t := 3. t := ''a''. ^t ]' in: Object).
  "même type, élargi : SmallInteger puis Integer"
  show value: (TypeChecker checkMethod: 'foo [ | t | t := 3. t := t + 1. ^t ]' in: Object).
  "Boolean : true puis false"
  show value: (TypeChecker checkMethod: 'foo [ | t | t := true. t := false. ^t ]' in: Object).
  "nil d'abord, puis le premier type ; nil ensuite reste permis"
  show value: (TypeChecker checkMethod: 'foo [ | t | t := nil. t := 3. t := nil. t := ''a''. ^t ]' in: Object).
  "même classe acceptée, autre classe refusée"
  show value: (TypeChecker checkMethod: 'foo [ | t | t := OrderedCollection new. t := OrderedCollection new. ^t ]' in: Object).
  show value: (TypeChecker checkMethod: 'foo [ | t | t := OrderedCollection new. t := Array new. ^t ]' in: Object).
  "any (argument non typé) : ne fixe rien (3 fixe ensuite, 'a' le contredit), ne contredit rien"
  show value: (TypeChecker checkMethod: 'foo: x [ | t | t := x. t := 3. t := ''a''. ^t ]' in: Object).
  show value: (TypeChecker checkMethod: 'foo: x [ | t | t := 3. t := x. ^t ]' in: Object).
  "une union d'abord (branche) : les membres suivants doivent y entrer"
  show value: (TypeChecker checkMethod: 'foo: b [ | t | t := b ifTrue: [3] ifFalse: [''a'']. t := ''b''. t := #(1). ^t ]' in: Object).
  "<var:> l'emporte (déjà vérifié par son type écrit)"
  show value: (TypeChecker checkMethod: 'foo [ | t | <var: #t type: ''Integer | String''> t := 3. t := ''a''. ^t ]' in: Object).
  "les deux méthodes du noyau corrigées"
  show value: ((TypeChecker checkClass: OutlineNode) select: [:p | (p message indexOfSubstring: 'première affectation') > 0]).
  show value: ((TypeChecker checkClass: StCompiler) select: [:p | (p message indexOfSubstring: 'première affectation') > 0])
]
