"Recette d'image (épique #203, étape 2) : un service sans IHM, réseau, vats, base objet et nœuds."
#(#name 'serveur'
  #version '1'
  #description 'réseau, vats, base objet, nœuds distribués, sans IHM'
  #author 'st'
  #packages #('Distribution' 'Base objet' 'Vats' 'Réseau' 'Shell')
  #compiler #smalltalk
  #heap 67108864
  #heapMax 1073741824
  #worldTemplate false
  #steps #(#absorbLoaded #recompileKernel)
  #entry #service)
