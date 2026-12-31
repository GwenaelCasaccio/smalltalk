"Are We Fast Yet benchmark, ported from its SOM version. MIT licence, and the Computer Language
 Benchmarks Game revised BSD licence (Copyright 2004-2013 Brent Fulgham): see bench/awfy/LICENSE.
 The inner-iteration count is the image size; verified sizes: 1 30 50 80 130 220 370 500 600 750
 1000 1700 2800."

AwfyBenchmark subclass: AwfyMandelbrot [
  innerBenchmarkLoop: innerIterations [ ^self verify: (self mandelbrot: innerIterations) inner: innerIterations ]
  verify: result inner: innerIterations [ | expected |
    expected := #(1 128 30 13243 50 37233 80 84972 130 232154 220 639352 370 1785368 500 3233055
      600 4605659 750 7201862 1000 12761391 1700 36933170 2800 99817673).
    1 to: expected size by: 2 do: [:i | (expected at: i) = innerIterations ifTrue: [^result = (expected at: i + 1)]].
    Transcript showCr: 'no verification result for ', innerIterations printString, ', result is ', result printString.
    ^false ]
  mandelbrot: size [ | sum byteAcc bitNum y |
    sum := 0.
    byteAcc := 0.
    bitNum := 0.
    y := 0.
    [y < size] whileTrue: [ | ci x |
      ci := (2.0 * y / size) - 1.0.
      x := 0.
      [x < size] whileTrue: [ | zrzr zi zizi cr escape z notDone |
        zrzr := 0.0.
        zizi := zi := 0.0.
        cr := (2.0 * x / size) - 1.5.
        z := 0.
        notDone := true.
        escape := 0.
        [notDone and: [z < 50]] whileTrue: [ | zr |
          zr := zrzr - zizi + cr.
          zi := 2.0 * zr * zi + ci.
          zrzr := zr * zr.
          zizi := zi * zi.
          zrzr + zizi > 4.0 ifTrue: [notDone := false. escape := 1].
          z := z + 1].
        byteAcc := (byteAcc bitShift: 1) + escape.
        bitNum := bitNum + 1.
        bitNum = 8
          ifTrue: [sum := sum + byteAcc. byteAcc := 0. bitNum := 0]
          ifFalse: [
            x = (size - 1) ifTrue: [
              byteAcc := byteAcc bitShift: 8 - bitNum.
              sum := sum + byteAcc.
              byteAcc := 0.
              bitNum := 0]].
        x := x + 1].
      y := y + 1].
    ^sum ]
]
