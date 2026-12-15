# Tableur

Un tableur dont les cases contiennent des objets et dont les formules sont du Smalltalk. Il marche
au bureau en console comme dans l'IHM native, et se pilote depuis le Workspace ou un script comme
n'importe quel objet.

- Application : menu des applications → **Tableur** (U), ou `sheet` dans un shell du bureau.
- Code : `st/kernel/99-sheet.st` (modèle), `99-sheetchart.st` (graphiques), `99-sheetfile.st`
  (fichiers), `99-sheetscript.st` (script, macros), `99-sheettool.st` (application).
- Historique, mesures et choix : [journal/tableur.md](journal/tableur.md).

## Formules

Une saisie qui commence par `=` est une formule : une expression Smalltalk évaluée avec la case
pour `self`.

| Écriture | Sens |
|---|---|
| `A1` | la valeur de la case A1 (n'importe quel objet) |
| `A` | la colonne A, un objet collection (`SheetRange`) : `A sum`, `A max`, `A count`, `A select: […]` |
| `A from: 2 to: 5` | une partie de colonne ; `(A to: C) from: 1 to: 10` : un rectangle |
| `A here` | la case de la colonne A sur la rangée de la formule |
| `self` | la case : `self address`, `self row`, `self column` |
| `taux` | une case nommée (`aSheet name: 'taux' at: 'B1'`, toujours en minuscules) |
| `x spill` | déborde une collection vers le bas (une collection de rangées : aussi vers la droite) |
| `(B from: 2 to: 9) chart`, `A lineChart` | un graphique, voir plus bas |

Tout le reste est du Smalltalk : `| t | t := 0. A do: [:x | t := t + x]. t`, `Date today`,
`A1 asUppercase`, `#(3 1 2) asSortedCollection asArray`. L'évaluation va de gauche à droite :
`A1 + A2 * 10` vaut `(A1 + A2) * 10`.

Les formules recopiées (Ctrl-D, Ctrl-R, coller) gardent leurs références relatives : `A1 + 1` en
A2 devient `A2 + 1` en A3. Elles partagent un seul code compilé.

### Erreurs

Une erreur est une valeur, affichée en rouge et propagée aux cases qui la lisent (la ligne d'état
l'explique, avec la case d'origine) :

| Affichage | Cause |
|---|---|
| `#ERR` | exception pendant le calcul (`1/0`, message non compris) |
| `#CYCLE` | référence circulaire |
| `#NOM?` | nom inconnu (ni case, ni colonne, ni nom, ni globale visible) |
| `#SYNTAXE` | formule mal écrite |
| `#DÉBORD` | un débordement rencontre une case occupée |
| `#REF` | référence à une case supprimée (rangée ou colonne retirée) |
| `#TEMPS` | limite de temps dépassée (2 s par formule dans l'outil) |
| `#INTERROMPU` | Ctrl-C pendant le calcul |

### Confiance

Une feuille créée au bureau ou par un script a confiance : ses formules voient les globales du
système. Une feuille **lue d'un fichier** ou faite d'un plan non sûr n'en a pas : ses formules ne
voient que les noms sans autorité d'un vat (`trusted: false`). « Feuille > Pleine confiance
(formules)… » la lui donne, après confirmation.

## L'application

- Grille : flèches (Maj : étendre la sélection), Ctrl-flèches (bord des données), Page haut/bas,
  Début/Fin, Tab. Souris : clic, glisser, clic sur un en-tête pour sélectionner une colonne ou une
  rangée, molette.
- Saisie : taper commence à éditer la case ; Entrée l'édite (barre de formule). Entrée valide et
  descend, Tab va à droite, Échap annule. Suppr efface la sélection.
- Ligne d'état : classe de la valeur ou erreur expliquée, et pour une sélection le nombre de cases
  et la somme.
- Touches : Ctrl-Z / Ctrl-Y (annuler, rétablir), Ctrl-D / Ctrl-R (recopier vers le bas, à droite),
  Ctrl-F (trouver), Ctrl-B (gras), Ctrl-I (inspecter la valeur), Ctrl-N, Ctrl-O, Ctrl-S, F5 (tout
  recalculer), F6 (macros). Copier / coller : TSV pour les autres programmes, formules relatives
  d'une case à l'autre.
- Menus : Fichier, Édition, Feuille (insérer et supprimer des rangées et des colonnes, trier,
  largeur, volets figés, nommer, graphiques, confiance), Format (décimales, gras, alignement,
  fond), Case (inspecter, déboguer la formule, expliquer l'erreur, macros).

Le calcul se fait dans le processus de l'application, par tranches, entre deux événements :
l'outil reste réactif pendant un long calcul. Un script qui modifie la feuille depuis un autre
processus voit ses changements affichés.

## Script

```smalltalk
| s |
s := Sheet named: 'ventes'.
s at: 'A1' put: 'mois'.  s at: 'B1' put: 'total'.
#('jan' 'fév' 'mar') doWithIndex: [:m :i | s at: {i + 1. 1} put: m. s at: {i + 1. 2} put: i * 100].
s formula: '(B from: 2 to: 4) sum' at: 'B5'.
s at: 'B5'.                      "600"
s onChange: [:sheet | Transcript showCr: 'changée'].
s open.                          "dans le Tableur du bureau"
```

- Adresses : `'B5'`, `#B5`, ou `{rangée. colonne}`.
- `Sheet rows: #(#('a' 'b') #(1 '=A2 * 2'))` : une feuille faite de rangées (un texte `=…` est une
  formule) ; `asRows` (formules en texte), `asValues` (valeurs calculées).
- `Sheet on: aCollection columns: {#size. #double -> '_ size * 2'}` : une rangée par objet, la
  colonne A tient l'objet, chaque colonne suivante est une formule sur lui (`_` le désigne).
- `insertRows:at:`, `deleteColumns:at:`, `sortTop:left:bottom:right:by:descending:`, `undo`,
  `redo`, `recalc`, `timeLimitMs:`, `trusted:`.

### Macros

Une macro est un bloc ou une méthode, proposée par F6 (Case > Macro…) et appliquée à la sélection.
Toutes ses écritures s'annulent d'un coup.

```smalltalk
s macro: 'Vider' do: [:sheet :range | range top to: range bottom do: [:r | sheet clear: {r. range left}]].

Sheet subclass: Budget [
  doubler: range [
    <macro: 'Doubler'>
    range top to: range bottom do: [:r | | v |
      v := self valueAtRow: r column: range left.
      v isNumber ifTrue: [self at: {r. range left} put: v * 2]]
  ]
]
```

## Graphiques

Un graphique est une valeur : `(B from: 2 to: 9) chart`, `A barChart`, `A lineChart` sur toute
collection de nombres. Dans une case, il s'affiche en courbe de caractères (`▁▃▆█`) ; dans l'IHM
native, la case est peinte en pixels (décoration `#chart`). « Feuille > Graphique de la sélection »
ouvre une fenêtre qui suit la feuille (barres en huitièmes de cellule en console, en pixels en
natif) ; la première rangée ou colonne de texte donne les libellés.

## Plans

Dans un tableau d'un plan, une cellule dont le texte commence par `=` est une formule : la grille et
le détail affichent sa valeur (A1 est la cellule en haut à gauche, l'en-tête). Le plan garde le
texte (exports, base des plans, plans partagés). Un plan non sûr calcule sans autorité. « Ouvrir
dans le tableur » (menu du tableau) l'ouvre dans le Tableur ; Ctrl-S (« Renvoyer au plan ») y
remplace le tableau, en une modification annulable du plan.

## Fichiers

- **Format du tableur** (`.sheet`) : cases, formules, largeurs, formats, noms, volets figés. Une
  valeur qui n'est pas une donnée simple (nombre, texte, symbole, booléen, tableau de ceux-ci) est
  écrite par son texte affiché. `aSheet asBytes`, `Sheet fromBytes:` ; une feuille lue est sans
  autorité.
- **CSV / TSV** : « Importer un CSV… » colle les valeurs à la case du curseur (séparateur deviné),
  « CSV : exporter… » écrit les valeurs affichées (`.tsv` : tabulations). Un champ `=…` reste du
  texte : un fichier venu d'ailleurs n'apporte jamais de formule. `Sheet fromCsv:`, `asCsv: $;`.

Les deux lecteurs refusent un contenu mal formé ou démesuré par `SheetFileError` seulement ; ils
sont essayés par le fuzzer (cible `sheet`, [fuzz.md](fuzz.md)).
