# Monolithe : thème de l'IHM native (maquettes)

Maquettes du thème d'une future IHM native (pixels, pas terminal), mélange de NeXTSTEP, d'Atari ST (GEM) et de BeOS. Rien n'est encore branché sur la VM : ce sont des pages HTML statiques, sans dépendance ni réseau, à ouvrir dans un navigateur.

| Page | Contenu |
|---|---|
| `index.html` | principes, ce que chaque système apporte, palette, reliefs et trames, typographie, métrique |
| `composants.html` | boutons, cases, radios, champs, listes, navigateur en colonnes, onglets, curseurs, menus, bulles, alertes |
| `fenetres.html` | anatomie annotée d'une fenêtre, active et inactive, onglets empilés, dialogue attaché, fenêtres réduites |
| `bureau.html` | écran complet de 1280×800 : barre de menus, Dock, icônes, navigateur, Workspace, Transcript |
| `theme.css` | les jetons (variables CSS), puis les composants |
| `ui.js` | barre de navigation, choix de la variante et de l'échelle, icônes 16×16 en pixel art |

Réglages, dans la barre du haut des pages (gardés d'une visite à l'autre, ou dans l'URL : `?theme=nuit&menus=next`) :

| Réglage | Valeurs | Touche |
|---|---|---|
| `theme` (variante) | **platine** (claire, sobre, par défaut), nuit (NeXT sombre), gem (noir et blanc pur) | `1` `2` `3` |
| `desk` (fond du bureau) | **gris**, vert (GEM), ardoise (NeXT) | |
| `scroll` (défilement) | **right**, left (comme NeXT) | `s` |
| `menus` | **bar** (barre du GEM), next (menus verticaux de NeXT) | `m` |
| `zoom` (échelle) | **1**, 1.25, 1.5, 2 | `z` |

À l'échelle 1, 1 px CSS = 1 pixel de l'écran natif.

## Décisions prises

- **Polices vectorielles** (pas de bitmap), embarquées : voir [Polices](#polices).
- **Défilement à gauche ou à droite** : un réglage.
- **Menus** : barre en haut (GEM) ou menus verticaux (NeXT), un réglage ; dans les deux modes, un menu se **détache** en petit menu flottant.
- **Dock et icônes du bureau** : les deux. Le Dock pour les applications et les fenêtres réduites, les icônes pour les disques, la base objet, les conteneurs et la corbeille.
- **Échelle quelconque**, arrondie au pixel : voir [Échelle](#échelle).
- **Sobre par défaut** : Platine sur un bureau gris neutre ; le jaune n'apparaît qu'à l'onglet actif et au focus. Le vert du GEM et l'ardoise de NeXT restent au choix.

## Ce que chaque système apporte

- **NeXTSTEP** : quatre gris et des reliefs d'un pixel, Helvetica, Dock de tuiles 64×64, fenêtres réduites en tuiles, navigateur en colonnes (catégories ▸ classes ▸ protocoles ▸ méthodes), barre de redimensionnement en bas, flèches de défilement groupées, glyphe ↵ sur le bouton par défaut.
- **Atari ST / GEM** : barre de menus blanche avec titres inversés et séparateurs en tirets, rayures horizontales de la fenêtre active, cases de fermeture et de plein écran, ligne d'info sous le titre, trames de 1 px (bureau vert, pistes), ombres dures, cases à cocher en croix, alertes avec icône à gauche, police système à chasse fixe.
- **BeOS** : l'onglet de titre jaune, aussi large que son titre et déplaçable le long du bord (onglets empilés), la sélection de texte jaune pâle, la Deskbar devenue le coin droit de la barre de menus.

## Règles

1. **Le jaune signifie le clavier**, et rien d'autre : onglet de la fenêtre active, anneau du champ actif, liseré de l'onglet de vue courant. Le logo et les décors n'en ont pas.
2. **Le noir signifie l'état** : la sélection avec focus, le titre de menu ouvert et l'entrée choisie sont inversés en noir et blanc. Sans focus, la sélection passe au gris.
3. **Le relief signifie qu'on peut presser** : ce qui est en relief se clique, ce qui est en creux se remplit, le papier n'a pas de relief.
4. **Formes au pixel, texte vectoriel** : ni dégradé, ni flou, ni arrondi, ni transparence. Les formes se dessinent avec `fill`, `line` et une trame 2×2, calées sur les pixels de l'écran. Seul le texte est lissé.
5. **Trois voix typographiques** : une grotesque pour les titres et les contrôles, une chasse fixe « système » pour les menus, les lignes d'info et la barre d'état, une monospace pour le code.
6. **Grille de 4 px**, dense : liste 17 px, champ 22, onglet 22, bouton 24, tuile 64.
7. **Pas d'état de survol** : seul l'appui change le dessin. Le survol ouvre une bulle après un délai, comme au bureau actuel.

## Jetons

Les noms viennent de `theme.css`, avec les valeurs de la variante Platine. Les autres variantes ne changent que les valeurs.

| Jeton | Platine | Rôle |
|---|---|---|
| `--ink` | `#000000` | traits, contours, sélection avec focus |
| `--shade` / `--mid` / `--face` / `--light` / `--hi` | `#555` `#8c8c8c` `#bdbdbd` `#d9d9d9` `#fff` | gris de NeXT : ombre, gris moyen, panneaux, clair, reflet |
| `--paper` | `#ffffff` | fond des textes et des listes |
| `--focus` (`-hi`, `-lo`) | `#ffcb00` | onglet actif, anneau de focus |
| `--text-sel` | `#ffe680` | sélection de texte |
| `--desk-a` / `--desk-b` | `#7d8085` / `#74777c` | trame du bureau (gris ; vert `#3b8a58`/`#2e7048`, ardoise `#545476`/`#4a4a6a`) |
| `--sel` / `--sel-off` | `#000` / `#aaa` | sélection avec et sans focus |
| `--danger` `--ok` `--link` `--tip` | | erreur, succès, lien, bulle |
| `--syn-*` | | coloration syntaxique (mêmes genres que `Highlighter kinds`) |
| `--icon-*` | | couleurs propres aux icônes, qui ne suivent pas les panneaux (sauf en 1 bit) |

Métrique : `--menubar-h` 20, `--tab-h` 22, `--info-h` 16, `--resize-h` 9, `--scroll-w` 16, `--btn-h` 24, `--field-h` 22, `--row-h` 17, `--tile` 64, `--drop` 3.

## Correspondance avec le thème actuel

Le bureau en terminal a déjà une classe `Theme` (`st/kernel/92-widgets.st`, attributs `Attr`), dont les styles dépendent d'un genre et d'un état (`styleFor:state:`, `92-wlayout.st`). Le thème natif peut garder ces rôles et y ajouter la métrique et les trames :

| Rôle de `Theme` | Monolithe |
|---|---|
| `normal` | `--text` sur `--paper` (vues de texte) ou sur `--face` (panneaux) |
| `selected` / `selectedFocus` | `--sel-off` / `--sel` (inversion) |
| `border` / `borderFocus` | cadre `--ink` ; le focus passe par l'onglet `--focus` et ses rayures, pas par la couleur du cadre |
| `title` / `titleFocus` | onglet `--tab-off` / `--focus`, avec ses rayures |
| `status` | ligne d'info (`--info-bg`, police système) |
| `menu` / `menuSelected` | `--menu` / `--menu-sel` |
| `error`, `dim`, `accent` | `--danger`, `--text-dim`, `--focus` |
| `syntax:` | `--syn-string`, `--syn-comment`, `--syn-symbol`… |

## Polices

Trois polices vectorielles libres, embarquées avec l'IHM (même rendu sur chaque hôte, natif ou page web) :

| Voix | Police proposée | Licence | Repli dans les maquettes |
|---|---|---|---|
| titres, contrôles | TeX Gyre Heros (dessin d'Helvetica) | GUST Font License | Nimbus Sans, Helvetica, Liberation Sans |
| système : menus, lignes d'info, état | IBM Plex Mono | OFL | JetBrains Mono, DejaVu Sans Mono |
| code | JetBrains Mono | OFL | DejaVu Sans Mono |

Lissage en niveaux de gris seulement, sans sous-pixel : le rendu ne dépend pas de l'écran et reste le même dans la page web. Les glyphes rastérisés se gardent en cache par (police, taille, échelle).

## Échelle

Les métriques sont en points logiques. À l'échelle *s* (1, 1,25, 1,5, 2…) :

- chaque position et chaque taille est multipliée par *s* puis **arrondie au pixel de l'écran** ;
- un trait de 1 point fait `max(1, ⌊s⌋)` pixels : un relief reste reflet + ombre + encre, jamais un demi-pixel flou ;
- les trames gardent un motif de 1 pixel de l'écran ;
- le texte est vectoriel, à la taille `12 × s` ;
- les icônes sont des rectangles sur une grille 16×16 (les cartes de `ui.js`), donc vectorielles : on les dessine à toute taille en arrondissant les bords au pixel. Le thème ne contient aucune image.

Le zoom des maquettes est celui du navigateur, qui n'arrondit pas : à ×1,25 et ×1,5, certains traits y paraissent flous, ce ne sera pas le cas dans l'IHM.

## Suite

Tranché le 2026-12-10 : rendu (formes, polices, icônes) **en Smalltalk** ; menus verticaux choisis par leurs **raccourcis** ; icônes du bureau **libres ou sur une grille** ; **icônes vectorielles**. Le plan de réalisation est dans [`PLAN.md`](PLAN.md).
