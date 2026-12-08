"Recherche d'une classe par son nom pour la persistance (82-units.st, étape 8 du plan « sans
 globales ») : nom canonique inchangé, nom qualifié par l'unité qui définit la classe."
TestCase subclass: ClassRegistryTest [
  testCanonicalName [
    (self expect: (ClassRegistry classNamed: 'Fs')) to beIdenticalTo: Fs.
    (self expect: (ClassRegistry classNamed: #OrderedCollection)) to beIdenticalTo: OrderedCollection.
    (self expect: (ClassRegistry classNamed: 'ZzNoSuchClassForRegistry')) to beNil
  ]
  "une globale qui n'est pas une classe n'est pas une classe"
  testNotAClass [
    (self expect: (ClassRegistry classNamed: 'Transcript')) to beNil
  ]
  testQualifiedName [
    (self expect: (ClassRegistry unitOf: Fs)) to equal: '85-files.st'.
    (self expect: (ClassRegistry qualifiedNameOf: Fs)) to equal: '85-files.st::Fs'.
    (self expect: (ClassRegistry classNamed: '85-files.st::Fs')) to beIdenticalTo: Fs
  ]
  "un nom qualifié ne désigne la classe que si elle vient de cette unité"
  testWrongUnit [
    (self expect: (ClassRegistry classNamed: '10-object.st::Fs')) to beNil.
    (self expect: (ClassRegistry classNamed: '85-files.st::ZzNoSuchClassForRegistry')) to beNil
  ]
  "la base objet lit un nom de classe canonique ou qualifié"
  testObjectDbReadsQualifiedNames [
    | info |
    info := DbClassInfo id: 1 className: '85-files.st::FileError'
      fieldNames: (DbClassInfo fieldNamesOf: FileError) format: FileError dbFormat.
    (self expect: info liveClassOrNil) to beIdenticalTo: FileError.
    info := DbClassInfo id: 2 className: '10-object.st::FileError'
      fieldNames: (DbClassInfo fieldNamesOf: FileError) format: FileError dbFormat.
    (self expect: info liveClassOrNil) to beNil
  ]
]
