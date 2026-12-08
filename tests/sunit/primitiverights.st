"Qui peut écrire <primitive:> (plan « sans globales, primitives explicites », étape 2) : une primitive
 non déclarée dans la table (21-primtable) est refusée par les deux compilateurs et à l'installation ;
 une primitive d'autorité ne s'installe qu'avec le miroir de structure racine."
Object subclass: PrHost [
]

TestCase subclass: PrimitiveRightsTest [
  nl [ ^String with: (Character value: 10) ]
  testUndeclaredNumberIsACompileError [
    | src l s |
    src := 'zzUndeclared [' , self nl , ' <primitive: 499> ^1 ]'.
    l := StCompiler primLispCompile: src in: PrHost.
    s := StCompiler compile: src in: PrHost install: false.
    (self expect: l) to equal: #(2 'undeclared primitive').
    (self expect: {s line. s messageText}) to equal: #(2 'undeclared primitive').
    (self expect: (StCompiler primLispCompile: 'zzDeclared [ <primitive: 20> ^1 ]' in: PrHost) primitive) to equal: 20
  ]
  "une méthode forgée avec un numéro hors de la table n'est pas installée"
  testForgedUndeclaredPrimitiveIsNotInstalled [
    | m r |
    m := StCompiler compile: 'zzForged [ ^1 ]' in: PrHost install: false.
    m instVarAt: 8 put: 499.
    r := [PrHost primInstall: m selector: #zzForged. #installed] on: InvalidMethod do: [:e | e messageText].
    (self expect: r) to equal: 'invalid method: undeclared primitive'.
    (self expect: (PrHost includesSelector: #zzForged)) to beFalse
  ]
  "compilateur du runtime (primCompile:mirror:) : refus sous un miroir atténué"
  testAuthorityPrimitiveNeedsTheRootMirror [
    | m r |
    m := StructureMirror system attenuateTo: {PrHost}.
    r := PrHost primCompile: 'zzSys [ <primitive: #fsFetch> ^nil ]' mirror: m.
    (self expect: (r isKindOf: CompiledMethod)) to beTrue.
    r := PrHost primCompile: 'zzSys2 [ <primitive: #fsSys> ^nil ]' mirror: m.
    (self expect: r) to equal: #(1 'authority primitive needs the root structure mirror').
    (self expect: (PrHost includesSelector: #zzSys2)) to beFalse.
    r := PrHost primCompile: 'zzSys2 [ <primitive: #fsSys> ^nil ]' mirror: StructureMirror system.
    (self expect: (r isKindOf: CompiledMethod)) to beTrue.
    (self expect: (PrHost includesSelector: #zzSys2)) to beTrue
  ]
  "compilateur Smalltalk (primInstall:selector:mirror:) : même refus"
  testAuthorityPrimitiveNeedsTheRootMirrorSmalltalkCompiler [
    | m cm r |
    m := StructureMirror system attenuateTo: {PrHost}.
    cm := StCompiler compile: 'zzSys3 [ <primitive: #terminalFlush> ^nil ]' in: PrHost install: false.
    r := [PrHost primInstall: cm selector: #zzSys3 mirror: m. #installed] on: InvalidMethod do: [:e | e messageText].
    (self expect: r) to equal: 'invalid method: authority primitive needs the root structure mirror'.
    (self expect: (PrHost includesSelector: #zzSys3)) to beFalse.
    cm := StCompiler compile: 'zzPure [ <primitive: #objectIdentical> ^false ]' in: PrHost install: false.
    PrHost primInstall: cm selector: #zzPure mirror: m.
    (self expect: (PrHost includesSelector: #zzPure)) to beTrue
  ]
]
