# Présentations

Des diapositives écrites en Smalltalk, qui peuvent montrer des objets vivants (une feuille du
tableur calculée, un graphique, un plan, le résultat d'un bout de code), au bureau en console comme
dans l'IHM native (`st --gui=native`). Application **Présentation** (initiale K, catégorie
Organisation), commande `deck` des shells.

## Écrire une présentation

```smalltalk
d := Deck title: 'Le tableur objet' do: [:d |
  d titleSlide: 'Le tableur objet' subtitle: 'formules en Smalltalk'.
  d slide: 'Pourquoi' do: [:s |
    s bullets: #('des formules en Smalltalk' 'des cases qui sont des objets') reveal: true.
    s text: 'Le **calcul** se refait seul.'.
    s notes: 'montrer A here'].
  d section: 'Démonstration'.
  d slide: 'Démo' layout: #twoColumns do: [:s |
    s left: (Sheet rows: #(#(1 2) #('=A1 + B1'))).
    s right: [:c | c code: 'A sum' live: true. c object: #(3 1 4 1 5) chart]]].
deck on: d.
```

- Mises en page : `#title` (titre et sous-titre centrés), `#content` (par défaut), `#twoColumns`
  (`left:` / `right:` : un objet, ou un bloc `[:c | …]` dont les éléments vont dans la colonne),
  `#section` (intercalaire), `#object` (titre sur une ligne, les objets prennent la place).
- Éléments : `text:` (Markdown : titres, listes, `**gras**`, `*italique*`, `` `code` ``,
  citations), `heading:`, `bullets:` / `bullets:reveal:` (révélés un par un : chaque point est une
  étape), `code:` / `code:live:` (évalué quand la diapositive est montrée, résultat dessous),
  `object:` (tout objet ; `s add: x` fait de même par `asSlideElement`), `notes:`.
- Un objet montre sa vue : feuille, graphique (`chart`, `barChart`, `lineChart` d'une collection),
  plan ; les autres, leur `printString`. Une classe s'y ajoute par `hasSlideView` (vrai) et
  `slideViewIn: aRenderer` (une vue).

`d dslString` rend l'écriture canonique, `Deck fromString: texte` la relit, et
`d asMarkdown`, `d asHtml` exportent. Éditions annulables : `insertSlide:at:`, `removeSlideAt:`,
`moveSlideAt:by:`, `duplicateSlideAt:`, `replaceSlideAt:withSource:`, `edit: [ … ]`, `undo`,
`redo`.

## L'application

Liste des diapositives à gauche, aperçu, et en bas le texte DSL de la diapositive choisie :
**Ctrl-E** le valide (une erreur s'affiche dans la ligne d'état, rien ne change). Ctrl-N ajoute
une diapositive, Ctrl-Z / Ctrl-Y annulent et rétablissent, Ctrl-S / Ctrl-O enregistrent et ouvrent
un fichier `.deck`. Menu Fichier : exports Markdown et HTML.

**F5** présente depuis le début, **F6** depuis la diapositive choisie, en plein écran (cadre 16:9) :

| Touche | Effet |
|---|---|
| Espace, →, ↓, Page bas, Entrée, clic | étape ou diapositive suivante |
| ←, ↑, Page haut, Retour arrière | précédente |
| Début, Fin | première, dernière |
| un numéro puis Entrée | aller à la diapositive |
| `b` | écran noir |
| `n` | notes, minuteur et étape |
| `t` | minuteur remis à zéro |
| Échap | sortir |

Dans l'IHM native, les gros titres sont dessinés dans la police de l'interface (décoration
`#slidetext`) ; en console, en demi-blocs.

## Plans

« Présenter ce plan » (menu Plan de l'outil des plans) ou `unPlan asDeck` : une diapositive par
nœud de premier niveau (tâches et sections en points, notes en texte, code en code, tableaux en
feuilles), un intercalaire quand ses enfants ont des enfants.

## Fichiers et confiance

Un fichier `.deck` est l'écriture DSL, mais il est **relu sans rien exécuter** : seuls les messages
de construction sont appliqués, sur des littéraux (nombres, chaînes, symboles, tableaux, `{…}`,
`nil`, `true`, `false`, fractions), `Sheet rows: …` et `SheetChart values: … kind: …`. Tout autre
texte lève `DeckError`. Une présentation lue n'a pas confiance : son code « live » n'est pas
évalué, et ses feuilles calculent sans autorité, tant qu'on ne choisit pas « Confiance (code
live)… » (menu Présenter).

## Diffuser

« Session partagée : diffuser… » (menu Présenter) : la présentation est suivie par d'autres à
travers un réflecteur (`docs/croquet.md`). Les spectateurs l'ouvrent par « Joindre une session
partagée », genre `v` (voir une présentation), ou `SharedDeckView join: salle at: adresse in:
desktop`. Le premier qui présente dans une salle en est le présentateur ; seuls ses déplacements
et ses éditions comptent. Les spectateurs reçoivent le texte et le relisent comme un fichier : le
code du présentateur n'est pas évalué chez eux.
