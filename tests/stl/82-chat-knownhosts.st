"The chat's server keys in a TlsKnownHosts, and the migration of its former store (known_servers:
 'host:port certificate-fingerprint' lines): nominal (the entry pins the certificate until the
 next connection replaces it by the key, the old file is kept, the migration is done once), a
 changed certificate refused, a corrupted and an oversized old file (ChatError only, nothing
 imported, the old file kept), and the certificate entries of TlsKnownHosts files"
Eval [
  | srv until mk a k nl d err |
  nl := String with: (Character value: 10).
  srv := ChatServer new directory: '/khsrv'; port: 7520; iterations: 2; yourself.
  srv addAccount: 'alice' password: 'secret1'.
  srv startInBackground.
  until := [:cond | | n | n := 0. [cond value or: [n > 500]] whileFalse: [(Delay forMilliseconds: 10) wait. n := n + 1]. cond value].
  mk := [(ChatClient host: 'localhost' port: 7520 nick: 'alice' password: 'secret1') reconnect: false; yourself].
  err := [:blk | [blk value. 'no error'] on: Error do: [:e | e class name asString , ': ' , e messageText]].

  "--- nominal: the old store pins the server's certificate (in capitals, with a blank line)"
  ChatClient knownHostsPath: '/kh1/known_hosts'.
  Mkdir new parents: '/kh1'.
  Fs write: '/kh1/known_servers' with: 'localhost:7520 ' , srv fingerprint asUppercase , nl , nl , 'other:1 ' , (String new: 64 withAll: $b) , nl.
  k := ChatClient knownHosts.
  (Fs exists: '/kh1/known_hosts') printNl.
  ((k pinFor: 'localhost:7520') = ('cert:' , srv fingerprint)) printNl.
  (k pinFor: 'other:1') printNl.
  "the first connection needs no question: the certificate is the one pinned; its key replaces it"
  a := mk value.
  a connect.
  (until value: [a isConnected]) printNl.
  ((ChatClient knownHosts pinFor: 'localhost:7520') = srv spkiPin) printNl.
  a disconnect.
  "the old file is kept as it was; a second look does not migrate again"
  ((Fs read: '/kh1/known_servers') startsWith: 'localhost:7520 ' , srv fingerprint asUppercase) printNl.
  Fs write: '/kh1/known_servers' with: 'late:2 ' , (String new: 64 withAll: $c) , nl.
  (ChatClient knownHosts pinFor: 'late:2') printNl.
  (ChatClient migrateKnownServers) printNl.

  "--- an old pin of another certificate: refused as a changed key, the entry stays"
  ChatClient knownHostsPath: '/kh2/known_hosts'.
  Mkdir new parents: '/kh2'.
  Fs write: '/kh2/known_servers' with: 'localhost:7520 ' , (String new: 64 withAll: $a) , nl.
  a := mk value.
  a trust: [:pin | true].
  a connect.
  (until value: [a state == #refused]) printNl.
  ((a lastError indexOfSubstring: 'server key changed') > 0) printNl.
  ((ChatClient knownHosts pinFor: 'localhost:7520') = ('cert:' , (String new: 64 withAll: $a))) printNl.

  "--- corrupted old files: only ChatError, nothing written by the migration itself"
  (err value: [ChatClient parseKnownServers: 'localhost:7520']) printNl.
  (err value: [ChatClient parseKnownServers: 'a:1 ' , (String new: 64 withAll: $a) , nl , 'b:2 xyz']) printNl.
  (err value: [ChatClient parseKnownServers: 'a:1 ' , (String new: 63 withAll: $a) , 'g']) printNl.
  (err value: [ChatClient parseKnownServers: 'a:1 b:2 ' , (String new: 64 withAll: $a)]) printNl.
  (err value: [ChatClient parseKnownServers: (String new: 65537 withAll: $a)]) printNl.
  (ChatClient parseKnownServers: '') printNl.
  ChatClient knownHostsPath: '/kh3/known_hosts'.
  Mkdir new parents: '/kh3'.
  Fs write: '/kh3/known_servers' with: 'localhost:7520 ' , srv fingerprint , nl , 'garbage' , nl.
  (err value: [ChatClient migrateKnownServers]) printNl.
  (Fs exists: '/kh3/known_hosts') printNl.
  "known_hosts: the servers will be asked about again; the old file stays for a look"
  k := ChatClient knownHosts.
  k hosts printNl.
  (Fs exists: '/kh3/known_servers') printNl.
  a := mk value.
  a connect.
  (until value: [a state == #refused]) printNl.
  ((a lastError indexOfSubstring: 'server key not accepted') > 0) printNl.

  "--- an oversized old file: refused before it is read"
  ChatClient knownHostsPath: '/kh4/known_hosts'.
  Mkdir new parents: '/kh4'.
  Fs write: '/kh4/known_servers' with: (String new: 70000 withAll: $a).
  (err value: [ChatClient migrateKnownServers]) printNl.
  ChatClient knownHosts hosts printNl.

  "--- certificate entries in TlsKnownHosts files"
  d := TlsKnownHosts parse: 'a:1 cert:' , (String new: 64 withAll: $e) , nl , 'b:2 cert:' , (String new: 63 withAll: $e) , nl , 'c:3 cert:' , (String new: 64 withAll: $E).
  d keys asSortedCollection asArray printNl.
  ((TlsKnownHosts textOf: d) = ('a:1 cert:' , (String new: 64 withAll: $e) , nl)) printNl.
  (TlsKnownHosts certificatePinOf: 'cert:' , (String new: 64 withAll: $0)) size printNl.
  (TlsKnownHosts certificatePinOf: (String new: 64 withAll: $0)) printNl.
  srv stop.
  ChatClient knownHostsPath: nil
]
