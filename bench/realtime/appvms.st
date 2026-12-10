"Applications du bureau en VM séparée, étape 0 : ce que coûte une VM enfant pour une application,
 l'aller-retour d'un événement et d'un redessin par le lien, et ce que devient l'hôte quand l'enfant
 meurt. Lancer : ./target/release/st bench/realtime/appvms.st (temps réel ; lit /proc/self/status
 pour la mémoire du processus, n'écrit aucun fichier)."
Object subclass: AppVmBench [
  AppVmBench class >> rssKb [
    | s i |
    s := [Fs read: '/proc/self/status'] on: Error do: [:e | ^nil].
    s splitLines do: [:l |
      (l startsWith: 'VmRSS:') ifTrue: [
        i := (l copyFrom: 7 to: l size) trimSeparators.
        ^(i copyFrom: 1 to: (i indexOf: $ ) - 1) asNumber]].
    ^nil
  ]
  AppVmBench class >> us: aBlock times: k [ | t0 | t0 := Delay clock. k timesRepeat: aBlock. ^Delay clock - t0 // k ]
  AppVmBench class >> show: aString [ Transcript showCr: aString ]
]

"gestionnaire côté enfant : une touche reçue rend les rangées redessinées"
Object subclass: AppVmScreen [
  | rows |
  rows: n [ rows := (1 to: n) collect: [:i | String new: 80 withAll: $x] ]
  rpcRequest: aMethod arguments: args [
    aMethod = 'key' ifTrue: [^(1 to: args first) collect: [:i | rows at: i]].
    ^nil
  ]
  rpcNotification: aMethod arguments: args [ ]
]

Eval [
  | rss0 rss t w ws ch r ok child |
  AppVmBench show: '--- coût d''une VM enfant (noyau entier)'.
  Smalltalk gc.
  rss0 := AppVmBench rssKb.
  AppVmBench show: 'hôte : RSS ' , rss0 printString , ' Ko ; tas ' , ((Smalltalk gcStats at: #heapBytes) // 1024) printString ,
    ' Ko, vivants ' , ((Smalltalk gcStats at: #liveBytes) // 1024) printString , ' Ko, mémoire Lisp ' ,
    ((Smalltalk lispMemory at: 1) // 1024) printString , ' Ko'.
  t := Delay clock. w := VmWorld new. w evaluate: '1'.
  AppVmBench show: 'VmWorld new + premier evaluate : ' , ((Delay clock - t) // 1000) printString , ' ms'.
  rss := AppVmBench rssKb.
  AppVmBench show: '  RSS en plus : ' , (rss - rss0) printString , ' Ko'.
  r := w evaluate: '| s m | s := Smalltalk gcStats. m := Smalltalk lispMemory. {s at: #heapBytes. s at: #liveBytes. m at: 1. m at: 3}'.
  AppVmBench show: '  enfant : tas ' , ((r at: 1) // 1024) printString , ' Ko, vivants ' , ((r at: 2) // 1024) printString ,
    ' Ko, mémoire Lisp ' , ((r at: 3) // 1024) printString , ' Ko, code ' , (r at: 4) printString , ' instructions'.
  ws := OrderedCollection new.
  rss0 := AppVmBench rssKb.
  t := Delay clock.
  4 timesRepeat: [| x | x := VmWorld new. x evaluate: '1'. ws add: x].
  AppVmBench show: '4 VM de plus : ' , ((Delay clock - t) // 4000) printString , ' ms chacune, RSS ' ,
    ((AppVmBench rssKb - rss0) // 4) printString , ' Ko chacune'.
  "une application ouvre des fenêtres, crée des objets : le tas de l'enfant grandit"
  rss0 := AppVmBench rssKb.
  w evaluate: 'Smalltalk at: #AppVmKeep put: ((1 to: 2000) collect: [:i | String new: 1000]). 1'.
  AppVmBench show: '  2 Mo d''objets vivants dans un enfant : RSS +' , (AppVmBench rssKb - rss0) printString , ' Ko'.
  ws do: [:x | x kill].
  t := Delay clock.
  VmWorld makeTemplate.
  AppVmBench show: 'modèle (makeTemplate) : ' , ((Delay clock - t) // 1000) printString , ' ms'.
  rss0 := AppVmBench rssKb.
  t := Delay clock.
  ws := (1 to: 4) collect: [:i | | x | x := VmWorld fromTemplate. x evaluate: '1'. x].
  AppVmBench show: 'copie du modèle (fromTemplate) : ' , ((Delay clock - t) // 4000) printString , ' ms chacune, RSS ' ,
    ((AppVmBench rssKb - rss0) // 4) printString , ' Ko chacune'.
  ws do: [:x | x kill].

  AppVmBench show: '--- aller-retour touche → rangées redessinées (canal RPC sur le lien)'.
  w evaluate: 'Smalltalk at: #AppVmSide put: (RpcChannel on: RpcVmTransport toParent handler: (AppVmScreen new rows: 50)). 1'.
  ch := RpcChannel on: (RpcVmTransport toWorld: w) handler: AppVmScreen new.
  #(0 1 2 24 50) do: [:n |
    AppVmBench show: '  ' , n printString , ' rangées de 80 : ' ,
      (AppVmBench us: [ch call: 'key' arguments: {n}] times: 100) printString , ' µs'].
  ch close.
  w kill.

  AppVmBench show: '--- pannes de l''enfant'.
  child := [:what :src | | x res |
    x := VmWorld new.
    res := [x evaluate: src timeoutMs: 5000] on: Error do: [:e | e messageText].
    (Delay forMilliseconds: 50) wait.
    AppVmBench show: '  ' , what , ' : ' , res printString , ' ; vivant ' , x isAlive printString ,
      ' ; raison ' , x deathReason printString.
    x isAlive ifTrue: [x kill]].
  child value: 'trap 9 (erreur fatale du runtime)' value: 'Lisp evaluate: ''(trap 9)'''.
  child value: 'tas plein' value: '| c | c := OrderedCollection new. [c add: (Array new: 1000)] repeat'.
  child value: 'boucle sans fin (délai de 5 s)' value: '[true] whileTrue'.
  child value: 'récursion sans fin' value: 'Object compile: ''appVmDeep ^self appVmDeep''. nil appVmDeep'.
  ok := VmWorld new.
  AppVmBench show: '  hôte vivant, nouvel enfant : ' , (ok evaluate: '3 + 4') printString.
  ok kill
]
