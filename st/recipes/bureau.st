"Recette d'image (épique #203, étape 2) : l'image d'aujourd'hui, tout le noyau, le bureau au démarrage
 interactif. Lue sans exécution par ImageRecipe (un tableau littéral de paires clé valeur)."
#(#name 'bureau'
  #version '1'
  #description 'tout le noyau : bureau, outils, applications'
  #author 'st'
  #packages #(#all)
  #compiler #smalltalk
  #heap 67108864
  #heapMax 1073741824
  #worldTemplate true
  #steps #(#absorbLoaded #recompileKernel #warmUp)
  #entry #desktop)
