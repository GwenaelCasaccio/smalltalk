"Corbeille (MemFs, HOME=/home) : rm met à la corbeille freedesktop (files/, info/*.trashinfo :
 chemin encodé, date), noms rendus uniques, répertoires et liens, contenu, restauration (par nom
 ou chemin d'origine, place déjà prise refusée, répertoire parent recréé), vidage, refus de mettre
 la corbeille dans elle-même, XDG_DATA_HOME, rm forever:, copie entre systèmes de fichiers
 (liens et droits gardés), forme de macOS (~/.Trash et ~/.st/trash-macos)"
Eval [
  | it t |
  Trash style: #freedesktop.
  mkdir named: '/home'.
  mkdir parents: '/w/d/sub'.
  cd to: '/w'.
  Fs write: 'a.txt' with: 'un'.
  Fs write: 'd/sub/f' with: 'f'.
  Fs write: 'mon fichier é.txt' with: 'accent'.
  ln target: 'a.txt' link: 'lien'.
  "--- rm met à la corbeille"
  (rm path: 'a.txt') printNl.
  (Fs exists: 'a.txt') printNl.
  Trash home printNl.
  (Fs names: '/home/.local/share/Trash/files') printNl.
  (Fs read: '/home/.local/share/Trash/info/a.txt.trashinfo') displayNl.
  (Fs read: '/home/.local/share/Trash/files/a.txt') printNl.
  "même nom une seconde fois : « a 2.txt »"
  Fs write: 'a.txt' with: 'deux'.
  rm path: 'a.txt'.
  Fs write: 'a.txt' with: 'trois'.
  rm path: 'a.txt'.
  (Fs names: '/home/.local/share/Trash/files') asArray sort printNl.
  "un répertoire non vide, un lien (pas suivi), un nom à encoder"
  (rm tree: 'd') printNl.
  rm path: 'lien'.
  rm path: 'mon fichier é.txt'.
  (Fs lkind: '/home/.local/share/Trash/files/lien') printNl.
  ((Fs read: '/home/.local/share/Trash/info/mon fichier é.txt.trashinfo') splitLines at: 2) printNl.
  (Fs read: '/home/.local/share/Trash/files/d/sub/f') printNl.
  "--- contenu : le plus récent d'abord (même seconde : tous)"
  (trash value collect: [:x | x name]) asArray sort printNl.
  (trash value detect: [:x | x name = 'mon fichier é.txt']) path printNl.
  (trash value detect: [:x | x name = 'a 2.txt']) printString printNl.
  "--- restaurer : par nom, par chemin d'origine (le plus récent de ce chemin)"
  (trash restore: 'd') printNl.
  (Fs read: '/w/d/sub/f') printNl.
  (Fs exists: '/home/.local/share/Trash/info/d.trashinfo') printNl.
  (trash restore: '/w/mon fichier é.txt') printNl.
  (Fs read: '/w/mon fichier é.txt') printNl.
  "place déjà prise"
  Fs write: '/w/a.txt' with: 'nouveau'.
  [trash restore: 'a.txt'] on: FileError do: [:e | e messageText displayNl].
  [trash restore: 'absent'] on: FileError do: [:e | e messageText displayNl].
  "répertoire d'origine disparu : recréé"
  mkdir named: '/w/x'.
  Fs write: '/w/x/g' with: 'g'.
  rm path: '/w/x/g'.
  rm forever: '/w/x'.
  (trash restore: 'g') printNl.
  (Fs read: '/w/x/g') printNl.
  "--- refus : la corbeille elle-même, ce qu'elle contient, la racine"
  [rm path: '/home/.local/share/Trash'] on: FileError do: [:e | e messageText displayNl].
  [rm path: '/home/.local/share/Trash/files/lien'] on: FileError do: [:e | e messageText displayNl].
  [rm path: '/home/.local'] on: FileError do: [:e | e messageText displayNl].
  [rm path: '/'] on: FileError do: [:e | e messageText displayNl].
  [rm path: '/nope'] on: FileError do: [:e | e messageText displayNl].
  "--- vider"
  trash empty printNl.
  trash value printNl.
  (Fs names: '/home/.local/share/Trash/info') printNl.
  "--- XDG_DATA_HOME"
  env at: 'XDG_DATA_HOME' put: '/home/data'.
  Fs write: '/w/b' with: 'b'.
  rm path: '/w/b'.
  Trash home printNl.
  (Fs exists: '/home/data/Trash/files/b') printNl.
  env remove: 'XDG_DATA_HOME'.
  "--- rm forever: et foreverMatching:"
  mkdir parents: '/w/e/f'.
  Fs write: '/w/e/f/h' with: 'h'.
  (rm forever: '/w/e') printNl.
  (Fs exists: '/w/e') printNl.
  Fs write: '/w/k1.log' with: '1'. Fs write: '/w/k2.log' with: '2'.
  (rm foreverMatching: '/w/*.log') printNl.
  (rm matching: '/w/a.txt') printNl.
  "--- copie (autre système de fichiers) : liens et droits gardés"
  mkdir parents: '/w/c/s'.
  Fs write: '/w/c/s/x' with: 'x'.
  Fs chmod: '/w/c/s/x' to: 448.
  ln target: 's/x' link: '/w/c/l'.
  Trash copyTree: '/w/c' to: '/w/c2'.
  {Fs read: '/w/c2/s/x'. Fs mode: '/w/c2/s/x'. Fs readlink: '/w/c2/l'. Fs lkind: '/w/c2/l'} printNl.
  "--- macOS : ~/.Trash, chemins d'origine dans ~/.st/trash-macos"
  Trash style: #mac.
  Trash home printNl.
  Fs write: '/w/m.txt' with: 'm'.
  rm path: '/w/m.txt'.
  Fs write: '/w/m.txt' with: 'm2'.
  rm path: '/w/m.txt'.
  (Fs names: '/home/.Trash') asArray sort printNl.
  (Fs read: '/home/.st/trash-macos') splitLines size printNl.
  (trash value collect: [:x | x name -> x path]) asArray printNl.
  (trash restore: 'm 2.txt') printNl.
  (Fs read: '/w/m.txt') printNl.
  (Fs read: '/home/.st/trash-macos') splitLines size printNl.
  trash empty printNl.
  (Fs exists: '/home/.st/trash-macos') printNl.
  Trash style: nil.
  rm help displayNl.
  trash help displayNl
]
