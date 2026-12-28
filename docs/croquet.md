# Sessions répliquées (à la Croquet)

Plusieurs participants (`st` natifs ou pages web) partagent des objets **sans serveur d'état** :
chacun fait tourner sa propre copie (*réplique*) du même modèle, et un *réflecteur* ne fait que
numéroter et dater les entrées de tous, puis les renvoyer à tous dans le même ordre. Comme une
réplique est déterministe (même mémoire de départ, mêmes entrées aux mêmes heures, mêmes calculs
bit à bit), toutes restent identiques. Le réflecteur ne garde ni ne comprend rien de l'état ; avec
un secret, il ne voit même plus les entrées.

Code : `st/kernel/89-replica.st` (réplique), `89-reflector.st` et `wasm/reflector.mjs`
(réflecteur), `89-replicasession.st` (session), `93-sharedscreen.st`, `93-sharedworkspace.st`,
`99-outlinezshared.st`, `99-chatshared.st`, `99-sharedsession.st` (applications). Historique,
mesures et choix : [journal/croquet.md](journal/croquet.md).

## Démarrer

```smalltalk
"un réflecteur (natif) ; la page a celui du relais : adresse 'reflector:'"
Reflector new listenOn: 7400.

"dans chaque participant, au démarrage : le modèle des conteneurs (la réplique en est une copie)"
VmWorld makeTemplate.
```

Au bureau : menu ≡ → **Joindre une session partagée** (`J`). Le lanceur demande la salle,
l'adresse du réflecteur (celle de la plateforme est proposée, `Platform current reflectorAddress` :
`localhost:7400` en natif, le relais dans la page), puis ce qu'on partage : `w` Workspace, `p`
plan, `d` discussion, `e` écran d'un éditeur de texte, `v` voir une présentation, `a` agenda (un
calendrier au nom de la salle).

Une salle s'écrit `'salle'` ou **`'salle#secret'`** : avec un secret, tout ce qui passe par le
réflecteur est chiffré (voir plus bas). Les titres des fenêtres ne montrent que le nom de la salle.

## Applications partagées

| | Code | Ce qui est partagé | Ce qui reste à chacun |
|---|---|---|---|
| Écran partagé | `SharedApplication join: 'salle' at: adr app: #TextEditor in: bureau` | l'application entière (elle tourne dans la réplique) | place de la fenêtre, focus, fermeture |
| Workspace | `SharedWorkspace join: 'salle' at: adr in: bureau` | texte, évaluations, variables des do-it | curseur, sélection, défilement |
| Plan | `SharedOutlineTool join: 'salle' at: adr in: bureau outline: unPlanOuNil` | le plan (le premier arrivé apporte le sien) | sélection, plis |
| Discussion | `SharedChat join: 'salle' at: adr in: bureau as: 'nom'` | les 500 derniers messages | |
| Calendrier | `AgendaTool joinShared: 'salle' at: adr in: bureau`, ou `outilAgenda share: unCalendrier room: 'salle' at: adr` | le texte DSL du calendrier, versionné (une écriture sur une version dépassée est refusée) | vue, sélection, autres calendriers ([agenda.md](agenda.md)) |

- **Workspace** : une frappe s'affiche tout de suite ; si quelqu'un a modifié le texte entre-temps,
  la modification est décalée (deux personnes qui tapent à deux endroits gardent leurs deux
  frappes). Ctrl-D et Ctrl-P évaluent dans la réplique, pour tous : Print it insère le résultat
  chez tous, une variable posée par l'un est lue par l'autre.
- **Plan** : l'outil des plans habituel. Une modification n'est faite qu'à son retour du
  réflecteur ; si quelqu'un a modifié le plan entre-temps, elle est refusée (message en bas de
  l'écran) et il suffit de la refaire. Pas d'annulation (Ctrl-Z) dans un plan partagé.
  « Enregistrer sous » garde une copie à soi.
