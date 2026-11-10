"UserInterrupt non traitée hors REPL : message, pile d'appels, arrêt"
Object subclass: Looper [ spin [ Smalltalk raiseSignal: Signal int. [true] whileTrue: [] ] ]
Eval [ Smalltalk enableInterrupts. Looper new spin ]
