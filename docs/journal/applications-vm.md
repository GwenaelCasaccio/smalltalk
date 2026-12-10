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

**Une panique Rust n'est pas couverte.** Aucun `catch_unwind` dans `src/` : une panique pendant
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
