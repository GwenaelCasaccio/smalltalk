"VmWorld (plan des conteneurs en VM, étape 6a) : budget avec suspension et reprise, temps, sortie
 cumulée et tronquée, taille de la réponse et du source, quota de mémoire Lisp, scellé, chargement,
 globales, modèle (copie d'un enfant qui attend) et remise à zéro"
Eval [
  | w a b r |
  w := VmWorld new.
  "budget : suspendu puis repris là où il en était"
  r := w evaluate: '| s | s := 0. 1 to: 300000 do: [:i | s := s + i]. s' budget: 200000.
  {r. w isSuspended. w suspendReason. w state} printNl.
  [r isNil] whileTrue: [r := w resume: 200000].
  {r. w isSuspended. w state} printNl.
  (w evaluate: '2 + 2' budget: 100000000) printNl.
  "une nouvelle demande abandonne l'évaluation suspendue (son processus est terminé dans l'enfant,
   ses ensure: s'exécutent) ; l'état du monde est gardé"
  w evaluate: 'Smalltalk at: #VmwKeep put: 5'.
  r := w evaluate: '[[true] whileTrue] ensure: [Smalltalk at: #VmwEnsured put: true]' budget: 5000000.
  {r. w isSuspended} printNl.
  {w evaluate: 'VmwKeep'. w isSuspended. w evaluate: 'Smalltalk at: #VmwEnsured ifAbsent: [false]'} printNl.
  "temps : l'évaluation est mise en pause (raison #time), on peut la reprendre ou détruire"
  w timeLimit: 200.
  r := w evaluate: '[true] whileTrue' budget: nil.
  {r. w isSuspended. w suspendReason} printNl.
  (w resume: nil) printNl.
  w kill.
  "sortie : cumulée depuis le dernier appel, tronquée à la limite"
  w := VmWorld new.
  w evaluate: 'Transcript show: ''un '''. w evaluate: 'Transcript show: ''deux'''.
  w output printNl.
  w output printNl.
  w outputLimit: 10.
  w evaluate: 'Transcript show: ''0123456789abcdef'''.
  {w output. w outputTruncated} printNl.
  "réponse et source trop grandes"
  w resultLimit: 1000.
  ([w evaluate: 'String new: 5000 withAll: $x' budget: nil] on: WorldError do: [:e | e messageText]) printNl.
  w sourceLimit: 50.
  ([w evaluate: '1 + 1 "' , (String new: 100 withAll: $y) , '"'] on: WorldError do: [:e | e messageText copyFrom: 1 to: 17]) printNl.
  w kill.
  "globales et chargement"
  w := VmWorld new.
  w at: 'VmwG' put: #(1 2 3).
  (w at: 'VmwG') printNl.
  (w at: 'VmwAbsent') printNl.
  w load: 'Object subclass: VmwPoint [ | x | x [ ^x ] x: v [ x := v ] ]'.
  (w evaluate: '(VmwPoint new x: 5; yourself) x') printNl.
  (Smalltalk includesKey: #VmwPoint) printNl.
  "quota de mémoire Lisp : dépassé, l'enfant meurt"
  w lispQuota: 20000.
  ([w evaluate: '1 to: 3000 do: [:i | Smalltalk at: (''vmwsym'' , i printString) asSymbol put: i]. 1'] on: WorldError do: [:e | e messageText]) printNl.
  w deathReason printNl.
  "scellé : ni classes, ni méthodes, ni globales, ni chargement ; le calcul marche"
  w := VmWorld new.
  w sealed: true.
  (w evaluate: '3 * 4') printNl.
  ([w evaluate: 'Object subclass: #VmwNo'] on: WorldError do: [:e | 'refusé']) printNl.
  ([w evaluate: 'Object compile: ''vmwNo [ ^1 ]'''] on: WorldError do: [:e | 'refusé']) printNl.
  ([w evaluate: 'Smalltalk at: #VmwNo put: 1'] on: WorldError do: [:e | 'refusé']) printNl.
  "compilé par l'enfant : les globales existantes se lisent, aucune nouvelle (épique #299, étape 7d)"
  (w evaluate: 'Array name') printNl.
  ([w evaluate: 'VmwNew := 1'] on: WorldError do: [:e | e messageText]) printNl.
  ([w load: 'Object subclass: VmwNo [ ]'] on: WorldError do: [:e | e messageText]) printNl.
  ([w sealed: false] on: WorldError do: [:e | e messageText]) printNl.
  "une globale existante ne s'écrit plus : ni affectation (STORE_GLOBAL, aussi dans une boucle traduite),
   ni value: sur son association ; elle se lit toujours (#337)"
  w := VmWorld new.
  w evaluate: 'Smalltalk at: #VmwSealProbe put: 1'.
  w sealed: true.
  ([w evaluate: 'VmwSealProbe := 7. VmwSealProbe'] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: '1 to: 300 do: [:i | VmwSealProbe := i]. VmwSealProbe'] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: '| a | a := [VmwSealProbe] method literals detect: [:l | l class == Association]. a value: 99. VmwSealProbe'] on: WorldError do: [:e | e messageText]) printNl.
  (w evaluate: 'VmwSealProbe + 1') printNl.
  w kill.
  "remise à zéro : neuf, limites et scellé gardés"
  w := VmWorld new.
  w evaluate: 'Smalltalk at: #VmwR put: 1'.
  w reset.
  (w evaluate: 'Smalltalk includesKey: #VmwR') printNl.
  w kill.
  "modèle : copie d'un enfant qui attend, faite avant une donnée de la session"
  VmWorld makeTemplate.
  Smalltalk at: #VmwSecret put: 'secret'.
  a := VmWorld fromTemplate.
  b := VmWorld fromTemplate.
  (a evaluate: 'Smalltalk includesKey: #VmwSecret') printNl.
  a evaluate: 'Smalltalk at: #VmwInA put: 1'.
  (b evaluate: 'Smalltalk includesKey: #VmwInA') printNl.
  (VmWorld template state) printNl.
  b reset.
  (b evaluate: '6 * 7') printNl.
  a kill. b kill
]
