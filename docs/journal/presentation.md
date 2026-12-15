# Présentation objet (épique #190)

Un outil de présentation dont les diapositives sont des objets et peuvent montrer des objets vivants
(feuille calculée, graphique, plan), au bureau en console et dans l'IHM native, avec la même
écriture en Smalltalk que les plans. Modèle : `st/kernel/99-deck.st` (`Deck`, `Slide`, éléments,
`DeckReader`) ; rendu : `99-deckview.st` (`BigText`, `SlideRenderer`, `SlideView`) ; exports :
`99-deckexport.st` ; diffusion : `99-deckshared.st` ; application : `99-decktool.st` (`DeckTool`,
commande `deck`) ; objets du tableur et des plans : `99-slideobjects.st`. Tests :
`tests/sunit/deck.st` (32 tests), `tests/stl/99-sharedeck.st` ; banc : `bench/deck.st` ; fuzz :
cible `deck`. Guide : `docs/presentation.md`.

## Étape 0 (#180) : mesures et choix

Mesures (instructions de la VM, `st` en `--release`, scripts du 2026-12-15) :

- coût fixe d'un programme vide : 17,7 M ;
- premier gros titre rastérisé (police `sansBold` de 9 px pour 4 rangées, ou 64 px dans une Form de
  1200 × 120) : ≈ 110 à 127 M, presque tout dans le chargement de la police et de ses glyphes ;
  chaque titre suivant ≈ 1,5 M, puis rien (cache `#lines` de `Color caches`) ;
- premier rendu d'un `MarkdownViewer` 100 × 30 : ≈ 194 M (code des chemins du Markdown et du texte
  riche), les suivants ≈ 0,25 M.

Choix :

- **en cellules** partout ; ce qui n'y tient pas (le gros titre en vraie police dans l'IHM native)
  est une décoration (`#slidetext`), comme les graphiques du tableur ;
- **gros titres en console** : le texte de la police vectorielle rastérisé à deux pixels par
  cellule, seuillé, rendu en demi-blocs `▀▄█` ; il garde les accents (une police bitmap 5×7 ne les
  aurait pas) et ne demande aucune donnée nouvelle ; trop large : une ligne en gras ;
