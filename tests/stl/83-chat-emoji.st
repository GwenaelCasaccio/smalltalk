"Discussion : émoticônes remplacées par leur emoji (mot entier seulement, rien entre accents graves)"
Eval [
  (ChatEmoji replaceIn: 'salut :) ça va ;-) ?') displayNl.
  (ChatEmoji replaceIn: ':D <3 :+1: xD') displayNl.
  (ChatEmoji replaceIn: 'f(x:) http://a.b :)) a:) `:)` fin :(') displayNl.
  (ChatEmoji replaceIn: 'deux
lignes :P') displayNl.
  (ChatEmoji replaceIn: ':) ') displayNl.
  (ChatEmoji replaceIn: 'rien') displayNl.
  (ChatEmoji forWord: ':tada:') displayNl.
  ((ChatEmoji replaceIn: ':)') = (String fromCodePoints: #(16r1F642))) printNl.
  ChatEmoji enabled: false.
  (ChatEmoji replaceIn: 'non :)') displayNl.
  ChatEmoji enabled: true.
  ChatEmoji at: ':-]' put: 'X'.
  (ChatEmoji replaceIn: 'a :-]') displayNl.
  ChatEmoji reset.
  (ChatEmoji replaceIn: 'a :-]') displayNl
]
