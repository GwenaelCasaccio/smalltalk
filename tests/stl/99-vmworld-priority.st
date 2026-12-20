"Priorités des conteneurs (plan des priorités, étape 5) : priority / priority:, option de
 création, vue de l'intérieur, gardée par les copies et la remise à zéro ; parts du processeur de
 deux conteneurs qui comptent en même temps ; WorldSession : tranches proportionnelles au poids,
 limite de temps sur toute l'évaluation (reprises comprises)"
Eval [
  | w c r a b ra rb s q |
  w := VmWorld new.
  {w priority. w weight} printNl.
  w priority: 7.
  {w priority. w weight. w evaluate: 'VmWorld ownPriority'} printNl.
  ([w priority: 0] on: WorldError do: [:e | e messageText]) printNl.
  ([w priority: 10] on: WorldError do: [:e | e messageText]) printNl.
  ([w priority: 'x'] on: WorldError do: [:e | e messageText]) printNl.
  "un conteneur ne change pas la sienne"
  (w evaluate: 'VmWorld primPriority: 0 set: 9') printNl.
  "remise à zéro : priorité reposée ; copie : celle de sa source"
  w reset.
  w priority printNl.
  w evaluate: 'nil'. w pause.
  c := VmWorld cloneOf: w.
  c priority printNl.
  c kill. w kill.
  c := VmWorld spawn: 'priority=3'.
  c priority printNl.
  c kill.
  ([VmWorld spawn: 'priority=12'] on: WorldError do: [:e | 'refusé']) printNl.

  "parts : deux conteneurs green tournent jusqu'à une même échéance (horloge commune de l'arbre,
   fixée par l'hôte : la compilation de la demande d'un conteneur peu prioritaire est lente aussi),
   après une première évaluation (mise en route) ; part = instructions de la VM faites (op
   INSTR_COUNT 74 : un tour de boucle Smalltalk n'a pas le même coût dans les deux)"
  a := VmWorld new. b := VmWorld new.
  "le code de la mesure est compilé une fois dans chaque conteneur : une demande mesurée n'est plus
   qu'un envoi (compiler une demande entière dans le conteneur le moins prioritaire lui prenait une
   partie de sa fenêtre, d'autant plus que le noyau est gros : rapport 9/5 de 39 sous ST_GC_VERIFY)"
  "la mesure commence à une heure commune, 500 ms après la demande : chacun a compilé la sienne avant
   (le compilateur Smalltalk du conteneur, épique #299, étape 7d, y passe plusieurs ms ; sous
   ST_GC_STEP, le moins prioritaire y perdait presque toute sa fenêtre) ; attente active, comme la
   mesure (un conteneur qui dort ne garde pas la même part)"
  {a. b} do: [:x | (x evaluate: 'Smalltalk at: #Measure put: [:start :end | | i0 | [Delay millisecondClock < start] whileTrue: []. i0 := Fs primSys: 74 a: '''' b: ''''. [Delay millisecondClock < end] whileTrue: []. (Fs primSys: 74 a: '''' b: '''') - i0]. 0')].
  q := [:ms | | t | t := Delay millisecondClock + 500. 'Measure value: ' , t printString , ' value: ' , (t + ms) printString].
  "mise en route : une première évaluation de chacun en même temps (sans elle, avec un petit eden
   (ST_GC_YOUNG), le premier servi perd jusqu'à 10 % de sa part)"
  ra := a evaluateLater: (q value: 20). rb := b evaluateLater: (q value: 20).
  ra value. rb value.
  ra := a evaluateLater: (q value: 300). rb := b evaluateLater: (q value: 300).
  r := ra value * 10 // (rb value max: 1).
  {'5/5 ×10'. r between: 9 and: 11. ra value > 1000000} printNl.
  a priority: 9.
  ra := a evaluateLater: (q value: 500). rb := b evaluateLater: (q value: 500).
  r := ra value // (rb value max: 1).
  "théorie : 16 ; mesuré 15 à 16 (interprété, JIT et optimiseur à seuil 1, variantes du GC), la
   compilation de la demande étant faite avant la fenêtre"
  {'9/5'. r between: 12 and: 24} printNl.
  a priority: 5. b priority: 6.
  "jusqu'à trois mesures : sous ST_GC_VERIFY, une disposition précise du tas (dès un fichier de plus
   dans le noyau, sans code exécuté) donne une fois un rapport hors de la fourchette ; la mesure
   suivante est juste"
  r := 0.
  1 to: 3 do: [:k | (r between: 17 and: 23) ifFalse: [
    ra := a evaluateLater: (q value: 300). rb := b evaluateLater: (q value: 300).
    r := rb value * 10 // (ra value max: 1)]].
  {'6/5 ×10'. r between: 17 and: 23} printNl.
  a kill. b kill.

  "WorldSession : tranche = 10 millions d'instructions × poids / 16"
  w := VmWorld new.
  s := WorldSession adopt: w named: 'prio' base: 'clone'.
  w priority: 9. s sliceBudget printNl.
  w priority: 1. s sliceBudget printNl.
  w priority: 5. s sliceBudget printNl.
  "limite de temps de 1000 ms pour toute l'évaluation : chaque lancement ou reprise rend la main
   après 300 ms (maxMs) ; les reprises finissent par atteindre la limite (le temps des autres
   processus de l'hôte entre deux tranches ne compte pas), la suivante est refusée ; la limite
   compte aussi la compilation de l'enveloppe de WorldSession par le conteneur (≈ 230 ms : épique
   #299, étape 7d)"
  WorldSession maxMs: 300.
  w timeLimit: 1000.
  r := s run: '[true] whileTrue'.
  {r isSuspended. w suspendReason} printNl.
  c := 0.
  [r isSuspended and: [w suspendReason == #budget and: [c < 20]]] whileTrue: [r := s resume. c := c + 1].
  {r isSuspended. w suspendReason. s isOutOfTime. s elapsed between: 1000 and: 1100. c between: 2 and: 6} printNl.
  r := s resume.
  {r isError. r text} printNl.
  "une nouvelle évaluation repart avec toute la limite"
  "le conteneur compile lui-même l'évaluation (épique #299, étape 7d) : elle peut dépasser une tranche"
  r := s run: '3 + 4'.
  [r isSuspended and: [w suspendReason == #budget]] whileTrue: [r := s resume].
  r text printNl.
  (s elapsed < 1000) printNl.
  w timeLimit printNl.
  WorldSession maxMs: 30000.
  s forget
]
