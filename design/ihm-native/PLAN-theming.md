# Plan : le bureau natif conforme aux maquettes (deux thèmes)

Demande du 2026-12-20 : que l'IHM native ressemble aux deux cibles `cibles/platine-barre.png` (Platine, barre de menus du GEM) et `cibles/nuit-next.png` (Nuit, menus verticaux de NeXT). Ce sont les rendus de `bureau.html` (`?theme=platine&menus=bar`, `?theme=nuit&menus=next`) : la maquette HTML est la spécification. Suivi et mesures : [`docs/journal/ihm-native.md`](../../docs/journal/ihm-native.md).

## Constat

Les palettes Platine et Nuit existent (`MonolitheTheme platine`, `nuit`), le mode des menus aussi (`UiSettings menus`). L'écart est dans le dessin : le bureau natif est une grille de cellules à chasse fixe avec quelques décorations (`etape8-*.png`), les maquettes ont :

- onglets de titre BeOS (jaune actif, gris inactif) avec rayures et cases, ligne d'info, barre de redimensionnement, flèches groupées ;
- listes en grotesque proportionnelle avec ▸, onglets de vue à liseré jaune ;
- menus avec raccourcis alignés, coches, séparateurs en tirets, entrées grisées ; menus NeXT en cascade et détachés ;
- barre d'état à droite (vat, processus, jauge mémoire, date) ;
- Dock à tuiles (indicateur, badge), fenêtres réduites en tuiles, icônes du bureau à gauche ;
- ligne courante, soulignement ondulé, bulle de type, résultats `→` en gris dans le Workspace ;
- Transcript horodaté et coloré.

## Décisions (2026-12-20)

1. **Texte proportionnel par une décoration `#text`** sur la grille de cellules (police d'un rôle : interface, système, code), pas une arborescence de vues en pixels à part. Le terminal ne change pas et ne paie rien.
2. **Deux thèmes = deux préréglages** (`UiSettings theme:`) qui regroupent variante, menus et fond ; chaque réglage reste modifiable.
3. **La liste des fenêtres quitte la barre des menus** : menu Fenêtre et Dock.

Règles inchangées : rendu en Smalltalk, pas de primitive de rendu, pas de transparence, décorations seulement sous `isDecorating`, données des décorations vérifiées (`PixelLook isValid:data:`), tests par empreintes.

## Étapes

0. **Scène de référence et écart mesurable** (fait : `outils/capture.sh`, écart de départ 24,0 % en Platine et 21,8 % en Nuit) : rendu de `bureau.html` par Chromium sans tête (1280×800, deux variantes) ; scène Smalltalk qui ouvre les mêmes fenêtres aux mêmes places ; export PNG du rendu simulé ; image côte à côte et différence. Outil de travail, pas un test.
1. **Deux thèmes nommés** : `UiSettings theme: #platine | #nuit`, Préférences.
2. **Texte proportionnel** : décoration `#text`, polices par rôle, rangée de 17 px.
3. **Cadre des fenêtres** : onglet, rayures, cases, inactif gris, ligne d'info, redimensionnement, flèches groupées.
4. **Barre des menus** : logo, application en gras, menus de l'application, zone d'état à droite.
5. **Menus** : déroulants complets ; menus NeXT en cascade et détachés.
6. **Navigateur de classes** : colonnes ▸, en-tête chemin et compte, flèches, onglets de vue.
7. **Éditeur de code et Workspace** : ligne courante, soulignement des erreurs, bulle de type, résultats en gris, ligne d'info.
8. **Bureau et Dock** : icônes à gauche, tuiles avec indicateur et badge, fenêtres réduites en tuiles.
9. **Transcript** : horodatage, niveaux colorés.
10. **Finitions** : empreintes (`monolithe.st`, `widgetlook.st`), bancs `desktop` et `decorations`, écart de l'étape 0, journal, guide, captures.

Un commit par étape sur `ihm-theming`, puis une PR.

## Avancement

Toutes les étapes sont faites (2026-12-20), un commit chacune sur `ihm-theming`. Écart final : 20,9 % en Platine, 22,2 % en Nuit. La part des pixels est dominée par le lissage et la chasse des polices et par la grille de cellules ; les images côte à côte de `target/ihm-ref/` montrent les mêmes éléments aux mêmes places. Captures : `captures/theme-platine.png`, `captures/theme-nuit.png`. Détails par étape : [`docs/journal/ihm-native.md`](../../docs/journal/ihm-native.md).
