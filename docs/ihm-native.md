# IHM native : le bureau en pixels (thème Monolithe)

Le bureau du terminal (`docs/bureau.md`) existe aussi en pixels, dans une fenêtre à lui : le thème
**Monolithe**, un mélange de NeXTSTEP (barre de redimensionnement, boutons en relief, menus
verticaux), de GEM (barre des menus, cases de fermeture et de plein écran, rayures, variante
1 bit) et de BeOS (onglet jaune du titre). Les mêmes applications, les mêmes vues : le look change,
pas le code. Plan et maquettes : `design/ihm-native/` ; journal : `docs/journal/ihm-native.md`.

The same frames, painted by the same `PixelLook` decorations, frame native X applications in the Smalltalk window manager, and the desktop can draw itself straight into an X window without `st-display` (`st --gui=x11`, `X11Display`): see [wm.md](wm.md).

## Ouvrir

| Où | Comment |
|---|---|
| binaire `st` | `st --gui=native`, ou `:gui native` au REPL |
| page web | dès le chargement de la page, sans choix ; Ctrl-Q montre le REPL et un bouton pour rouvrir le bureau (`docs/web.md`, « Écran natif ») |
| code | `Desktop openNative` (rend la main à la fermeture) |

Le binaire a besoin de l'**assistant d'affichage** `ffi/st-display` : `make -C ffi st-display`. Il est cherché dans `ST_DISPLAY`, à côté de `st`, puis dans `ffi/` du dépôt. `st-display --headless` garde l'image sans fenêtre (tests). La page n'en a pas besoin : elle dessine dans un `<canvas>`.

L'assistant existe en deux versions, qui parlent le même protocole et partagent le même cœur (`ffi/display-core.c`) :

- **Linux, BSD** : GTK 4, chargé par `dlopen`, sans ses en-têtes (`st-display.c`).
- **macOS** : Cocoa (`st-display-mac.m`, AppKit), sans GTK ni rien à installer, Retina compris. Particularités :
  - ⌘ arrive comme Ctrl, donc ⌘C, ⌘V et ⌘Q font ce qu'on attend sur Mac. `ST_DISPLAY_CMD=super` en fait une touche Super à part.
  - Une touche ⌥ qui compose un caractère envoie ce caractère.
  - Le pavé tactile défile d'un cran par 10 points.
  - Pour garder GTK sous macOS : `make -C ffi st-display-gtk`, avec GTK 4 de Homebrew.

Ctrl-Q ferme le bureau ; tout le reste se fait comme au terminal (`docs/bureau.md`) : touches,
souris, menus, raccourcis, applications.

## Réglages

`~/.st/ui-settings` (dans la page : `/.st/ui-settings`), une ligne `clé valeur` par réglage ; on
les change aussi dans l'application **Préférences** (catégorie Système, ou clic droit sur le bureau),
qui les applique tout de suite et les enregistre.

| Clé | Valeurs (la première est le défaut) | Effet |
|---|---|---|
| `variant` | `platine`, `nuit`, `gem` | gris clair sobre, sombre, GEM 1 bit (noir et blanc, trames) |
| `desk` | `gris`, `vert`, `ardoise` | couleur du bureau |
| `scrollSide` | `right`, `left` | côté des barres de défilement |
| `menus` | `both`, `bar`, `vertical` | barre des menus GEM, menus verticaux NeXT (clic sur le nom de l'application), ou les deux |
| `icons` | `grid`, `free` | icônes du bureau alignées sur une grille ou posées librement |
| `scale` | `1` `1.25` `1.5` `1.75` `2` `2.5` `3` `4` | échelle de l'interface (arrondie au pixel, traits d'épaisseur entière) |
| `codeSize` | 8 à 48 pixels (12) | taille de la police du code, donc des cellules |

L'échelle de l'écran (HiDPI) s'ajoute à `scale`. Un menu se **détache** par son entrée
« » Détacher » : il reste ouvert dans sa propre petite fenêtre.

## Les deux thèmes des maquettes

**Platine** (barre des menus du GEM) et **Nuit** (menus de NeXT) sont des préréglages de la
variante, des menus et du fond (`UiSettings theme: #platine`, rangée « Thème » des Préférences) ;
changer un de ces réglages à la main quitte le thème. Le bureau suit les rendus de
`design/ihm-native/bureau.html` (cibles dans `design/ihm-native/cibles/`) :

