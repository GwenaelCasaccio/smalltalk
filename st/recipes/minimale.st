"Recette d'image (épique #203, étape 2) : le noyau et le compilateur, sans IHM ni réseau ; un script."
#(#name 'minimale'
  #version '1'
  #description 'noyau et compilateur Smalltalk, sans IHM'
  #author 'st'
  #packages #('Compilateur')
  #compiler #smalltalk
  #heap 16777216
  #heapMax 268435456
  #worldTemplate false
  #steps #(#absorbLoaded #recompileKernel)
  #entry #script)
