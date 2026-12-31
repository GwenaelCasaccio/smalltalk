"Are We Fast Yet benchmark, ported from its SOM version. MIT licence: see bench/awfy/LICENSE."

AwfyBenchmark subclass: AwfySieve [
  benchmark [ | flags |
    flags := Array new: 5000 withAll: true.
    ^self sieve: flags size: 5000 ]
  verifyResult: result [ ^669 = result ]
  sieve: flags size: size [ | primeCount |
    primeCount := 0.
    2 to: size do: [:i |
      (flags at: i - 1) ifTrue: [ | k |
        primeCount := primeCount + 1.
        k := i + i.
        [k <= size] whileTrue: [flags at: k - 1 put: false. k := k + i]]].
    ^primeCount ]
]
