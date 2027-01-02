# IHM native « Monolithe »

Bureau en pixels, à côté du bureau en terminal. Thème et maquettes : [`design/ihm-native/`](../../design/ihm-native/README.md) ; plan : [`design/ihm-native/PLAN.md`](../../design/ihm-native/PLAN.md).

## Plan (2026-12-10)

Plan validé le 2026-12-10, avec ces choix :

- rendu entièrement en Smalltalk, sans primitive d'accélération ;
- polices et icônes vectorielles ;
- fenêtre de l'hôte en GTK 4, par un assistant C `ffi/st-display` ;
- TrueType d'abord, puis CFF ;
- une seule arborescence de vues avec deux rendus.

Étapes :

0. mesures ;
1. `Form` et canevas en pixels ;
2. rastériseur ;
3. polices ;
4. icônes ;
5. assistant d'affichage ;
6. thème et rendus ;
7. widgets ;
8. bureau ;
9. applications et VM séparées ;
10. page web ;
11. documentation.

## Étape 0 : mesures

Programme : `bench/realtime/pixels.st`, en temps réel, binaire `st --release`, x86_64. Les valeurs varient d'environ 20 % d'un lancement à l'autre.

| Opération | Temps |
|---|---|
| copie d'une ligne de 1280 pixels (5 Ko, `primReplaceFrom:to:with:startingAt:`) | 3 à 7 µs |
| remplissage d'un écran 1280 × 800 (800 lignes copiées) | 3,3 à 4,3 ms |
| rectangle 80 × 24 (bouton) | 30 µs |
| boucle Smalltalk par octet (`at:put:`), 100 × 100 pixels | 19 ms, soit 2 s pour un écran |
| rastérisation d'un « o » (2 contours de 24 segments), flottants, 8 / 12 / 24 px | 6 / 17 / 45 ms |
| même chose en virgule fixe (1/256 px, entiers) | 7 / 6 à 7 / 14 ms |
| composition d'un glyphe en BGRA, calcul par canal, 8 × 8 | 1,8 à 3 ms |
| composition par plages (copies d'encre et de fond, table pour les bords), 12 × 12 | 2 ms |
| table de composition d'un couple de couleurs (256 × 4 octets) | 6 à 10 ms, une fois |
| pose d'un glyphe 8 × 16 déjà composé (16 copies de ligne) | 30 à 40 µs |
| écran de code plein, 50 × 100 glyphes en cache | 95 ms |
| tube vers un processus fils (`cat`), 16 Mo | 9 à 12 ms, soit 2,3 à 3 ms par image de 4 Mo |

Profil Lisp de la rastérisation (`st --profile`) : l'interpréteur domine (`run!`, envois arithmétiques, contextes), le code traduit par le JIT des méthodes ne fait que 14 % des instructions. Le seuil du JIT (`--st-jit 1`) ne change presque rien. Le code Smalltalk fait environ un million d'opérations élémentaires par seconde ; accélérer l'interpréteur sort du cadre de ce plan.

Avec environ 600 appels de dessin en cellules dans 90 `drawOn:`, dont 16 applications qui dessinent elles-mêmes, une arborescence unique à deux rendus reste faisable, à condition d'une transition (ci-dessous).

### Conclusions

1. **Les copies sont bon marché, le calcul par pixel est hors de prix** (≈ 1 µs par opération). Le rendu ne calcule un pixel qu'en remplissant un cache. Dessiner, c'est copier des lignes.
2. **Les caches doivent survivre au démarrage**, parce qu'un glyphe coûte 5 à 15 ms à rastériser et environ 2 ms par couple de couleurs à composer, donc une fenêtre de code à froid coûterait 1 à 2 s. Trois moyens :
   - les couvertures (une par police, taille et échelle) et les compositions courantes (couleurs du thème) sont rangées dans l'**image** du noyau ;
   - un processus de basse priorité **préchauffe** le reste ;
   - une couleur rare se dessine directement depuis la **liste des plages** du glyphe, environ 60 copies, sans composition gardée.
3. **Pas de redessin complet** : un écran de code plein coûte 95 ms même en cache.
   - Chaque fenêtre garde son image.
   - On ne redessine que les dommages : une ligne tapée, environ 2 ms.
   - Le défilement décale l'image par des copies de lignes (environ 4 ms pour un écran), puis dessine les lignes nouvelles.
4. **Le tube vers l'assistant suffit** : une image complète en 2 à 3 ms, des dommages ordinaires bien moins.
5. **La rastérisation se fait en virgule fixe** (entiers), plus régulière que les flottants à partir de 12 px.
6. **Transition pour les applications** : le canevas en pixels accepte d'abord le protocole des cellules (`text:x:y:attr:`, `fill:`, `box:`…) sur une grille à chasse fixe. Toute application tourne en natif tout de suite ; ses vues passent ensuite au vrai rendu une à une.

Objectifs retenus pour la suite :

- écho d'une frappe en moins de 16 ms ;
- défilement d'une page en moins de 30 ms ;
- ouverture d'une fenêtre de code en moins de 300 ms avec les caches de l'image ;
- aucune attente au-delà d'une tranche pour le préchauffage, qui est préemptible.

## Étape 1 : images et canevas en pixels

`st/kernel/91-pixels.st` (catégorie Bureau-Pixels) :

- **`Color`** : entier `16rRRGGBB`, toujours opaque (`r:g:b:`, `hex:`, `mix:with:alpha:`, `luminance:`, `bytes:`). La classe prépare les **lignes d'octets** d'une couleur ou d'un motif répété (`patternRow:`, 2048 pixels + le motif), qui servent à tous les remplissages.
- **`Form`** : `width × height`, BGRx dans un `ByteArray`.
  - Remplissages découpés aux bords : `fill:color:`, `fill:pattern:phaseX:phaseY:`, `dither:color:color:` (damier aligné sur l'image), `stripes:color:every:`.
  - Copies entre images, et dans la même image dans les deux sens : `copy:rect:toX:y:`, `scroll:dx:dy:`. La copie par blocs de la VM se comporte comme `memmove`.
  - `copyRect:`, `digest` (SHA-256), `asciiWith:` et `histogram` pour les tests ; dommages notés sur demande (`trackDamage`).
- **`PixelCanvas`** : origine et découpe, protocole voisin de `Canvas` (`sub:`, `fill:color:`, `hline`/`vline`, `frame:`, `bevel:light:dark:`, `dither:`, `stripes:`, `dashX:…`, `draw:atX:y:`, `scroll:`).
- **`DamageList`** : fusionne les rectangles qui se touchent ; au-delà d'une limite, garde l'enveloppe.
- **`PixelCache`** : **les** caches du rendu (lignes, puis glyphes et icônes aux étapes suivantes) dans un seul objet, une table bornée par sorte. Un ajout remplace la table par une copie augmentée, sans section critique.

Cliquet de l'inventaire : `#stateClassVariables` passe de 20 à 21 pour ce cache unique (`Color caches`, déclaré partagé : des données pures, calculées de leur clé). Les deux premières versions s'en passaient, mais coûtaient plus cher :

- `Smalltalk withoutInterrupts:` faisait monter `#serviceMethods` ;
- une variable de classe réaffectée faisait monter `#writtenClassVariables`.

Tests : `tests/sunit/pixels.st`, 24 tests.

- Couleurs, lignes en cache.
- Découpe sur tous les bords, remplissage plus large qu'une ligne préparée.
- Phase de la trame et des rayures, y compris sous un sous-canevas coupé.
- Copies découpées des deux côtés ; défilements chevauchants dans les quatre sens.
- Dommages : fusion, pont, limite.
- Sous-canevas, relief, contour, pointillés, empreinte.

Banc `bench/pixels` : 1,38 million d'instructions par tour (bouton, trame, image 16 × 16, défilement de 100 lignes ; ≈ 8 000 instructions par ligne copiée, surtout des envois).

## Étape 2 : rastérisation des contours

`st/kernel/91-raster.st` :

- **`Path`** :
  - sous-chemins de points flottants : `moveTo:`, `lineTo:`, `quadTo:…`, `curveTo:…`, `close` ;
  - formes toutes faites : rectangle, ellipse (4 cubiques), trait épais en quadrilatère ;
  - `scaleX:y:translateX:y:`, `snapped` (points arrondis au pixel, pour des icônes nettes), `bounds`.
  - Les courbes sont aplaties à la construction (tolérance 0,2 px). Le nombre de pas est borné (64 pour une quadratique, 128 pour une cubique), et un contour de plus de 200 000 segments lève `RasterError` : des points forgés (police non fiable) ne font jamais boucler.
- **`Rasterizer`** : accumulation d'aire signée en **virgule fixe** (1/256 px, unités de 1/65536), règle non nulle ou pair-impair, taille bornée (4 Mpx).
  - Par rapport au prototype de l'étape 0 : la somme courante repart à zéro à chaque rangée, et le dernier morceau d'un segment coupé aux colonnes reçoit le reste de la division. Une erreur d'arrondi ne glisse donc plus d'une rangée à l'autre (le prototype laissait une traînée en bas de l'anneau).
  - Ce qui sort à gauche de l'image compte dans la première colonne, ce qui sort à droite est ignoré.
- **`Coverage`** : alphas 8 bits et leurs **plages** par rangée (alpha 0 omis).
  - `drawOn:atX:y:ink:paper:` pose l'encre pleine par copies de ligne et les bords par la table de composition (256 pixels, en cache par couple encre/fond dans `Color caches`).
  - Les pixels à 0 ne sont pas touchés, puisque le fond est déjà peint (pas de transparence).
  - `formInk:paper:` donne une `Form` en cache pour les couleurs courantes.

Tests : `tests/sunit/raster.st`, 15 tests.

- Rectangle entier exact, demi-pixels à 64/128.
- Indépendance du sens de parcours.
- Aire d'un cercle à moins de 2 %, symétrie.
- Trous en non nul et en pair-impair, recouvrement plafonné à 255.
- Découpe des quatre côtés, y compris un bord en biais hors de l'image.
- Formes dégénérées, limites (taille, segments d'une courbe démesurée).
- Trait épais, transformations et calage, plages.
- Composition (le fond déjà là reste sous les pixels vides), découpe à la pose, table en cache.

Mesures : un anneau de 12 px en 4,3 ms, 24 px en 8,6 ms (temps réel) ; banc `bench/raster` : 8,8 millions d'instructions par anneau rastérisé et composé.

## Étape 3 : polices vectorielles

Polices embarquées, avec leurs licences, dans `st/fonts/` (≈ 990 Ko) :

| Rôle | Police | Format | Licence |
|---|---|---|---|
| `#sans`, `#sansBold` | TeX Gyre Heros | CFF | GUST |
| `#system` | IBM Plex Mono | TrueType | OFL |
| `#code`, `#codeBold` | JetBrains Mono | TrueType | OFL |

`build.rs` les met dans la bibliothèque (`src/resources.rs`). La VM les sert par l'op `Sys` **`RESOURCE` (90)** qu'elle traite elle-même : même réponse en natif, dans la page web et dans les harnais (`MemFs`). Côté Smalltalk : `Fs resource: 'fonts/x.ttf'`.

`st/kernel/91-fonts.st` :

- **`FontBytes`** : lectures big-endian bornées. Tout décalage hors du fichier lève `FontError`.
- **`FontFace`** :
  - répertoire des tables, `head`, `hhea`, `maxp`, `cmap` (formats 12 puis 4, recherche dichotomique, sans table construite), `hmtx`, `OS/2` (hauteur d'x et des capitales), `post` (chasse fixe), `kern` (format 0) ;
  - `glyf` et `loca` : points implicites des quadratiques, glyphes composés (déplacement, échelle, matrice 2 × 2), profondeur ≤ 8, 64 composants au plus ;
  - contours lus à la demande, gardés par glyphe.
- **`CffOutlines`** et **`CffCharString`** : INDEX, DICT, sous-routines locales et globales (biais), charstrings Type 2 (tous les tracés, `hintmask`, les quatre `flex`). Profondeur d'appel ≤ 10, 20 000 opérations au plus par glyphe. Pas de polices CID (refusées par une `FontError`).
- **`Font`** = une face à une taille en pixels.
  - Calage léger : la hauteur d'x tombe sur un pixel (échelle verticale ajustée à part), la ligne de base sur une rangée. Avances entières pour une police à chasse fixe (grille des caractères).
  - Glyphes rastérisés une fois, dans une case de la fonte par numéro de glyphe ; Latin-1 gardé, avances gardées.
  - `widthOf:`, `fit:width:` (points de suspension), tabulations tous les 8 espaces, crénage `kern`.
  - **Cache de ligne** : `draw:on:atX:y:ink:paper:` pose une `Form` par (fonte, texte, encre, fond), marges comprises (approche négative, débord des lissages). `drawGlyphs:` dessine glyphe par glyphe, pour un texte long ou un fond qui n'est pas uni.
- **`Fonts`** : `named: #sans size: 13`, faces et fontes dans `Color caches`, `flushGlyphs`.
- **`FontBuilder`** : petites polices TrueType (glyphes simples, composés, quadratiques, cmap 4), pour les tests et le fuzz.
- `PixelCanvas>>wavyX:y:width:color:` : souligné ondulé des erreurs.

`PixelCache` (étape 1) passe à deux tables par sorte : une petite table récente recopiée à chaque ajout, fusionnée par paquets de 64 dans la grande. Remplir n entrées coûte n²/128 copies au lieu de n²/2.

Mesures, en temps réel :

| Opération | Temps |
|---|---|
| ouvrir Plex Mono (TrueType) | 1,8 ms |
| ouvrir Heros (CFF : les INDEX sont lus d'un coup) | 66 ms |
| rastériser un glyphe à 13 px | ≈ 7 ms |
| rastériser un glyphe à 32 px | 20 à 40 ms |
| première pose d'une ligne de 47 caractères | 13,7 ms |
| ligne en cache | **0,35 ms** |

- Une ligne de 47 caractères coûtait 48 ms avec des clés-tableaux dans le cache, 13,7 ms avec les glyphes dans la fonte.
- Poser un glyphe en cache coûte une copie par rangée (≈ 7 µs l'appel de primitive) ; d'où le cache de ligne.
- La rastérisation à froid reste lente : les glyphes courants iront dans l'image (préchauffage), à l'étape 6.

Banc `bench/fonts` : 86 millions d'instructions par tour (9 glyphes rastérisés et une ligne posée ; l'ouverture de la face compte pour un dixième).

Fuzz : cible **`font`** (`tests/fuzz.rs`, `font_smoke` en CI, entrées de `FontBuilder`).

- Premier constat : un glyphe démesuré (coordonnées 16 bits, petit `unitsPerEm`) se rastérisait jusqu'à 4 Mpx, soit plus de 400 millions d'instructions. Un glyphe de plus de 4 em de côté est maintenant refusé, et une `RasterError` devient une `FontError`. Non-régression : `testFontHugeGlyphIsRefused` dans `tests/sunit/fuzzregressions.st`.
- Deuxième campagne de 3 minutes : aucun constat.
- Reste à faire : une entrée de départ CFF. Le CFF est exercé pour l'instant par les tests de Heros abîmée.

Tests : `tests/sunit/fonts.st`, 12 tests.

- Faces embarquées ; avances connues (Heros « a » = 556, « W » = 944 ; Plex Mono 600) ; caractère absent → `.notdef`.
- Métriques calées ; empreintes des lignes rastérisées des trois polices.
- Largeurs (texte mixte, tabulations, `.notdef`) ; points de suspension.
- Ligne en cache identique au dessin glyphe par glyphe ; souligné ondulé.
- Police construite : simple, composée, quadratique.
- Polices tronquées à chaque longueur, en-tête et répertoire forgés, composé récursif ; vraies polices tronquées et table CFF abîmée : jamais d'autre erreur que `FontError`.

Cliquet de l'inventaire : `#serviceMethods` passe de 759 à 760 pour `Fonts class >> resource:`, qui nomme `Fs`.

## Étape 4 : icônes vectorielles

`st/kernel/91-icons.st` :

- **`Icon`** : des couches peintes dans l'ordre. Chaque couche est un contour sur une grille de 16 unités et un rôle de couleur.
  - Rôles : `#ink #paper #face #shade #light #mid #hi #yellow #red`, les jetons `--icon-*` des maquettes.
  - Une couche **nette** a ses points arrondis au pixel après mise à l'échelle : rectangles et droites francs à toute taille (16, 24, 40 px sans pixel mélangé). Les courbes (disques, bulles, insecte) restent lissées.
  - DSL : `rect:`, `frame:` (cadre percé), `circle:`, `ring:`, `line:` (trait épais), `polygon:`, `fill:svg:` et `fill:smoothSvg:`.
- **`IconPath`** : sous-ensemble du `d` de SVG (`M L H V Q C Z`, absolus et relatifs, couples implicites après `M`, nombres collés). Lecture bornée : 4 096 caractères, 12 chiffres par nombre ; une erreur est une `IconError`.
  - Les nombres sont lus à la main : `asNumber` ne lit pas `10.5` comme attendu.
- **`IconPalette`** : `color` (Platine, Nuit), `mono` (GEM 1 bit : couvertures au seuil de 128, ni gris ni lissage) et `inverted` (icône choisie sur le bureau).
- **`Icons`** : le premier jeu, repris des maquettes. Logo, application, Workspace, navigateur, Transcript, Shell, inspecteur, débogueur, base objet, conteneurs, disque, dossier, corbeille, alertes (attention, question, arrêt).
  - `Icons form: #folder size: 32 palette: … background: …` : en cache par (icône, taille, palette, fond), 1 024 entrées.
- `Coverage>>blendOn:atX:y:color:` : composition sur ce qui est déjà peint. Encre pleine par copies de ligne, bords mélangés avec la couleur de la couche d'en dessous (pas avec le fond). `thresholded` donne le rendu 1 bit.

Mesures : ≈ 50 ms par icône rendue à froid en temps réel (96 rendus en 4,8 s). Banc `bench/icons` : 56 millions d'instructions par icône à 32 px. Comme pour les glyphes, le cache se remplit une fois ; l'image et le préchauffage viendront à l'étape 6.

Tests : `tests/sunit/icons.st`, 9 tests.

- Toutes les icônes à 16, 24 et 32 px.
- Icônes en rectangles sans pixel mélangé, à 16, 24 et 40 px.
- Variante 1 bit en noir et blanc seulement.
- Caches par taille, palette et fond ; palettes, rôle et nom inconnus.
- Couches composées sur la couche d'en dessous.
- SVG : absolu, relatif, couples implicites, courbes ; erreurs et bornes.

La galerie des icônes ira dans l'outil « Galerie des composants » quand il aura un rendu en pixels (étape 7) : en cellules, il ne peut pas les montrer.

## Étape 5 : l'écran natif, un assistant d'affichage

`ffi/st-display.c`, assistant en C de la même famille que `st-ffi` : tubes, trames Wire, décodeur partagé `wire.c` (déjà fuzzé par `fuzz-wire`). Construit par `make -C ffi st-display`, hors de cargo.

- **GTK 4 par `dlopen`** (`libgtk-4.so.1`), sans en-têtes ni pkg-config : les fonctions utiles (GTK, GDK, GLib, Cairo) sont prises par `dlsym`. Il se construit donc partout ; seule l'exécution demande GTK.
- **`--headless`** : l'image est gardée sans fenêtre. Les tests de l'assistant tournent sans écran.
- L'assistant garde une image de l'écran (B G R x, ce qu'attend Cairo en `RGB24`). Une surface Cairo neuve l'enveloppe à chaque dessin : GTK garde un instantané de la surface peinte, et marquer modifiée une surface gardée déclenchait une assertion de Cairo.
- Messages :
  - `hello`, `open` (titre, taille), `title` ;
  - `damage` (rectangle et pixels), `scroll` (le contenu d'un rectangle bouge sans en sortir, comme `Form>>scroll:dx:dy:`), `present` ;
  - `sync` (aller-retour), `checksum` (FNV-1a de l'image, pour les tests) ;
  - `clipboardSet`, `clipboardGet`, `echo` (renvoie un événement : tests), `close`.
- Événements : `size` (pixels et facteur d'échelle), `key` (nom, point de code, modificateurs, appui), `mouse` (appui, relâchement, mouvement), `wheel`, `focus`, `close`, `clipboard`.
- Bornes : côtés au plus 16 384, pixels exactement de la taille annoncée ; un message inconnu ou mal formé est ignoré.

`st/kernel/91-display.st` :

- **`DisplaySession`** : `open` (fenêtre) et `open: #('--headless')`. L'assistant est cherché dans `ST_DISPLAY`, à côté de `st`, puis dans `ffi/st-display` du dépôt.
  - `show:rect:` envoie un rectangle d'une `Form` en bandes d'au plus 192 Ko ; `showAll:`, `scroll:dx:dy:`, `present`, `sync` (rend les µs).
  - Les événements arrivent dans une file lue par un processus. `nextEvent` et `pollEvent` rendent les `Key` et `MouseEvent` existants (coordonnées en pixels) ou un tableau (`#size`, `#focus`, `#close`…).
  - Touches de modificateur seules ignorées ; Maj retirée pour une touche imprimable, comme au terminal. Le glisser vient du bouton tenu ; la molette donne un événement par cran.
- **`DisplaySimulator`** : le même protocole en mémoire, pour le harnais (déterministe, sans assistant).
- **`NativeScreenDemo`** : une fenêtre qui montre texte, icônes et une ligne d'état, en attendant le bureau natif de l'étape 8. Lancée par `st --gui=native` ou `:gui native` au REPL ; `--gui` seul reste le bureau du terminal.
- Aucune primitive nouvelle : `Job` et les tubes suffisent. Le plafond `#serviceMethods` passe de 760 à 761 (`DisplaySession class >> open:`, qui lit `Fs` et `Smalltalk` pour trouver l'assistant).

Mesures, réelles, GTK 4.22 sur Wayland (XWayland), fenêtre de 1280 × 763 :

| Opération | Temps |
|---|---|
| aller-retour `sync` | 2,6 ms |
| un caractère (9 × 15) envoyé et affiché | 2,9 ms |
| une ligne de texte (1280 × 18) | 3,1 ms |
| défilement d'une ligne (`scroll` + une bande) | 2,0 ms |
| écran entier envoyé et affiché | 22 ms |

La latence d'une touche à l'écran est donc dominée par l'aller-retour, bien sous une image à 60 Hz. L'écran entier n'est envoyé qu'à l'ouverture et au redimensionnement.

Tests :

- `tests/sunit/display.st`, 9 tests contre le simulateur : taille, dommages et défilement au même checksum que la `Form`, découpage en bandes, traduction des touches, de la souris et des autres événements, presse-papiers sans écran.
- `ffi/tests/display.st`, 5 tests contre le vrai assistant en `--headless` : mêmes checksums que la `Form` après dommages et défilements, grand dommage, événements renvoyés, messages mal formés ignorés.
- `ffi/tests/display-gtk.st` (avec `FFI_GTK=1`) : une vraie fenêtre GTK, checksum, et les mesures au Transcript.
- `ffi/test.sh` lance les deux ; le job CI `ffi` les passe sous `xvfb-run`.

Le premier essai réel a trouvé deux défauts, que le simulateur ne pouvait pas voir :

- le défilement de l'assistant laissait le contenu sortir du rectangle, contrairement à la `Form` ;
- l'assertion de Cairo sur la surface gardée.

Sur la machine de mesure, le compositeur cessait d'envoyer des images aux fenêtres après les premières : un programme GTK 4 minimal en Python ne redessine pas plus, probablement un écran verrouillé ou une fenêtre cachée. Le contenu de l'image est vérifié par checksum ; le rendu à l'écran reste à voir à l'œil.

## Étape 6 : thème Monolithe, le bureau peint en pixels

Le plan prévoyait que chaque widget délègue son dessin à un *look*. La transition retenue est plus simple et garde tout le code d'aujourd'hui : les vues dessinent toujours sur l'écran de cellules (`Screen`, `Canvas`), et c'est **l'écran de cellules qui est peint en pixels**. Le bureau entier et toutes ses applications s'ouvrent donc tout de suite dans la fenêtre native ; `tests/tui.rs` passe à l'identique (69 tests). Le dessin des widgets en pixels (onglets, reliefs, barres de défilement) vient à l'étape 7, par-dessus leurs rectangles de cellules.

`st/kernel/91-theme.st` :

- **`UiSettings`** : variante (`platine`, `nuit`, `gem`), fond du bureau (`gris`, `vert`, `ardoise`), côté du défilement, mode des menus, échelle (1 à 4, valeurs proposées), taille du code (8 à 48 px).
  - Gardés dans `~/.st/ui-settings`, en texte « clé valeur ». Le plan disait `~/.st/ui.st`, mais ces réglages ne sont pas du Smalltalk et ne sont jamais évalués.
  - Lus comme un texte non fiable : au plus 64 Ko et 256 lignes ; une ligne inconnue ou une valeur invalide est ignorée. Les modificateurs refusent une valeur invalide (`UiSettingsError`).
- **`Platform>>readPreference:` / `writePreference:with:`** : les fichiers de préférences de `~/.st` (`/.st` dans la page web). `I18n` passe aussi par eux. Plafond `#serviceMethods` de 761 à 765 : ces deux méthodes, plus `UiSettings load` et `save`.
- **`MonolitheTheme`** : les jetons de `theme.css` pour les trois variantes et les fonds du bureau.
  - Métrique et tailles de police en pixels CSS, mises à l'échelle (`px:`, `metric:`, `font:`) : échelle des réglages × échelle de l'écran (annoncée par l'assistant).
  - Couleurs des attributs de cellule (`cellColors:`) :
    - palette ANSI lisible sur le papier de la variante ;
    - fonds des barres et des sélections pris aux gris de NeXT et à l'inversion du GEM ;
    - une encre trop proche de son papier (blanc vif pensé pour un terminal sombre) devient noire ou blanche ;
    - en 1 bit, tout est noir ou blanc.
- **`BoxGlyphs`** : filets (U+2500-U+257F : fins, gras, doubles, coins arrondis tracés droits) et pavés (U+2580-U+2595) dessinés dans la cellule. Ils se raccordent d'une cellule à l'autre quelle que soit la police.
- **`CellPainter`** : peint un `Screen` dans une `Form`, les cellules changées seulement.
  - La différence avec l'image précédente est faite par la primitive du rendu (`Screen>>render`). Ses déplacements `ESC[y;xH` donnent les plages changées (`spansIn:`, avec `indexOfSubstring:startingAt:`) : aucune primitive nouvelle.
  - Une plage se reconnaît à ses cellules (copie d'un bloc du tableau). Une plage déjà vue est reposée de son cache en une copie par rangée de pixels. Le cache pèse au plus 4 images de l'écran (2 Mo au moins), puis repart de rien.
  - Sinon la plage se fait suite par suite de même attribut : fond, texte par les glyphes de la police, ou cellule par cellule pour les filets, les caractères larges (deux cellules) et ce qui sort du latin.
  - Curseur : barre de deux pixels à l'échelle ; la cellule qu'il quitte est repeinte.

`st/kernel/93-desktop.st` et `93-desktopnative.st` :

- **`TerminalDevice`** : les appels du bureau au terminal d'avant (taille, entrée, réveil, image), réunis dans un objet. `Desktop` passe par `self device`.
- **`NativeCellDevice`** : la fenêtre native.
  - Taille en cellules d'après la taille en pixels.
  - Les touches passent telles quelles ; la souris est convertie en cellules, et un mouvement qui reste dans la même cellule est ignoré.
  - Un changement de taille réveille le bureau (`Key signal`) ; la fermeture de la fenêtre finit l'entrée.
  - Un processus au-dessus du compositeur lit les événements, pour que la saisie n'attende pas une application occupée.
  - Les glyphes du code sont rastérisés d'avance, sous les calculs (priorité 3).
- `Desktop openNative` : lancé par `st --gui=native` et `:gui native`. Le réveil du compositeur depuis une application (`wakeCompositor`) passe par la file du périphérique natif, sans autorité.

Captures (assistant simulé, 110 × 34 cellules, code à 13 px) : `design/ihm-native/captures/etape6-platine.png`, `etape6-nuit.png`, `etape6-gem.png`.

Mesures (temps réel, 100 × 32 cellules, code à 12 px, cellule de 7 × 17) :

| Opération | Temps |
|---|---|
| premier dessin, glyphes à rastériser | ≈ 0,9 s |
| écran entier redessiné, rangées connues | ≈ 17 ms |
| écran entier, rangées nouvelles | ≈ 58 ms |
| rendu et lecture des plages changées (écran entier) | 0,7 + 5,6 ms |
| rien de changé | 0,1 ms |

Avant le cache des plages, le redessin de l'écran entier coûtait 144 ms. Le parcours des suites cellule par cellule (≈ 4 µs par cellule) et la construction du texte de chaque suite dominaient. Banc `bench/cells` (un tour = écran entier plus une rangée changée) : 151 millions d'instructions au départ, 47 millions ensuite.

Tests : `tests/sunit/theme.st`, 34 tests.

- Réglages : défauts, aller-retour, lignes invalides ignorées, bornes, fichier.
- Jetons des variantes, 1 bit, fonds, échelles.
- Couleurs des attributs, y compris en 1 bit et en 256 couleurs.
- Peintre :
  - première image entière, cellules changées seulement ;
  - texte au pixel près de la police ;
  - filets raccordés, pavés, caractères larges ;
  - curseur, couleurs du thème, changement de taille ;
  - redessin depuis le cache identique, budget du cache.
- Périphérique : taille, touches, souris en cellules, mouvements groupés, changement de taille, fermeture, réveil, image de l'assistant au même checksum.
- Le bureau entier lancé dans la fenêtre simulée, puis fermé par Ctrl-Q.

Restes :

- en GEM 1 bit, le texte est encore lissé (gris) : les glyphes en 1 bit viendront avec les widgets natifs ;
- le cache des glyphes n'est pas gardé d'un lancement à l'autre (0,9 s au premier dessin) ;
- les réglages ne se changent pas encore depuis le bureau.

## Étape 7 : composants dessinés en pixels (décorations)

Les composants restent des vues en cellules. Chacun **note une décoration** sur son canevas : `Canvas>>decorate: genre rect: r data: d`.

- Au terminal, l'écran ne garde aucune décoration : `Screen` a une case de plus, `decorations`, ajoutée en dernier car le runtime lit les autres à place fixe. Elle reste à nil, donc rien n'est noté et rien ne coûte. `tests/tui.rs` passe à l'identique.
- L'écran du bureau natif et les tampons de ses fenêtres les collectent (`collectDecorations`).
- Une décoration est `{genre. rectangle. clip. données}`, en cellules.
  - Un remplissage (`fill:code:attr:`) ou une composition (`blit:x:y:clip:`, tampon de fenêtre) qui la touche l'efface comme ses cellules. Sinon elle serait dessinée par-dessus la fenêtre qui la recouvre.
  - La composition emporte les décorations du tampon, décalées et coupées.
  - La méthode à primitive devient `Screen>>primBlit:x:y:clip:` ; elle est déclarée dans `84-typesprims.st`.

`CellPainter` repeint les cellules des décorations apparues, changées ou disparues. Il dessine ensuite, opaques, les décorations qui touchent ce qui a été repeint.

`st/kernel/91-widgetlook.st`, **`PixelLook`** (look Monolithe) :

- **bouton** : cadre noir et face grise en relief de NeXT. Le bouton par défaut (`#default`, `#primary`) a un second cadre ; le focus, un filet jaune dans la face ; un bouton inactif a un libellé éteint. Le libellé est centré en TeX Gyre Heros (voix de l'interface) ;
- **case** du GEM : carré cerné, croix lissée quand elle est cochée, cadre jaune au focus ;
- **interrupteur** : piste cernée (jaune en marche), curseur en relief à gauche ou à droite ;
- **radio en losange** : losange cerné, losange plein quand il est choisi ;
- **progression** : piste en creux, part faite en jaune bordée de noir ; sans total, un bloc qui avance.
- En GEM 1 bit, les contours sont rastérisés au seuil : rien que du noir et du blanc.

Widgets qui notent leur décoration (`92-wparts.st`) : `Button`, `Checkbox`, `Switch`, `RadioSet` (une par option), `ProgressBar`. La galerie des composants les montre dans le bureau natif : captures `design/ihm-native/captures/etape7-*.png`.

Tests : `tests/sunit/widgetlook.st`, 12 tests.

- Rien n'est noté au terminal.
- Translation et clip par le canevas ; effacement par un remplissage qui touche, pas par un remplissage à côté ; remplacement au même endroit ; transfert par la composition.
- Décorations et états notés par chaque widget.
- Face et libellé du bouton ; chaque état visible (focus, inactif, par défaut, coché, choisi, marche, progression, bloc qui avance).
- Noir et blanc seuls en 1 bit.
- Retour aux cellules quand une décoration disparaît ; décoration redessinée après un repeint des cellules.
- Une empreinte de toutes les décorations, dans tous les états et les trois variantes : à reprendre si le look change exprès.

Le reste du plan de l'étape va avec le bureau natif (étape 8), car il touche les fenêtres :

- barres de défilement (dessinées aujourd'hui en caractères par les listes et les textes) ;
- onglets, menus déroulants, dialogues ;
- sélection jaune pâle du texte ;
- souris au pixel près.

La bordure de la fenêtre active (ANSI 14, cyan au terminal) prend l'encre du thème (noir en Platine, blanc cassé en Nuit).

## Étape 8 : le bureau natif

Le bureau et ses fenêtres notent des **décorations**, comme les composants de l'étape 7. Le peintre les dessine en pixels ; au terminal, rien ne change (`tests/tui.rs` passe à l'identique). Fichier : `st/kernel/93-desktopmonolithe.st`.

- **Fenêtres** (`Window>>decorateFrameOn:title:`) :
  - titre : onglet jaune de BeOS (gris quand la fenêtre est inactive) et rayures de la fenêtre active ;
  - cases du GEM : la fermeture, toujours à la place du `×` des cellules, et le plein écran (`isZoomX:y:`, seulement à l'écran natif) ;
  - côtés cernés et barre de redimensionnement de NeXT, coupée près des coins ;
  - une application qui ne répond pas garde son titre dans l'onglet.
- **Barre des menus** du GEM (`#menubar`) : logo, application en gras, menus, fenêtres (l'active inversée), mode à droite.
- **Menus** (`PopupMenu`) : panneau de NeXT, raccourci séparé à droite (« Zoom (F3) » devient « Zoom … F3 »), triangle des sous-menus, flèches de défilement.
- **Menus verticaux** (réglage `menus vertical`) : la barre ne montre plus les menus. F9 ou un clic sur le nom de l'application ouvre un menu vertical, avec un sous-menu par menu de l'application. Avec `both`, on a les deux.
- **Menus détachés** : à l'écran natif, chaque menu d'application finit par « » Détacher ». L'initiale « » » ne cache aucune entrée : une entrée de menu se choisit par sa première lettre. L'entrée ouvre une fenêtre `TornMenu`, qui relit les entrées à chaque dessin pour suivre l'état des actions.
- **Dock** : la barre du bas, à l'écran natif. Il montre la tuile du lanceur, puis une tuile par fenêtre, avec une icône d'après le nom de l'application. Le message s'affiche à droite des tuiles. Un clic ramène la fenêtre ; un clic droit propose plein écran ou fermer.
- **Icônes du bureau** (`DeskIcon`, mode flottant hors zoom) : Shell, Workspace, Classes, Objets, Conteneurs, Corbeille.
  - Elles sont dessinées sur le fond du bureau, entre le fond et les fenêtres.
  - Un clic ouvre l'application ; la corbeille dit qu'elle est vide.
  - Glisser déplace l'icône. Sur la grille (réglage `icons grid`), elle se pose sur la case libre la plus proche ; en mode libre, là où on la lâche.
  - Clic droit sur le bureau : « Aligner les icônes », « Préférences… ».
- **Fond du bureau** : à l'écran natif, l'attribut du fond est le fond 8, que le thème peint en `deskA` (`Desktop>>deskAttr`).
- **Barres de défilement** (`ScrollView`) : rainure tramée et ascenseur en relief avec sa prise.
  - Le côté vient de `Theme current scrollSide` (réglage `scrollSide`), et le contenu laisse la colonne libre.
  - Un clic ou un glisser sur la barre amène le contenu à cet endroit.
  - Le point de la barre n'est plus pris par l'enfant décalé (`viewAtX:y:`).
- **Préférences** (`PreferencesTool`, inscrite au lanceur) : une liste de choix par réglage.
  - Chaque choix s'applique tout de suite (`Desktop>>applyUiSettings:`) : `NativeCellDevice>>useSettings:` refait le thème et le peintre, recalcule la grille pour la taille de la fenêtre et réveille le bureau.
  - **Enregistrer** écrit `~/.st/ui-settings` ; **Défauts** revient aux défauts.
  - Nouveau réglage `icons` (`grid` / `free`).

Ce qui a changé dans le mécanisme :

- **Recouvrement** : un remplissage ou une composition qui recouvre une partie d'une décoration la **coupe** (`Rect>>without:`, au plus quatre morceaux qui gardent le même rectangle de dessin) au lieu de l'effacer. Une fenêtre posée sur une autre laisse voir le reste de sa barre de titre.
- **Peintre** : une décoration inchangée n'est redessinée que là où ses cellules ont été repeintes, morceau par morceau. Une décoration nouvelle ou changée l'est en entier.
- **Curseur** : il est dessiné avant les décorations ; un menu ouvert sur une saisie le cache.

Captures : `design/ihm-native/captures/etape8-{platine,nuit,gem,menu}.png`.

Tests : `tests/sunit/monolithe.st`, 18 tests.

- Rectangles moins un rectangle ; recouvrement partiel.
- Bureau au terminal inchangé.
- Barres, Dock et icônes ; cadre et case plein écran.
- Grille et pose sur la case libre ; icônes libres et « Aligner » ; clic sur une icône.
- Dock ; menus verticaux et « Détacher » ; menu détaché.
- Préférences appliquées ; taille du code et grille.
- Barre de défilement à droite, à gauche et au clic ; décoration d'un menu.
- Empreinte des décorations du bureau dans les trois variantes.

Les tests de l'étape 7 suivent la nouvelle règle : coupe au lieu d'effacement. `tests/stl/69-tools.txt` a une application de plus.

Banc `cells` : inchangé (47 387 784 instructions par unité, contre 47 374 852).

Laissé pour plus tard :

- l'onglet déplaçable le long du titre et l'empilement des onglets (« Empiler ») ;
- les fenêtres réduites dans le Dock, pastilles et badges ;
- les ombres dures, qui tomberaient hors des cellules de la fenêtre ;
- les dialogues attachés à leur fenêtre ;
- la trame du bureau en GEM 1 bit (le cache des rangées de cellules ne connaît pas leur position) ;
- la place des icônes gardée d'une session à l'autre.

## Étape 9 : applications dans leur VM, coût des décorations

**Fenêtres distantes** (`93-remoteapp.st`). La VM d'une application envoie déjà les rangées de cellules modifiées. Elle envoie maintenant aussi ses **décorations**, et l'hôte les peint comme celles d'une fenêtre locale. Le plan prévoyait autre chose : une `Form` dessinée dans l'enfant et des dommages en pixels. Ce chemin-ci n'a pas d'image à transporter et garde le thème et l'échelle de l'hôte.

- `start` porte deux valeurs de plus : « décorer ? » (l'écran de l'hôte est natif) et le côté des barres de défilement. Un hôte au terminal ne reçoit rien de plus.
- `rows` porte un septième argument : nil si les décorations n'ont pas changé depuis le dernier envoi, sinon la liste, avec les rectangles en tableaux pour le Wire (`PixelLook class>>encode:`).
- L'hôte vérifie la liste (`PixelLook class>>decode:in:`, `isValid:data:`), puisqu'elle vient d'une autre VM :
  - seulement les genres qu'une fenêtre note (pas la barre des menus, le Dock ni les icônes du bureau) ;
  - des données de la forme attendue, avec des chaînes, des nombres et des listes bornés ;
  - des rectangles dans le tampon, au plus 4096.

  Une liste mal formée est ignorée en entier ; le peintre de l'hôte ne reçoit jamais une donnée qu'il ne sait pas dessiner.
- La case plein écran d'une fenêtre distante marche à l'hôte (`isZoomX:y:` : tampon décoré).

**Outils existants** : ce sont des vues en cellules et des composants qui notent leurs décorations, ils passent en natif sans changement. Le navigateur de classes est déjà en colonnes (catégories, classes, côtés, sélecteurs, source dessous) : rien à refaire.

**Coût** : nouveau banc `bench/decorations.st`. Un tour repeint un bureau de 100 × 32 cellules et ses décorations (barre des menus, Dock, six icônes, cadre, six boutons, quatre cases, barre de défilement), puis un bouton qui change d'état, puis un caractère. Trois corrections :

- **Une décoration inchangée** est redessinée une seule fois, sur l'englobant des parties repeintes, et non une fois par rangée : un côté de fenêtre de 24 rangées était dessiné 24 fois à chaque repeint complet.
- **Images gardées** (`PixelLook>>imageOf:width:height:data:paper:`, cache `#decorations` de 128 images) : une décoration est dessinée une fois pour un thème, un genre, une taille, des données et un fond. La redessiner n'est plus qu'une copie. Les petites marques (croix, losange, cases du GEM) le sont aussi (cache `#looks`).
- **Rien au terminal** : les vues ne calculent les données d'une décoration que si l'écran les note (`Canvas>>isDecorating`). Le banc `desktop` était à +6 % sans cela ; il est à +2 %, sous le seuil.

Mesures en temps réel (100 × 32, Platine), après la première image (glyphes et icônes rastérisés) :

| Cas | Avant | Après |
|---|---|---|
| Repeint complet avec les décorations | 110 à 160 ms | ≈ 60 ms (le coût des cellules seules) |
| Un bouton qui change | 8 ms | 6 ms |
| Un caractère | 5 à 14 ms | 5 à 14 ms |

Banc `decorations` : 340 220 489 instructions par unité, ajouté à `bench/baseline.txt` ; la première image compte pour beaucoup.

`gcpause` (+3,8 %) : une collecte complète recopie tout le tas vivant, qui grandit avec le noyau (étapes 7 à 9). Sa référence est mise à jour à la main (5 401 → 5 604), sans `--update` : celui-ci aurait aussi changé `compile` et `stcompile`, qui ne relèvent pas de ce travail.

Corrections de l'étape 8 :

- `tests/stl/69-browser-nav` échouait : la recherche `/x // 2` trouvait `px // 2` dans le look, et les implémenteurs de `x` comptaient `DeskIcon>>x`. Les expressions sont réécrites, et `DeskIcon` a `column` et `row`.
- `93-menubar` et `99-appvat-probe` voient l'application Préférences, qui lit `~/.st/ui-settings`.
- Le harnais ne montre que le premier programme en échec : il faut relancer tous les programmes après une correction, pas seulement celui-là.

Tests :

- `tests/sunit/remoteapp.st` : une vraie VM enfant, dont les boutons, la case et le cadre arrivent à l'hôte, sont composés avec la fenêtre et passent sur l'écran du bureau.
- `tests/sunit/monolithe.st` : aller-retour encode/décode ; huit listes mal formées refusées.

## Étape 10 : la page web

**But** : le bureau natif dans la page, rendu par la même VM (WASM) et le même code Smalltalk, donc les mêmes pixels.

**Transport** : `DisplaySession class >> open:` demande son transport à la plateforme (`Platform current displayTransport:`), au lieu de chercher l'assistant lui-même.

- `NativePlatform` lance `ffi/st-display`, comme avant.
- `WebPlatform` ouvre une socket vers l'adresse réservée `st-display:0`. `web/www/net.js` la reconnaît à la connexion et ne l'envoie pas au relais : les octets écrits vont à la page par le Worker (`{display: {id, data}}`), et ce que la page renvoie arrive comme des données de la socket (`web_net_event`).

Pas de primitive ni d'op `Sys` nouvelle : la socket de la page (`WebNet`) sert telle quelle, avec ses trames `Framing`.

**La page** : `web/www/display.js` refait en JavaScript ce que fait l'assistant.

- Wire de base, trames, image gardée en B G R x avec la même empreinte FNV-1a, dommages, défilement.
- `putImageData` du rectangle englobant à `#present`.
- Événements : touches (noms de GTK d'après `KeyboardEvent.key`), souris en pixels de l'écran (`devicePixelRatio` arrondi), molette en crans, focus, taille.
- Collage du navigateur : nouvel événement `{#paste. texte}`, que `NativeCellDevice` change en collage du terminal (`Key pasteStart` … `pasteEnd`, 1 Mo au plus).
- `index.html` cache le terminal pendant que le canvas est ouvert, et le rend à la fermeture (Ctrl-Q).
- `?gui=native` fait taper `:gui native` par le Worker après le démarrage. Les octets passent toujours de façon asynchrone : jamais un appel de la VM depuis un import de la VM.

**Tas** : l'image de l'écran du peintre est un objet du tas : 1280 × 800 pixels font 4 Mo. Avec le tas de 16 Mo de la page, l'ouverture échouait (« cannot instantiate with this size »). La page prend donc 64 Mo pour `?gui=native` ; `?heap=N` choisit. Les conteneurs gardent 16 Mo.

**Mesures** : sans le JIT des méthodes (coupé dans la page), la première image du bureau prend ≈ 10 s sous Node pour 1280 × 800 pixels, et ≈ 5 s dans Chromium sans tête pour 1100 × 700 : glyphes et icônes rastérisés, décorations. Ensuite, seul ce qui change est repeint.

**Tests** :

- `wasm/display-smoke.mjs` (CI, job `wasm`) : la VM de la page et `display.js` sur un canvas simulé.
  - Taille annoncée (160 × 100 CSS à l'échelle 2 → 320 × 200 2).
  - Dommages et défilement : l'empreinte de la page égale celle que la VM calcule sur la même `Form`.
  - Touche, flèche, clic, molette traduits par `DisplaySession`, collage, fermeture.
  - Le bureau natif entier, peint puis fermé par Ctrl-Q depuis le canvas.
  - `DISPLAY_CAPTURE=f.ppm` écrit l'image.
- `tests/sunit/theme.st` : collage de la page (`testPasteFromThePage`), transport des deux plateformes.
- Vérifié aussi dans Chromium sans tête, par le protocole DevTools : bureau peint dans le canvas, Ctrl-Q rend le terminal (`design/ihm-native/captures/etape10-page.png`).

Cliquet `#serviceMethods` 765 → 767 : les deux `displayTransport:`.

## Étape 11 : documentation et règles

- Guide `docs/ihm-native.md`. Il couvre :
  - l'ouverture (binaire, page, code) et l'assistant ;
  - les réglages de `ui-settings` et l'application Préférences ;
  - le fonctionnement : cellules, décorations, pas de transparence, VM enfants, protocole de l'écran et son transport par plateforme ;
  - comment écrire une décoration ou une icône ;
  - les bancs et les tests.
- `AGENTS.md` :
  - une ligne du tableau « Où trouver quoi » et le guide dans la liste ;
  - les règles des décorations : notées seulement sous `isDecorating`, genre déclaré et vérifié dans `PixelLook`, pas de transparence ni de primitive de rendu, empreintes plutôt que captures ;
  - les polices et les décorations d'une VM enfant parmi les octets non fiables ;
  - le piège du harnais, qui ne signale que le premier programme en échec ;
  - la commande et le tas de l'écran de la page.
- Bancs : ils ont été ajoutés au fil des étapes, rien de nouveau ici. La CI les compare à `bench/baseline.txt` :
  - `pixels` (étape 1), `raster` (2), `fonts` (3), `icons` (4) ;
  - `cells` (6) ;
  - `decorations` (9).

Bilan du plan (étapes 0 à 11) : le même bureau, les mêmes applications et les mêmes vues, en cellules au terminal et en pixels au thème Monolithe, dans une fenêtre GTK 4 ou dans la page. Le rendu est entièrement en Smalltalk ; aucune primitive de rendu n'a été ajoutée.

Restes connus :
- la barre de défilement dessinée à la main par le shell (blocs dépliés) ;
- un changement de `scrollSide` pendant qu'une application tourne dans sa VM ;
- la première image dans la page, lente sans le JIT des méthodes.

## Après le plan : les trois restes

### Barre de défilement des blocs du shell

Un bloc déplié plus long que sa place défile seul, avec une barre dessinée à la main en caractères (`│` et un pouce inversé).

- **En natif** : la barre est la décoration `#scroll` de `ScrollView` (`{position. taille}` en rangées), notée une seule fois, à la première rangée visible de la barre. Au terminal, le dessin est inchangé.
- **Côté** : la barre suit le réglage `scrollSide` du thème. À gauche, elle prend la colonne 0, laissée libre par le corps du bloc, qui commence à la colonne 2.
- **Souris** : un clic ou un glissé sur la barre fait défiler le corps jusqu'au point touché, comme `ScrollView`. Relâcher le bouton sur la barre ne déclenche pas de clic sur la ligne.
- **Test** : `tests/stl/80-shell-blocks.st` vérifie la décoration (colonne, hauteur), le clic en bas (fin du corps), le relâchement et le clic en haut (début du corps).

### Côté des barres de défilement d'une application dans sa VM

L'enfant recevait `scrollSide` une seule fois, au démarrage (`start`). Si l'utilisateur changeait le réglage dans Préférences, l'application qui tournait dans sa VM gardait l'ancien côté.

- `Desktop>>applyUiSettings:` prévient chaque application (`Application>>uiSettingsChanged:`). Le point d'accroche ne fait rien pour une application de l'hôte, qui dessine déjà avec le thème courant.
- `RemoteApplication` envoie à l'enfant la notification `settings` : `{scrollSide}`, comptée comme les autres événements, avec le numéro 0 (sans fenêtre).
- `RemoteAppServer>>applySettings:` change le thème de l'enfant, invalide et redispose ses fenêtres. Leurs rangées et décorations repartent vers l'hôte. Une valeur inconnue est ignorée.
- **Test** : `tests/sunit/remoteapp.st`, `RemoteScrollSideTest`. Une vraie VM enfant (`RemoteScrollApp`, une liste de 40 lignes) : la barre passe à gauche puis revient à droite, et un côté inconnu ne change rien. Avec 80 lignes, la première image de l'enfant dépassait les 10 s (virtuelles) d'attente du test.

### Première image du bureau natif dans la page

**Mesure** : sous Node, on ouvre le bureau natif trois fois de suite dans la VM de la page. La première image prend 10,0 s, les suivantes 0,99 s et 0,85 s. Les caches du rendu (glyphes, icônes, décorations) font 90 % du coût, parce que la page n'a pas de JIT des méthodes.

**Préchauffage dans l'image** :

- Le dernier fichier du noyau, `99-zzwarmup.st`, appelle `Platform current warmUpImage` juste avant que l'image soit écrite.
- `NativePlatform` ne fait rien : le binaire a son JIT, et son image sert aussi au terminal.
- `WebPlatform` appelle `NativeCellDevice prewarmScales: #(1 2)` : un bureau natif rendu une fois sur l'écran simulé, à chaque échelle, sur une grille de 40 × 22 cellules. L'image de l'écran est dans le tas, et les décorations de taille fixe servent à toute taille de fenêtre.

**Tas** :

- Les caches ajoutent ≈ 3 Mo au noyau vivant, qui passe de ≈ 13 à ≈ 16 Mo. Il ne tient plus dans 16 Mo.
- L'image de la page est écrite dans un tas de 32 Mo : une image ne se reprend pas dans un tas plus petit que celui où elle a été écrite ; sinon, le noyau est rechargé depuis ses sources, en ≈ 22 s.
- La page prend 32 Mo par défaut, et 64 Mo pour `?gui=native`. Le Worker en prend au moins 32.
- Les conteneurs prennent le tas de la page. C'était un défaut de l'étape 10 : avec `?gui=native`, un conteneur de 16 Mo ne pouvait pas reprendre l'instantané d'une VM de 64 Mo (« instantané d'une mémoire plus grande »).
- Coût mémoire sous Node, pour un processus avec une VM : ≈ 440 Mo à 16 Mo de tas, ≈ 560 Mo à 32, ≈ 800 Mo à 64.

**Résultat** :

| | Avant | Après |
|---|---|---|
| Première image, Node, 1280 × 800 | 10,0 s | 0,9 s |
| Chromium, du clic sur Démarrer au bureau peint (`?gui=native`) | ≈ 12 s | ≈ 2 s |
| Démarrage de la page | 0,9 s | 0,7 s |
| Image compressée | 5,6 Mo | 6,4 Mo |
| Construction de l'image | 7 s | 23 s |

Tests sous Node : `web-smoke`, `worker-smoke` et `display-smoke` passent avec le tas de la page (32 Mo, et 64 Mo pour l'écran). Le binaire `st` et les harnais ne changent pas : ils tournent sur `NativePlatform`.

### Rastérisation plus rapide, pixels identiques (2026-12-11)

**Mesure** : on vide les caches du rendu, puis on mesure à froid dans la VM de la page, sous Node, à l'échelle 2.

| Étape | Temps |
|---|---|
| Faces des polices | 0,2 s, 1,3 Mo vivants |
| 95 glyphes ASCII des deux polices de code | 6,0 s |
| 95 glyphes de la police sans empattement | 3,3 s |
| Reste du bureau | 5,7 s, dont ≈ 4,2 s pour les 8 icônes du bureau |

Caches remplis, en octets vivants : faces 1 290 000, décorations 486 000, glyphes 465 000, lignes 108 000, icônes 106 000, rangées 66 000.

Profiler ce rendu demande une précaution : quand le profileur compte les appels, il coupe les chemins rapides (`special-fast!` : `at:`, `size`…). Ces envois apparaissent alors comme de vrais appels et faussent les proportions. Les décisions viennent donc de mesures de temps étape par étape.

**Changements** (aucun pixel ne change : empreintes des suites et de `display-smoke` identiques) :

- **`Rasterizer class>>coverageOf:…`, boucle finale** : la plupart des cases sont à 0, car seules les cellules des bords reçoivent une part. La somme et l'alpha ne sont recalculés que sur une case non nulle, avec des contrôles en ligne au lieu d'un `abs` et d'un `min:` envoyés à chaque pixel. Un pixel à 0 n'est pas écrit, puisque le `ByteArray` est neuf.
- **Plages de `Coverage>>runs`** : elles sont calculées au même passage (`setRuns:`) au lieu d'être tirées des alphas au premier dessin. Test `testRunsFromTheRasterizerMatchTheAlphas`, sur des formes, des trous, le pair-impair, des formes coupées et des glyphes.
- **`FontFace>>pathOf:…`** : l'échelle d'une police est une fraction (taille / unités par em), et chaque coordonnée passait par l'arithmétique des fractions, avec un pgcd à chaque opération. `Path` ne garde que `asFloat` de chaque coordonnée. Pour une coordonnée entière, on calcule donc directement `(ox × d + c × n) asFloat / d asFloat` : c'est le même flottant que la fraction réduite convertie, car la division flottante est correctement arrondie et la fraction est la même.

**Bancs** :

| Banc | Gain |
|---|---|
| `icons` | −31 % |
| `fonts` | −30 % |
| `decorations` | −16 % |
| `raster` | −11 % |
| `cells` | −7 % |

Références mises à jour pour ces cinq bancs seulement.

**Page** : le bureau entier à froid passe de 5,7 à 3,9 s, une fois les glyphes ASCII en cache. Les glyphes eux-mêmes restent lents : ≈ 25 ms chacun, dont ≈ 1,3 s pour le parcours des segments et ≈ 0,6 s pour la boucle finale sur 95 glyphes. Dans la page, une boucle Smalltalk vide de 114 000 tours prend déjà 0,6 s, parce que le code est interprété deux fois : le Smalltalk par le runtime Lisp, et le Lisp par la VM WASM. L'image préchauffée reste donc utile.

**Essai, non retenu ici : le JIT des méthodes dans la page**, qui est coupé (`stjit` = 1). Avec le seuil par défaut (10 000 appels), le rendu à froid gagne 25 à 30 % : bureau 3,9 → 2,9 s, glyphes de code 5,9 → 4,1 s, boucle vide 0,58 → 0,15 s. Mais l'image n'est plus écrite à la construction : la cause reste à chercher. Il faudrait l'activer seulement après la reprise de l'image, et suivre la mémoire de code ajoutée.

### Écran natif sous macOS sans GTK : assistant Cocoa (2026-12-11)

**Pourquoi** : sous macOS, l'assistant GTK demandait d'installer GTK 4. Il ne se chargeait même pas, puisqu'il cherchait `libgtk-4.so.1`, un nom de Linux. La VM, elle, ne connaît pas GTK : elle lance `st-display` et lui parle par le protocole Wire.

**Séparation** : le protocole, l'image de l'écran, les dommages, le défilement, l'empreinte et `--headless` passent dans `ffi/display-core.c`. Le dorsal y ajoute une fenêtre par cinq fonctions : `backend_open`, `backend_title`, `backend_present`, `backend_clipboard_set` et `backend_clipboard_get`. Il remonte les événements par `display_send_*`. `st-display.c` devient le dorsal GTK, et son comportement ne change pas : tests `--headless` et vraie fenêtre GTK passés.

**Dorsal Cocoa** (`ffi/st-display-mac.m`) :

- **Fenêtre et dessin** : une `NSWindow` et une vue qui dessine l'image par CoreGraphics. Le format B G R x correspond directement à `kCGBitmapByteOrder32Little | kCGImageAlphaNoneSkipFirst`, sans conversion. Le dessin se fait sans lissage, à l'échelle Retina (`backingScaleFactor`).
- **Lecture des messages** : l'entrée standard est lue par un `dispatch_source` sur la file principale, servie par la boucle d'AppKit.
- **Touches** : les touches spéciales portent leurs noms GDK (codes virtuels Apple → `Return`, `BackSpace`, `Left`, `Page_Up`, `F1`…), les autres leur point de code.
  - ⌘ arrive comme Ctrl ; `ST_DISPLAY_CMD=super` en fait une touche Super à part. ⌘ + touche passe par `performKeyEquivalent:` et arrive donc à la VM ; le menu Quitter n'a pas de raccourci, pour que ⌘Q soit le Ctrl-Q du bureau.
  - Avec ⌘ ou Ctrl, on envoie la touche ignorant les modificateurs, pas le caractère de contrôle.
  - Une touche ⌥ qui compose un caractère envoie ce caractère, sans Alt.
  - Les touches mortes sont ignorées : pas de méthode de saisie (`NSTextInputClient`), à faire si besoin.
- **Souris** : les boutons sont numérotés comme dans GTK (1 gauche, 2 milieu, 3 droit).
- **Molette et pavé tactile** : en crans × 100, 10 points de défilement précis valant un cran ; le reste est gardé pour l'événement suivant.
- **Le reste** : focus par la fenêtre clé, fermeture décidée par la VM, presse-papiers par `NSPasteboard`.

**Construction** : `ffi/Makefile` construit le dorsal Cocoa sous Darwin (`-fobjc-arc -framework Cocoa`), sous le nom `st-display`. `make st-display-gtk` force le dorsal GTK, qui cherche aussi `libgtk-4.1.dylib` de Homebrew.

**Tests** : `ffi/tests/display-gtk.st` devient `display-window.st`, puisque le test ne dépend pas du dorsal. `ffi/test.sh` gagne `FFI_DISPLAY_ONLY=1` (seulement `st-display` : sous macOS, `st-ffi` demanderait GLib) et `FFI_WINDOW=1`. Le nouveau job CI `ffi-macos` construit le dorsal Cocoa, vérifie le protocole en `--headless`, puis une vraie fenêtre dans la session graphique de l'exécuteur.

Le fichier `.m` n'a pas pu être compilé ici, faute d'en-têtes Cocoa sous Linux : c'est la CI macOS qui le compile et le vérifie. L'essai à l'écran sur un Mac reste à faire.

### Déplacement des fenêtres par bitblt (2026-12-11)

**Constat** : déplacer une fenêtre dans le bureau natif était lent. Un bitblt existait, `Form>>copy:rect:toX:y:`, mais le déplacement ne s'en servait pas.

À chaque pas, le bureau recompose ses cellules. Le peintre repeint alors toutes celles qui ont changé, c'est-à-dire presque toute la fenêtre pour un décalage d'une cellule. De plus, chaque cellule franchie produisait une image : les glissés n'étaient pas fusionnés, seuls les survols l'étaient. La fenêtre prenait donc du retard sur le pointeur.

Mesure en natif, avec JIT, sur un écran simulé de 1280 × 800 (182 × 47 cellules) et une fenêtre de texte de 70 × 30 cellules : composition 7 ms, peinture 49 ms, envoi 12 ms, soit ≈ 68 ms par pas et 1 883 cellules repeintes.

**Changements** :

- **Glissés fusionnés** : `Desktop>>dispatchPending:` ne traite que le dernier des mouvements déjà arrivés, survol ou glissé, pourvu qu'ils aient le même bouton et les mêmes modificateurs (`isMotion:`, `motion:continues:`).
- **Bitblt au déplacement** : `Desktop>>moved:from:` est appelé après le `relayout` d'un glissé de titre, en mode flottant, et seulement sur l'écran natif. On décale de (dx, dy) l'englobant des deux positions, à trois endroits :
  - dans la `Form` du peintre (`Form>>scroll:dx:dy:`) ;
  - dans l'image de l'écran, par le message `#scroll` que l'assistant GTK et `display.js` savaient déjà faire, sans renvoyer de pixels ;
  - dans le rendu précédent des cellules (`Screen>>scrollRendered:dx:dy:`, le tableau `old` lu par `screenRender`).
- **Ce qui reste repeint** : la comparaison suivante ne repeint que les cellules qui diffèrent (bande découverte, fenêtres qui se recouvrent).
  - Les décorations entièrement dans la partie déplacée sont décalées dans `lastDecorations`. Celles qui la coupent font repeindre leurs cellules aux deux places, puisque leurs pixels n'ont bougé qu'en partie.
  - Le curseur déplacé est effacé au rendu suivant.
- **Pourquoi c'est exact** : les pixels et le souvenir des cellules sont décalés ensemble, et la comparaison corrige tout le reste.
- **Grands sauts** : quand l'englobant dépasse deux fois la surface de la fenêtre, on repeint comme avant.

**Résultat**, même mesure :

| | Avant | Après |
|---|---|---|
| Cellules repeintes par pas | 1 883 | 31 |
| Peinture | 49 ms | 26 ms |
| Envoi | 12 ms | 3 ms |
| Total par pas | ≈ 68 ms | ≈ 36 ms |
| Instructions par pas (banc) | 105 millions | 36 millions |

Le reste est un coût fixe par image : composition, comparaison des décorations, plages, recomposition après `relayout`. C'est le même pour une seule touche frappée, et la prochaine piste si on veut aller plus loin.

**Banc** : `windowmove`, 60 pas en aller-retour sur un bureau de 150 × 40.

**Tests** (`tests/sunit/monolithe.st`) :

- `testWindowMoveByBitBltEqualsFullRepaint` : une fenêtre au-dessus d'une autre, puis celle de dessous, en pas de toutes les directions, curseur du texte visible. À chaque pas, l'image de l'assistant doit avoir la même empreinte que celle du peintre ; à la fin, l'image doit avoir la même empreinte qu'après un repeint complet ; et un pas d'une cellule doit repeindre moins du quart de la fenêtre. Sans le bitblt, ce test échoue.
- `testWindowMoveOnTheTerminalRepaints` : au terminal, rien n'est décalé.

Suites `smalltalk`, `tui` et `shell` passées ; `display-smoke` passé.

### Image du binaire préchauffée, démarrage plus rapide (2026-12-12)

**Constat** : au démarrage, le bureau natif était lent. Mesure sur un écran simulé de 1280 × 800, en natif avec JIT : première image 2,5 s caches vides, 0,5 s caches remplis ; et les glyphes du code, rastérisés d'avance en tâche de fond, 1,8 s de plus, qui ralentissaient la première image. L'image de la page emportait déjà ces caches, celle du binaire non (`NativePlatform>>warmUpImage [ ^self ]`).

**Ce qui est fait** :
- `Platform class>>warmUpBinaryImage` → `NativePlatform>>warmUpBinaryImage` : `NativeCellDevice prewarmScales: #(1 2)`, comme la page (glyphes du code, icônes, décorations, aux échelles 1 et 2).
- Il est appelé par le pilote du binaire (`st-cli-main!`, `st/90-boot.lisp`) juste avant d'écrire l'image, et seulement si une image sera écrite : nouvel entier de l'élément de démarrage 0 (`src/bin/st.rs`). `--no-image`, `--kernel` et les harnais des tests ne le paient pas : `warmUpImage`, appelé au chargement du noyau, reste vide en natif.

**Mesures** (même écran simulé) :

| | Avant | Après |
|---|---|---|
| Première image du bureau | 2 540 ms | 217 à 266 ms |
| Glyphes du code d'avance | 1 802 ms | 1 ms |
| Image sur disque | 25,3 Mo | 32,6 Mo |
| Construction de l'image (une fois par version) | ≈ 10 s | ≈ 8,7 s, dont ≈ 4,8 s de préchauffage (le reste a baissé de 10,3 à 3,9 s avec le changement de la VM ci-dessous) |
| Démarrage de `st` avec l'image | 0,30 s | 0,30 s |

**Bancs** : sur l'image préchauffée, les méthodes du rendu sont déjà traduites par le JIT des méthodes, et les bancs comptaient deux fois moins d'instructions (`raster` 3,9 M au lieu de 7,85 M par unité, `decorations` 146 M au lieu de 285 M). Ils dépendraient alors du préchauffage. `ST_NO_WARMUP=1` donne une image sans les caches, à part, puisque le réglage entre dans l'empreinte de l'image ; `bench/run.sh` le pose. Les bancs retrouvent leurs références.

Le démarrage lui-même passe de 0,94 s à 0,30 s par un autre changement, dans la VM : `Alloc` ne lit plus les pages neuves du tas qu'il réserve ([vm](vm.md)).

**Tests** : `tests/image.rs` (image écrite, relue, refaite), `tests/sunit/kernelunits.st`.

### Moins de travail par image (2026-12-12)

**Constat** : profil d'un déplacement de fenêtre (60 pas, natif, JIT). Plus de la moitié des instructions n'étaient pas du dessin :
- 27 % dans `Magnitude>>max:` et `min:` : de vrais envois pour comparer deux entiers, surtout depuis `Rect>>intersect:` et `setX:y:width:height:` ;
- ≈ 16 % dans `CellPainter>>paint:`, qui croisait chaque décoration avec chaque rectangle repeint (un par rangée), en allouant un `Rect` par intersection ;
- ≈ 4 % de comparaisons de tableaux : les décorations apparues ou disparues étaient cherchées par `includes:`, avec un coût quadratique ;
- 5 % dans `between:and:`, appelé par `OrderedCollection>>at:` et `at:put:`.

**Ce qui est fait** (sans primitive) :
- `Rect` : `setX:y:width:height:`, `intersect:` et `merge:` comparent en ligne (`ifTrue:`) ; `intersects:` répond sans construire le rectangle d'intersection.
- `CellPainter>>repaintedIn:spans:` : l'englobant de ce qui a été repeint sous une décoration se calcule en cellules, une recherche dans les plages par rangée de la décoration. Le curseur et les décorations changées, qui ne sont pas des rangées, sont croisés comme avant. L'englobant obtenu est le même, donc les pixels aussi.
- `CellPainter>>decorations:notIn:` : les décorations de l'image précédente sont rangées par rectangle ; le résultat est un `IdentitySet`. Une décoration de l'image courante est changée si elle y est, ce qui revient au même que l'ancien `includes:` par égalité.
- Le fond d'une décoration n'est cherché que si elle est dessinée.
- `OrderedCollection>>at:` et `at:put:` comparent les bornes en ligne.

**Mesures** :

| | Avant | Après |
|---|---|---|
| Pas de fenêtre, temps réel, JIT chaud (fenêtre 70 × 30 cellules, écran simulé 1280 × 800) | 36 ms | 22 ms |
| Même chose, premier tour de 60 pas | 43,5 ms | 32 ms |
| Banc `windowmove` (instructions par pas) | 66,1 M | 57,3 M |
| Banc `decorations` | 285 M | 264 M |
| Banc `cells` | 44,2 M | 42,2 M |
| Banc `ocollection` | 2 408 | 1 978 |

Une partie de ce qui reste se trouve dans les copies de lignes de `Form>>copy:rect:toX:y:`. Ce sont des instructions facturées : avec l'écran simulé, elles comptent aussi la copie qui serait faite par l'assistant. Le reste est réparti : plages du rendu (`spansIn:`), fusion des rectangles abîmés, composition du bureau.

Référence des bancs mise à jour (`bench/baseline.txt`, valeurs de `./bench/check.sh` sur cette branche). Le banc `gc` y était à +3,00 %, au seuil, mais il donne la même valeur sur le code de `master` : c'est un écart plus ancien, sans lien avec ce changement.

**Tests** : `tests/sunit/monolithe.st` (dont `testWindowMoveByBitBltEqualsFullRepaint` : même empreinte qu'un repeint complet à chaque pas), `theme.st`, `widgetlook.st`, `display.st`, `remoteapp.st`, `kernelunits.st`, `inventory.st`.

## Plein écran sans place pour l'image de l'écran (2026-12-15)

**Défaut** : en agrandissant le bureau natif en plein écran, il s'arrêtait sur `Error: cannot instantiate with this size` (`CellPainter>>paint:` → `Form width:height:color:` → `Class>>basicNew:`, puis trap 9). L'image de l'écran est un seul `ByteArray` de largeur × hauteur × 4 octets (≈ 8 Mo pour 1920 × 1080, ≈ 59 Mo pour 5120 × 2880). Un si gros objet demande un bloc d'un seul tenant dans l'ancien tas. Quand ce tas est à sa taille maximale et morcelé, les collectes du repli de l'allocation (`Smalltalk gc`, deux essais, puis la réserve de secours) ne rendent pas de bloc assez grand, car elles ne compactent pas. L'erreur arrivait dans la boucle du bureau et l'arrêtait. Il n'y a pas de fuite : 12 passages de 700 × 507 à 1920 × 1080 laissent le même vivant (≈ 23 Mo), mais le plus grand bloc libre descend de 120 à 53 Mo.

**Correction** (sans primitive nouvelle) :
- `CellPainter>>formColumns:rows:` lâche d'abord l'ancienne image, pour que son bloc serve à nouveau.
- Si l'allocation échoue, il fait un compactage (`Smalltalk compact`) puis un second essai.
- Si cela ne suffit pas, `paint:` rend nil. `NativeCellDevice>>present:` remet alors la grille d'avant et réveille le bureau (`Key signal`) : le bureau revient à sa taille, et le reste de la fenêtre reste vide jusqu'au prochain changement de taille. Avant, le bureau s'arrêtait.
- `CellPainter` répond à `columns` et `rows`.
- Cliquet `#serviceMethods` 774 → 775 (`formColumns:rows:` nomme `Smalltalk`).

**Test** : `NativeDesktopTest>>testResizeWithoutRoomKeepsTheGrid` (`tests/sunit/monolithe.st`). Le bureau passe à 9000 × 7000 pixels, soit une image d'≈ 250 Mo, au-delà du tas des harnais. Il revient à 70 × 24, puis suit un changement de taille qui tient. Sans la correction, le test retrouve la même erreur.

**Tas par défaut du binaire `st`** : le maximum de l'ancien tas passe de 4 × `--heap` (256 Mo) à 1 Gio, ou 4 × `--heap` si c'est plus (`DEFAULT_HEAP_MAX`, `src/bin/st.rs`). Il n'est que réservé : le tas grandit toujours vers quatre fois son vivant, et sans programme la mémoire résidente est la même (313 Mo dans les deux cas). Le plein écran a ainsi de la marge pour son bloc d'un seul tenant. Le compactage et le retour à l'ancienne grille restent le recours.

La mémoire de la VM est réservée à `heap_max` cellules, soit ≈ 8,6 Gio pour 1 Gio de tas. Elle est désormais projetée avec `MAP_NORESERVE` (`MmapOptions::no_reserve_swap`, `src/memory.rs`) : l'overcommit heuristique de Linux refuse d'un bloc une réservation plus grande que la RAM et le swap réunis. Seules les pages touchées comptent.

## Thèmes conformes aux maquettes (épique #358, 2026-12-20)

Demande : que le bureau natif ressemble aux rendus de `bureau.html` en Platine (barre du GEM) et en Nuit (menus de NeXT), cibles dans `design/ihm-native/cibles/`. Plan : `design/ihm-native/PLAN-theming.md` (étapes 0-10, issues #347-#357). Décisions : texte proportionnel par une décoration `#text` sur la grille de cellules ; deux thèmes = deux préréglages de `UiSettings` ; la liste des fenêtres quitte la barre des menus.

### Étape 0 : scène de référence et écart mesurable (#347)

`design/ihm-native/outils/capture.sh [platine|nuit]` :
- rend la référence par Chromium sans tête : `bureau.html?theme=…&menus=…&capture=1`. Le paramètre `capture` (nouveau) ne montre que l'écran de 1280 × 800, sans bord ;
- lance `scene.st` par le binaire `st`. La scène est le bureau natif sur l'écran simulé (`DisplaySession simulated`), avec les applications de l'hôte (`Application placement: #host`) : Navigateur sur `OrderedCollection`, Transcript, Workspace avec le texte de la maquette aux mêmes places en cellules, et le menu « Exécution » ouvert (en menus de NeXT : le menu principal). L'image est écrite en octets B G R x bruts ;
- `compare.py` (Pillow) en fait un PNG, une image côte à côte (référence | rendu | différence en rouge) et la part des pixels qui diffèrent (seuil 24 sur 255).

Sorties dans `target/ihm-ref/`. C'est un outil de travail : les tests restent sur les empreintes. La CLI écrit sur le vrai système de fichiers : la scène n'est jamais lancée par un harnais.

Écart au départ : **24,0 %** des pixels en Platine, **21,8 %** en Nuit. Environ 15 s pour les deux thèmes.

Écarts relevés, outre le dessin (étapes 2 à 9) :
- la grille de 7 × 17 px ne couvre que 1274 × 799 sur 1280 × 800 : bandes non peintes à droite et en bas ;
- barre des tâches en bas (`Lanceur`, fenêtres) et liste des fenêtres dans la barre des menus : absentes des maquettes ;
- le Dock montre des icônes à étiquette, pas des tuiles de 64 px ; pas d'icônes du bureau à gauche ;
- les menus du Workspace s'appellent Fichier, Édition, Exécution, Code, Affichage (maquette : Fichier, Édition, Évaluer, Fenêtre, Aide) ; leurs entrées sont en anglais (`Do it`, `Print it`) ;
- le Navigateur a trois colonnes, avec `instance` / `classe` en liste (maquette : quatre colonnes, onglets de vue) ;
- le Workspace a un volet « Variables » et une zone de résultat (maquette : résultats `→` dans le texte) ;
- le Transcript de la scène est vide : `Transcript` écrit sur la sortie de la CLI.

### Étape 1 : deux thèmes nommés (#348)

`UiSettings theme: #platine | #nuit` règle d'un coup la variante, les menus (`bar` pour Platine, `vertical` pour Nuit) et le fond. `theme` rend nil dès qu'un de ces réglages est changé à la main. La rangée « Thème » des Préférences met à jour les autres choix. Ce n'est pas une clé du fichier de réglages : seuls les réglages qu'il fixe sont enregistrés.

### Étape 2 : texte proportionnel (#349)

Deux styles de cellule, `Attr ui` (32) et `Attr system` (64), sans séquence au terminal. `Canvas ui:` / `system:` ne les posent qu'à l'écran natif. `CellPainter` dessine une suite de cellules de ce style dans la police de l'interface (grotesque) ou la police système (chasse fixe du GEM). Chaque mot reste à sa colonne, donc la souris et les colonnes ne changent pas ; ▸ est dessiné en triangle. Les listes (`ListView`) sont en police de l'interface. Plutôt qu'une arborescence de vues en pixels, la grille de cellules reste la vérité : le terminal ne paie rien.

### Étape 3 : cadre des fenêtres (#350)

- **Onglet de BeOS** aussi large que le titre (`Window>>tabColumns`), avec cases et rayures. Une fenêtre inactive a un onglet gris, sans cases.
- Le reste de la rangée du titre n'est plus la fenêtre : il laisse voir ce qui est dessous, et un clic y va au bureau.
- Filets d'un pixel et ombre portée en **calques** (`Screen overlayKinds` : `#wedge #shadow`, puis `#squiggle` à l'étape 7). Les autres décorations ne les effacent pas et ils ne les effacent pas ; ils sont peints après elles, dans leur emprise en sous-cellules (`PixelLook footprint:data:in:`).
- Barre de redimensionnement de NeXT, barres de défilement de deux colonnes avec les flèches groupées en bas.

Écart : 23,0 % / 21,7 %.

### Étape 4 : barre des menus (#351)

À l'écran natif, ni liste des fenêtres ni mode (flottant / pavage). La barre a :
- le logo, le nom de l'application en grotesque grasse, les menus en chasse fixe grasse ; le titre du menu ouvert est inversé (`#barMenu`) ;
- à droite, la zone d'état de BeOS : `vat hôte · N processus`, une jauge de l'ancien tas (taille moins libre, à jour sans attendre la fin d'un cycle) et la date.

La zone d'état est relue **une fois par minute**, gardée avec la clé `{jour. heure. minute}`. Sans ce cache, la barre peinte en morceaux et peinte en entier différait : `testWindowMoveByBitBltEqualsFullRepaint` échouait. Test `testMenuBarStatus`.

### Étape 5 : menus (#352)

- **`PopupMenu`** :
  - séparateurs (`'' -> #separator`, sautés par les flèches) ;
  - `compact:`, sans rangées de bord ;
  - `style: #vertical title:` : cascade de NeXT, où le sous-menu s'ouvre à droite de son parent, qui reste montré (`levels`, clic sur un parent pour y revenir).
- **Raccourcis** :
  - `PopupMenu class >> isShortcut:` reconnaît `Ctrl-D`, `F3`, `Esc`… et non « (types) » ;
  - au GEM, `gemShortcutOf:` donne `^D`, `⇧^D`, `◆T` ;
  - chez NeXT, la lettre du raccourci choisit l'entrée.
- **Dessin** : le déroulant du GEM a une coche dans la marge, des traits pointillés entre les groupes et une ombre de deux pixels. Chez NeXT, le titre est noir et les rangées en relief. `drawKey:…` prend, glyphe par glyphe, une police qui l'a (`Font>>hasGlyphFor:`).
- **Groupes** : `Action startsGroup` sépare les groupes. `Application>>entriesOf:commonFrom:` insère les séparateurs ; les menus d'une application d'une autre VM les reçoivent (10e champ de la spécification d'une action).
- **Menus du bureau** : Fenêtre (Paver, Plein écran, Réduire en tuile, Fermer, Suivante) et Aide.
- **Workspace** : menus Évaluer (Faire, Afficher, Inspecter, Déboguer, Profiler…, puis les groupes) et Fenêtre, en français (`93-i18nui.st`).

Tests `testMenuSeparatorsAndShortcuts`, `testCascadeMenu`. Écart : 22,4 % / 22,6 %.

### Étape 6 : navigateur de classes (#353)

À l'écran natif, le Navigateur a quatre colonnes : catégories ▸ | classes ▸ | protocoles | méthodes.
- Les protocoles viennent des pragmas `<category:>` ; « -- tous -- » est en tête.
- Les onglets Instance, Classe, Commentaire et Historique sont sous les colonnes (décoration `#tab`, filet jaune de l'onglet actif).
- La ligne d'information donne le chemin catégorie ▸ classe ▸ sélecteur et le nombre de méthodes. Les volets restent dans le menu Affichage.

Au terminal, la disposition ne change pas. Test `testNativeBrowser`.

### Étape 7 : éditeur et Workspace (#354)

- Le texte choisi est peint sur le jaune `#textSel`. C'est le style `Attr mark` (128), posé seulement en natif.
- Le trait ondulé rouge des problèmes (calque `#squiggle`, 3 px en bas de la cellule) souligne le sélecteur nommé par le message (`#fooo`), sinon la ligne.
- Le Workspace natif n'a ni volet des variables ni sortie tant qu'elle est vide. Sa ligne d'information donne la ligne, la colonne, le compilateur et l'état du brouillon (enregistré ou non).
- Print it écrit `→ valeur` sur la ligne suivante.

Tests `testTextSelectionMark`, `testSquiggle`, `testNativeWorkspace`. La scène évalue vraiment les lignes de la maquette.

### Étape 8 : bureau et Dock (#355)

- **Plus de ligne d'état en bas** de l'écran natif. La zone des fenêtres (`Desktop>>area`) va jusqu'en bas, à gauche du Dock. Le message du bureau s'affiche au pied de cette zone, tant qu'il y en a un (`drawMessageOn:`). Le terminal garde sa ligne d'état (`statusLineText`).
- **Dock de NeXT** : une colonne de 9 cellules (64 px) à droite, des tuiles de 4 rangées (`dockTiles`, une décoration `#dock` par tuile : icône, état, titre, pastille).
  - Le logo ouvre le lanceur.
  - Les applications rangées (`Desktop class >> dockedApps`) viennent ensuite, puis les autres qui tournent. Pastille noire si l'application tourne, jaune pour celle du dessus, « … » sinon (un clic la lance), pastille rouge « ! » si elle ne répond pas.
  - Clic droit : Nouvelle fenêtre, Quitter l'application.
- **Fenêtres réduites en tuile** (`Desktop>>minimize:`, case de réduction de l'onglet, Fenêtre ▸ Réduire en tuile) :
  - la fenêtre sort de la pile visible : elle n'est ni dessinée, ni touchée, ni active, et sort du pavage ;
  - sa tuile, en bas du Dock, porte son titre sur un bandeau noir ;
  - un clic la rend (`activate:` la remet).
  - Les tuiles réduites gardent leur place avant celle des applications (au plus la moitié de la colonne).
- **Icônes de lieux à gauche** : Disque, Base objet, Projets, Conteneurs ; la corbeille est en bas de la première colonne (`alignIcons`).

Tests `testDock`, `testMinimizeBox`, `testIconsOnTheGrid` mis à jour ; empreinte des décorations refaite (tuiles, onglets, trait ondulé). Écart : 20,2 % en Platine.

### Étape 9 : Transcript (#356)

À l'écran natif, `TranscriptView` met devant chaque ligne l'heure de sa première apparition, en gris, et peint en rouge le niveau qui suit (Avertissement, Erreur, Warning, Error). L'heure n'est que dans la vue : le texte du Transcript ne change pas (`stampedText:`). La scène écrit le journal des maquettes dans le Transcript du bureau. Test `testTranscriptStamps`.

### Étape 10 : finitions et mesures (#357)

**Écart final** (`outils/capture.sh`) : 20,9 % des pixels en Platine (24,0 % au départ), 23,1 % en Nuit (21,8 %).

La part des pixels ne mesure pas bien la ressemblance. Ce qui reste vient surtout :
- du lissage des polices et de leur chasse : nos polices embarquées ne sont pas celles du navigateur, et chaque glyphe décalé d'un pixel compte ;
- de la grille de 7 × 17 px, qui ne couvre que 1274 × 799 pixels et place les fenêtres à la cellule près ;
- des contenus qui diffèrent : la vraie liste des catégories, la date, le nombre de processus.

En Nuit, la part a monté parce que les zones noires des menus et de l'éditeur, plus grandes que dans la maquette, comptent beaucoup. Les images côte à côte, seul juge, montrent les mêmes éléments aux mêmes places dans les deux thèmes : barre, menus, Navigateur, Workspace, Transcript, Dock, icônes. Captures : `design/ihm-native/captures/theme-platine.png`, `theme-nuit.png`.

**Bancs** (`./bench/run.sh`, par unité) :

| Banc | Mesure | Ligne de base | Écart |
|---|---|---|---|
| `desktop` (terminal) | 1 739 670 | 1 702 304 | +2,2 %, sous le seuil de 3 % |
| `decorations` | 54,5 M | 169 M | −68 % |
| `pixels` | 814 966 | 814 325 | inchangé |

- Le `desktop` était à +5,2 % : `Desktop>>active` lisait l'état réduit d'une fenêtre dans ses propriétés (une recherche dans un dictionnaire à chaque appel). L'état est maintenant une variable de `Window`. Le reste vient des tests natifs ajoutés aux chemins communs (`Canvas ui:`, `mark:`, `area`).
- Le `decorations` baisse parce que le bureau natif peint beaucoup moins : pas de ligne d'état, ni de liste des fenêtres ou de barre des tâches ; les tuiles du Dock sont en cache.

Les lignes de base ne sont pas réécrites ici : c'est à décider à la fusion.

### Après relecture : onglets et menus de NeXT

Deux écarts relevés à la relecture des captures :
- **Onglets du Navigateur** (`PixelLook tab:…`) :
  - le libellé est dessiné avant le cadre : sa ligne en cache débordait de sa boîte et coupait le filet du haut et le jaune de l'onglet actif ;
  - police de 12 px, ligne de base à 4 px du bas, pour tenir dans une rangée de 17 px (24 dans la maquette) ;
  - onglets accolés, sans colonne vide entre eux.
- **Menus de NeXT** : sans séparateurs. La maquette n'a pas de trait entre les groupes, et la rangée vide en trop disparaît (`PopupMenu>>style:title:`, `enter:` en cascade).

Écart : 20,9 % en Platine, 22,2 % en Nuit. Scène : `SCENE_MENU=0` pour la rendre sans menu ouvert.

### Menus de NeXT : la feuille de style de la maquette

Comparés à `.vmenu` de `theme.css`, les menus de NeXT avaient plusieurs écarts, maintenant corrigés :
- **Ombre** : les deux styles ont l'ombre de deux pixels (`box-shadow: 2px 2px 0`).
- **Rangées** :
  - chaque rangée est sous un filet d'encre, avec un relief complet (clair en haut et à gauche, moyen en bas et à droite) ;
  - la rangée choisie garde le filet, sans relief ;
  - les reliefs sont peints après tous les textes.
- **Texte** :
  - le libellé est découpé à sa rangée (`PixelCanvas sub:`) : la ligne en cache d'un libellé accentué de la rangée choisie débordait de 3 px sur la rangée du dessus, ce qui laissait un trait clair ;
  - ligne de base à 5 px du bas ;
  - flèches des sous-menus plus petites.
- **Position** : le menu est à une colonne du bord.
- **Entrées** : Infos en tête (description de l'application, Préférences…) et Cacher avant Quitter, qui réduit en tuiles les fenêtres de l'application (`Desktop>>hideApplication:`).

Test `testNextInfoAndHide`.

### Rangées de 20 px pour les menus de NeXT, titres des fenêtres

- **Pas propre aux menus de NeXT** : à l'écran natif, leurs rangées ont la hauteur de la maquette (20 px), sans suivre la grille de 17.
  - `Desktop>>openMenu:atX:y:` donne au menu `pitch: {hauteur d'une cellule. hauteur d'une rangée. bloc du décalage du pointeur}`.
  - Le menu compte en pixels la hauteur de ses niveaux en cellules (`cellsForRows:`, titre et ombre compris), les rangées visibles et la place de la cascade : le titre du sous-menu est à la cellule la plus proche de l'entrée choisie, puisqu'une décoration commence au bord d'une cellule.
  - Le clic trouve l'entrée au pixel près : `NativeCellDevice>>lastSubY` donne le décalage du pointeur dans sa cellule, noté quand l'événement arrive.
  - Le dessin reçoit la hauteur des rangées en 6e champ de la décoration `#menu`, vérifié (entre 4 et 256 px) ; `menu:…pitch:`.
  - Au terminal, et pour les déroulants du GEM, rien ne change.
- **Titres des fenêtres** : la ligne en cache du titre débordait au-dessus de l'onglet et coupait son filet du haut. Le titre est découpé à l'intérieur de l'onglet.

Test `testNextMenuPitch` (hauteur, clic au pixel près, place du sous-menu, données vérifiées) ; empreinte refaite.

### Barres de défilement des vues de texte et des listes, sous-menu collé

- **Barres de défilement** : les vues qui défilent seules (`TextView` : Workspace, Transcript, source du Navigateur, éditeur ; `ListView` : colonnes du Navigateur) n'avaient pas de barre, seule la `ScrollView` générique en avait. À l'écran natif, elles ont maintenant la barre de NeXT sur deux colonnes à droite (`View>>vBarOn:top:visible:total:`, décoration `#scroll`) :
  - toujours pour le texte, comme dans la maquette ; seulement quand elle déborde pour une liste ;
  - les flèches groupées en bas font défiler d'une rangée, un appui ou un glisser ailleurs sur la barre saute (`vBarTopFor:…`) ;
  - pas de barre pour une saisie d'une ligne (`LineInput`) ni dans une `ScrollView` ;
  - `TextView` garde dans une variable si sa barre est montrée, et son texte en tient compte (`textColumns`), car `scrollToCursor` lit cet état à chaque mouvement du curseur ;
  - au terminal, rien ne change : `drawOn:` ne fait que le texte quand l'écran n'est pas décoré.
- **Cascade** : à l'écran natif, le sous-menu est collé à son parent, sans colonne d'écart.

Test `testTextAndListScrollBars`.

### Tas de la page : caches du rendu rendus à la mémoire basse

**Constat** : le job `wasm` échouait sur `session-smoke` (deux pages de 32 Mo, une session répliquée) : « GC emballé » dans la page qui reçoit l'instantané, puis dans celle qui l'envoie. Master y était déjà au bord (échec sur 6c383e3, succès sur bda73ee).

**Mesure** (tas vivant de l'image de la page, après deux collectes, sous Node) :

| | master | branche | après |
|---|---|---|---|
| tas vivant | 24,07 Mo (71 %) | 25,10 Mo (74 %) | 24,89 Mo |
| sans les caches du rendu | 20,52 Mo | 20,73 Mo | |

Les thèmes ajoutent ≈ 0,8 Mo, répartis : la police `#system` (IBM Plex Mono, barre du GEM) aux deux échelles ≈ 0,2 Mo, décorations ≈ 0,26 Mo, icônes ≈ 0,1 Mo, code ≈ 0,2 Mo.

**Correction** :

- `NativeCellDevice class>>prewarmScales:` ne garde pas les lignes de texte du bureau d'essai (sorte `#lines`) : elles se refont vite depuis les glyphes en cache.
- `LowSpaceWatcher` (`81-lowspace.st`) vide les caches qui se refont à la demande (`releaseCaches` : `Color caches`, ≈ 4 Mo dans l'image de la page) à chaque alerte, et n'interrompt personne quand il y avait quelque chose à rendre. L'image de la page démarre déjà au niveau 1 (80 % après le dernier cycle), alerte donnée avant le veilleur et réarmée seulement sous 60 % : à son lancement, il vide les caches si le niveau est au moins 1.

**Résultat** : `session-smoke` passe en local (arrivée par instantané en 12 s, 38 s en tout ; avant : échec après 6 min) ; les autres tests de fumée de la page aussi (`web-smoke`, `worker-smoke`, `display-smoke`, `node-smoke`, `net-smoke`). La page de l'écran natif (64 Mo) n'atteint pas le niveau 1 et garde ses caches.

**Suite `syslisp.st`** : avec l'objet du noyau refait, elle remplissait le tas de 64 Mo du harnais (« tas plein » à la promotion d'un objet jeune : 9 Mo libres, mais en morceaux de 64 Ko au plus). La PR gardait seulement le dernier compilateur des modules du runtime (`SysLispTest>>runtime:`) ; Runtime Smalltalk 8h (#360), fusionnée juste avant, y répondait déjà en rendant le compilateur de chaque test de comparaison (`modules:in:do:`). Les deux changements fusionnés ne s'accordaient pas (`removeKey:ifAbsent:` envoyé à une association) : la version de 8h est remise.

### Banc windowmove : plages des rangées et hachage des tableaux (2026-12-21)

Le banc `windowmove` était à +80 % (71 M par unité, référence 39 M) depuis `505f495d` (#363), masqué par le `tee` du job des bancs (journal outillage).

- **Cause principale** : `CellPainter` ne gardait qu'une plage par rangée, de la première à la dernière colonne touchée (`addSpan:to:`). Quand la fenêtre se déplace, la bande découverte d'un côté et l'ombre (#363) de l'autre fusionnaient, et toute la fenêtre était repeinte : 1614 cellules par image au lieu de 28 à 88. Chaque rangée a maintenant une liste de plages disjointes, fondues seulement quand elles se touchent ou sont à moins de `SpanGap` (4) cellules. Résultat : 141 cellules par image.
- **`SequenceableCollection>>hash`** valait `self size` : toutes les clés de même longueur tombaient dans la même alvéole, et le cache des rangées (`rowCache`, clés = tableaux de cellules) se cherchait par comparaisons successives. Le hachage mélange maintenant la taille et les éléments (tous jusqu'à 256, puis un échantillon régulier), de façon cohérente avec `=`.
- Mesures intermédiaires (`./bench/run.sh`) : `windowmove` 71,3 M → 67,1 M, `dictionary` 12 812 → 15 311 (ce banc n'appelle pas ce `hash` : décisions de traduction du JIT des méthodes, dont le travail est compté ; revenu à 12 425 avec la suite).
- **`spansIn:`** comptait un octet par cellule : une rangée de filets (`═`, trois octets) s'étendait jusqu'au bord de l'écran. La largeur d'un texte est maintenant sa largeur d'affichage (`displayWidth`).
- **`merge:`** triait les rectangles abîmés par rangée : avec deux plages par rangée, elles alternaient et rien ne se réunissait (56 rectangles au lieu de 5). Le tri se fait maintenant par colonne, largeur puis rangée, et un rectangle contenu dans le précédent est omis.
- **`repaintedIn:spans:`** rend les rectangles exacts des parties repeintes (rangées voisines de mêmes colonnes réunies), et non leur englobant. Avec plusieurs plages par rangée, l'englobant couvrait les cellules non repeintes entre deux plages, où une décoration redessinée pouvait recouvrir un calque (ombre) qui, lui, n'y était pas redessiné. L'englobant coûte 3 % de moins sur le banc, mais il n'est pas sûr.
- **Ombre décalée avec la fenêtre** : `Desktop>>moved:from:` élargit d'une cellule à droite et en bas le rectangle décalé par bitblt, pour que l'ombre se déplace avec la fenêtre au lieu d'être repeinte aux deux places. Un calque se compose sur le fond de sa première cellule : `scroll:dx:dy:on:` note celui sur lequel chaque calque déplacé était composé (`movedOverlays`), et `paint:` redessine le calque et ses cellules si le fond de sa nouvelle place diffère (`repapered:fresh:on:` : une ombre qui passe du bureau au cadre d'une autre fenêtre).
- **Défaut de master corrigé** : après le bitblt, la partie du rectangle que le décalage ne recouvre pas (bande découverte) gardait les pixels d'avant. Si ses cellules ne différaient pas pour le rendu (le blanc sous l'ancien cadre, qui est une décoration, remplacé par le blanc de même fond de la fenêtre de dessous), il restait un filet de l'ancien bord. `invalidate:outside:on:` invalide maintenant cette bande. `testWindowMoveByBitBltEqualsFullRepaint` ne le voyait pas, car le glissement final de l'autre fenêtre repeignait la zone. Deux tests le voient : `testWindowMoveDiagonalEqualsFullRepaint` (un pas en diagonale) et `testWindowMovesEqualFullRepaint` (tous les pas). Ils comparent au repeint complet sans autre glissement, et échouent sur master.
- Mesures finales : `windowmove` **51,5 M** (71,3 M sur master, référence 39,4 M), `decorations` 55,0 M (référence 169 M), `desktop` 1,70 M, `pixels` 0,83 M (+2 %), `dictionary` 12 425. La référence de `windowmove` mesurait un rendu faux : la bande découverte en diagonale, un pas sur deux dans ce banc, n'était pas repeinte. Il reste 30 M par tour et 1,32 G de mise en place, contre environ 20 M et 1,18 G avant #363. Le surcoût vient surtout du redessin complet des cellules du bureau après un `relayout` (`Desktop>>draw`, dont le Dock : environ 10 M par tour), du bitblt (`Form>>scroll:dx:dy:`) et de l'envoi des rectangles à la session.

Deuxième passe (même jour) :

- **Bancs locaux faussés par le cache des images** : `st` garde dans `~/.st/images` une image par empreinte du noyau, écrite par le premier lancement, avec ou sans préchauffage (`ST_NO_WARMUP`) et selon ses options. Une image écrite par un autre lancement faussait les bancs : strings +22 %, grammar ×3,8, sans rapport avec le code. Avant de comparer des bancs en local, vider `~/.st/images`. La CI part d'un cache vide.
- **`Form>>copy:rect:toX:y:`** : une copie par rangée de pixels passait par un bloc (`rows value: i`) et deux produits. `mem-copy!` copie sans frais, mais l'enveloppe coûtait environ 3 000 instructions par rangée, soit 1,37 M par bitblt de la fenêtre du banc. La boucle avance maintenant les décalages d'une rangée (vers le haut quand source et destination se chevauchent dans la même image) : 0,46 M. Cela profite à tout ce qui copie des images (rangées du cache, bitblt, envoi à la session, simulateur) : `pixels` −28 %.
- **`Screen>>clearDecorationsIn:overlays:`** : chaque remplissage parcourait les décorations une première fois (`anySatisfy:`), puis une seconde pour reconstruire la liste. Un seul parcours ne recopie plus la liste qu'à partir de la première décoration touchée.
- **`CellPainter`** :
  - les décorations sont comparées une fois à celles de l'image précédente : égales, il n'y en a ni de nouvelles ni de disparues ;
  - `decorations:notIn:` compare place par place avant de construire son index ;
  - une décoration hors de l'englobant des rangées repeintes ne cherche plus ses parties repeintes ;
  - `addSpan:to:` a un chemin rapide pour le cas courant, des morceaux de texte de gauche à droite, sans collection ni tri.
- **`SequenceableCollection>>hash`** : un échantillon d'au plus 16 éléments au lieu de 256. Hacher jusqu'à 256 éléments à chaque recherche dans le cache des rangées coûtait 5 % sur `cells`. Avec 16, `cells` passe à −3 % de sa référence et `windowmove` gagne aussi.
- Répartition d'un tour de `windowmove`, mesurée par des variantes du banc arrêtées à chaque étape :
  - dessin des cellules du bureau : 6,0 M ;
  - décalage : 1,9 M ;
  - peinture : 11,6 M ;
  - envoi à la session et simulateur : 2,1 M ;
  - mise en place : 21,6 M par unité.

  La peinture ne traite que 27 rangées et 60 cellules par tour. Son coût vient des méthodes appelées une fois par image (`paint:`, `spansIn:`, `merge:`), encore interprétées en 60 tours. Le profileur Smalltalk (`--st-profile`) échantillonne au temps virtuel : il surestime les copies facturées, mais elles coûtent aussi des instructions par leur enveloppe.
- Mesures : `windowmove` **43,2 M** (71,3 M sur master, référence 39,4 M), `cells` 26,4 M (−3 %), `pixels` 0,59 M (−28 %), `decorations` 53,9 M (−68 %). `blocks` (+3,2 %) et `ocollection` (+4,8 %) montent avec le changement du hachage, alors qu'ils ne l'appellent pas : décisions de traduction du JIT des méthodes, comme `dictionary` plus haut.
- Référence des bancs refaite, avec accord, depuis les valeurs de la CI du commit `fdff9bae` (et non depuis une mesure locale : `composite` y diffère). `windowmove` 43,25 M, `decorations` 53,9 M, `pixels` 0,59 M, `cells` 26,5 M. Les hausses de 1 à 2 % des autres bancs (`fib` 2 066, `strings` 5 380…) étaient déjà mesurées par la CI avant ces changements : la référence n'avait pas été refaite depuis, et le `tee` du job les masquait.

### Glissé des fenêtres au pixel près, dans l'assistant (2026-12-12)

**Constat** : même à 22 ms par pas, une fenêtre glissée avançait par cellules entières, soit des sauts de 7 px en largeur et de 17 px en hauteur, et elle suivait le pointeur au rythme de la VM. Le déplacement ne pouvait pas paraître fluide.

**Ce qui est fait** : le glissé passe dans l'assistant d'affichage. La version 2 du protocole ajoute trois messages, dans le cœur C (`ffi/display-core.c`, donc GTK et Cocoa), dans `web/www/display.js` et dans `DisplaySimulator` :
- `{#lift. x. y. l. h [. gx. gy]}` : l'assistant copie ce rectangle de son image, puis le dessine par-dessus, décalé comme le pointeur depuis le dernier appui de bouton (ou depuis gx, gy). Il le redessine à chaque mouvement de la souris et l'affiche aussitôt, sans attendre la VM.
- `{#drop}` : fin, sans affichage.
- `{#pointer. x. y}` : comme un mouvement du pointeur (tests).
- Ce que la fenêtre soulevée recouvre est gardé et remis avant chaque dommage, défilement ou empreinte, puis elle est redessinée. L'image de l'assistant et son empreinte restent donc celles de la VM : les tests par empreinte ne changent pas.
- `hello` répond 2 ; `DisplaySession>>canLift` le lit. Avec un assistant de version 1, le glissé reste celui d'avant (bitblt par cellule). `DisplaySession simulated: 1` joue un tel assistant.

Côté bureau (`93-desktop.st`) :
- `Desktop>>canLift:` vaut vrai en mode flottant, sans plein écran, sur l'écran natif d'un assistant de version 2. Saisir le titre appelle `lift:`. La fenêtre n'est plus composée (`lifted`), donc le bureau se peint sans elle, une fois.
- Pendant le glissé, les mouvements ne marquent rien à redessiner : ni composition ni peinture.
- Au relâchement, `dropLifted` envoie `drop`. La fenêtre est posée à son ancienne place plus `NativeCellDevice>>liftDelta`, le déplacement en pixels de l'appui au relâchement, arrondi à la cellule. Elle arrive donc à moins d'une demi-cellule de l'endroit montré, puis elle est repeinte.
- La fenêtre glissée montre son contenu au moment de la saisie : une application qui se redessine pendant le glissé n'apparaît qu'au lâcher. C'est le prix d'un glissé sans aller-retour avec la VM, et le comportement du GEM et des premiers NeXT, avec le contenu en plus.

**Résultat** : la fenêtre suit le pointeur au pixel près, au rythme de la souris et de l'écran, même si la VM est occupée. La VM ne travaille qu'à la saisie (bureau sans la fenêtre) et au lâcher (fenêtre posée).

**Tests** :
- `tests/sunit/monolithe.st` :
  - `testWindowLiftFollowsThePointerAndDrops` : saisie par le périphérique, en pixels ; bureau sans la fenêtre, même empreinte chez l'assistant ; rien repeint pendant le glissé ; position au lâcher ; image identique à un repeint complet.
  - `testWindowLiftRoundsToTheNearestCell` : moins d'une demi-cellule ne déplace pas ; au terminal, rien n'est soulevé.
  - `testWindowMoveByBitBltEqualsFullRepaint` passe à un assistant de version 1.
- `ffi/tests/display.st` : `testLiftLeavesTheImageToTheVm` (le vrai assistant en `--headless`, aussi compilé sous AddressSanitizer) : empreinte de la VM à travers dommages sous la fenêtre, pointeur hors de l'image, défilement, lâcher ; soulèvements mal formés ignorés.
- `wasm/display-smoke.mjs` : la même chose pour `display.js`, sans la VM.

### Latence de frappe (#523 étape 1 de l'épique #522, 2026-12-29)

**Mesure** : nouveau banc déterministe `bench/typing.st`. On tape 100 touches dans un texte de 40 lignes, dans une fenêtre zoomée sur un bureau natif de 100 × 32 cellules (écran simulé), et le bureau est peint après chaque touche. On le lance avec 0, 100 et 300 touches pour retirer la mise en place. Au départ, une touche coûtait 17,4 millions d'instructions, soit ≈ 7 ms réels (JIT chaud). Répartition par étape (profil `--st-profile`, différence avec et sans frappe) :
- l'application (`TextView>>handleKey:`) : 2 % ;
- la composition (`Desktop>>drawDamaged`) : 25 % ;
- la peinture (`CellPainter>>paint:`) : 69 %, dont 43 % pour la rangée de pixels refaite (`rowForm:`) ;
- l'envoi à l'assistant : 2 %.

Une touche ne repeint qu'une rangée, du caractère tapé à la fin de la ligne (le texte se décale), soit ≈ 50 glyphes. Ce n'était pas la quantité de travail qui coûtait, mais le coût de chaque glyphe : cinq `Rect` alloués par copie de glyphe, et un crénage nul multiplié par l'échelle de la police (une fraction, donc `retry:coercing:` à chaque glyphe).

**Ce qui est fait** :
- `Form>>copy:rect:toX:y:` et `PixelCanvas>>draw:atX:y:` ont un chemin sans rectangle quand la source tient entière dans l'image et dans la découpe, et qu'aucun dommage n'est noté : `Form>>drawWhole:atX:y:` et `copyBits:left:top:width:height:toX:y:`.
- `Font>>layout:do:` saute un crénage nul.
- Le cache des rangées de `CellPainter` est rangé par une empreinte de toutes les cellules (`rowHash:`, `cachedRow:`, `cacheRow:form:`). Le hachage des tableaux ne lit que seize éléments, si bien que les versions successives d'une ligne qu'on tape tombaient dans la même case et se comparaient en entier.

**Résultat** : 11,9 millions d'instructions par touche (−32 %), ≈ 6 ms réels. Les autres bancs de l'écran baissent aussi : `pixels` −10 %, `fonts` −9 %, `cells` −18 %, `decorations` −9 %, `windowmove` −13 %, `raster` −7 %, `desktop` −2 % (référence non réécrite). La cible de 5 ms n'est pas encore atteinte. Ce qui reste : la copie des glyphes rangée par rangée (≈ 16 appels de primitive par glyphe), la comparaison des décorations à chaque peinture (`decos = lastDecorations`, 4 %) et leur découpe à chaque remplissage (`Screen>>clearDecorationsIn:overlays:`, 10 %).

**Tests** : `tests/sunit/pixels.st` `testWholeCopyMatchesTheClippedCopy` (mêmes pixels que la copie coupée, dedans comme à cheval sur un bord, dommages notés) ; `tests/sunit/theme.st` `testRowCacheKeepsEachVersionOfALine`.

### Défilement au pixel près (#525, étape 2 de l'épique #522, 2026-12-29)

**Constat** : le bureau défile par rangées de cellules, trois par cran. Un pavé tactile envoie des parts de cran. GTK les transmettait telles quelles et la VM en comptait au moins un cran par message, d'où un défilement bien trop rapide ; Cocoa et la page les arrondissaient au cran. Le défilement sautait de trois rangées.

**Ce qui est fait** (version 3 du protocole, dans `ffi/display-core.c`, donc GTK et Cocoa, dans `web/www/display.js` et dans `DisplaySimulator`) :
- La VM annonce sa version dans `hello` (3). L'assistant la garde (`display_vm_version`, `vmVersion` de la page) et envoie alors la molette sans arrondi : Cocoa ne cumule plus jusqu'au cran, et la page convertit `deltaY` (100 pixels, 3 lignes ou un tiers de page font un cran). Avec une VM plus ancienne, rien ne change.
- `{#nudge. x. y. l. h. dy}` : l'assistant montre le contenu du rectangle décalé de dy pixels. La bande découverte répète la rangée du bord, et dy = 0 met fin au décalage. C'est un calque comme la fenêtre soulevée : retiré puis remis autour de chaque dommage, défilement ou empreinte, sous une éventuelle fenêtre soulevée. L'image et son empreinte restent celles de la VM.
- `{#shown}` → `{#shown. empreinte}` : l'empreinte de ce qui est montré, calques compris, pour les tests.
- `DisplaySession>>wheelEvents:` cumule les parts de cran (`wheelRest`). Un cran entier devient un événement de molette, et le reste s'annonce par `{#wheelRest. dx. dy. x. y}` quand il change.
- `NativeCellDevice>>wheelRest:atX:y:` demande au bureau la vue qui défile sous le pointeur, c'est-à-dire la première qui comprend `scrollBy:` en remontant depuis la vue visée (`Desktop>>wheelViewRectAtX:y:`, bloc posé par `Desktop>>device:`). Il envoie `nudge` avec le reste converti en pixels (trois rangées par cran). Quand un cran entier fait défiler la vue de trois rangées, le reste repart de là, donc le contenu avance de façon continue. Après 150 ms sans molette, un processus remet la vue à la grille (`endNudge` : `nudge` à 0, reste oublié).

**Limites** : au bout du texte, la vue ne peut plus défiler, mais le décalage montre quand même la bande du bord jusqu'au retour à la grille. Le retour à la grille n'est pas animé (l'étape 11 le fera). Le défilement horizontal reste au cran.

**Tests** :
- `tests/sunit/display.st` : `testWheelPartsAccumulate`, `testWheelPartsWithAnOlderAssistant`.
- `tests/sunit/monolithe.st` : `testWheelPartNudgesTheTextUnderThePointer` (rectangle et décalage envoyés, empreinte inchangée, retour à la grille, rien hors d'une vue qui défile).
- `ffi/tests/display.st` : `testNudgeLeavesTheImageToTheVm` (le vrai assistant : ce qui est montré change, l'empreinte de la VM non, à travers un dommage et un soulèvement ; décalages mal formés ignorés).
- `wasm/display-smoke.mjs` : bande montrée décalée, empreinte, dommage dessous, fin, décalage démesuré refusé.

### Chasse aux glitchs du rendu incrémental (#526, étape 3 de l'épique #522, 2026-12-29)

**Ce qui est fait** : `tests/sunit/glitches.st` (`GlitchTest`). Pour chaque graine de `GlitchTest class >> seeds` (huit, versionnées), 40 opérations tirées par `ReplicaRandom` se jouent sur un bureau natif de 64 × 20 cellules en mode flottant, avec un écran simulé. Les opérations : ouvrir un texte ou une liste à une place tirée, taper, déplacer la fenêtre active (bitblt de `Desktop>>moved:from:`), la pousser à moitié hors de l'écran, défiler, activer, fermer, zoomer, ouvrir le menu puis Échap. Après chaque opération, l'empreinte de l'image du périphérique est comparée à celle d'un peintre neuf (`CellPainter theme:`) qui peint une copie de l'écran du bureau, cellules, décorations et curseur. La copie est nécessaire parce que le rendu compare à l'état précédent de l'écran. Un échec donne la graine, le pas et la suite des opérations ; il se rejoue en ne laissant que cette graine. Aucune cible de fuzz : les opérations passent par l'API du bureau, pas par des octets, et le test les tire déjà au hasard.

**Glitchs trouvés et corrigés** (dans `CellPainter`, `91-theme.st`), tous liés au texte en police proportionnelle (styles `ui` et `system` : listes, titres, boutons). `paintWords:` cale chaque mot sur sa colonne et le coupe avant le mot suivant ou la fin de la suite de même attribut, si bien que le rendu d'une cellule dépend de toute la suite :
1. Une plage repeinte qui commence au milieu d'une suite y place le mot depuis le début de la plage, d'où des glyphes décalés.
2. Une suite voisine d'une plage repeinte peut avoir changé de bornes (une fenêtre ouverte ou déplacée par-dessus la coupe autrement), donc de coupe et de points de suspension, sans qu'aucune de ses cellules ne change.

   Correction des cas 1 et 2 : `proportionalSpans:of:` élargit, avant la peinture, toute plage qui commence ou finit contre une telle suite, ou dedans, à la suite entière. Les plages sont donc élargies avant d'être notées, et les décorations sont redessinées sur tout ce qui a été repeint. Un premier essai qui élargissait dans `paintRow:` laissait les décorations non redessinées sur la partie élargie, ce que le test a trouvé aussi.
3. Quand une fenêtre glisse par bitblt, la suite d'une fenêtre voisine change de bornes au bord de la partie déplacée, sans qu'aucune cellule ne diffère. Correction : `invalidateEdgesOf:on:` fait rendre les colonnes contre les bords gauche et droit de la partie déplacée, seulement là où la cellule est déjà d'un texte proportionnel. Une invalidation sans ce filtre coûtait 22 % au banc `windowmove`.

**Mesures** : `windowmove` 39,6 millions d'instructions par pas (référence 44,3), `cells` 22,6 (27,1). La suite prend ≈ 90 s dans le harnais : 320 repeints complets.

### Forme du pointeur (#527, étape 4 de l'épique #522, 2026-12-29)

**Ce qui est fait** (version 4 du protocole) :
- `{#cursor. nom}` avec les noms `#arrow #text #hand #resize #resizeH #resizeV #move #wait #forbidden`. Un autre nom ou un message mal formé est ignoré.
- Le cœur C vérifie le nom (`display_cursor_names`) puis appelle le dorsal (`backend_cursor`). GTK utilise `gtk_widget_set_cursor_from_name` avec les noms CSS (`default`, `text`, `pointer`, `nwse-resize`, `ew-resize`, `ns-resize`, `move`, `wait`, `not-allowed`). Cocoa passe par `NSCursor`, avec un rectangle de curseur sur toute la vue (`resetCursorRects`, `invalidateCursorRectsForView:`). La page règle `canvas.style.cursor`, et le simulateur ignore le message.
- `DisplaySession>>cursor:` n'envoie qu'un changement (`lastCursor`), et rien à un assistant de version 3 ou moins.
- `Desktop>>updateCursorFor:` est appelé en tête de `handleMouse:`, seulement si le périphérique est natif : au terminal, rien ne coûte.
- `Desktop>>cursorAtX:y:` décide de la forme. Pendant un glissé, c'est `#move`, ou `#resize` (coin) ou `#resizeH` (bord des tuiles). Sur un menu ouvert, la barre ou le Dock, c'est la flèche. Une application qui ne répond pas donne `#wait`, les cases du cadre `#hand`, le titre `#move` en mode flottant et le coin `#resize`. Sinon, c'est `cursorAtX:y:` de la vue sous le pointeur.
- Ces méthodes sont dans `93-desktopnative.st`, par `extend`, car `92-widgets.st` n'est pas touché : `View` (flèche), `TextView` (texte), `Widget` (`#forbidden` s'il est désactivé, sinon `cursorWhenEnabled`), et la main pour `Button`, `Checkbox`, `RadioSet`, `Select`, `Tabs` et `Collapsible`.

**Tests** :
- `tests/sunit/display.st` : `testCursorIsSentWhenItChanges`.
- `tests/sunit/monolithe.st` : `testPointerShapeFollowsTheViewUnderIt` (texte, bouton, bouton désactivé, titre, coin, fond, barre).
- `ffi/tests/display.st` : `testCursorMessagesAreAccepted` (le vrai assistant, noms connus, inconnus et mal formés).
- `wasm/display-smoke.mjs` : `style.cursor` posé, nom inconnu sans effet.

### Saisie composée : touches mortes et IME (#528, étape 5 de l'épique #522, 2026-12-29)

**Constat** : l'assistant envoyait chaque touche avec son point de code. Une touche morte (`^` puis `e`) ou une méthode de saisie (pinyin, kana) ne donnait rien, ou des caractères isolés. Sous Cocoa, une touche morte était ignorée (`cp == 0`).

**Ce qui est fait** (version 5 ; la VM l'annonce dans `hello`, l'assistant n'agit autrement qu'avec une VM de version 5) :
- Événements : `{#preedit. texte. curseur}` (texte en composition, vide à la fin, curseur en caractères) et `{#commit. texte}` (texte composé). Message de la VM : `{#caret. x. y. l. h}`, la place du curseur de texte en pixels (`display_caret`).
- GTK : un `gtk_im_multicontext_new()` attaché au contrôleur des touches (`gtk_event_controller_key_set_im_context`), signaux `commit`, `preedit-changed` et `preedit-end`, focus transmis au contexte, `gtk_im_context_set_cursor_location` au déplacement du curseur. Les caractères passent alors par `commit`. Les raccourcis (Ctrl, Alt) et les touches spéciales restent des touches : le contexte simple ne les prend pas.
- Cocoa : `StView` implémente `NSTextInputClient`. `keyDown:` passe par `interpretKeyEvents:` pour les caractères sans ⌘ ni Ctrl, et pour tout pendant une composition. `insertText:`, `setMarkedText:`, `unmarkText` donnent `commit` et `preedit`. `doCommandBySelector:` renvoie la touche telle quelle (Retour, Effacement, flèches). `firstRectForCharacterRange:` place la fenêtre de l'IME sous `display_caret`.
- Page : une zone de texte cachée prend le focus du canvas quand la VM est de version 5. Elle est posée au curseur de texte par `caret`, car seule une zone éditable reçoit l'IME. Ses touches partent comme celles du canvas, sauf pendant une composition (`isComposing`, code 229) et sur la touche morte qui l'ouvre. `compositionupdate` donne `preedit`, `compositionend` donne `preedit` vide puis `commit`.
- VM :
  - `DisplaySession` borne le texte en composition à 256 caractères et le curseur à sa taille ; un message mal formé est ignoré.
  - Le texte composé devient des touches, sans les caractères de contrôle, au plus 4096.
  - `caret:` n'envoie que les changements.
  - `NativeCellDevice>>present:` écrit le texte en composition, souligné (attribut de la cellule plus `Attr underline`, caractères larges sur deux cellules), dans les cellules de l'écran au curseur de texte. Il peint, puis remet les cellules : le rendu suivant repeint ce qui a changé. Il envoie ensuite la place du curseur.

**Tests** :
- `tests/sunit/display.st` : `testComposedInput` (bornes, contrôles, curseur de texte).
- `tests/sunit/monolithe.st` : `testPreeditIsShownAtTheCaret` (texte montré sans changer les cellules, image d'avant au retour, curseur envoyé).
- `ffi/tests/display.st` : `testComposedInputMessages`.
- `wasm/display-smoke.mjs` : `caret`.

Les dorsaux GTK et Cocoa ne sont pas essayés avec une vraie méthode de saisie : la CI construit Cocoa (`ffi-macos`) et ouvre une fenêtre, sans IME.

### Fichiers déposés depuis le système (#529, étape 6 de l'épique #522, 2026-12-29)

**Ce qui est fait** (version 6 ; l'assistant n'accepte un dépôt qu'avec une VM de version 6) :

*Assistants*
- Le cœur C envoie `{#files. x. y. chemins}` : 64 chemins au plus, de moins de 4096 octets chacun (`display_send_drop`). Le nom `drop` sert déjà à la VM pour poser une fenêtre soulevée.
- GTK : un `GtkDropTarget` de `GdkFileList` sur la zone de dessin (`g_file_get_path`).
- Cocoa : `registerForDraggedTypes:` (URL de fichiers), `draggingEntered:`, `performDragOperation:`.
- Page : `dragover` et `drop` sur le canvas. La page n'a pas les chemins des fichiers : elle envoie leur contenu, par morceaux de 128 Ko (`{#fileData. x. y. nom. début. octets. fini}`, 16 fichiers de 32 Mo au plus).

*VM*
- `DisplaySession` ne garde que des chemins absolus sans octet nul, et vérifie la forme des morceaux (nom de 255 caractères au plus, début positif, octets de 256 Ko au plus).
- `NativeCellDevice` écrit les morceaux au fil de l'eau dans `~/Dépôts`. Le nom est rendu sûr (sans `/` ni caractères de contrôle, sans `.` en tête) et unique (`nom (2)`…). Un morceau qui ne suit pas le précédent, ou un fichier qui dépasse 32 Mo, abandonne l'arrivée. Le fichier complet est ensuite déposé comme un fichier du système.
- Le bureau reçoit le dépôt par un bloc (`filesTarget:`) exécuté dans le compositeur (`deferUI:`). `Desktop>>dropFiles:atX:y:` garde les chemins qui existent :
  - si l'application de la fenêtre sous le point les prend (`acceptsDroppedFiles`), il les lui accorde (`grantPath:by:`, comme le dialogue des fichiers) puis lui poste `acceptFiles:` ;
  - sinon, l'éditeur ouvre chacun des fichiers, 8 au plus.
- Les chemins viennent d'un geste de l'utilisateur, comme un choix dans le dialogue des fichiers. Ils restent non fiables : l'application qui ne les prend pas n'a rien.

*Applications*
- L'éditeur ouvre le premier fichier.
- Le tableur ouvre la première feuille `.sheet`.
- Le shell insère les chemins cités (`'…'`, apostrophe écrite `'\''`).
- `RemoteApplication` passe les chemins à l'application de sa VM (événement `files`).

**Cliquet** : `#serviceMethods` passe de 829 à 831. Il compte `Desktop >> dropFiles:atX:y:` et `NativeCellDevice class >> fs`, le seul nom des fichiers du périphérique (justifié dans `tests/sunit/inventory.st`).

**Tests** :
- `tests/sunit/display.st` : `testDroppedFilesAreChecked`.
- `tests/sunit/monolithe.st` : `testDroppedFilesGoToTheApplicationUnderThem` (shell, chemins absents ou relatifs laissés) et `testDroppedFileContentIsWrittenThenDropped` (morceaux, nom rendu sûr, morceau qui ne suit pas).
- `wasm/display-smoke.mjs` : `drop` (découpe en morceaux).

### Plusieurs fenêtres du système (#530, étape 7 de l'épique #522, 2026-12-29)

**Protocole** (version 7) :
- `{#openWindow. id. titre. l. h}` ouvre une fenêtre du système de plus (1 ≤ id < 16). Sa taille revient par `{#from. id}` puis `{#size…}`.
- `{#closeWindow. id}` la referme.
- `{#target. id}` envoie les messages de dessin suivants (damage, scroll, present, checksum, title, cursor…) à la fenêtre id. 0 désigne la principale.
- Côté assistant, `{#from. id}` précède les événements d'une autre fenêtre que la précédente. Il est ajouté par `send_buf` quand le dorsal a posé `display_from`.
- Les messages de la principale ne changent pas : une VM ou un assistant plus ancien n'en voit rien.

**Cœur C** : la fenêtre principale garde `display_image` ; les autres gardent leur image dans `wins[]`. `select_target` échange l'image courante. La fenêtre soulevée et la bande décalée ne vivent que sur la principale : leurs fonctions ne font rien sous une autre cible. `display_resize_window` est appelé par un dorsal quand une fenêtre change de taille.

**Dorsaux** :
- GTK : `make_window(id…)` fait la fenêtre, la zone de dessin et ses contrôleurs. Le numéro passe en donnée de chaque signal (`FROM(data)`). L'IME et le dépôt de fichiers restent sur la principale.
- Cocoa : `StView` porte `wid`, posé dans `display_from` à chaque événement ; `drawRect:` dessine l'image de sa fenêtre.
- Page : une seule fenêtre. Elle se dit de version 6 ; une `openWindow` reçue quand même est refermée tout de suite (`from`, `close`).

**VM** :
- `DisplaySession` :
  - enveloppe les événements d'une autre fenêtre (`{#inWindow. id. événement}`, `post:`) ;
  - `#size` d'une autre fenêtre ne change pas la taille de la principale ;
  - `target:` n'envoie que les changements.
  - `DisplaySimulator` garde une image par fenêtre (`imageOf:`).
- `Desktop>>detach:` : la fenêtre reste dans `windows` (active, au premier plan, dans son application). Elle est notée détachée (propriété `#detached`), retirée du pavage, et n'est ni composée (`drawWindowsOn:`, chemin `#active` de `drawDamaged`) ni touchée (`windowAtX:y:`).
- `Desktop>>refresh` la rend (`renderDirty` pour une fenêtre sans processus) puis la donne au périphérique (`presentWindows:`). Celui-ci la montre dans une fenêtre du système, peinte depuis son tampon par un `CellPainter` à elle. Il ouvre et referme les fenêtres du système au fil des détachements.
- Retour des événements : le périphérique les convertit en cellules de la fenêtre ; le bureau les reçoit dans le compositeur (`detachedEvent:for:`).
  - Touche : la fenêtre est activée, puis la touche suit `handleKey:`.
  - Souris : traitée par `handleMouse:` à la place de la fenêtre. La propriété `#mouseWindow` force la fenêtre visée et écarte la barre du haut et le Dock ; la rangée du titre ne fait rien.
  - Fermeture : la fenêtre est rattachée (`attach:`).
  - Taille : les bornes de la fenêtre suivent.

**Coût au terminal** : une lecture de propriété par image (`refresh`) et par événement de souris (`windowAtX:y:`, `handleMouse:`). Banc `desktop` 1,731 M par unité (1,708 M avant, référence 1,744 M), `cells` 23,1 M (référence 27,1 M), `windowmove` 39,8 M (référence 44,3 M).

**Tests** :
- `tests/sunit/display.st` : `testSystemWindowsHaveTheirImageAndEvents`.
- `tests/sunit/monolithe.st` : `testDetachedWindowLivesInASystemWindow` (montrée dans sa fenêtre, plus composée ni touchée, touche et clic reçus, refermée rattachée).
- `ffi/tests/display.st` : `testSystemWindows` (assistant réel : images par fenêtre, bornes, cible rendue).
- `wasm/display-smoke.mjs` : `windows`.

**Piège** : après un changement d'un fichier du noyau, le harnais recompile ce fichier par-dessus `kernel.stobj`. Une méthode d'un `extend` peut alors perdre contre la méthode qu'elle remplace (ici `Button>>label` de `93-i18nui.st` : `I18nTest>>testDialogCancelIsNotEditorUndo` échouait). `st/boot/regen.sh` refait l'image du noyau, et le test passe.

### Arbre d'accessibilité (#531, étape 8 de l'épique #522, 2026-12-29)

**Protocole** (version 8) :
- `{#a11y. posés. retirés. focus}` envoie l'arbre par différences. Un nœud posé s'écrit `{id. parent. rôle. nom. valeur. états. x. y. l. h}`, bornes en pixels de l'image.
- Rôles : group window label button checkbox radio combo text list item progress slider tabs tab menu. Un rôle inconnu devient `group`.
- États : 1 focus, 2 désactivé, 4 coché, 8 choisi, 16 déplié.
- `{#a11yDump}` (tests) rend l'arbre gardé.
- Le `hello` de l'assistant porte ses limites : la page dit `#(#oneWindow)`. Elle se dit donc de version 8 sans offrir de fenêtres du système (`DisplaySession>>canOpenWindows`).

**Cœur C** : il garde au plus 2048 nœuds, avec des textes de 1024 octets au plus ; un nœud mal formé est laissé. Il appelle `backend_a11y(focus_moved)`.

**Dorsaux** :
- Cocoa : un `NSAccessibilityElement` par nœud (rôle, cadre à l'écran, libellé, valeur, activé), avec ses parents et enfants. La vue rend les nœuds de premier niveau (`accessibilityChildren`) et le focus (`accessibilityFocusedUIElement`). Le focus est notifié quand il change.
- GTK 4 : un arbre à soi demanderait une sous-classe de `GtkAccessible`, que l'assistant chargé par `dlopen` sans en-têtes ne peut pas faire. Le nœud qui a le focus est donc mis dans le libellé de la zone de dessin (« bouton Valider », « case à cocher Garder (coché) », « texte : ligne… »). Il est annoncé quand le focus change (`gtk_accessible_announce`, GTK ≥ 4.14 ; symboles facultatifs).
- Page : un arbre ARIA caché (rôles ARIA, `aria-label`, `aria-checked`, `aria-disabled`, `aria-valuetext`). Une région `aria-live` dit le nœud du focus, et `aria-activedescendant` est posé sur la zone de saisie.

**VM** :
- `View` répond à `a11yRole` (`#group` par défaut), `a11yName`, `a11yValue` et `a11yFlags`. Bouton, case, choix, liste déroulante, étiquette, texte (valeur : la ligne du curseur), liste, progression et fenêtre donnent les leurs.
- `Desktop>>accessibilityNodes` parcourt les fenêtres montrées. Une vue `#group` sans nom n'est pas un nœud : ses enfants vont à son parent.
- `NativeCellDevice>>noteAccessibility` (depuis `present:`) refait l'arbre au plus toutes les 250 ms. Il garde un numéro par vue et n'envoie que les nœuds changés, les ids disparus et le focus.

**Coût** : banc `typing` 22,0 M par unité, contre 21,4 M sans l'arbre (+3 %). Au terminal, rien : le bloc n'est posé que pour le périphérique natif (`desktop` 1,746 M, référence 1,744 M).

**Tests** :
- `tests/sunit/monolithe.st` : `testAccessibilityTreeFollowsTheViews` (fenêtre, bouton, case cochée puis décochée, focus, fenêtre fermée).
- `ffi/tests/display.st` : `testAccessibilityTree` (posés, changés, retirés, mal formés, textes bornés).
- `wasm/display-smoke.mjs` : `a11y`.

**Limite** : les nœuds d'une fenêtre détachée (étape 7) ne sont pas envoyés.

### Zone en pixels dans une fenêtre (#532, étape 9 de l'épique #522, 2026-12-29)

**Choix** : une vue ne peut pas envoyer ses pixels. Une VM enfant enverrait des centaines de Ko à chaque image, et la taille d'une cellule en pixels n'est connue que de l'hôte. La vue enregistre donc son dessin en un petit programme dans l'espace en pixels de ses cellules (`PixelRecorder` : `fill`, `frame`, `text`, `image`), que l'hôte rejoue à l'échelle du rectangle (décoration `#pixels`, `PixelLook>>pixelZone:…`).
- Dans l'hôte, la taille est celle de l'écran natif (`PixelView cellPixels`, d'après le peintre du périphérique) : le rejeu est au pixel près.
- Dans une VM enfant ou les tests, elle vaut 8 × 16 par cellule, et l'hôte met à l'échelle.

**Vérification** (`PixelLook isValid: #pixels data:`, `isValidPixelOp:`) :
- taille du dessin de 1 à 4096, 4096 opérations au plus ;
- coordonnées de ±100000, couleurs RGB, cadres de 1 à 64 pixels ;
- textes de 1000 caractères au plus dans une police du thème (4 à 256 pixels) ;
- images au format de `#image` (128 × 128 au plus), affichées sur 256 × 256 au plus.

**Vue** : `PixelView` (dans `92-wyviews.st`) garde son programme tant que la taille ne change pas (`redraw` le refait). Au terminal, elle montre `alt:` ou `fallback:`. Un clic donne le point du dessin.

**Portages** :
- La fenêtre d'un graphique du Tableur (`ChartView`) dessine barres ou ligne avec le code de `#chart` (`PixelLook>>chart:…`) sur un enregistreur. Les cellules de la grille gardent `#chart`, une ligne.
- Le grand titre d'une diapositive (`SlideView`) est une opération de texte calculée comme `#slidetext` (`PixelLook class>>slideTextOp:…`).
- `#chart` et `#slidetext` restent acceptés d'une VM enfant d'avant.
- `DrawingView` et `ImageView` (#513) gardent leur image réduite ; `PixelView` est la base pour un dessin au pixel près.

**Types** : signatures de `PixelRecorder`, `PixelView`, `ChartView>>pixelsOf:in:` et des méthodes du pointeur et de l'accessibilité des étapes 4 et 8, dans `99-xtypesextracted.st`. Les planchers de Bureau-Composants (59 %) et du Tableur (57 %) tiennent.

**Tests** :
- `tests/sunit/widgetlook.st`, `PixelZoneTest` : enregistrement à la taille des cellules, rejeu en pixels (couleur au bon endroit, cadre), repli au terminal, données vérifiées, graphique du Tableur.
- `tests/sunit/deck.st` : le titre devient une décoration `#pixels`.

### Texte proportionnel avec les vraies métriques (#533, étape 10 de l'épique #522, 2026-12-29)

**`ProseView`** (`92-wyviews.st`) hérite de `PixelView` : une `PixelView` n'enregistre que du dessin, et la sélection doit le refaire à chaque changement.
- **Mise en page en pixels.** La police est celle de l'interface (`Fonts named: #sans`, et `#sansBold` pour les titres), à une taille tirée de la hauteur d'une cellule. Les largeurs viennent de `Font>>widthOf:`. La coupure se fait aux espaces quand c'est possible, et les espaces du début d'une ligne sont sautés. Les titres `# …` sont 1,5 fois plus hauts, et une puce `- …` met son texte en retrait. La mise en page est gardée tant que la largeur et le texte ne changent pas.
- **Sélection et curseur.** `xOf:in:` donne l'abscisse d'une position, et `indexAtX:y:` la position la plus proche d'un point. Le texte sélectionné est un segment à part, posé sur son fond (opération `#text` à 8 éléments : fond connu, comme le veut le rendu sans transparence). Le curseur est une barre d'un pixel.
- **Souris.** Le périphérique natif garde le dernier point du pointeur en pixels (`NativeCellDevice>>lastPointerPixels`). La vue s'en sert quand il est dans la cellule de l'événement, sinon elle prend le centre de la cellule (VM enfant, terminal, fenêtre détachée). Un mouvement qui reste dans la même cellule n'est pas envoyé au bureau : pendant un glissé, la sélection peut retarder d'un glyphe.
- **Terminal.** Le texte est coupé en cellules.
- **Ce qui reste en cellules.** `MarkdownViewer` (liens, blocs de code, défilement) n'est pas porté. `ProseView` couvre le sous-ensemble titres, puces et paragraphes. Les libellés du thème gardent leurs styles proportionnels (`Attr ui`, `system`, `mark`).

**Tests** (`tests/sunit/widgetlook.st`, `ProseViewTest`) :
- largeurs propres à chaque glyphe ;
- coupure dans la largeur, sans espace en tête ;
- titres et puces ;
- aller-retour position → point → position pour chaque position ;
- sélection à la souris et au clavier, copie ;
- décoration vérifiée, avec la sélection sur son fond ;
- repli en cellules.

### Animations courtes sans transparence (#534, étape 11 de l'épique #522, 2026-12-29)

**Principe.** Une animation est une transition entre deux images composées par le bureau, pas un état des vues : le bureau en cellules ne change pas.
- Le bureau note une transition au périphérique natif (`Desktop>>motion:`). Au terminal, rien n'est noté.
- À l'image suivante, `NativeCellDevice>>present:` garde les pixels d'avant de la zone, peint l'image, puis montre cinq images intermédiaires (16 ms chacune). Chacune est composée de pixels d'avant et de pixels d'après (fond connu, sans mélange). L'image finale est la même qu'animations coupées.

**Genres** :
- `#reveal` : dévoilée de haut en bas (menu, `openMenu:atX:y:`) ;
- `#wipe` : balayée vers la droite ou la gauche (`Switch>>toggle`) ;
- `#slide` : glisse depuis la droite (`notify:`) ;
- `#zoom` : cadres de 2 pixels de la fenêtre vers sa tuile du Dock (`minimize:`).

Au plus quatre transitions sont notées par image.

**Coupures** :
- préférence `UiSettings motion` (`on`/`off`, ligne « Animations » des Préférences, écrite dans `ui-settings`) ;
- réglage du système, message nouveau `{#motion. 0|1}` de l'assistant (version 9), envoyé après `hello` et à chaque changement :
  - GTK : `gtk-enable-animations` (par `dlsym`, facultatif), suivi par `notify::` ;
  - Cocoa : `accessibilityDisplayShouldReduceMotion`, et la notification de changement ;
  - page : `matchMedia('(prefers-reduced-motion: reduce)')` ;
  - `--headless` : `ST_DISPLAY_REDUCED_MOTION=1` ;
- assistant simulé (`DisplaySession simulated` : `isSimulated`), sauf `forceMotion:` dans les tests.

Le simulateur répond aussi `{#motion. 0}` après `hello` en version 9. `DisplaySession simulated` vaut maintenant 9.

**Coût.** Rien au terminal : seuls l'ouverture d'un menu, une notification, une réduction et une bascule appellent `motion:`, qui répond sans rien faire hors de l'écran natif.

| Banc | Mesure | Ligne de base |
|---|---|---|
| `desktop` | 1,717 M | 1,744 M |
| `decorations` | 49,8 M | 54,6 M |

**Tests** :
- `display.st` : réglage suivi, rien avant la version 9.
- `monolithe.st` :
  - un menu animé montre `motionFrames - 1` images, et son image finale a la même empreinte que sans animation ;
  - aucune image avec le réglage du système ;
  - chaque genre compose une image qui n'est ni l'avant ni l'après ;
  - préférence écrite et relue ;
  - terminal.
- `ffi/tests/display.st` : réglage après `hello`.
- `wasm/display-smoke.mjs` : `motion` (version 9 annoncée, rien pour une VM de version 8).

### Échelle par moniteur (#535, étape 12 de l'épique #522, 2026-12-29)

**Avant** : l'échelle de l'écran arrivait déjà avec `size` et la VM refaisait thème et peintre quand elle changeait (`NativeCellDevice>>resize:`). Mais rien ne l'annonçait quand la fenêtre changeait de moniteur sans changer de taille logique. Les fenêtres du système (étape 7) prenaient l'échelle de la principale.

**Dorsaux** :
- **GTK.** Un `notify::scale-factor` sur chaque zone de dessin relit la taille logique (`gtk_widget_get_width`/`height`) et refait l'image. Pour une fenêtre du système, l'échelle de son widget est envoyée.
- **Cocoa.** `viewDidChangeBackingProperties` existait déjà. Une fenêtre du système prend le `backingScaleFactor` de sa propre fenêtre, pour l'image, le dessin et le pointeur.
- **Page.** Une requête `(resolution: Ndppx)` est refaite à chaque changement. `resize` envoie `size` aussi quand seule l'échelle change.

**Cœur** :
- échelle par fenêtre (`wins[id].scale`) ;
- `display_scale_of(id)` sert au dessin et aux coordonnées du pointeur ;
- `display_resize_window_scaled` envoie `size` avec l'échelle de la fenêtre.

Le protocole ne change pas : `size` portait déjà l'échelle.

**VM** :
- L'échelle est non fiable : un entier de 1 à 8 (`NativeCellDevice class>>isScale:`), sinon l'événement est ignoré.
- Un changement d'échelle vide les caches des pixels (`PixelCache>>flush` sur `Color caches`). Les polices, lignes, icônes et décorations d'avant ne resserviront pas et prendraient la place des nouvelles.
- Une fenêtre détachée dont `size` porte une autre échelle reçoit son propre peintre (thème à cette échelle). Sa taille en cellules se compte avec lui.

**Tests** :
- `monolithe.st` :
  - changement à chaud 1 → 2 : cellules doublées, même grille ; pixels de la fenêtre identiques à ceux d'un écran ouvert à l'échelle 2 (la fenêtre seule : l'heure de la barre du haut change) ;
  - échelle forgée ignorée ;
  - fenêtre détachée à l'échelle de son moniteur, la principale inchangée.
- `wasm/display-smoke.mjs` : `scale` (devicePixelRatio 1 → 2 → 1, même à taille égale).
- `ffi/test.sh` : les fenêtres du système passent par la taille avec échelle.

## Bureau natif plus fluide avec plusieurs fenêtres (2026-12-29)

**Signalé** : sur master, en mode graphique natif, l'ouverture d'un Browser est lente, le glissé d'une fenêtre saccade, et tout ralentit quand plusieurs fenêtres sont ouvertes (Browser, inspecteur…).

**Mesure.** Un script lance le bureau sur un écran simulé (`DisplaySession simulated`, 150 × 45 cellules). Il ouvre les applications, puis joue des événements par `echo:`. Chaque phase compte les instructions de la VM, sous le profileur. Trois causes ressortent.

**1. Chaque image comparait toutes les décorations de l'écran.** Un mouvement du pointeur, un réveil ou un mouvement pendant un glissé faisaient comparer à `CellPainter>>paint:` la liste entière des décorations à celle de l'image précédente, même quand rien n'avait changé. Le coût grandissait avec le nombre de fenêtres. Le profil donnait 84 % du temps dans `paint:`, dont `SequenceableCollection>>=` et `Rect>>=`.

Correctif : `paint:` sort tout de suite quand rien n'a changé, c'est-à-dire :
- aucune cellule ;
- aucun calque déplacé ;
- les mêmes décorations, soit la même collection de l'écran et de la même taille (`sameDecorationsAs:`) — `Screen>>decorate:…` ajoute, un effacement en fait une nouvelle ;
- le curseur au même endroit.

**2. Toute fenêtre d'application redessinée recomposait tout l'écran.** Chaque bloc posté à une application (touche, clic) redessine ses fenêtres, puis appelle `Desktop>>noteRendered` : `damage := #composite`. Le compositeur faisait alors `draw`, c'est-à-dire :
- toutes les fenêtres recopiées depuis leurs tampons ;
- le dock et la barre du haut ;
- les fenêtres sans processus redessinées en entier.

Le chemin `#active` ne recomposait que la fenêtre active, mais il excluait les fenêtres asynchrones, donc toutes les applications.

Correctif :
- `Application>>renderWindows` passe ses fenêtres à `noteRendered:` (gardées sous `withoutInterrupts`, prises par `takeRendered`).
- `Desktop>>drawRendered:` recompose en entier, de l'arrière vers l'avant, ces fenêtres et toutes celles posées sur l'une d'elles, bornes et ombre comprises (`shadowRectsOf:`). Les ombres d'avant de ces fenêtres sont d'abord retirées.
- Ce chemin n'est pris que si rien n'est peint par-dessus les fenêtres (`canDrawRendered`) : menu, bulle, notification, objet glissé, plein écran ou fenêtre agrandie.

Ne recomposer que les rectangles touchés donnait les mêmes cellules, mais pas les mêmes pixels. Les décorations des fenêtres du dessus étaient coupées en morceaux, et un morceau prend le fond de sa première cellule (`CellPainter>>paperOf:on:`), pas celui de la décoration entière. Recomposer les fenêtres en entier redonne la découpe du dessin complet.

**3. Le lâcher d'une fenêtre soulevée repeignait tout.**
- **Avant** : `dropLifted` posait `damage := #all`, puis le peintre repeignait la fenêtre à sa nouvelle place (175 M instructions).
- **Maintenant** :
  - le bureau, déjà peint sans elle pendant le glissé, ne recompose qu'elle (`#dropped`, puis `drawRendered:`) ;
  - le peintre repose les pixels gardés à l'appui (`NativeCellDevice>>lift:on:`, `CellPainter>>keepLifted:on:` et `placeLiftedBy:dy:on:`), avec le rendu des cellules (`Screen>>renderedRowsIn:` et `putRendered:of:from:at:`) et les décorations entières dans la fenêtre.

  La comparaison suivante repeint ce qui diffère :
  - les cellules changées pendant le glissé ;
  - les décorations à cheval, gardées entières dans la liste du peintre pour que leurs morceaux soient repeints ;
  - le curseur ;
  - les bords d'un texte proportionnel voisin.

  Le rectangle reposé est envoyé à l'assistant avec les dommages de l'image suivante.

**Autre** : `PixelCache>>copyOf:` crée la copie à sa taille, au lieu de l'agrandir pendant la copie.

**Mesures** (instructions de la VM, écran simulé de 150 × 45 cellules, applications dans leur processus) :

| Cas | master | maintenant |
|---|---|---|
| 100 mouvements du pointeur, 5 fenêtres | 314 M | 80 M |
| une frappe dans le Workspace, 3 fenêtres | 23,6 M | 15,4 M |
| lâcher d'une fenêtre de 84 × 26 | 175 M | 80 à 134 M |

Un mouvement pendant un glissé coûte environ 1,3 M (l'assistant déplace les pixels). L'appui (`lift:`) repeint encore tout l'écran sans la fenêtre (60 M).

**Restes** :
- L'ouverture d'un Browser coûte environ 900 M instructions sur une VM qui vient de démarrer. Les deux tiers sont la première peinture, avec des glyphes encore rastérisés. Le reste est le Browser : `SystemDictionary>>allClasses` trié deux fois, la hiérarchie.
- Une frappe repeint encore toute la fenêtre de l'application (`renderWindows` redessine chaque fenêtre en entier quand aucune vue n'est marquée).

**Tests** : `GlitchTest>>testPartialCompositionEqualsFullDraw:` (`tests/sunit/glitches.st`, 4 graines de 40 pas). Les opérations sont tirées au hasard :
- fenêtres ouvertes, fermées, activées, déplacées ;
- une fenêtre changée puis recomposée seule (`renderOne`, par `noteRendered:`) ;
- une fenêtre soulevée puis lâchée plus loin (`liftDrop`).

Après chaque pas, l'image peinte pas à pas doit être celle d'un peintre neuf, et l'écran celui d'un dessin complet du bureau. Un échec nomme les cellules, les décorations ou l'englobant des pixels qui diffèrent.

## Partie transparente d'une fenêtre glissée (2026-12-29)

**Signalé** : après le glissé d'une fenêtre, la rangée du titre hors de l'onglet (transparente : on y voit ce qui est dessous) montre ce qui était sous la fenêtre à son ancienne place. Elle se corrige d'elle-même une dizaine de secondes plus tard.

**Cause.** Le glissé au pixel près travaille sur un tampon de pixels pris à l'appui, rangée du titre comprise :
- l'assistant déplace ce rectangle avec le pointeur ;
- au lâcher, le peintre le repose avec le rendu des cellules d'avant (`CellPainter>>placeLiftedBy:dy:on:`, PR #540).

La partie transparente n'appartient pourtant pas à la fenêtre. Là où les cellules de dessous sont les mêmes aux deux places, rien ne la repeint, et les pixels de l'ancienne place restent jusqu'à ce qu'autre chose repeigne ces cellules. Mes scénarios (écran simulé, puis assistant réel `--headless` avec une copie qui écrit son image) donnent une image juste après le lâcher ; le cas signalé dépend de ce qu'il y a dessous.

**Correctif** : la partie transparente est rafraîchie d'après la position, jamais tirée du tampon.
- `Desktop>>seeThroughOf:` : la rangée du titre hors de l'onglet, en cellules.
- `NativeCellDevice>>lift:on:hole:` la passe :
  - au peintre (`keepLifted:on:hole:`), qui l'invalide au lâcher au lieu de la reposer ; les décorations qui la touchent ne sont pas déplacées avec la fenêtre ;
  - à l'assistant, par un message nouveau du protocole, version 10 : `{#liftHole. x. y. l. h}`, en pixels de l'image à la place du `lift`, borné au soulevé. Pendant le glissé, l'assistant ne dessine pas la fenêtre dans cette zone, où l'on voit son image dessous à la position courante (`display-core.c`, donc GTK et Cocoa, et `web/www/display.js`).
- La VM n'envoie `liftHole` qu'à un assistant de version 10 ou plus (`DisplaySession>>canLiftHole`).

**Tests** :
- `NativeGlitchesTest>>testDroppedWindowRepaintsItsSeeThroughPart` : des pixels barbouillés dans la zone à l'appui ne la suivent pas au lâcher ; le test échoue sans le correctif.
- `ffi/tests/display.st` `testLiftHoleShowsTheImageBelow` : image montrée (avec la fenêtre soulevée) et empreinte, zones mal formées.
- `wasm/display-smoke.mjs` : la zone montre l'image dessous, le reste du soulevé est dessiné.

**Reste** : une rangée de texte proportionnel d'une liste du Navigateur (« Bureau-Composants », « Bureau-Traductions ») est parfois peinte décalée de quelques pixels par la peinture incrémentale, mais pas par un peintre neuf. Ce défaut existe avant tout glissé ; le lâcher le recopie avec la fenêtre.

## Fenêtre qui s'ouvre, menus surgissants rapides et à la NeXT (2026-12-29)

**Fenêtre ouverte avec une rangée de titre blanche.** Tant que l'application n'a pas dessiné son tampon à la taille de la fenêtre (un Navigateur qui s'ouvre), `Window>>compositeOn:clip:` remplissait de blanc toute la fenêtre, y compris la rangée du titre hors de l'onglet, qui est transparente. Quand le tampon arrive, seule la fenêtre est recomposée, et cette partie n'est jamais recopiée : le blanc restait. Maintenant, à l'écran natif, seuls l'onglet et le corps sont remplis. Test : `NativeGlitchesTest>>testWindowWithoutBufferKeepsItsSeeThroughPart` (il échoue sans le correctif).

**Menus surgissants lents.** Profil de l'ouverture du menu d'un Navigateur (clic droit, bureau en marche, assistant simulé) : 2,6 milliards d'instructions, dont la moitié dans `PopupMenu>>mnemonics`.
- `labelOf:` les demandait pour chaque entrée dessinée, et elles étaient recalculées à chaque fois : un dessin quadratique, en locale anglaise. Elles sont maintenant gardées pour le tableau d'entrées montré (propriété `#mnemonics`, clé : l'identité du tableau).
- À la première ouverture, près de la moitié du reste allait au texte des cellules sous le menu, que son image cache ensuite. Une décoration ordinaire (pas un calque) est opaque sur tout son rectangle : `PixelLook>>imageOf:…` part d'une forme remplie du fond.
  - Quand un menu est dessiné en entier dans l'image (`fresh`), `CellPainter>>spans:without:on:` retire ses cellules des plages à peindre.
  - Une plage n'est coupée qu'au bord d'une suite de texte proportionnel (`isRunEdge:row:cells:width:`) ; sinon elle reste entière.
  - Limitée aux menus : sous toute décoration fraîche, les morceaux de rangées coupées manquaient le cache des rangées entières (banc `decorations` +8 %).
  - **Pieces are not cached** (`spans:without:on:cut:`, `paintRow:from:to:of:cache:`). Under `ST_GC_STEP=200 ST_GC_YOUNG=65536`, `glitches.st` filled the 64 MB heap (trap 2), while it passes on master. The cut pieces each entered the row cache and filled it faster. Each reset of that cache leaves up to four screens of pixels for the collector, and stepped marking collects them too late. Pieces cut beside a menu are now painted without entering the cache. Benches unchanged: `decorations` 52.79 M per unit, `desktop` 1.78 M.

Mesures, deux Navigateurs ouverts, clic droit dans le second (temps de composition et de peinture du bureau, horloge réelle) :

| Ouverture | Avant | Après |
|---|---|---|
| Première (instructions, profil) | 2,4 milliards | 1,3 milliard (puis environ 260 ms) |
| Suivantes | 397 ms | 60 ms |

Bancs : `desktop` -1,3 %, `decorations` -3,3 %, `stcompile` -3,3 % par rapport à la ligne de base. `gc` est à +3,7 % : les sélecteurs ajoutés font grandir la table des symboles, que chaque collecte mineure parcourt en entier (`gc-map-roots!` : 43 M → 72 M d'instructions pour 40 collectes ; le travail de copie ne change pas). C'est un effet de seuil, comme `stcompile` après la PR #540 ; à corriger dans le GC. Test : `testMenuOverTextPaintsLikeAFullRepaint` (thèmes Platine et Nuit : ouverture, changement d'entrée, fermeture identiques à un repeint complet).

**Menus surgissants à la NeXT.** Quand les menus sont ceux de NeXT seulement (`menus vertical`, préréglage du thème Nuit), `Desktop>>openMenu:atX:y:` donne au menu surgissant le style `#vertical` : titre noir (l'application active, sinon « Bureau » : `popupMenuTitle`), rangées en relief, sous-menus en cascade, sans traits entre les groupes, comme le menu ≡. Test : `testPopupMenuFollowsTheNextMenus`.

Les tests de ces correctifs sont dans `tests/sunit/nativeglitches.st` : avec eux, `monolithe.st` arrivait au bout du tas du harnais (64 Mo ; caches des polices et des rangées gardés d'un test à l'autre, dans leur budget), et une variante de la peinture tombait sur un trap 2.

## Shared vector engine, package Vectoriel (Apprendre step 4, #743; 2027-01-02)

Extracted from the Apprendre epic (#753) into its own PR, so that Apprendre (#754) and City Hall (#738) both use it.

What was there first:
- Master has the pixel pieces: `Path`, `Rasterizer` and `Coverage` (91-raster), `Form`, `PixelView`
  and `PixelRecorder` (the `#pixels` decoration), and a small SVG path parser for icons. It has no
  general drawing engine.
- The City Hall branch (steps 0-3) has none yet either; its vector step (8) is not done.
So the engine is new, generic and shared: `st/kernel/93-vector.st`, package *Vectoriel* (requires
*Bureau*), category *Bureau-Vectoriel*.

Design:
- A scene is data: shapes with a style, in units (y downwards).
- The SVG text is the reference form. Numbers are rounded to hundredths, so the text and the
  fingerprint are the same on every machine.
- Rasterisation is in Smalltalk on the kernel's `Path` and `Rasterizer`: nothing new in the
  runtime, no primitive.
  - Each shape is filled and then stroked, in order. A stroke is built as an outline: segments as
    quadrilaterals, circles and rectangles as rings.
  - Each shape is rasterised over its own bounding box only. Rasterising every shape over the whole
    form made the 200 squares of a 120 % figure far too slow at the size of a native pane.
  - Texts blend their glyph coverages over the drawing. An opaque line form would erase lines under
    the label's box.
  - Forms are cached in `Color caches`, kind `#vectors`, by fingerprint and size.
- Console: the scene without its texts is rasterised at 2 × 4 pixels per cell. A pixel far from the
  background becomes a Braille dot, so light fills stay blank. Texts are written as characters at
  their place.
- Native: `VecView` is a `PixelView`. It records the raster as `#image` operations in tiles of at
  most 128 × 128. These operations already exist and are bounded and checked by `PixelLook`, so the
  display protocol, the web page and child VMs need no change.

Geometry with constraints (`st/kernel/93-vectorfigure.st`, the step's done-when):
- `GeoFigure` holds named elements in their order of definition. A move recomputes them all in that
  order, with exact arithmetic (kernel fractions), so `violations` checks each constraint by exact
  equality.
- A refused move restores the earlier positions.
- `GeoView` is a `VecView`.
  - The mouse picks the nearest movable point within 6 units and drags it.
  - Space cycles through the movable points; Tab stays the focus key of the window.
  - The arrow keys move the chosen point by one unit; a point on a segment is projected back onto it.

Tests:
- `tests/sunit/vector.st`, 22 tests:
  - SVG text, rounding, escaping, fingerprints;
  - raster: fill, background and stroke pixels, determinism, cache;
  - Braille;
  - tiles valid for `PixelLook isValidPixelOp:`;
  - groups;
  - eleven bad scenes and the shape bound.
- `tests/sunit/vectorfigure.st`, 16 tests:
  - exact constructions (centroid as the intersection of two medians, foot, point on a segment);
  - four moves that keep every constraint;
  - sliding and clamping on a segment;
  - a constructed point cannot be moved;
  - a refused move changes nothing;
  - parallel lines;
  - seven bad definitions;
  - manipulation with the keyboard and the mouse;
  - **done when**: a figure manipulated with the keyboard keeps its constraints, with the checksum of
    its console form (Braille text) and of its native form (raster digest).