- **Barre des menus** : logo, nom de l'application en grotesque grasse, ses menus (plus Fenêtre et
  Aide), titre du menu ouvert inversé ; à droite la zone d'état (domaine et processus, jauge de
  l'ancien tas, date), relue une fois par minute. Pas de liste des fenêtres : menu Fenêtre et Dock.
- **Menus** : déroulants du GEM (coche, raccourcis `^D` `⇧^D` `◆T`, traits pointillés entre les
  groupes : `Action startsGroup`) ; menus de NeXT en cascade (titre noir, sous-menu à droite de son
  parent), qu'on peut détacher. Quand les menus sont ceux de NeXT seulement (`menus vertical`,
  thème Nuit), un menu surgissant (clic droit, menu d'une vue) en prend l'allure, avec pour titre
  l'application active (`Desktop>>popupMenuTitle`).
- **Fenêtres** : onglet de BeOS aussi large que le titre, cases de fermeture (à gauche), de
  réduction en tuile et de plein écran (au bout) ; filets d'un pixel, ombre portée, barre de
  redimensionnement de NeXT, barres de défilement de deux colonnes.
- **Dock** : colonne de tuiles de 64 pixels à droite (`Desktop>>dockColumns`, `dockTiles`) : le
  logo (lanceur), les applications rangées (`Desktop class >> dockedApps`) puis celles qui tournent,
  avec une pastille (jaune pour celle du dessus), « … » pour une application qui ne tourne pas (un
  clic la lance) et une pastille rouge si elle ne répond pas ; en bas les fenêtres réduites
  (`Desktop>>minimize:`, bandeau noir du titre, un clic la rend). Pas de ligne d'état en bas : le
  message du bureau s'affiche au pied de la zone des fenêtres tant qu'il y en a un.
- **Bureau** : des lieux à gauche (Disque, Base objet, Projets, Conteneurs) et la corbeille en bas.
- **Outils** : Navigateur en quatre colonnes (catégories, classes, protocoles d'après les pragmas
  `<category:>`, méthodes) avec des onglets de vue ; Workspace sans volet des variables, résultats
  `→ valeur` dans le texte, trait ondulé rouge sous l'erreur, ligne d'information ; Transcript avec
  l'heure de chaque ligne et le niveau en rouge.

Le texte proportionnel vient de styles de cellule (`Attr ui`, `Attr system`, `Attr mark` pour le
texte choisi), posés seulement à l'écran natif (`Canvas ui:`, `system:`, `mark:`) : au terminal
rien ne change. L'écart aux maquettes se mesure par `design/ihm-native/outils/capture.sh`
(Chromium sans tête et la scène `outils/scene.st` ; part des pixels qui diffèrent, image côte à
côte dans `target/ihm-ref/`) : un outil de travail, jamais un test.

## Comment c'est fait

- **Le bureau reste en cellules.** Les vues dessinent des caractères dans un `Screen` ; le
  périphérique natif (`NativeCellDevice`, `93-desktopnative.st`) peint les cellules changées en
  pixels (`CellPainter`, `91-theme.st`) avec les polices vectorielles embarquées
  (`91-fonts.st` : TrueType et CFF, en Smalltalk) et envoie les rectangles changés à l'écran.
- **Les décorations** portent ce qui ne tient pas dans des cellules : boutons, cases, radios,
  interrupteurs, progressions, barres de défilement, menus, cadre et titre des fenêtres, barre des
  menus, Dock, icônes du bureau. Une vue les note sur ses cellules
  (`c isDecorating ifTrue: [c decorate: #button rect: r data: {…}]`) ; au terminal l'écran ne les
  collecte pas (rien ne coûte), en natif `PixelLook` (`91-widgetlook.st`) les peint par-dessus les
  cellules. Ce qui recouvre une décoration la coupe ; une fenêtre (`blit`) emporte les siennes.
- **Glisser une fenêtre se fait au pixel près, dans l'assistant** (protocole version 2 : `lift`,
  `drop`) : quand on saisit le titre (mode flottant), `Desktop>>lift:` demande à l'assistant de garder
  les pixels de la fenêtre. L'assistant les dessine lui-même par-dessus son image, décalés comme le
  pointeur, à chaque mouvement de la souris, sans aller-retour avec la VM. Pendant ce temps, le bureau
  se peint sans la fenêtre, et rien d'autre pendant le glissé. Au lâcher, `Desktop>>dropLifted` la pose
  à la case la plus proche du déplacement en pixels (`NativeCellDevice>>liftDelta`). L'image de
  l'assistant et son empreinte restent celles de la VM (ce que la fenêtre soulevée recouvre est gardé
  et remis avant chaque dommage, défilement ou empreinte). La fenêtre glissée montre son contenu tel
  qu'il était quand on l'a saisie.
  La rangée du titre hors de l'onglet est transparente : on y voit ce qui est sous la fenêtre. Elle
  n'est donc pas prise dans les pixels gardés (version 10 : `{#liftHole. x. y. l. h}`, envoyé après
  `lift` par `NativeCellDevice>>lift:on:hole:`, zone donnée par `Desktop>>seeThroughOf:`).
  L'assistant ne dessine pas la fenêtre soulevée dans cette zone, qui montre son image à la position
  courante. Au lâcher, le peintre ne la repose pas : il la repeint depuis l'écran.
