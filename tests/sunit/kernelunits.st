"Unités du noyau (82-units.st) : chaque fichier déclare exactement ses noms libres à sa fin
 (requires:) ; ce qu'il fournit est ce qu'il définit."
TestCase subclass: KernelUnitsTest [
  "le parse des fichiers est en Smalltalk sous STL_COMPILER=smalltalk"
  KernelUnitsTest class >> defaultTimeoutMs [ ^120000 ]
  "le cliquet : un nom employé sans être déclaré, ou déclaré sans être employé, est une erreur ; le
   message donne la ligne à corriger (KernelUnit requiresComment écrit le commentaire complet) ;
   parse de tout le noyau : plus de 600 s de temps virtuel sous ST_GC_VERIFY=1 ST_GC_YOUNG=65536"
  testEveryUnitDeclaresExactlyItsFreeNames [
    <timeout: 3600000>
    | report |
    report := WriteStream on: String new.
    KernelUnit allDo: [:u | | d |
      u declaredRequires isNil
        ifTrue: [report nextPutAll: u name , ' : pas de commentaire requires: ' , u requiresComment; nl]
        ifFalse: [
          d := u discrepancy.
          ((d at: 1) isEmpty and: [(d at: 2) isEmpty]) ifFalse: [
            report nextPutAll: u name , ' : à déclarer ' , (d at: 1) printString , ', en trop ' , (d at: 2) printString; nl]].
      u problems do: [:p | report nextPutAll: p; nl]].
    (self expect: report contents) to equal: ''
  ]
  testDeclaredRequires [
    | u |
    u := KernelUnit named: '85-files.st'.
    (self expect: (u declaredRequires includes: 'Capability')) to beTrue.
    (self expect: (u declaredRequires includes: 'Fs')) to beFalse.
    (self expect: u declaredRequires) to equal: u declaredRequires asSortedCollection asArray
  ]
  testProvidesAreTheDefinedClasses [
    | u |
    u := KernelUnit named: '85-files.st'.
    (self expect: (u provides includes: 'Fs')) to beTrue.
    (self expect: (u provides includes: 'Object')) to beFalse.
    u provides do: [:n | (self expect: ((Smalltalk at: n asSymbol ifAbsent: [nil]) isKindOf: Behavior)) to beTrue]
  ]
  "un nom défini par l'unité n'est pas libre ; la superclasse d'une classe définie l'est"
  testOwnNamesAreNotFree [
    | u |
    u := KernelUnit named: '82-units.st'.
    (self expect: (u freeNames includes: 'KernelUnit')) to beFalse.
    (self expect: (u freeNames includes: 'Object')) to beTrue.
    (self expect: (u freeNames includes: 'World')) to beTrue.
    (self expect: u problems) to equal: #()
  ]
  testEveryKernelFileIsAUnit [
    (self expect: KernelUnit all size) to equal: World kernelFileNames size.
    (self expect: (KernelUnit all collect: [:u | u name]) asArray) to equal: World kernelFileNames asArray
  ]
]
