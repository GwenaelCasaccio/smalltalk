# Tableur objet (épique #168)

Un tableur dont les cases contiennent des objets et dont les formules sont du Smalltalk, au bureau
en console et dans l'IHM native. Modèle : `st/kernel/99-sheet.st` (`Sheet`, `SheetCell`,
`SheetRange`, `SheetFault`, `SheetSpill`, éditions) ; application : `st/kernel/99-sheettool.st`
(`SheetView`, `SheetInput`, `SheetTool`, commande `sheet`). Tests : `tests/sunit/sheet.st`,
`tests/sunit/sheettool.st` ; banc : `bench/sheet.st`.

## Syntaxe des formules (choix de l'utilisateur, plus Smalltalk qu'un DSL)

- `A1` est la valeur de la case ; `A` est la colonne, un objet (`SheetRange`, une collection) :
  `A sum`, `(A from: 2 to: 5) average`, `(A to: C) rows`, `A here` (la case de la colonne sur la
  rangée de la formule), `A select: […]`.
- `self` est la case de la formule (`self address`, `self row`) ; les globales sont celles du
  système (feuille de confiance) ou celles d'un vat sans autorité (`trusted: false`).
- Les noms (`taux`) désignent une case (`Sheet>>name:at:`), en minuscules pour ne pas se confondre
  avec une colonne ou une globale.
- `x spill` déborde une collection vers le bas (une collection de rangées : aussi à droite).

## Étape 0 : mesures

| Mesure | Instructions |
|---|---|
| `TableView`, dessin d'une table 1 000 × 100 | ≈ 1,3 G (largeurs recalculées sur toutes les cases à chaque dessin) |
| `OutlineTable rows:` de 100 000 cases | ≈ 0,5 G |
| `DataTable` 10 000 × 100 paresseuse, premier dessin | ≈ 0,53 G ; suivant ≈ 49 M (formate les 100 colonnes, même invisibles) |
| `StParser` d'une petite formule | ≈ 310 k |
| `Compiler compile:for:view:` | ≈ 815 k |
| `valueWithReceiver:` | ≈ 6 000 par appel (un bloc : ≈ 560) |

D'où une grille à part (`SheetView`) : largeur fixe par colonne, seules les cases visibles sont
formatées ; et des formules compilées une fois en bloc.

## Étapes 1 à 3 : modèle, formules, recalcul

- Une formule est compilée comme un do-it (`Compiler compile:for:view:`) pour `SheetCellBase`
  (classe vide, superclasse de `SheetCell` : la méthode exige un receveur de sa classe), enveloppée
  en bloc `[:slot1 … | formule]` : les cases et colonnes lues en sont les arguments, la méthode est
  exécutée une fois (`valueWithReceiver:` avec la case) pour obtenir le bloc, puis seul le bloc est
  appelé à chaque calcul.
- Les noms libres sont relevés par un lecteur d'identifiants (`Sheet class>>scanIdentifiers:`,
  ≈ 145 k pour une petite formule contre 310 k pour `StParser`) qui saute chaînes, symboles,
  commentaires, tableaux littéraux, mots-clés et arguments de bloc. Le texte où les références sont
  remplacées par des emplacements est le **modèle** : les formules recopiées (`A1 + 2`, `A2 + 2`…)
  ont le même modèle et partagent un seul code compilé (`codeCache` de la feuille).
- Dépendances notées pendant le calcul (`note:reads:`, `note:extent:` pour une colonne entière),
  gardées d'un calcul à l'autre (une arête en trop ne fait que périmer une case de plus), oubliées
  quand la formule change ou que la case est effacée. Les cases d'un débordement en font partie :
  vider la case qui le bloquait relance la formule.
- Clés des cases `(rangée - 1) × 16411 + colonne` : avec un pas de 16 384, le hachage des
  `Dictionary` (`* 40503 \\ taille`) mettait les cases d'une colonne dans la même alvéole (une
  chaîne de 2 000 formules ne finissait pas en 100 s).
- Erreurs = valeurs (`SheetFault` : `#ERR #CYCLE #NOM? #SYNTAXE #DÉBORD #REF #TEMPS
  #INTERROMPU`), propagées par les arguments avec la case d'origine. Limite de temps par formule
  (`timeLimitMs:`, processus de surveillance qui lève `SheetTimeout`) ; Ctrl-C dans l'outil
  (`UserInterrupt`) n'arrête que la formule en cours.
- Recalcul : file des cases périmées en largeur, calcul à la demande (`value`), ou par tranches
  (`computeStaleFor: ms`, pour l'outil). Éditions annulables (`SheetCellEdit`, groupes, et pour la
  structure un instantané) ; insertion et suppression de rangées et colonnes réécrivent les
  formules (une référence perdue devient `refError`, qui vaut `#REF`).
- Mesures après ces choix : chaîne de 2 000 formules recalculée en ≈ 120 ms ; banc `sheet`
  ≈ 317 k instructions par case recalculée (création de la chaîne comprise).

## Étape 4 : application console