- **Rien d'un pair n'est évalué chez soi** : le plan arrive par le registre de données (types
  vérifiés), et sa copie n'est pas de confiance (un bloc de code s'évalue dans le bac à sable).
  Le Workspace évalue dans la réplique, qui est scellée (ni fichiers, ni réseau, ni horloge ou
  aléa de l'hôte).

## Session à la main

```smalltalk
s := ReplicatedSession join: 'salle' at: 'localhost:7400'.      "ou 'salle#secret'"
s load: 'Object subclass: Compteur [ | n | replicaInput: m [ n := (n ifNil: [0]) + m. Replica publish: n ] ]'.
s model: 'Compteur'.                 "seulement par le premier participant"
s submit: 5.                         "une entrée, pour toutes les répliques"
s nextOutputTimeoutMs: 1000.         "ce que la réplique publie (Replica publish:)"
s outputs.                           "tout ce qui est arrivé ; chaque publication rendue une fois"
s eval: '3 + 4'.                     "évaluation dans la réplique (résultat : #(#result '7'))"
s close.
```

Dans la réplique, `Replica now` (heure de la dernière entrée), `Replica random`, `Replica seq` et
`Replica publish:` remplacent l'horloge, l'aléa et la sortie de l'hôte.

Pour un modèle à soi, avec des vues locales, sous-classer `SharedModel` (déclarer ses entrées dans
`inputs`, publier par `publish:`) et relier une vue par `SharedModelView join:at:model:onEvent:`
(la vue demande son état par `do: #refresh with: #()`) ; `SharedWorkspaceModel` et
`SharedChatModel` sont de petits exemples.

## Arrivée, divergences, départ

- Le premier participant crée la réplique. Un arrivant reprend l'**instantané** de la réplique du
  plus ancien présent, puis le flot qui le suit. L'instantané est **en delta** : seulement ce qui
  diffère du modèle des conteneurs dont la réplique est la copie (≈ 270 Ko compressés au lieu de
  18 Mo pour toute la mémoire du système). Il ne se reprend que sur un modèle de même empreinte :
  l'arrivant envoie la sienne avec sa demande, et un pair d'un autre modèle (page web et binaire,
  autre version) reçoit l'instantané complet. Une session gardée (`savedData`) est toujours un
  instantané complet.
- Toutes les 600 entrées (`join:at:digestEvery:`), chaque participant met l'empreinte de sa
  réplique dans le flot. Celui dont l'empreinte diffère de celle du plus ancien présent reprend un
  instantané (`divergences`, `lastError`).
- Quand le dernier participant part, la salle n'existe plus, sauf si on l'a gardée (persistance).

## Chiffrement de bout en bout

Avec `'salle#secret'`, la clé est tirée du secret et du nom de la salle (PBKDF2-SHA256) ; chaque
entrée, empreinte et morceau d'instantané est scellé (ChaCha20-Poly1305, nonce tiré à chaque
message). Le réflecteur, et quiconque écoute la salle, ne voit que le nom de la salle, les
numéros, les heures et des octets opaques. Un participant qui n'a pas le secret n'obtient pas
d'instantané, et ses entrées ne sont pour les autres que des tops (le même effet chez tous ceux qui
ont la clé). Le secret ne quitte jamais l'hôte.

## Persistance

```smalltalk
Fs write: '/home/moi/atelier.croquet' with: s savedData.          "instantané de la réplique"
s := ReplicatedSession resume: 'atelier' at: adr data: (Fs read: '/home/moi/atelier.croquet').
```

La session gardée reprend si l'on arrive le premier dans la salle ; sinon on rejoint les présents
comme d'habitude. Une salle chiffrée est gardée scellée par sa clé, et ne se reprend que sous le
même nom avec le même secret (`WorldError` sinon, comme pour un fichier altéré ou étranger).
Depuis le format `croquet-session2`, elle est scellée **par morceaux** de 32 Ko. Chaque morceau
porte son numéro et leur nombre : un morceau retiré, ajouté ou déplacé rend la session illisible.
Ni l'écriture ni la reprise ne tiennent alors le clair entier en mémoire à côté du scellé.
Une session gardée chiffrée dans l'ancien format (`croquet-session1`, scellée d'un bloc) se lit
toujours.

## Page web

Dans la page, le réflecteur est celui du relais (`node wasm/relay.mjs`, adresse `'reflector:'`)
et les répliques vont dans la file déterministe de la page. Un `st` natif peut rejoindre le même
réflecteur que les pages (celui du relais), et retrouver les pages dans la même salle. Voir
`docs/web.md`.

## Observer une session

L'application « Moniteur de session » (catégorie Conteneurs, `st/kernel/99-sessionmonitor.st`) s'ouvre depuis le lanceur, ou depuis le menu Session de la fenêtre d'une application partagée.

À gauche, les sessions de la VM. À droite, pour la session choisie :
- la salle (chiffrée ou en clair), l'état et les participants ;
- l'heure du réflecteur et le numéro du flot ;
- le débit en événements par seconde ;
- l'âge de la réplique et la période des empreintes ;
- les divergences et les reprises ;
- les **empreintes côte à côte** : la nôtre et celles des autres participants, par numéro du flot. `≠` marque une empreinte différente de la nôtre.

