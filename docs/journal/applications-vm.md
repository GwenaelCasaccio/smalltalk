# Applications du bureau en VM séparée

Plan repris le 2026-12-10 (branche `apps-vats`, partie de `prims-distantes`). Les applications
tournent déjà dans des vats légers (`placement: #vat`, préréglage `hostCode` : voir
[bureau.md](bureau.md)) : un vat léger limite l'**autorité** d'une application, pas ses
**pannes** (il partage le tas et la VM de l'hôte : un trap arrête la session). Ce plan ajoute un
placement de plus, l'application dans **sa propre VM** (`VmWorld`), avec son tas, ses pannes et
ses quotas, en parallèle du bureau. Aucun placement existant n'est retiré : hôte, vat léger et VM
séparée coexistent.

Décisions : première application, l'éditeur de texte ; une VM par application (confirmé par les
mesures ci-dessous) ; vats légers par défaut, VM séparée en option par application.

Étapes : 0 mesures et inventaire ; 1 fenêtre distante ; 2 le bureau offert (facette) ; 3 fichiers
et autorité ; 4 placement d'une application dans une VM ; 5 migration ; 6 robustesse, guide.

## Étape 0 : mesures et inventaire

`bench/realtime/appvms.st` (temps réel, CLI ; lit `/proc/self/status`). Machine chargée : les
temps sont des ordres de grandeur, deux lancements concordent à 10 % près.

### Coût d'une VM enfant

