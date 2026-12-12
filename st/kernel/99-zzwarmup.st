"Noyau : dernier fichier chargé, juste avant que l'image soit écrite. La plateforme y prépare ce que
 son image doit emporter (Platform >> warmUpImage) : rien pour le binaire st (son pilote appelle
 Platform class >> warmUpBinaryImage, hors des harnais) ; dans la page web, les
 caches du rendu natif (glyphes, icônes, décorations), sans quoi la première image du bureau natif
 prend ≈ 10 s sans le JIT des méthodes (≈ 1 s une fois les caches remplis)."
Eval [ Platform current warmUpImage ]

"unité du noyau : noms libres déclarés (82-units.st, vérifié par tests/sunit/kernelunits.st)"
"requires: Platform"