Touches :
- `c` comparer maintenant ;
- `p` prendre un instantané de la réplique (`savedData`, gardé par l'outil) ;
- `e` enregistrer le flot (ou arrêter) ;
- `v` voyage dans le temps ;
- `q` quitter la session ;
- `l` relire ;
- `?` aide.

L'outil se relit chaque seconde et à chaque divergence.

« Comparer maintenant » est une entrée du flot (`ReplicatedSession>>checkNow`, Wire de `#(#check)`). Chaque participant prend l'empreinte de sa réplique juste après, donc au même point du flot, même avec `digestEvery: 0`. La comparaison suit la règle habituelle : la référence est le plus ancien présent.

Pour un script, la session donne :
- `room`, `participants`, `eventCount`, `reflectorTime`, `digestEvery` ;
- `peerDigests` (les 8 dernières empreintes de chaque autre participant) ;
- `resyncs`, `replicaAgeMs`.

Une application partagée nouvelle dit sa session par `sharedSession` : l'action du moniteur s'ajoute alors à son menu.

## Voyage dans le temps

Une réplique est déterministe à partir de son flot. L'enregistrer suffit donc pour la rejouer jusqu'à n'importe quel événement : l'instantané de départ, puis pour chaque événement son numéro, son heure et les octets Wire de son entrée (ou un top).

```smalltalk
rec := session startRecording: 10000.      "instantané au repos, puis chaque événement appliqué"
session stopRecording.                    "aussi arrêté quand la réplique est reprise"
r := SessionReplay on: rec.
r stepTo: 42.  r step.  r toTime: us.     "0 : l'instantané ; en arrière : repris de l'instantané"
r modelText.  r digest.  r evaluate: '…'.  r close.
SessionReplay firstDivergenceOf: recA and: recB    "premier événement fautif, ou nil"
rec withInput: (Wire encode: {#in. autre}) at: 7   "copie : et si ce participant avait reçu autre chose ?"
```

Quelques règles :
- **Rejeu à part.** La réplique rejouée est une `ReplicaWorld` scellée comme les autres. Elle ne parle qu'à l'outil, jamais à la session.
- **Empreinte et évaluation.** Ce sont des entrées pour la réplique : sa mémoire change, et le pas suivant repart de l'instantané.
- **Dichotomie.** Elle compare les empreintes de deux rejeux depuis l'instantané, sur le plus long début où les deux enregistrements ont les mêmes numéros du flot. Pour que deux participants soient comparables, ils doivent commencer à enregistrer au même numéro.
- **Enregistrement venu d'un pair.** `SessionRecording fromBytes:` vérifie chaque champ et lève `SessionRecordingError`. Les entrées sont relues par Wire au rejeu.
- **Taille.** Un enregistrement garde l'instantané entier (plusieurs Mo) : `withInput:at:` le partage au lieu de le copier.

L'application « Voyage dans le temps » (`st/kernel/99-timetravel.st`, touche `v` du moniteur) montre la liste des événements, une entrée n'étant montrée que par sa taille.

Touches :
- `Entrée` rejoue jusqu'à l'événement choisi et montre le modèle ;
- `d` empreinte ;
- `h` aller à une heure ;
- `c` comparer à l'enregistrement d'un autre participant : premier événement fautif, et les deux modèles avant et après ;
- `i` inspecter le rejeu ;
- `l` relire ;
- `?` aide.

## Tableau de bord du réflecteur

L'application « Réflecteur » (`st/kernel/99-reflectortool.st`) montre les réflecteurs de la VM sous forme d'arbre : réflecteur → salles → clients.
- **Ce qu'elle affiche.**
  - Pour une salle : ses clients, ses entrées et octets (le total, et le débit par seconde entre deux lectures, relues chaque seconde), ses envois directs (les instantanés envoyés aux arrivants), le numéro et l'heure du flot.
  - Pour un client : son heure d'arrivée, et les entrées qu'il a soumises avec leurs octets.
- **Ce qu'elle ne montre pas.** Jamais le contenu d'un message. Le réflecteur ne garde ni instantané ni état : la persistance d'une session est chez ses participants.
- **Les touches.** `f` ferme une salle (tous ses clients sont déconnectés), `d` déconnecte un client.
- **Le relais de la page.** Le réflecteur de `wasm/relay.mjs` n'y figure pas : il a son journal (`--verbose`).

## Présence

Chacun sait qui est là et ce qu'il fait.
- **Ce qu'on voit.** Le titre du Workspace partagé et du plan partagé liste les présents, avec la couleur de chacun (`SessionPresence colorOf:`, d'après son numéro : la même chez tous). Le curseur et la sélection des autres sont montrés dans le Workspace, l'élément qu'ils ont choisi dans le plan : au terminal, des cellules colorées ou une pastille ; sous l'IHM native, en plus un filet de la couleur (calque `#peercaret`).
- **Comment elle circule.** La présence est un état de vue (`SessionPresence` : application, curseur, sélection, chemin d'un élément). Elle est publiée par `ReplicatedSession>>publishPresence:`, seulement quand elle a changé (vérifié toutes les 300 ms), et envoyée directement à chaque participant, chiffrée comme le reste quand la salle a un secret. Elle n'entre jamais dans le flot : ni la réplique ni ses empreintes ne la voient, elle ne peut pas faire diverger. Un arrivant reçoit celle des présents, et celle d'un partant est oubliée.
- **Ce qu'un pair envoie.** Sa présence est vérifiée (`SessionPresence fromWire:` : forme, textes de 32 octets, indices bornés, 1 Ko au plus) ; une présence mal formée est ignorée. `presence` rend celle des autres, `onPresence:` prévient d'un changement.
