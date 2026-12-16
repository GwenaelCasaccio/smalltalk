"Croquet, étape 9 : rejoindre une session partagée depuis le bureau (natif ou page). Le lanceur
 demande la salle ('salle', ou 'salle#secret' : tout est alors chiffré de bout en bout),
 l'adresse du réflecteur (celle de la plateforme est proposée, Platform>>reflectorAddress :
 localhost:7400 en natif, le relais dans la page), puis ce qu'on y partage : un Workspace, un
 plan, une discussion ou l'écran d'une application."

Application subclass: SharedSessionLauncher [
  SharedSessionLauncher class >> appName [ ^'Joindre une session partagée' ]
  SharedSessionLauncher class >> appDescription [ ^'Workspace, plan, discussion, écran, présentation ou calendrier à plusieurs, par un réflecteur (sans serveur d''état)' ]
  SharedSessionLauncher class >> appCategory [ ^'Réseau' ]
  "genres : touche, libellé, ouverture (salle, adresse, bureau)"
  SharedSessionLauncher class >> kinds [
    ^{{$w. 'Workspace'. [:room :addr :d | SharedWorkspace join: room at: addr in: d]}.
      {$p. 'plan'. [:room :addr :d | SharedOutlineTool join: room at: addr in: d]}.
      {$d. 'discussion'. [:room :addr :d | d prompt: 'Nom :' initial: '' then: [:n | n isEmpty ifFalse: [SharedChat join: room at: addr in: d as: n]]]}.
      {$e. 'écran (éditeur de texte)'. [:room :addr :d | SharedApplication join: room at: addr app: #TextEditor in: d]}.
      {$v. 'voir une présentation'. [:room :addr :d | SharedDeckView join: room at: addr in: d]}.
      {$a. 'agenda (calendrier partagé)'. [:room :addr :d | AgendaTool joinShared: room at: addr in: d]}}
  ]
  start [
    desktop prompt: 'Salle (salle ou salle#secret) :' initial: '' then: [:room |
      room isEmpty ifFalse: [
        desktop prompt: 'Réflecteur :' initial: Platform current reflectorAddress then: [:addr |
          desktop
            choose: (self class kinds inject: 'Partager :' into: [:s :k | s , ' ' , (String with: (k at: 1)) , ' ' , (k at: 2)])
            keys: (self class kinds inject: '' into: [:s :k | s , (String with: (k at: 1))])
            then: [:c | self open: c room: room at: addr]]]]
  ]
  open: aCharacter room: aRoom at: anAddress [
    | k |
    k := self class kinds detect: [:x | (x at: 1) = aCharacter] ifNone: [^nil].
    ^(k at: 3) value: aRoom value: anAddress value: desktop
  ]
]

Eval [ Application register: SharedSessionLauncher ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: AgendaTool Application Array Platform SharedApplication SharedChat SharedDeckView SharedOutlineTool
  SharedWorkspace String"
