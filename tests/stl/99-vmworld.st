"Conteneurs en VM (VmWorld) : copie du système dans une VM à part, green ou native ; évaluation,
 isolation, sortie, erreurs, valeur non copiable, budget d'instructions, capacités, imbrication,
 parent non bloqué, délai, destruction"
Eval [
  | w n r k |
  #(#green #native #pool) do: [:p |
    w := p = #green ifTrue: [VmWorld new] ifFalse: [p = #native ifTrue: [VmWorld native] ifFalse: [VmWorld pooled]].
    Transcript showCr: '--- ' , p , ' ' , w placement printString.
    (w evaluate: '3 + 4') printNl.
    (w evaluate: '#(1 $a ''b'' #c) , #(nil true)') printNl.
    "mémoire à part : une globale créée dans l'enfant n'existe pas dans l'hôte"
    (w evaluate: 'Smalltalk at: #VmwZ put: 42. VmwZ') printNl.
    (Smalltalk includesKey: #VmwZ) printNl.
    (w evaluate: 'VmwZ + 1') printNl.
    "sortie du Transcript de l'évaluation"
    (w evaluate: 'Transcript show: ''dans l''''enfant''. 5') printNl.
    w output printNl.
    "erreur : WorldError, l'enfant reste vivant"
    ([w evaluate: '1/0'] on: WorldError do: [:e | e messageText]) printNl.
    ([w evaluate: '3 +'] on: WorldError do: [:e | 'compilation']) printNl.
    w isAlive printNl.
    "valeur non copiable : son printString"
    (w evaluate: 'Object new') printNl.
    "imbrication : l'enfant crée son propre conteneur"
    (w evaluate: '(VmWorld new) evaluate: ''6 * 7''') printNl.
    (w evaluate: '(VmWorld native) evaluate: ''6 * 8''') printNl.
    (w evaluate: '(VmWorld pooled) evaluate: ''6 * 9''') printNl.
    "le parent n'est pas bloqué pendant que l'enfant calcule"
    r := w evaluateLater: '| s | s := 0. 1 to: 200000 do: [:i | s := s + i]. s'.
    n := 0.
    [r isReady] whileFalse: [n := n + 1. (Delay forMilliseconds: 1) wait].
    r value printNl.
    (n > 0) printNl.
    "délai dépassé : le conteneur est détruit"
    ([w evaluate: '[true] whileTrue' timeoutMs: 300] on: WorldError do: [:e | e messageText]) printNl.
    w state printNl.
    ([w evaluate: '1'] on: WorldError do: [:e | 'mort']) printNl].
  "budget d'instructions : au-delà, l'enfant meurt"
  w := VmWorld spawn: 'limit=20000000'.
  (w evaluate: '1 + 1') printNl.
  ([w evaluate: '[true] whileTrue'] on: WorldError do: [:e | e messageText]) printNl.
  w state printNl.
  w deathReason printNl.
  "capacités retirées : pas de conteneur dans le conteneur (ni chez ses descendants)"
  w := VmWorld spawn: 'nospawn'.
  ([w evaluate: 'VmWorld new'] on: WorldError do: [:e | e messageText]) printNl.
  w kill.
  w := VmWorld spawn: 'nonative'.
  ([w evaluate: 'VmWorld native'] on: WorldError do: [:e | e messageText]) printNl.
  ([w evaluate: 'VmWorld pooled'] on: WorldError do: [:e | e messageText]) printNl.
  (w evaluate: '(VmWorld new) evaluate: ''[VmWorld native] on: WorldError do: [:e | #refuse]''') printNl.
  w kill.
  "options fausses"
  ([VmWorld spawn: 'limit=x'] on: WorldError do: [:e | 'refusé']) printNl.
  "plusieurs conteneurs à la fois"
  k := (1 to: 4) collect: [:i | VmWorld new].
  (k collect: [:x | x evaluate: x id printString , ' * 10']) printNl.
  k do: [:x | x kill].
  (k collect: [:x | x state]) printNl
]
