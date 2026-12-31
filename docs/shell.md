# Shell : commandes externes `!…!`

Le shell (REPL `st -i` et shell du bureau) accepte, en plus du Smalltalk, des commandes externes
écrites entre deux `!`. C'est une syntaxe **du shell seulement** : le Smalltalk des méthodes, du
Workspace, des fichiers `.st` et du Browser reste tel quel. La ligne tapée est réécrite avant la
compilation (`ShellSyntax expand:`, `st/kernel/95-shellcmd.st`), puis évaluée comme du Smalltalk
ordinaire.

```smalltalk
!git status!
!ls -lh /tmp!
files := !ls! lines.                     "la commande rend son résultat (ProcessResult)"
!cp @{src} @{dest}/copie.txt!            "valeurs Smalltalk passées en arguments"
!make! . !./run-tests!                   "la seconde n'est lancée que si la première a réussi"
```

## Règles

- **`!` ouvre, le premier `!` non échappé ferme.** Une commande non fermée en fin de ligne fait
  continuer la saisie (comme un crochet ouvert).
- **Toujours le programme externe** : `!ls -lh!` lance le binaire `ls`, sans shell Unix. Il n'y a
  donc ni `|`, ni `>`, ni `&&`, ni `$VAR` ; `cd`, `export`, `source`, `alias`… ne sont pas des
  programmes : l'erreur indique la commande du shell Smalltalk à utiliser (`cd to: '…'`,
  `env at:put:`).
- **Mots** : découpés aux blancs ; des apostrophes groupent (`!git commit -m 'deux mots'!`) ; une
  apostrophe non fermée est une erreur.
- **Développement** : `~` (répertoire de l'utilisateur) et les motifs `*`, `?`, `[…]` dans le
  dernier élément d'un chemin nu, relativement au répertoire du processus ; un motif qui ne trouve
  rien est une erreur (`aucun fichier pour …`). Rien dans des apostrophes ni dans une
  interpolation.
- **Interpolation `@{expr}`** : `expr` est du Smalltalk (un tableau à accolades, `@{a. b}` donne
  deux valeurs). Chaque valeur devient un argument, **jamais redécoupé** : une chaîne avec des
  blancs reste un seul argument. Chaînes, symboles, nombres (`3/4` pour une fraction),
  caractères, `FileEntry` (son chemin) et collections (un argument par élément). Collée à du texte
  (`@{dir}/x`), une interpolation doit donner exactement une valeur.
- **Échappements** : `\!`, `\@`, `\\` seulement ; un `\` suivi d'autre chose reste un `\`.

## Lancement, résultat, échec

La commande est lancée immédiatement, à son tour dans la ligne. Elle rend un `ExternalCommand`
qui répond comme son résultat (`ProcessResult` : `output`, `status`, `lines`…). Un statut non nul
lève `CommandFailed` (reprenable, porte le résultat) : **le reste de la ligne n'est pas évalué**.
La sortie s'affiche au fil de l'eau au REPL et dans le bloc du shell du bureau.

Messages lus avant le lancement, juste après le `!` fermant :

| Message | Effet |
|---|---|
| `stdin: 'texte'` | entrée standard |
| `env: {'K' -> 'v'}` | variables ajoutées pour ce programme |
| `result` | le `ProcessResult`, sans erreur si le statut est non nul |
| `succeeded` | `true` / `false`, sans erreur |
| `ifSucceeded: [:r \| …]`, `ifFailed: [:r \| …]` | selon le statut, sans erreur |
| `argv` | les arguments obtenus, sans lancer |
| `tty` | programme interactif sur le terminal (`!vim notes.txt! tty`) |
| `stream` | source de pipe au fil de l'eau (`!tail -f log! stream ==> first: 5`) |

Une commande n'est lancée qu'une fois ; `stdin:` ou `env:` après le lancement est une erreur.

## Différences et pièges

- `!git stash show stash@{0}!` : `@{` ouvre une interpolation ; écrire `stash\@{0}`.
- Une apostrophe dans un argument : `@{'it''s'}`.
- Un `!` dans une chaîne ou un commentaire Smalltalk de la ligne n'ouvre rien (`'!'`, `"!"`,
  `$!`).
- Sur la page web, il n'y a pas de programmes externes : l'erreur le dit.

## Outils

- Coloration de la ligne en cours (commandes en cyan) et de `:history`.
- Tab : dans une commande, le premier mot complète les programmes du `PATH`, les suivants les
  chemins (insérés en `@{'…'}` s'ils contiennent un blanc, `'`, `!`, `@` ou `\`) ; dans `@{…}`,
  la complétion Smalltalk.
- `:help` (ligne « Programmes »), `run help`.

Plan et historique : [journal/commandes.md](journal/commandes.md).

## File jobs: `io` and archives

`cp`, `mv`, `rm` and `trash` are Smalltalk commands (not external programs) that run as jobs of the domain's I/O manager, in the shell's process: Ctrl-C cancels them, a question (a file exists, an error) is asked at the prompt, and `io undo` undoes them. `io` lists and drives the jobs; `io extract: 'a.zip'` and `io compress: #('src') to: 'src.tar.gz'` work on archives (zip, tar, tar.gz, gz) in Smalltalk, with hostile entries refused and listed. `io help` gives the whole list; details in [files.md](files.md#from-the-shell).