| Mesure | Valeur |
|---|---|
| `VmWorld new` + premier `evaluate:` | 120 à 137 ms |
| mémoire résidente en plus, par VM (noyau entier, rien d'autre) | 36 Mo (49 Mo pour la première : pages communes touchées une fois) |
| tas de l'enfant | 64 Mo réservés, 12 Mo vivants (le même vivant que l'hôte au moment de la copie) |
| 2 Mo d'objets vivants de plus dans l'enfant | + 4 à 12 Mo résidents |
| `VmWorld makeTemplate` | 120 ms |
| `VmWorld fromTemplate` (copie d'un modèle en pause) | 770 ms, 37 Mo : **plus lent** que `new` et pas moins cher |

- **Une VM par application** : à 36 Mo et 0,13 s par application, c'est raisonnable pour quelques
  applications ouvertes (l'hôte seul : 170 à 200 Mo). Une VM commune n'économiserait que ces
  36 Mo par application, au prix de pannes partagées : on garde une VM par application. Ce coût
  est celui d'une copie de toute la mémoire de l'hôte (pages touchées par la copie) : le réduire
  (copie paresseuse, noyau réduit d'application) est une piste pour plus tard, pas un prérequis.
- `fromTemplate` ne sert pas ici : il attend que le modèle soit rendu (pause) et copie autant. Le
  lancement d'une application passera par `VmWorld new`.

### Aller-retour d'un événement

Canal RPC sur le lien d'une VM enfant (`RpcVmTransport`), une requête `key` dont la réponse est
une liste de rangées de 80 caractères (ce qu'enverrait la fenêtre distante après une touche) :

| Rangées rendues | 0 | 1 | 2 | 24 | 50 |
|---|---|---|---|---|---|
| µs par aller-retour | 3 950 à 4 300 | 2 900 à 3 460 | 2 740 à 2 830 | 2 100 à 2 410 | 2 330 à 2 440 |

- La taille des rangées ne compte pas (50 rangées = 4 Ko) : le coût est celui de l'aller-retour
  (réveil des deux VM, Wire, processus du canal), 2 à 4 ms, en baisse au fil des appels (JIT). La
  mesure de l'étape 3d des primitives distantes donnait 1,15 ms sur une machine moins chargée.
- Une touche → redessin à 2-4 ms reste sous une image (16 ms) : la fenêtre distante peut
  envoyer ses rangées modifiées après chaque événement, sans regroupement. Le compositeur ne doit
  pas attendre la réponse (étape 1) : il dessine ce qu'il a, la réponse arrive en notification.

### Pannes de l'enfant

| Panne dans l'enfant | Ce que voit l'hôte | Raison | Hôte |
|---|---|---|---|
| `Lisp evaluate: '(trap 9)'` (erreur fatale du runtime) | `conteneur mort : erreur fatale` | `erreur fatale` | continue |
| tas plein (`OrderedCollection` de tableaux sans fin) | `conteneur mort : tas plein` | `tas plein` | continue |
| boucle sans fin, délai de 5 s | `temps dépassé (5000 ms) : conteneur détruit` | `détruit` | continue |
| récursion sans fin | `conteneur mort : tas plein` | `tas plein` | continue |

Après les quatre, un nouvel enfant répond (`3 + 4` → 7). Les mêmes pannes dans un vat léger
arrêtent la session : c'est ce que le plan apporte.

**Une panique Rust n'est pas couverte** (gardée depuis l'étape 6). Aucun `catch_unwind` dans `src/` : une panique pendant
la tranche d'une VM enfant (`run` dans `src/vm/pool.rs`) termine le fil du groupe qui la faisait
tourner, la tâche reste `RUNNING` (jamais rendue à la file, jamais morte) et un parent qui
l'attend sans délai attend toujours. Garde prévue à l'étape 6 : la tranche sous `catch_unwind`, la
VM marquée morte (« panique : message »), le fil continue.

### Inventaire des applications

Ce que touche le code de chaque application (recherche dans son code : indicatif). Placement
actuel : `#vat` = vat léger, rien = hôte.

| Application | Placement | Fichiers | Base objet | Réseau | Presse-papiers | Système vivant |
|---|---|---|---|---|---|---|
| TextEditor | `#vat` | × | | | (widgets) | débogueur Lisp (outil de l'hôte) |
| WidgetGallery | `#vat` | | | | | |
| EvalHistoryTool | `#vat` | | base de l'historique | | | |
| AgendaTool | `#vat` | × | bases de plans | | | |
| DbTool | `#vat` | × | × | | | |
| ChatTool | `#vat` | × | | × | × | |
| VatProcessTool | `#vat` | × | | | | × |
| OutlineTool | hôte | × | bases de plans | | | bac à sable (conteneur) |
| ShellTool, FileTextViewer, ChangesTool, ProfileViewer, TestRunnerTool, ChatServerTool | hôte | × | | | | selon l'outil |
| Browser, Inspector, MethodList, Debugger, Workspace, TranscriptTool, LispBrowser, LispDebugger, LispSessionsTool, DomainTool, GrantsTool, VatTool, WorldTool, WorldInspector, TutorialAssistant | hôte | | | | | × : regardent le système vivant, restent dans l'hôte |
| LauncherApp, CollectionViewer, TutorialNotes | hôte | | | | | |

L'éditeur, première application, utilise :
- **fichiers** : `Fs exists:`, `size:`, `mtime:`, `read:`, `write:with:`, `absolute:`,
  `dirname:` ; gros fichiers lus à la demande (`PieceTable onFile:`, appels répétés) ;
- **services du bureau** : `message:`, `prompt:initial:then:`, `choose:keys:then:`,
  `confirm:then:`, `chooseFile:in:filter:then:`, `chooseNewFile:initial:then:`, `invalidate`,
  le presse-papiers par ses widgets ; `ToolJob run:in:then:` (vérification des types en
  arrière-plan) ; ouvrir une autre fenêtre (`TextEditor openIn:`) ;
- **un outil de l'hôte** : « Déboguer ce fichier Lisp » ouvre `LispSessionsTool` dans l'hôte, à
  demander par la facette.

Tous ses rappels de dialogue ont déjà la forme `…then: [:x | …]`, ce que l'étape 2 rendra par une
promesse. Les fichiers passeront par `confineFiles:` (étape 5 des primitives distantes),
élargis par le dialogue des fichiers (étape 3).

### Point à régler à l'étape 4

`Application class>>placement:` appelle déjà `#vat` le **vat léger** (préréglage `hostCode`), alors
que le préréglage `vat` de `DomainSpec` est un vat **dans une VM**. Le nouveau placement prendra un
nom distinct (`#vm`, ou un `DomainSpec` complet) sans changer le sens de `#vat`.

## Étape 1 : fenêtre distante

`st/kernel/93-remoteapp.st`. Le compositeur ne change pas : une application dans sa VM est, pour le
bureau de l'hôte, une application comme les autres (`RemoteApplication`, avec son processus) dont
les fenêtres (`RemoteWindow`) ont un tampon rempli par l'enfant.

- **Hôte.** `RemoteApplication launch: #Classe in: aDesktop` crée la VM (`Domain spawn:` avec le
  préréglage `container` : pas de `VmWorld` nommé, le cliquet des services ne bouge pas), y crée le
  serveur (`RemoteAppServer serveParent`), ouvre le canal RPC sur le lien et envoie `start`. Ce que
  l'enfant envoie est traité dans le processus de l'application (`post:`) : fenêtre ouverte
  (`RemoteWindow` ajoutée au bureau), rangées, titre, message, fenêtre fermée.
- **`RemoteWindow`.** Bornes, focus, touches, souris, collage et fermeture partent en notifications,
  sans attendre la réponse : le compositeur poste l'événement au processus de l'application
  distante, qui l'envoie et rend la main. Fermer passe par la garde de la fenêtre : l'enfant décide
  (sa propre garde) et répond `closed`. `renderDirty` / `renderBuffer` ne dessinent rien : le tampon
  est à la taille de la fenêtre, blanc en attendant les rangées.
- **Enfant.** `ChildDesktop` : un bureau sans terminal qui ne tourne pas (tout y est synchrone,
  comme les bureaux des tests), dont les bornes des fenêtres viennent de l'hôte (`relayout` ne fait
  que donner des bornes de départ) et qui devient `Desktop current` de la VM (`Desktop class >>
  current:`, nouveau). `RemoteAppServer` applique chaque événement (une touche passe par
  `ChildDesktop>>handleKey:` : les raccourcis de l'application y sont servis), redessine toutes les
  fenêtres (comme `renderWindows` après chaque bloc), compare chaque rangée à la dernière envoyée
  et n'envoie que celles qui ont changé, avec le curseur et le numéro du dernier événement traité.
  Le message de la barre d'état de l'enfant part à l'hôte.
- **Accusés et « ne répond pas ».** Chaque événement envoyé est compté ; `rows` ou `ack` portent le
  numéro du dernier traité. Tant que l'enfant n'a pas tout traité, l'application est occupée
  (`isBusy`, `busyMicros`) : le bureau garde la saisie suivante pour elle et la marque « ne répond
  pas » au-delà du délai, comme une application de l'hôte. Les rangées sont appliquées avant que
  l'accusé ne réveille qui attend (`waitIdle:` : un test lisait la fenêtre entre les deux).
- **Mort de l'enfant.** `RpcChannel` prévient maintenant son gestionnaire de la fermeture
  (`rpcChannelClosed:`, facultatif, après la dernière notification) : l'application ferme ses
  fenêtres. Quand l'hôte arrête l'application (`stopProcess`, fermeture de force, fin du bureau), la
  VM est arrêtée et la fermeture du canal ne déclenche plus rien (une course fermait les fenêtres
  deux fois).
- **Pas d'interruption** d'un événement de l'enfant : un conteneur tourne sans tranches de temps, son
  lecteur attend la fin de l'événement en cours. « Fermer de force » arrête la VM. À revoir à
  l'étape 6.
- Ce que l'étape 1 ne fait pas encore (étape 2) : invites et menus que l'application demande au
  bureau (ils s'ouvrent sur celui de l'enfant, qu'on ne voit pas), actions de l'application dans les
  menus de l'hôte, presse-papiers.

Tests : `tests/sunit/remoteapp.st` (10, bureau de l'hôte qui ne tourne pas, VM enfant réelle) —
fenêtre ouverte et premier rendu, touches (seules les rangées modifiées reviennent), souris aux
coordonnées de la fenêtre, collage, redimensionnement (tout revient à la nouvelle taille), fermeture
par l'hôte et par l'application (la dernière fenêtre termine l'application et arrête la VM), mort
de l'enfant (`trap 9` : fenêtres fermées, l'hôte continue), deux applications dans deux VM,
application inconnue ; aussi sous `ST_JIT_THRESHOLD=1`, `STL_COMPILER=smalltalk`, `ST_GC_VERIFY=1`,
`ST_GC_STEP=200`. `tests/tui.rs` `an_application_in_its_own_vm_on_the_real_desktop` : bureau réel
(compositeur, processus par application), lancée depuis un Workspace, trois touches qui reviennent
à l'écran. Dans le harnais, la copie de la VM prend environ 11 s virtuelles (mémoire copiée
facturée) : les touches du test viennent après.


## Étape 2 : bureau offert

Correction de l'étape 1 : les dialogues **d'une fenêtre** (`Window>>alert:`, `confirm:then:`,
`ask:initial:then:`, dialogues des fichiers de la fenêtre) sont dessinés dans la fenêtre elle-même ;
ils passaient déjà par les rangées. Ce qui restait invisible, c'est ce que l'application demande au
**bureau** : l'invite de la barre du bas, ses menus, la palette et le pied de page (actions de
l'application), le menu contextuel, le dialogue des fichiers du bureau, le presse-papiers.

- **Demandes au bureau = promesses.** `ChildDesktop` redéfinit `openPrompt:then:else:` (invite,
  confirmation, choix d'une touche, saisie masquée), `openMenu:atX:y:` et `openFileDialog:then:` :
  le serveur garde les blocs sous un numéro et envoie `ask {demande. genre. description}` ; l'hôte
  ouvre la vraie invite (`PromptBox fromRemoteSpec:`), le menu ou le dialogue (`FileDialog
  fromRemoteSpec:`) sur son bureau, et la réponse revient en événement compté (`answer {0. demande.
  valeur}`, nil si annulée). L'enfant n'attend jamais : il exécute le bloc à l'arrivée de la
  réponse, puis redessine. Un menu porte ses entrées par libellés et état (actif, inactif,
  sous-menu) ; l'hôte renvoie le chemin de l'entrée choisie (indices), l'enfant exécute son bloc.
  Un menu refermé sans choix ne répond pas : l'enfant ne garde que le dernier. Le choix d'une touche
  (Character) voyage en chaîne d'un caractère (le Wire de base n'a pas de caractères). Le zoom
  (entrée « Zoom » du menu d'une fenêtre) est demandé à l'hôte.
- **Menu contextuel.** Au clic droit, l'hôte transmet la souris et n'ouvre pas de menu
  (`RemoteWindow>>menuEntries` est vide ; le bureau n'ouvre plus de menu vide) ; l'enfant donne le
  clic à la vue puis ouvre le menu de sa fenêtre (`Window>>menuEntries` : presse-papiers, menu de
  l'application, Zoom, Fermer), ce qui passe par la demande `menu`.
- **Actions annoncées.** Après chaque événement, l'enfant compare la description des actions de
  l'application (`ui {nom. menus. actions}` : nom, libellé, menu, raccourci affiché, visible,
  active, cochable, cochée, séquences de touches) à la dernière envoyée, et ne l'envoie que si elle
  a changé (avant les rangées : l'hôte l'a quand l'accusé arrive). L'hôte en fait un `ActionSet` et
  une `Keymap` : le code commun du bureau s'en sert tel quel (barre des menus, F9, palette, pied de
  page, aide, raccourcis de l'application traduits par la keymap de l'hôte). Une action choisie
  envoie `action {0. nom}` ; l'enfant l'exécute (`runFor:`, qui revérifie qu'elle est active).
  Deux changements dans le bureau : les menus passent par `Application>>menuBar` (instance ; la
  classe par défaut) et le cache du pied de page par `Application>>uiVersion`.
- **Presse-papiers.** Dans l'enfant, `SystemClipboard backend:` est un `RemoteClipboard` : copier
  envoie `clip {texte}` (l'hôte fait `TextView clipboard:` : son presse-papiers interne et celui du
  système), coller est un appel `paste` qui rend `TextView clipboard` de l'hôte (dans le processus de
  la requête : le programme du presse-papiers peut prendre un peu de temps ; délai
  `SystemClipboard pasteTimeout`).
- **Limite (étape 3).** Le dialogue des fichiers du bureau liste les fichiers **de l'hôte** et rend un
  chemin ; ceux d'un dialogue dans une fenêtre listent ceux de l'enfant. Les deux disent la même
  chose tant que l'enfant voit les fichiers de l'hôte ; la powerbox (accorder le fichier choisi à la
  VM) est l'étape 3.

Tests : `tests/sunit/remoteapp.st` (18, 8 nouveaux) — actions et menus annoncés, action exécutée par
l'enfant, raccourci de l'application traduit par l'hôte, état coché et pied de page, action qui
devient inactive, invite (réponse, annulation), confirmation et choix d'une touche, menu contextuel
avec sous-menu et entrée inactive, presse-papiers dans les deux sens, dialogue des fichiers ; aussi
sous les quatre variantes. `tests/tui.rs` : le même test du bureau réel vérifie aussi les menus de
l'application dans la barre du haut, son raccourci (Alt-C) et une invite de l'enfant répondue dans
la barre du bas de l'hôte.

## Étape 3 : fichiers et autorité

La VM d'une application est un **conteneur confiné** (`VmWorld>>confineFiles:`, étape 5 des
primitives distantes) : ses appels système de fichiers et d'environnement sont exécutés par l'hôte,
sous l'accès de l'application ; les autres sont refusés dans l'enfant.

- **Accès.** Les mêmes déclarations que pour une application placée dans un vat léger :
  `Application class>>vatFiles` (racines, inscriptibles ou non), `vatExec`, `vatNetwork`, plus les
  chemins accordés par la powerbox et mémorisés pour la classe (`grantedPaths`). La construction de
  l'accès passe côté classe (`Application class>>newAppAccess`), pour servir aux deux placements.
  `RemoteApplication` le donne à un `FileAccessPort`, politique du serveur des fichiers de la VM.
- **Un canal par lien.** Le lien d'une VM enfant ne porte qu'un flux RPC, et celui-ci sert déjà les
  fichiers du conteneur confiné. Plutôt qu'un second flux, le serveur des fichiers de l'hôte
  (`PrimitiveServer`) et le port de l'enfant (`RemotePort`) ont un **pair** (`peer:`) à qui ils
  passent les requêtes et notifications qui ne sont pas les leurs, et la fermeture du canal :
  `RemoteApplication` est le pair du serveur, `RemoteAppServer` celui du port (il prend le canal du
  port imposé, `Primitive currentPort channel`, s'il y en a un ; sinon il ouvre le sien). Le
  protocole de l'application est inchangé.
- **Powerbox.** Le dialogue des fichiers ouvert par l'hôte pour l'enfant a l'application distante
  pour demandeur (`FileDialog>>requester:`) : le chemin choisi lui est accordé
  (`RemoteApplication>>grantPath:by:`, preuve par la capacité du dialogue, comme pour un vat léger),
  ajouté à l'accès en cours (effet immédiat dans l'enfant) et mémorisé pour sa classe (repris au
  prochain lancement).
- **Sortie.** La sortie de l'enfant (Transcript, `printNl`) ne doit pas être écrite au terminal du
  bureau : `FileAccessPort>>outputTo:` la passe à un bloc ; l'application en garde les 10 000
  derniers caractères (`output`). Le serveur de l'enfant retire la redirection `#transcript`
  héritée de la copie du processus de l'hôte (elle visait une copie d'un flux de l'hôte, où la sortie
  se perdait).
- **Refusé dans l'enfant** (`RemotePort containerLocalOps`) : réseau, programmes, conteneurs
  imbriqués, image. Les servir depuis l'hôte demanderait aussi de faire suivre leurs événements
  (vecteur 19 : sockets, fin d'un programme), que `RemotePort` ne fait pas encore : une application
  qui a besoin du réseau ou de programmes (discussion, shell) reste dans un vat léger. `vatExec` et
  `vatNetwork` sont gardés dans l'accès pour le jour où ils seront servis.
- **Base objet.** Pas traitée ici : deux VM qui ouvrent les mêmes fichiers d'une `ObjectDB` auraient
  chacune leurs tables en mémoire (la base suppose un seul processus Unix et une seule VM). Les
  applications qui s'en servent (historique du Workspace, plans, base objet, discussion) restent
  dans un vat léger ; à revoir avec la migration (étape 5) si l'une d'elles doit passer dans sa VM.

Tests : `tests/sunit/remoteapp.st` (22, 4 nouveaux) — fichier lu sous la racine déclarée, refus
hors d'elle, powerbox (fichier choisi lu ensuite, mémorisé, repris par un nouvel accès), sortie
gardée par l'application, pas de conteneur dans l'enfant ; le dialogue des fichiers de l'étape 2 est
maintenant une powerbox (chemins retirés à la fin de chaque test). Suites `rpcprims`, `rpc`,
`ports` inchangées ; `remoteapp` sous les quatre variantes ; test du bureau réel.

## Étape 4 : placement, cycle de vie

- **Placement `#vm`.** `Application placement: #vm` (ou `DomainSpec container`, préréglage
  `#container` : `domainPreset`). `launchIn:` — lanceur, menus, `Desktop>>launch:`, descripteurs —
  lance alors `RemoteApplication launch: laClasse in: unBureau`. Pas de VM dans la VM : l'enfant est
  une copie de l'hôte (les réglages de placement aussi), et son bureau (`ChildDesktop>>hostsVms`,
  faux) y lance l'application ; sans cela, l'éditeur placé `#vm` relancerait une VM depuis la
  sienne (refusé : conteneur confiné). Une application ouverte autrement (`runNew:` et un bloc à
  exécuter dans l'application : un outil ouvert sur un objet) tourne dans l'hôte : un bloc ne
  traverse pas le lien.
- **Document.** `RemoteApplication launch:in:document:` accorde le chemin à l'accès de l'application
  avant le démarrage et le passe à l'enfant (`start`), qui l'ouvre par `Application>>openDocument:`
  (nouveau, rien par défaut ; `TextEditor` ouvre le fichier). `TextEditor openIn:file:` (commande
  `edit`, ouverture d'un fichier par un outil) passe par là quand l'éditeur est placé `#vm`.
- **Instance unique, applications par classe.** `Application>>appClass` (la classe de l'enfant pour
  une application distante) sert à `Desktop>>applicationOfClass:`, au lanceur (application déjà
  lancée) et au retrait d'un chemin accordé ; une application à instance unique déjà lancée revient
  au premier plan.
- **Modifications non enregistrées.** L'enfant dit quand une fenêtre change d'état (`dirty {w.
  booléen}`) ; `RemoteWindow>>isDirty` le rend : quitter le bureau demande confirmation, comme
  pour une fenêtre de l'hôte.
- **Application arrêtée.** Quand la VM meurt (erreur fatale, tas plein…), la fenêtre principale reste
  avec « Application arrêtée » et la raison (`Domain>>stopReason`) ; les autres se ferment, la barre
  d'état le dit. `r` relance l'application dans une VM neuve (même classe, même document : la
  nouvelle d'abord, puis l'ancienne quitte — quitter arrête le processus qui exécute la relance),
  une autre touche ferme la fenêtre et l'application. (Erreur trouvée en chemin : `allButFirst`
  n'existe pas dans le noyau ; l'erreur d'un bloc posté par la fermeture du canal était avalée.)
- **Outil Isolation des applications** : Espace fait passer une application de l'hôte à un vat
  léger, puis à sa VM (`[hôte]`, `[vat]`, `[VM]`).
- Guide : `docs/applications.md`, « Dans sa VM ».

Tests : `tests/sunit/remoteapp.st` (28, 6 nouveaux ; la mort de l'enfant vérifie maintenant la
fenêtre arrêtée) — fenêtre arrêtée fermée par une touche, relance dans une VM neuve, placement par
`DomainSpec container` et lancement par un descripteur (comme le lanceur), ouverture sur un document
accordé, état modifié dit à l'hôte ; `tests/stl/88-vatextensions` (le cycle de l'outil passe par
`#vm`) ; `tests/tui.rs` `the_text_editor_placed_in_its_own_vm` : le vrai éditeur placé `#vm`, ouvert
sur un fichier depuis un Workspace, deux lettres tapées puis Ctrl-S (raccourci de l'éditeur traduit
par l'hôte) : le fichier est enregistré par l'hôte sous l'accès de l'application.
`tests/stl/81-lowspacerunaway` : avec le noyau un peu plus gros, l'occupation de départ tombe juste
au seuil de 90 % et le niveau 2 est signalé deux fois ; le programme affiche maintenant les niveaux
vus (sans leur nombre), ce qu'il voulait vérifier.

## Étape 5 : migration

- **Choix.** Seul l'éditeur de texte passe dans sa VM par défaut (`TextEditor defaultPlacement`
  → `#vm`) : c'est l'application qui ouvre des données de taille arbitraire (gros fichiers) et ne
  demande que des fichiers. Les autres applications isolées restent dans un vat léger : la
  discussion veut le réseau, l'historique, l'outil de la base et l'agenda la base objet (refusés
  dans l'enfant, étape 3), la galerie n'a rien à isoler ; les outils du système vivant (Browser,
  inspecteur, débogueur…) travaillent sur les objets de l'hôte.
- **`#vm` ouvert autrement : vat léger.** Un outil qui ouvre l'éditeur pour le configurer (`openIn:`
  puis `setText:` : texte d'un appel système, d'un bloc du shell, d'un nœud d'un plan) le fait
  tourner dans l'hôte ; il y est maintenant isolé comme `#vat` (`Application class >>
  isIsolatedHere` : accès aux fichiers, environnement en lecture seule, accords), pas avec tous les
  droits de l'hôte.
- **Bureau qui ne tourne pas.** `Desktop>>hostsVms` vaut maintenant `isRunning` (sauf
  `hostsVms:`) : un bureau de test (`Desktop on:`, features Gherkin, programmes) lance l'éditeur
  dans l'hôte, en vat léger, comme avant ; seul le vrai bureau lance des VM.
- **Fenêtre ouverte au lancement, touches d'avance.** Démarrer une VM prend du temps (≈ 130 ms
  réels) : les tests du bureau réel tapaient dans l'éditeur juste après l'avoir ouvert, et leurs
  touches partaient vers la fenêtre précédente. La fenêtre distante s'ouvre maintenant dans
  l'appelant (`RemoteApplication class >> start:in:document:`, comme une application de l'hôte qui
  ouvre la sienne dans `launchIn:`), la VM démarre ensuite dans le processus de l'application ; ce
  que reçoit la fenêtre avant que l'enfant ait ouvert la sienne (touches, collage) est gardé et
  rejoué dans l'ordre, puis ses bornes et son focus sont envoyés. L'enfant qui ne peut pas lancer
  l'application (inconnue, erreur au lancement, aucune fenêtre) répond `failed` : la fenêtre se
  ferme, un message le dit.
- **Document mémorisé pour la classe**, comme dans un vat léger : l'éditeur ouvert par le shell
  (`edit file:`) se voit accorder le fichier pour la session.

Tests : `tests/sunit/remoteapp.st` (30 : touches tapées avant le démarrage rejouées, application
inconnue dont la fenêtre se ferme ; aussi sous les quatre variantes) ; les tests du bureau réel qui
utilisent l'éditeur (`tests/tui.rs` : shell, plusieurs curseurs, barres de recherche, navigation dans
le code, chaque application dans son processus) passent avec l'éditeur dans sa VM, sans changement
du rythme des touches ; `88-appvats`, `88-vatextensions` : placement de l'éditeur `#vm`.

## Étape 6 : robustesse

- **Panique de la VM.** Une panique Rust pendant la tranche d'une VM enfant (un défaut de la VM,
  jamais du programme qu'elle exécute) n'est plus perdue avec son fil : `pool::slice` passe la
  tranche sous `catch_unwind` dans le groupe de fils et dans la file déterministe (où la tranche
  tourne dans le fil de la racine : c'était la session entière). La VM est jetée (son état n'est
  plus sûr ; sa destruction est elle-même gardée), l'enfant meurt avec `panique de la VM :
  message`, sa tâche est morte, le parent est prévenu comme pour toute mort ; le fil prend la
  tâche suivante. Le message de la panique est aussi écrit sur la sortie d'erreur par le crochet
  de Rust (laissé : c'est un défaut à signaler). Tests : `pool::tests` (une tranche qui panique,
  dans les deux files ; un frère continue, un autre enfant tourne ensuite ; déclencheur réservé
  aux tests, `Task::panic_next`).
- **Interrompre.** Ctrl-C (ou « Interrompre ») sur une application dans sa VM qui ne répond pas
  arrête sa VM (`RemoteApplication>>interrupt`) : un événement de l'enfant ne s'interrompt pas
  (le conteneur tourne sans tranches de temps, son lecteur attend la fin de l'événement). La
  fenêtre dit « interrompue », `r` relance. Une vraie interruption de l'événement demanderait des
  tranches dans l'enfant : laissé.
- **Raison lisible** : la fenêtre arrêtée et la barre d'état affichent la raison telle quelle
  (`displayString`, sans guillemets).
- **Mort sur le bureau réel** (`tests/tui.rs`,
  `an_application_whose_vm_dies_can_be_relaunched`) : une application placée `#vm`, une touche
  qui fait une erreur fatale du runtime dans sa VM (`trap 9` : la session entière s'arrêterait
  dans l'hôte ou un vat léger) ; la fenêtre « Fragile (arrêtée) » avec « erreur fatale » et
  « r : relancer », la barre d'état le dit ; relancée, la nouvelle VM repart de zéro et reçoit
  les touches.

Tests : `tests/sunit/remoteapp.st` (29, dont l'interruption d'un enfant qui boucle ; aussi sous
les quatre variantes), `pool::tests` (2), `tests/tui.rs` (69).

## Bilan du plan

Une application du bureau peut tourner dans sa VM (`placement: #vm`, préréglage `container` des
domaines) : ses pannes — erreur fatale, tas plein, boucle, panique — n'arrêtent que sa VM, sa
fenêtre le dit et la relance. L'hôte lui offre le bureau (fenêtres, menus, invites, dialogues,
presse-papiers) et ses fichiers sous son accès ; elle n'a ni réseau, ni programmes, ni base
objet, ni conteneurs. L'éditeur de texte y est par défaut ; les autres applications isolées
restent dans un vat léger. Coût : ≈ 130 ms et 36 Mo par application (étape 0).

Restes : interruption d'un événement de l'enfant (tranches dans le conteneur) ; base objet et
réseau dans l'enfant (par le canal, comme les fichiers) ; une application ouverte par un outil qui
la configure tourne dans l'hôte (en vat léger) ; image sur disque pour démarrer plus vite.
