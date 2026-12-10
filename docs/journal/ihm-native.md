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