- **Le défilement suit le pavé tactile au pixel près** (protocole version 3 : `nudge`, `shown`). La
  VM annonce la version 3 dans son `hello` ; l'assistant envoie alors la molette en parts de cran,
  sans arrondi (`{#wheel. dx. dy …}` en crans × 100). `DisplaySession>>wheelEvents:` les cumule : un
  cran entier donne un événement de molette, comme avant, et le reste s'annonce par
  `{#wheelRest. dx. dy. x. y}`. `NativeCellDevice>>wheelRest:atX:y:` trouve alors la vue qui défile
  sous le pointeur (`Desktop>>wheelViewRectAtX:y:`) et demande à l'assistant d'en montrer le contenu
  décalé du reste (trois rangées par cran, comme les vues) : `{#nudge. x. y. l. h. dy}`. La bande
  découverte répète la rangée du bord. Comme pour la fenêtre soulevée, l'image de l'assistant et son
  empreinte restent celles de la VM. Sans molette pendant 150 ms (`NativeCellDevice class>>nudgeDelayMs`),
  la vue revient à la grille (`endNudge`). `{#shown}` rend l'empreinte de ce qui est montré, calques
  compris (tests).
- **Le pointeur prend la forme de ce qu'il survole** (protocole version 4 : `{#cursor. nom}`, avec les
  noms `#arrow #text #hand #resize #resizeH #resizeV #move #wait #forbidden`). `Desktop>>cursorAtX:y:`
  la choisit à chaque événement de souris de l'écran natif. Pendant un glissé, c'est `#move`
  (`#resize` pour un coin). Le titre d'une fenêtre flottante donne `#move`, son coin `#resize`, ses
  cases `#hand`, une application qui ne répond pas `#wait`. Ailleurs, la vue sous le pointeur répond
  à `cursorAtX:y:` en coordonnées locales : `View` donne la flèche, `TextView` et ses sous-classes le
  texte, `Button`, `Checkbox`, `RadioSet`, `Select`, `Tabs` et `Collapsible` la main, et un `Widget`
  désactivé `#forbidden`. Une vue nouvelle n'a qu'à redéfinir `cursorAtX:y:`.
  `DisplaySession>>cursor:` n'envoie que les changements. GTK passe par
  `gtk_widget_set_cursor_from_name` (noms CSS), Cocoa par `NSCursor` (rectangle de curseur sur toute
  la vue ; AppKit n'a ni flèche oblique ni sablier publics : croix et flèche à la place), la page par
  `canvas.style.cursor`. Au terminal, rien n'est calculé.
- **Touches mortes et méthodes de saisie (IME)** (version 5 de la VM et de l'assistant). Pendant une
  composition, l'assistant envoie `{#preedit. texte. curseur}`, puis `{#commit. texte}` à la fin.
  `NativeCellDevice` montre le texte en cours souligné au curseur de texte, le temps d'une peinture
  (les cellules du bureau ne changent pas). Le texte composé arrive en touches, comme tapé au
  clavier. Le curseur de texte part vers l'assistant (`{#caret. x. y. l. h}`, en pixels) pour placer
  la fenêtre de l'IME. GTK passe par un `GtkIMContext` (multicontexte) attaché au contrôleur des
  touches, Cocoa par `NSTextInputClient` (`interpretKeyEvents:`), la page par une zone de texte
  cachée posée au curseur (`compositionupdate`, `compositionend`). Les raccourcis et les touches
  spéciales restent des touches. Avec une VM plus ancienne, rien ne change.
- **Fichiers déposés depuis le système** (version 6). L'assistant envoie `{#files. x. y. chemins}`.
  Le bureau garde les chemins absolus qui existent (64 au plus). Si l'application de la fenêtre
  sous le point les prend (`Application class >> acceptsDroppedFiles`), il les accorde à son accès
  (powerbox) et lui envoie `acceptFiles:` dans son processus. Sinon, l'éditeur ouvre chacun des
  fichiers, 8 au plus.
  - L'éditeur ouvre le premier fichier.
  - Le tableur ouvre la première feuille `.sheet`.
  - Le shell insère les chemins, entre apostrophes, au curseur.
  - Une application dans sa VM reçoit les chemins par l'événement `files`.

  La page n'a pas les chemins : elle envoie le contenu par morceaux de 128 Ko
  (`{#fileData. x. y. nom. début. octets. fini}`). La VM l'écrit dans `~/Dépôts`, sous un nom
  rendu sûr et unique, dans son système de fichiers gardé dans l'OPFS, puis le traite comme un
  fichier déposé.
- **Fenêtres du système** (version 7, assistant natif). Menu Fenêtre, « Détacher en fenêtre du
  système » : la fenêtre active part dans une fenêtre du système à elle (Alt-Tab, second écran).
  Elle reste une fenêtre du bureau : active, dans son application, avec son tampon de cellules.
  Elle n'est plus composée sur l'écran du bureau. Ses touches, clics et changements de taille
  reviennent à la place de la fenêtre. La refermer, ou « Garder dans le bureau », la rattache.
  Une seule fenêtre reste le défaut. La page n'a qu'une fenêtre : elle se dit de version 6 et
  l'entrée n'y est pas.
- **Accessibilité** (version 8). Le périphérique natif tire un arbre des vues du bureau au plus
  toutes les 250 ms : rôle (`a11yRole`), nom, valeur, états, bornes. Il l'envoie par différences
  avec le focus au clavier (`{#a11y. posés. retirés. focus}`). Une vue nouvelle se rend accessible
  en répondant à `a11yRole`, `a11yName`, `a11yValue` et `a11yFlags`. Le lecteur d'écran l'entend
  ainsi :
  - Cocoa : un `NSAccessibilityElement` par nœud ;
  - page : un arbre ARIA caché et une région vivante qui dit le focus ;
  - GTK 4 : le nœud qui a le focus seulement, dans le libellé de la zone de dessin et par une
    annonce (sans sous-classe de `GtkAccessible`, pas d'arbre à soi).
- **Zone en pixels** (`PixelView`). Une vue dessine en pixels à la taille de ses cellules :
  `PixelView draw: [:p | p fill: … color: …; frame: …; text: … x: … y: … role: … size: …
  color: …; draw: uneForm atX: … y: …]`. Le dessin est enregistré en un petit programme
  (`PixelRecorder`) puis rejoué par l'hôte à la taille réelle (décoration `#pixels`). Venu d'une
  VM enfant, le programme est vérifié : 4096 opérations au plus, coordonnées et couleurs bornées,
  images de 128 × 128 au plus. Au terminal, la vue montre un texte (`alt:`) ou un dessin en
  cellules (`fallback:`). Les graphiques du Tableur (fenêtre `ChartView`) et les titres des
  diapositives passent par elle ; `PixelView dataFor:drawing:` le fait pour une vue qui garde son
  dessin en cellules.
- **Texte proportionnel** (`ProseView text: '…'`). Le texte courant est écrit en police de
  l'interface, avec les vraies largeurs des glyphes et coupé en pixels, dans une zone qui garde sa
  taille en cellules. La vue reconnaît les titres `# …`, les puces `- …` et les paragraphes.
  - Sélection à la souris : le glyphe sous le pointeur, d'après sa position en pixels.
  - Clavier : flèches, début et fin (Maj étend la sélection), Ctrl-A, Ctrl-C.
  - Au terminal, le même texte est coupé en cellules. Le code reste en chasse fixe (`TextView`).
- **Animations courtes.** L'écran natif en joue quatre, chacune en ~100 ms (cinq images
  intermédiaires composées entre les pixels d'avant et ceux d'après, sans transparence) :
  - l'ouverture d'un menu, qui se dévoile ;
  - la réduction d'une fenêtre dans le Dock (cadres vers sa tuile) ;
  - une notification, qui glisse depuis la droite ;
  - la bascule d'un interrupteur, balayée dans le sens du bouton.

  Pour les couper : Préférences → Animations → aucune (`motion off` dans `~/.st/ui-settings`). Le
  réglage « réduire les animations » du système les coupe aussi : GTK `gtk-enable-animations`,
  macOS « Réduire les animations », page `prefers-reduced-motion`. Elles sont coupées dans les
  harnais (assistant simulé).
- **Échelle par moniteur.** Quand la fenêtre passe sur un écran d'une autre densité, l'image suit
  à chaud : polices, icônes et décorations sont refaites à la nouvelle échelle. Une fenêtre détachée
  a l'échelle de son propre moniteur. Les dorsaux suivent GTK `scale-factor`, Cocoa
  `backingScaleFactor` et, dans la page, `devicePixelRatio`.
- **Avec un assistant de version 1, déplacer une fenêtre ne la repeint pas** : `Desktop>>moved:from:` décale l'image déjà peinte
  (`CellPainter>>scroll:dx:dy:on:` : `Form>>scroll:dx:dy:` sur l'englobant des deux positions, le
  même `#scroll` dans l'image de l'écran, sans renvoyer de pixels) et le rendu précédent des cellules
  (`Screen>>scrollRendered:dx:dy:`) avec les décorations entièrement déplacées ; la comparaison des
  cellules repeint le reste (bande découverte, fenêtres qui recouvrent, décorations coupées). Un
  grand saut (englobant de plus de deux fois la fenêtre) est repeint. Les glissés en retard sont
  fusionnés (`Desktop>>dispatchPending:`) : la fenêtre suit le pointeur.
- **Pas de transparence** : glyphes, icônes et décorations sont composés une fois sur un fond
  connu, gardés en cache (`Color caches`), puis copiés par lignes. Tout le rendu est en Smalltalk,
  sans primitive propre (seulement les copies d'octets générales).
- **Applications dans leur VM** (`93-remoteapp.st`) : l'enfant envoie ses rangées de cellules et
  ses décorations ; l'hôte les vérifie (`PixelLook isValid:data:`) et les peint avec son thème.
- **L'écran** est un protocole de messages Wire (`91-display.st`, en-tête de `ffi/st-display.c`) :
  dommages en B G R x, défilement, présentation, synchronisation, empreinte FNV-1a de l'image,
  presse-papiers, fenêtre soulevée (version 2, `DisplaySession>>canLift`) ; événements en retour (touches, souris, molette, taille, focus, fermeture,
  collage). Le transport vient de la plateforme (`Platform current displayTransport:`) :
  l'assistant pour `st`, la socket réservée `st-display:0` pour la page. `DisplaySession simulated`
  (avec `DisplaySimulator`) le joue en mémoire, pour les tests.

## Écrire un look : une décoration nouvelle

1. Un genre dans `PixelLook class >> kinds`, ses données (tableaux de nombres, chaînes, symboles,
   booléens) dans `encode:`/`decode:in:` et leur vérification dans `isValid:data:` : elles viennent
   aussi des VM enfants, donc **non fiables** (tailles bornées, rien d'autre que ce qui est attendu).
2. Son dessin dans `render:data:on:width:height:paper:` : une méthode qui peint sur un
   `PixelCanvas` de la taille des cellules couvertes, avec les couleurs du thème
   (`theme color: #face`) ; le résultat est gardé par (thème, genre, taille, données, fond).
3. La vue qui la note, seulement sous `c isDecorating` (le terminal ne doit rien payer).
4. Un test dans `tests/sunit/widgetlook.st` ou `monolithe.st` : empreinte de l'image
   (`DisplaySimulator checksumOf:`), pas une capture.

## Une icône nouvelle

Les icônes sont vectorielles, sur une grille de 16 unités, en couches de rôles de couleur
(`#ink #paper #face #shade #light #mid #hi #yellow #red`), que chaque variante colore
(`IconPalette` ; GEM : noir et blanc). Ajouter le nom à `Icons class >> names` et une méthode du
même nom :

```smalltalk
Icons class >> printer: i [
  i rect: #ink x: 1 y: 1 width: 14 height: 14.
  i rect: #face x: 2 y: 2 width: 12 height: 12.
  i fill: #paper svg: 'M4 2 H12 V7 H4 Z'.   "sous-ensemble du d de SVG : M L H V Q C Z"
  i circle: #ink x: 8 y: 11 radius: 1.5
]
```

`Icons form: #printer size: 32 palette: IconPalette color background: 16rE6E6E1` la rend (en cache).
Une application prend son icône du Dock par `Desktop class >> iconForAppNamed:`.

## Mesures et bancs

Bancs déterministes (`./bench/check.sh`) : `pixels` (remplissage, trame, copie, défilement),
`raster` (rastérisation), `fonts` (texte), `icons`, `cells` (écran de cellules peint),
`decorations` (bureau complet avec ses décorations), `windowmove` (fenêtre déplacée pas à pas), `typing` (une touche tapée dans un texte zoomé, puis le bureau peint : coût d'un caractère de bout en bout). Temps réel : `bench/realtime/pixels.st`.
Ordres de grandeur (natif, 100 × 32 cellules) : repeint complet ≈ 60 ms après la première image,
un caractère ≈ 6 ms dans un éditeur (banc `typing` : 11,9 millions d'instructions par touche, dont ≈ 70 % pour peindre la rangée touchée et 25 % pour la composition) ; un pas de fenêtre (70 × 30 cellules, écran de 182 × 47) ≈ 22 ms (JIT chaud) au lieu de
≈ 68 ms en la repeignant. Dans la page, il n'y a pas de JIT des méthodes ; la première image prend ≈ 1 s, parce que l'image de la page
emporte les caches du rendu (`Platform>>warmUpImage`). Sans eux, elle prenait ≈ 10 s. L'image du
binaire `st` les emporte aussi (`Platform class>>warmUpBinaryImage`, appelé seulement quand une
image est écrite) : première image du bureau natif ≈ 0,2 s au lieu de 2,5 s, plus 1,8 s de glyphes.

## Tests

- `tests/sunit/display.st` (protocole, simulateur, événements), `theme.st` (réglages, peintre,
  périphérique natif), `widgetlook.st` et `monolithe.st` (décorations, bureau natif, Préférences),
  `remoteapp.st` (décorations d'une VM enfant).
- `ffi/test.sh` : l'assistant réel, `--headless`. Avec `FFI_GTK=1`, aussi GTK ; avec `FFI_WINDOW=1`, la fenêtre de l'assistant, GTK ou Cocoa. `FFI_DISPLAY_ONLY=1` ne construit que `st-display`, ce qui convient à macOS. Le job CI `ffi-macos` construit l'assistant Cocoa et le vérifie, en `--headless` puis avec une vraie fenêtre (`ffi/tests/display-window.st`).
- `tests/sunit/glitches.st` : chasse aux glitchs. Des suites d'opérations tirées d'après une graine
  (fenêtres ouvertes, déplacées, fermées, activées, texte tapé, défilé, zoom, menu) se jouent sur un
  bureau natif. Après chaque opération, l'image peinte pas à pas doit être celle d'un peintre neuf
  qui peint tout l'écran. Les graines sont versionnées dans `GlitchTest class >> seeds`, et un échec
  nomme la graine, le pas et les opérations jouées.
- `node wasm/display-smoke.mjs web/www/vm_web.wasm web/www/st.img` : l'écran de la page.

Calque `#peercaret` (présence des sessions partagées, `docs/croquet.md`) : un filet vertical de deux pixels à gauche d'une cellule, de la couleur d'un participant. Données : `{couleur}`, l'une de `#red #green #yellow #blue #magenta #cyan`.

## Over X11 and Wayland

The display helper's protocol (version 1) also runs without `st-display`: over X11 (`X11Display`, `Desktop openX11`, [wm.md](wm.md)) and over Wayland (`WlDisplay`, `Desktop openWayland`, `st wayland --desktop`, [wayland.md](wayland.md)). Both keep the screen image like `DisplaySimulator`, so checksums are the same.

