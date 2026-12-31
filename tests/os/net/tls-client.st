"TLS on bare metal (epic #587, step 6): the network has no TLS of its own (EOPNOTSUPP), so the
 image puts a TlsStream over a clear TCP connection to a server of the host (10.0.2.2, started by
 tests/os/run.sh with tests/tls/server-chain.pem, TLS 1.3: it answers a line in capitals),
 checked by the SPKI pin of tests/tls/server.pem; then a wrong pin is refused."
Eval [
  | pin s r |
  pin := 'd41f11ed7345d6a65e10391540dcaeda0860d1d94ff860c6f3ff66ce0f1356b9'.
  s := TlsStream connectTo: '10.0.2.2' port: 47314
    config: (TlsConfig client: 'localhost' trust: (TlsTrust pinSpki: pin)).
  s waitConnected.
  Transcript showCr: 'tls: ' , s protocolVersion , ' ' , (s spkiPin = pin) printString.
  s sendLine: 'hello over tls'.
  Transcript showCr: s nextLine.
  s close.
  r := [(Socket tlsTo: '10.0.2.2' port: 47314 pin: (String new: 64 withAll: $0)) waitConnectedMs: 20000. 'connected']
    on: NetError do: [:e | (e messageText indexOfSubstring: 'mismatch') > 0].
  Transcript showCr: 'wrong pin refused: ' , r printString
]
