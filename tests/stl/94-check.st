"Vérification contre un modèle : noms résolus dans le modèle (variables d'instance et de classe,
 globales), erreurs et avertissements, rien de créé dans le système vivant ; verify ; Browser"
Object subclass: Chk [
  | live |
  live [ ^live ]
]
Eval [
  | env base sub r d br ms |
  env := ModelEnvironment named: 'vérif'.
  env base: LiveEnvironment default.
  env load: 'Object subclass: Base [
  | a |
  Shared := 0.
  a [ ^a ]
]
Base subclass: Sub [
  | b |
  sum [ ^a + b ]
]
Object subclass: Chk [
  | model |
]' unit: 'v.st'.
  base := env classNamed: 'Base'.
  sub := env classNamed: 'Sub'.
  "variables d'instance : celles du modèle (héritées comprises), pas celles du système vivant"
  (sub check: 'm [ ^a + b ]') printNl.
  (sub check: 'm [ ^c ]') printNl.
  ((env classNamed: 'Chk') check: 'm [ ^model ]') printNl.
  ((env classNamed: 'Chk') check: 'm [ ^live ]') printNl.
  (Chk compile: 'probe [ ^live ]') printNl.
  "variables de classe : la classe, ses superclasses, et le côté classe"
  (sub check: 'm [ ^Shared ]') printNl.
  (sub classSide check: 'm [ Shared := 3 ]') printNl.
  (sub classSide check: 'm [ ^a ]') printNl.
  "globales : classes du modèle, globales de la base qui ne sont pas des classes ; majuscule inconnue = avertissement"
  (sub check: 'm [ ^Sub new ]') printNl.
  (sub check: 'm [ Transcript show: ''x''. ^Smalltalk ]') printNl.
  (sub check: 'm [ ^Inconnue new , Autre , Inconnue ]') printNl.
  (Smalltalk includesKey: #Inconnue) printNl.
  "autres erreurs du générateur"
  (sub check: 'm [ ^[:x | ^x] ]') printNl.
  (sub check: 'm [ self := 3 ]') printNl.
  (sub check: 'm [ inconnu := 3 ]') printNl.
  (sub check: 'm [ | t | t := 1. ^[:x | t + x + b] ]') printNl.
  (sub check: 'm [ ^ ]') printNl.
  "une méthode nommée error n'est pas une erreur"
  (sub check: 'error [ ^1 ]') printNl.
  r := sub compile: 'error [ ^1 ]' ifFail: [:e | e messageText].
  r printNl.

  "compile:ifFail: : refus des erreurs, avertissements gardés"
  r := sub compile: 'bad [ ^zzz ]' ifFail: [:e | 'refusé : ' , e messageText].
  r printNl.
  (sub includesSelector: #bad) printNl.
  r := sub compile: 'warn [ ^Plus new ]' ifFail: [:e | e messageText].
  r warnings printNl.
  (sub methodAt: #sum) warnings printNl.
  "rien n'est installé dans le système vivant"
  (Smalltalk includesKey: #Sub) printNl.
  (Smalltalk includesKey: #Plus) printNl.

  "verify : après un changement de structure (b retiré), les méthodes qui l'utilisent sont en erreur"
  env verify size printNl.
  env defineClass: 'Sub' superclass: 'Base' instVarNames: #() classVarNames: #() unit: 'v.st'.
  ms := env verify.
  (ms collect: [:a | a key printString , ' : ' , a value]) asArray printNl.
  "les classes importées (Object ici) ne sont pas vérifiées"
  ((ms collect: [:a | a key methodClass name]) includes: 'Object') printNl.

  "Browser sur le modèle"
  d := Desktop on: (Screen width: 100 height: 30).
  br := Browser openIn: d on: env.
  ((br menuEntries collect: [:e | e key]) includes: 'Vérifier le modèle') printNl.
  br selectClass: (env classNamed: 'Base').
  br source text: 'mot [ ^Nouveau , Autre ]'.
  br accept printNl.
  d message printNl.
  br source text: 'mot2 [ ^b ]'.
  br accept printNl.
  d message printNl.
  br verifyModel.
  d message printNl.
  d active title printNl.
  br problemList list labels asArray printNl.
  "modèle sans problème"
  br := Browser openIn: d on: (ModelEnvironment named: 'vide').
  br verifyModel.
  d message printNl.
  "sur le système vivant, rien à vérifier"
  (Browser openIn: d) verifyModel.
  d message printNl
]
