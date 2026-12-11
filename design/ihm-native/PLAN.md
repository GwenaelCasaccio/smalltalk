# Plan : IHM native « Monolithe »

Validé le 2026-12-10 avec les choix proposés : A, GTK 4 ; B, TrueType puis CFF ; C, une arborescence à deux rendus. Le thème est fixé par les maquettes de ce répertoire (`README.md`). Suivi et mesures : [`docs/journal/ihm-native.md`](../../docs/journal/ihm-native.md).

Restes faits après le plan (2026-12-11) : barre des blocs du shell en décoration, `scrollSide` transmis aux applications dans leur VM, première image du bureau natif dans la page ≈ 1 s (caches du rendu dans l'image de la page).

État : étapes 0 (mesures), 1 (`91-pixels.st`), 2 (`91-raster.st`), 3 (`91-fonts.st`), 4 (`91-icons.st`), 5 (`91-display.st`, `ffi/st-display`) 6 (`91-theme.st`, `93-desktopnative.st` : le bureau en cellules peint dans la fenêtre native) 7 (`91-widgetlook.st` : décorations en pixels des boutons, cases, radios, interrupteurs, progressions) 8 (`93-desktopmonolithe.st` : cadre des fenêtres, barre des menus, menus verticaux et détachés, Dock, icônes du bureau, barres de défilement, Préférences) 9 (décorations des applications dans leur VM, cache des images des décorations, banc `decorations`) 10 (écran natif de la page web : `display.js`, socket réservée `st-display:0`) et 11 (guide `docs/ihm-native.md`, règles d'`AGENTS.md`) faites : **plan terminé**.

Les mesures ajoutent au plan :

- caches de glyphes et d'icônes rangés dans l'image du noyau, préchauffage de basse priorité, dessin direct par plages pour les couleurs rares (étapes 3 et 4) ;
- rastérisation en virgule fixe (étape 2) ;
- défilement par décalage de l'image de la fenêtre (étapes 7 et 8) ;
- canevas en pixels qui accepte d'abord le protocole des cellules, pour que toute application tourne en natif avant d'avoir son vrai rendu (étapes 6 et 9).

## Décisions déjà prises

- Rendu **entièrement en Smalltalk** : formes, rastérisation des polices et des icônes, composition. Aucune primitive d'accélération nouvelle ; les copies de lignes passent par la copie par blocs existante (`primReplaceFrom:to:with:startingAt:`).
- **Polices vectorielles** embarquées (TeX Gyre Heros, IBM Plex Mono, JetBrains Mono), lissage en niveaux de gris.
- **Icônes vectorielles** (chemins), pas d'images.
- Défilement **à gauche ou à droite**, menus **en barre ou verticaux** (avec menus détachés), **Dock et icônes du bureau**, icônes du bureau **libres ou alignées sur une grille** : des réglages.
- Échelle quelconque, arrondie au pixel ; sobre par défaut.
- Menus verticaux : une entrée se choisit par son **raccourci** affiché à droite (à la NeXT), pas par son initiale ; la règle des initiales reste pour la barre de menus.

## Idées qui rendent le Smalltalk assez rapide

1. **Aucune transparence dans le thème** : tout texte et toute icône se posent sur un fond uni connu. On compose donc une fois chaque glyphe et chaque icône avec ses deux couleurs (encre, fond), on garde le résultat en cache, et dessiner revient à **copier des lignes d'octets** : une copie par blocs par ligne, sans calcul par pixel.
2. **Rectangles pleins** : une ligne préparée une fois, recopiée sur la hauteur.
3. **Trames** : deux lignes préparées (paire, impaire), recopiées en alternance.
4. **Dommages seulement** : chaque fenêtre garde son image (backing store) ; on ne redessine que les rectangles modifiés, et on n'envoie à l'écran que ceux-là.
5. **Le calcul par pixel** (rastérisation d'un contour) n'a lieu qu'au premier dessin d'un glyphe ou d'une icône à une taille donnée ; le JIT des méthodes le prend en charge.

Le rendu étant en Smalltalk, il est **déterministe** : le même sur tous les hôtes, natif ou web. On peut donc le tester dans le harnais par empreinte des pixels.

## Étapes

### 0. Étude et mesures (rien de livré, des chiffres)

- Coût en instructions de la VM et en temps réel :
  - copie d'une ligne de 1280 pixels ;
  - remplissage plein écran par lignes copiées ;
  - boucle par pixel avec le JIT ;
  - prototype de rastérisation d'un glyphe de 12 px ;
  - débit d'un tube vers un processus fils pour une image de 1280×800×4 octets.
- Fixer les objectifs à tenir, à confirmer par les mesures :
  - écho d'une frappe à l'écran en moins de 16 ms ;
  - redessin d'un écran plein, caches chauds, en moins de 50 ms ;
  - premier dessin d'une fenêtre de code, caches froids, en moins de 300 ms.
- Trancher les trois choix ouverts (voir en fin de plan).

### 1. Images et canevas en pixels

- `Form` : largeur, hauteur, octets BGRA dans un `ByteArray`, pas de ligne.
- `Color` : couleurs du thème, en entiers 32 bits.
- `PixelCanvas`, avec le protocole de `Canvas` là où il a un sens :
  - origine, rectangle de découpe, sous-canevas ;
  - `fill:`, `hline`, `vline`, cadre, relief et creux (`raised:`, `sunken:`), trame 2×2 ;
  - copie d'une `Form` sur une autre, avec découpe ;
  - liste des dommages : réunion de rectangles, fusion bornée.
- Tests : empreinte SHA-256 des pixels (déterministe), bornes (rectangles vides, hors champ, tailles 0 et maximales).
- Bancs : remplissage, copie, trame.

### 2. Rastérisation de contours

- `Path` :
  - segments, courbes quadratiques et cubiques ;
  - aplatissement adaptatif, borné en nombre de segments ;
  - transformation (échelle, translation).
- Rastériseur par accumulation d'aire signée (la méthode de font-rs et fontdue) :
  - sortie : une couverture 8 bits ;
  - règles non nulle et pair-impair ;
  - contour (stroke) des segments convertis en polygones, pour les icônes.
- Composition de la couverture en BGRA avec deux couleurs, puis cache.
- Calage au pixel : les coordonnées entières de la grille restent entières à toute échelle (règle « traits d'épaisseur entière »).
- Tests :
  - formes de référence (carré, cercle, triangle) comparées à leur aire exacte ;
  - empreintes ;
  - tailles 1 px et très grandes ;
  - chemins dégénérés.

### 3. Polices

- Lecteur TrueType en Smalltalk :
  - tables `head`, `hhea`, `maxp`, `cmap` (formats 4 et 12), `loca`, `glyf` (glyphes composés compris), `hmtx`, `kern` ;
  - plus tard `GPOS` pour les paires.
- Lecteur **CFF** (charstrings Type 2) pour les `.otf`, dont TeX Gyre Heros. Voir le choix B : il peut être évité.
- Octets non fiables (une police peut venir de l'utilisateur), selon les règles d'`AGENTS.md` :
  - chaque taille et chaque décalage est borné par ce qui reste à lire ;
  - une erreur est une `FontError`, jamais une autre `Error` ni un trap ;
  - cible de fuzz `font` dans `fuzz/run.sh`, défauts trouvés dans `tests/sunit/fuzzregressions.st`.
- Métriques : avance, approche, ligne de base, hauteur d'x. Calage léger : la ligne de base et la hauteur d'x tombent sur un pixel, sans hinting des glyphes.
- `Font` et le cache des glyphes, par (police, taille × échelle, encre, fond), borné, vidé au changement de thème.
- Mesure et dessin du texte : UTF-8, tabulations, points de suspension, souligné ondulé des erreurs.
- Polices embarquées avec le noyau (`build.rs`, comme les `.st`) et leurs licences (GUST, OFL) dans `st/fonts/`.
- Tests : glyphes connus (avances, empreintes), texte mixte, caractère absent (glyphe .notdef), polices tronquées ou forgées.

### 4. Icônes vectorielles

- Format : une DSL Smalltalk de chemins, plus un sous-ensemble du `d` de SVG (`M L H V Q C Z`) pour reprendre des dessins existants.
  - Grille de 16 ou 32 unités.
  - Chaque remplissage nomme un rôle de couleur (encre, papier, face, ombre, jaune, danger) : les icônes suivent la variante, et la variante 1 bit les rend en noir et blanc.
- Premier jeu, repris des maquettes : application, Workspace, navigateur, Transcript, Shell, inspecteur, débogueur, base objet, conteneurs, disque, dossier, corbeille, alertes (question, attention, arrêt). Ensuite des tracés plus fins que les cartes 16×16.
- Cache par (icône, taille, échelle, variante).
- Galerie dans l'outil « Galerie des composants ».

### 5. L'écran natif : un assistant d'affichage

- `ffi/st-display`, petit programme C de la même famille que `st-ffi` :
  - codec Wire partagé, tubes, décodeur fuzzé, construit hors de cargo, job CI ;
  - ouvre une fenêtre (choix A) et garde une image de l'écran ;
  - reçoit des **rectangles de dommages** (position, taille, pixels) et les affiche ;
  - renvoie les événements : touches (avec modificateurs, sans perte), souris, molette, redimensionnement, facteur d'échelle de l'écran, focus, fermeture, presse-papiers.
- Côté Smalltalk :
  - `DisplaySession` : envoi des dommages, lecture des événements, traduits en `Key` et `MouseEvent` existants mais en pixels ;
  - `DisplaySimulator` en mémoire, comme `FfiSimulator`, pour le harnais (déterministe).
- Pas de primitive nouvelle : `Job` et les tubes existent.
- Lancement : `st --gui=native` (et `:gui native` au REPL) ; `--gui` seul reste le bureau du terminal.
- Mesures : débit, latence d'un aller-retour clavier → écran.

### 6. Thème et « look » en Smalltalk

- `MonolitheTheme` :
  - les jetons de `theme.css` : couleurs des trois variantes, métrique en points, polices ;
  - les réglages : variante, fond du bureau, côté du défilement, mode des menus, échelle ;
  - réglages gardés dans `~/.st/ui.st`, comme `ui-language`.
- **Une seule arborescence de vues, deux rendus** :
  - les widgets actuels délèguent leur dessin et leur taille préférée à un *look* : `TerminalLook` reprend le code d'aujourd'hui sans le changer, `PixelLook` dessine Monolithe ;
  - les applications ne changent pas ;
  - `tests/tui.rs` doit passer à l'identique.
- Unités de mise en page :
  - en terminal, une cellule ;
  - en natif, des pixels ;
  - `Constraint fixed: n` se lit en largeurs moyennes de caractère (largeur) ou en lignes (hauteur) de la police du widget, ce qui garde le sens des tailles des applications existantes.
- Les widgets à grille de texte (éditeur, listes, tables, journaux) gardent leurs coordonnées en lignes et colonnes, converties par les métriques de leur police (le code est en chasse fixe).

Fait (2026-12-11), par une transition plus simple que la délégation widget par widget :

- les vues gardent leur protocole de cellules ; l'écran de cellules est **peint en pixels** par `CellPainter` (`91-theme.st`), aux couleurs du thème, cellules changées seulement (la différence vient du rendu existant) ;
- le bureau passe par un **périphérique** : `TerminalDevice` (les appels d'avant) ou `NativeCellDevice` (`93-desktopnative.st`) ; `st --gui=native` ouvre le bureau entier, toutes ses applications, dans la fenêtre native ;
- les réglages sont dans `~/.st/ui-settings` (texte « clé valeur », jamais évalué : pas un `.st`) ;
- les unités de mise en page restent des cellules (cellule = avance et hauteur de la police du code) ;
- le dessin des widgets en pixels (le *look* Monolithe : onglets, reliefs, barres de défilement) vient à l'étape 7, par-dessus leurs rectangles de cellules.

### 7. Widgets natifs

- Dessin `PixelLook` de chaque composant :
  - bouton (normal, pressé, focus, défaut, désactivé), case en croix, radio en losange ;
  - champ, liste, table, arbre ;
  - navigateur en colonnes (NeXT) ;
  - onglets, curseur, progression, bulle ;
  - barre de défilement (flèches groupées, gauche ou droite) ;
  - menus déroulants ; dialogues et alertes.
- Éditeur de texte en pixels : sélection jaune pâle, curseur, coloration, défilement fluide par lignes.
- Souris en pixels : appui, glisser, double clic, molette.
- Tests : empreintes par composant et par état, dans les trois variantes ; navigation au clavier.

Fait (2026-12-11) : les composants notent une **décoration** sur leurs cellules (`Canvas>>decorate:rect:data:`), que seul l'écran natif peint, opaque, par-dessus (`PixelLook`) : bouton, case, interrupteur, radio, progression. Barres de défilement, onglets, menus, dialogues, sélection du texte et souris au pixel passent à l'étape 8 avec les fenêtres.

### 8. Bureau natif

- Fenêtres :
  - onglet BeOS **déplaçable** et empilement des onglets (commande « Empiler ») ;
  - cases GEM (fermer, plein écran) et réduire en tuile ;
  - rayures de la fenêtre active, ligne d'info ;
  - barre de redimensionnement NeXT, ombres dures ;
  - dialogues attachés à leur fenêtre.
- Compositeur natif : le modèle actuel (compositeur à la priorité 6, un processus par application). Une image par fenêtre, composition par dommages, le compositeur n'attend jamais une application.
- Menus :
  - barre GEM (titre de l'application, coin d'état façon Deskbar) ;
  - **ou** menus verticaux NeXT (sous-menus attachés, raccourcis à droite) ;
  - menus **détachés** dans les deux modes.
- Dock : tuiles des applications (lancer, ramener, pastille, badge), fenêtres réduites, menu de chaque tuile.
- Icônes du bureau : disques, base objet, conteneurs, dossiers, corbeille ; placement **libre ou sur une grille** (réglage, commande « Aligner »).
- Application « Préférences » pour les réglages du thème.

Fait (2026-12-11), par décorations comme l'étape 7 :

- cadre des fenêtres : onglet, rayures, cases du GEM, barre de NeXT ;
- barre des menus, menus verticaux (réglage `menus`) et détachés ;
- Dock : lanceur et fenêtres ;
- icônes du bureau, sur une grille ou libres (réglage `icons`, « Aligner ») ;
- barres de défilement à droite ou à gauche ;
- application Préférences.

Restent :

- l'onglet déplaçable le long du titre et l'empilement des onglets ;
- les fenêtres réduites dans le Dock, pastilles et badges ;
- les ombres dures ;
- les dialogues attachés ;
- la trame du bureau en 1 bit ;
- la place des icônes gardée d'une session à l'autre.

### 9. Applications et VM séparées

- Faire passer les outils existants en natif (Workspace, navigateur, Transcript, inspecteur, débogueur, Shell, éditeur, plans, discussion, conteneurs…) et corriger ceux qui dessinent en cellules à la main.
- Le navigateur de classes prend la forme en colonnes, réglable (colonnes ou volets actuels).
- Applications dans un vat léger : rien de spécial, même VM.
- Applications dans leur VM (`RemoteWindow`) : la VM de l'application dessine dans sa propre `Form` et envoie ses **dommages** au compositeur, par le même format que vers l'assistant d'affichage.
- Mesure du coût.

Fait (2026-12-11), autrement que prévu ci-dessus : l'enfant n'envoie pas de pixels. Il envoie ses **décorations** avec ses rangées de cellules, et l'hôte les peint avec son propre peintre. C'est le même chemin que pour une fenêtre locale, sans image à transporter, et le thème reste celui de l'hôte.

- Les outils existants passent en natif sans changement : ce sont des vues en cellules et des composants qui notent leurs décorations.
- Le navigateur de classes est déjà en colonnes (catégories, classes, côtés, sélecteurs, source dessous).
- Coût : banc `decorations` ; les images des décorations sont gardées.

Restent :

- ~~la barre de défilement dessinée à la main par le shell (blocs dépliés)~~ : faite après le plan (décoration `#scroll`, côté du thème, clic sur la barre) ;
- ~~un changement de `scrollSide` pendant qu'une application tourne dans sa VM~~ : fait après le plan (notification `settings` vers l'enfant).

### 10. Page web

- `WebPlatform` : un `<canvas>` dans la page reçoit les mêmes rectangles de dommages (`putImageData`) et renvoie les événements.
- Le rendu reste en Smalltalk dans la VM WASM, donc le même pixel pour pixel.

Fait (2026-12-11) : `Platform current displayTransport:` donne le transport de l'écran. Le binaire lance l'assistant ; la page ouvre une socket vers l'adresse réservée `st-display:0`, que `web/www/net.js` envoie à la page au lieu du relais. `web/www/display.js` parle le protocole de `ffi/st-display` sur un `<canvas>`. Aucune primitive, aucune op `Sys` nouvelle. `?gui=native` ouvre le bureau natif au démarrage, avec un tas de 64 Mo. Test `wasm/display-smoke.mjs` (CI, job `wasm`) ; capture `captures/etape10-page.png`, prise dans Chromium.

### 11. Documentation, journal, cliquets

- Guide `docs/ihm-native.md` (utilisation, réglages, écrire un look ou une icône), entrée de journal par étape (mesures).
- `AGENTS.md` : règles nouvelles (pas de transparence, dessin par copies de lignes, octets de police non fiables, empreintes des tests).
- Bancs dans `bench/` (instructions par unité) : remplissage, texte chaud et froid, composition d'une fenêtre.

Fait (2026-12-11) : guide `docs/ihm-native.md` (ouvrir, réglages, fonctionnement, écrire une décoration ou une icône, bancs, tests) ; `AGENTS.md` : ligne du tableau, règles des décorations (seulement sous `isDecorating`, genre déclaré et vérifié dans `PixelLook`, pas de transparence ni de primitive de rendu, empreintes plutôt que captures), polices et décorations parmi les octets non fiables, piège du premier programme en échec, commande de l'écran de la page. Les bancs étaient faits au fil des étapes (`pixels`, `raster`, `fonts`, `icons`, `cells`, `decorations`).

## Choix à trancher (étape 0)

**A. Fenêtre de l'hôte.**
- **Proposé :** GTK 4 dans `st-display`. GLib et GTK sont déjà requis par l'assistant du FFI ; GTK donne le presse-papiers, le facteur d'échelle et les méthodes de saisie (IME), et marche sous Linux (Wayland, X11) et macOS.
- Autre possibilité : SDL 2, plus petit, mais il faudrait refaire le presse-papiers et la saisie.
- Autre possibilité : le FFI GTK actuel sans assistant nouveau. Il lui manque les tableaux, les structures et les rappels, et chaque image devrait traverser l'introspection : plus lourd.

**B. Format des polices.**
- **Proposé :** TrueType (`glyf`) d'abord, avec IBM Plex Mono et JetBrains Mono qui existent en `.ttf`.
- Pour la voix Helvetica, deux options :
  - lire aussi CFF, pour garder TeX Gyre Heros ;
  - prendre une grotesque libre en `.ttf`, comme Arimo ou Liberation Sans, moins proche d'Helvetica.

**C. Unité de mise en page.** L'arborescence unique à deux looks est proposée ci-dessus. L'étape 0 vérifie, widget par widget, combien de code suppose des cellules. Si c'est trop, on fait une boîte à outils native à part, qui garde le même modèle d'`Application`.