- **plein écran** : un mode générique du bureau (`Desktop>>fullScreen:`, `exitFullScreen`,
  `windowsArea`) plutôt qu'un zoom : la fenêtre déborde de l'écran d'une cellule de chaque côté
  (pas de cadre, ni barre des menus, ni ligne d'état) ; les dialogues ouverts par-dessus restent
  visibles et reçoivent la souris ;
- **fichiers** : l'écriture DSL (comme les plans), mais **relue sans rien exécuter** : `DeckReader`
  analyse le texte (`StParser parseDoIt:`) et n'applique que les messages de construction, sur des
  littéraux, `Sheet rows:` et `SheetChart values:kind:`. Pas de conteneur (`OutlineSandbox`), pas de
  vue de vat : il n'y a aucun code à exécuter, donc rien à enfermer. Une présentation lue n'a pas
  confiance : son code « live » n'est pas évalué tant que l'utilisateur ne la lui donne pas.

## Étapes 1 à 4 (#181-#184) : modèle, rendu console, mode présentation, application

- `Deck` (titre, diapositives, annulation par instantanés : copies des diapositives, les éléments ne
  changent pas, une modification les remplace ; `MaxHistory` 200), `Slide` (titre, mise en page
  `#title #content #twoColumns #section #object`, éléments, notes), éléments `SlideText` (Markdown),
  `SlideHeading`, `SlideBullets` (révélation : un point par étape), `SlideCode` (« live » : évalué la
  première fois que la diapositive est montrée, résultat sous le code), `SlideObject`.
  `asSlideElement` : une chaîne devient un texte, tout autre objet un `SlideObject`.
- DSL : `Deck title:do:`, `d titleSlide:subtitle:`, `d slide:do:`, `d slide:layout:do:`,
  `d section:`, `s text:`, `s bullets:reveal:`, `s code:live:`, `s object:`, `s left:` / `s right:`
  (un objet ou un bloc `[:c | …]`), `s notes:`. `dslString` écrit la forme canonique (éléments
  consécutifs d'une colonne dans un seul bloc), que `Deck fromString:` relit en la même écriture.
- `SlideRenderer` : marges, titre (gros si la place le permet), éléments empilés (le texte à sa
  hauteur, les objets se partagent le reste), pied de page (titre, numéro) ; caches par élément (le
  `MarkdownViewer`, la vue d'un objet, le résultat du code).
- `SlideView` : `#preview` (toutes les étapes), `#present` (touches : Espace, flèches, Page, Retour
  arrière, Début, Fin, numéro + Entrée, `b` écran noir, `n` notes et minuteur, `t` minuteur à zéro,
  Échap), `#follow` (spectateur : Échap seulement). En présentation, cadre 16:9 centré
  (`SlideView class>>frameIn:`, 32 colonnes pour 9 rangées, bandes noires au-delà de 10 %).
- `DeckTool` (Présentation, initiale K, catégorie Organisation) : liste, aperçu, texte DSL de la
  diapositive choisie (Ctrl-E le valide : relu par `DeckReader` ; une erreur s'affiche, rien ne
  change), Ctrl-N, Ctrl-Z / Ctrl-Y, F5 (depuis le début), F6 (depuis la diapositive choisie),
  fichiers `.deck`, exports, confiance, diffusion. Commande `deck` / `deck on: aDeck`.

## Étape 5 (#185) : objets vivants

`hasSlideView` / `slideViewIn:` : une feuille montre sa grille (`SheetView`, calculée), un
graphique son `ChartView`, un plan son arbre (`OutlineView`) ; les autres objets leur
`printString` dans un bloc de code. `99-slideobjects.st` est chargé après le tableur et les plans
(le noyau se charge par ordre alphabétique : `99-deck*` passe avant `99-sheet*`).

## Étape 6 (#186) : IHM native

Décoration `#slidetext` (`PixelLook`) : données `{texte. rôle. alignement}` vérifiées (texte de
1000 octets au plus, rôle `#sans #sansBold #code #codeBold`, alignement `#left #center`) ; la police
du rôle à la hauteur du rectangle, réduite si le texte est trop large ; image en cache
(`#decorations`). Les transitions (glissement par `scrollRendered`) ne sont pas faites : une
diapositive se redessine d'un coup.

## Étape 7 (#187) : diffusion

`SharedDeckModel` (dans la réplique d'une session, `docs/croquet.md`) ne tient que du texte (au plus
256 Ko) et une position ; le premier qui présente devient le présentateur, lui seul avance ou
remplace le texte ; `stop` libère la place. `SharedDeckView` (« voir une présentation » dans le
lanceur des sessions) relit le texte par `DeckReader` (rien n'est exécuté chez le spectateur, le code
« live » n'y est pas évalué) et suit diapositive et étape ; un arrivant reçoit l'état (`refresh`).
Côté présentateur, `DeckTool>>broadcast:at:` (« Session partagée : diffuser… ») : le mode
présentation envoie ses déplacements, chaque édition renvoie le texte. La vue présentateur se
résume aux notes et au minuteur du mode présentation (`n`) : le bureau n'a qu'un écran.

## Étape 8 (#188) : fichiers, plans, exports, fuzz

- `Outline>>asDeck` (« Présenter ce plan » dans l'outil des plans) : diapositive de titre, puis par
  nœud de premier niveau une diapositive (ses tâches, sections et cases en points, ses notes en
  texte, ses blocs de code en code, ses tableaux en feuilles), ou un intercalaire suivi de
  diapositives quand ses enfants ont eux-mêmes des enfants. La confiance du plan passe à la
  présentation et à ses feuilles.
- `Deck>>asMarkdown` (une diapositive par section, notes en citation, feuilles en tableaux
  calculés, graphiques en courbe) et `Deck>>asHtml` (page autonome : style intégré, diapositives
  16:9, graphiques en SVG, aucun lien externe ; tout le texte échappé). Rien n'y est exécuté.
- `DeckReader` vérifie la forme de chaque argument (texte, symbole, booléen, tableau de textes) et
  borne son travail (100 000 nœuds, profondeur 32) : seule `DeckError` sort.
- Cible de fuzz `deck` : un texte lu ne lève que `DeckError`, la présentation lue n'a pas
  confiance, ses exports ne lèvent rien, et son écriture se relit en elle-même. Campagne de 90 s :
  4 656 exécutions, aucun constat.

## Banc

`bench/deck.st` (100 unités : une diapositive d'une présentation de 20, construite, écrite, relue
et rendue à chacune de ses 4 étapes, cinq fois) : 16,7 M par unité. Répartition : la première
rastérisation d'un titre ≈ 130 M (une fois), une relecture de la présentation ≈ 65 M (le parseur
Smalltalk), un rendu ≈ 3 M (Markdown recalculé à chaque étape, puisque les points révélés changent
le texte).

## Cliquets

`#serviceMethods` 779 → 782 : `DeckTool>>fs`, `SlideRenderer>>resultOf:` (Compiler, code « live »),
`DeckTool>>askBroadcast` (Platform, adresse du réflecteur). Les listes du lecteur sont des méthodes
qui rendent des littéraux (une variable de classe compterait comme état).