`SheetTool` (« Tableur », initiale U, catégorie Organisation, commande `sheet` des shells) : barre de
formule (adresse, `SheetInput`), grille (`SheetView` : en-têtes, sélection rectangulaire, volets
figés, Ctrl-flèches jusqu'au bord des données, souris et molette), ligne d'état (classe de la
valeur ou erreur expliquée ; nombre et somme de la sélection). Le calcul se fait dans le processus de
l'application par tranches de 40 ms (`postQuiet:`) : l'outil reste réactif pendant un long calcul.
Un script qui modifie la feuille depuis un autre processus est vu par l'écouteur (`post:`).
Presse-papiers en TSV pour les autres programmes ; entre cases de la feuille, les formules sont
recopiées en relatif. Touches : Ctrl-Z/Y, Ctrl-D/R (recopie), Ctrl-F, Ctrl-B, Ctrl-I (inspecter),
Ctrl-N, F5 ; les touches du bureau (F9, Alt-…) restent libres.

Cliquets : `#serviceMethods` 775 → 778 (`Compiler`, `StCompiler`, `Processor` nommés par la feuille).

## Étape 5 : cellules objets

Une case garde n'importe quel objet ; son texte vient de `sheetCellText` (par défaut
`displayString`, `nil` vide) et son alignement de `sheetAlign` (nombres à droite) : une classe
change son rendu dans la grille en les redéfinissant. `Sheet on: aCollection columns: specs` fait
une feuille d'objets : la colonne A tient l'élément, chaque spécification est un sélecteur unaire
(`#size` donne `A2 size`) ou `titre -> 'formule'` où `_` désigne l'élément. Dans l'outil : Ctrl-I
inspecte la valeur ; « Déboguer la formule » rejoue le bloc de la formule, avec les valeurs
actuelles de ses cases, dans le débogueur (`SheetCell>>debugIn:`).

## Étape 6 : tableaux du plan

Une cellule d'un tableau de plan (`OutlineTable`) dont le texte commence par `=` est une formule :
le détail et la grille (`TableView`) affichent sa valeur (`OutlineTable>>displayTexts`, une feuille
refaite à chaque dessin, A1 = la cellule en haut à gauche), le plan garde le texte (exports, DSL,
base des plans, plans partagés inchangés). Un plan non sûr calcule sans autorité
(`trusted: false`), avec une limite de 500 ms par formule. « Ouvrir dans le tableur » (menu du
tableau) ouvre une feuille faite du tableau ; « Renvoyer au plan » (Ctrl-S dans le Tableur) remplace
ses cellules par une seule modification annulable du plan (colonnes, rangées, cellules).

## Étape 7 : IHM native et graphiques

Un graphique est une valeur (`SheetChart`, `st/kernel/99-sheetchart.st`) : `(B from: 2 to: 9)
chart`, `A lineChart`, ou « Graphique de la sélection » / « Ligne (graphique) » dans l'outil (une
fenêtre `ChartView` par graphique, refaite quand la feuille change ; la première rangée ou colonne
de texte donne les libellés). Échelle de min(0, minimum) au maximum, ramenée à 0-1000, au plus une
valeur par colonne de pixels (moyennes par paquets).

- Console : dans une case, une courbe en huitièmes de cellule (`▁▂▃▄▅▆▇█`) ; dans la fenêtre, des
  barres en huitièmes.
- IHM native : décoration nouvelle `#chart` (`PixelLook`) — données `{#bars|#line. valeurs}`,
  au plus 1000 entiers de 0 à 1000, vérifiées par `isValid:data:` (elles peuvent venir d'une VM
  enfant) ; peinte en barres (couleur de la sélection, cernées d'encre) ou en ligne, sur une ligne
  de base. La grille la note sur une case dont la valeur est un graphique, la fenêtre sur sa zone ;
  seulement sous `c isDecorating` (rien au terminal).

## Étape 8 : fichiers et sécurité

`st/kernel/99-sheetfile.st`. Deux formats lus depuis des octets non fiables, bornés (au plus un
million de cases, les limites de rangées et colonnes de la feuille) et qui ne lèvent que
`SheetFileError` :

- CSV / TSV (`SheetCsv`, RFC 4180 : guillemets doublés, CRLF ou LF, champs sur plusieurs lignes ;
  séparateur deviné sur la première ligne). Lu en **valeurs seulement** : un champ `=…` reste du
  texte (pas de formule venue d'un fichier d'ailleurs) ; écrit les textes affichés.
- Format du tableur (`.sheet`) : Wire de `Sheet>>asData` (version, nom, cases {rangée colonne
  valeur formule}, largeurs, formats, noms, volets figés). Une valeur qui n'est pas une donnée simple
  est écrite par son texte affiché. `Sheet class>>fromData:` vérifie chaque champ (adresses, version,
  formats, noms, case double, valeur et formule à la fois…). Une feuille lue est **sans autorité**
  (`trusted: false` : ses formules ne voient que les noms sans autorité d'un vat) et ses formules
  ont une limite de temps dans l'outil ; « Pleine confiance (formules)… » la lui donne après
  confirmation.

Outil : Ouvrir (Ctrl-O), Enregistrer (Ctrl-S : renvoie au plan si la feuille en vient), Sous un
autre nom, Importer un CSV (à la case du curseur, annulable), CSV : exporter (`.tsv` : tabulations).
Tous les accès aux fichiers passent par `SheetTool>>fs` (cliquet `#serviceMethods` 778 → 779).

Fuzz : cible `sheet` (`tests/fuzz.rs`) : un CSV lu se réécrit et se relit en les mêmes rangées ;
une feuille lue n'a pas d'autorité, sa réécriture se relit octet pour octet. Campagne de 60 s :
1 152 exécutions, 136 entrées, aucun constat.

## Étape 9 : script, macros, documentation

`st/kernel/99-sheetscript.st` : `formula:at:`, `rangeFrom:to:`, `open` (Tableur du bureau des
commandes). Macros : blocs `[:sheet :range | …]` nommés par `macro:do:`, ou méthodes `<macro:
'nom'>` d'une sous-classe de `Sheet` (sans argument ou avec la sélection), lues dans le source par
`StParser` comme les pragmas des tests ; F6 dans l'outil les propose (au plus neuf, par leur
chiffre). `runMacro:on:` exécute sous `batch:` et regroupe les éditions de la macro en une seule
(`SheetGroupEdit`) : une annulation la défait entière. Guide : `docs/tableur.md`.
