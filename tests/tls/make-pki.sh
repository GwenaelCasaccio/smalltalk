#!/bin/sh
# Remakes the test PKI of the TLS epic (#587) in tests/tls/ with OpenSSL (3.4 or later: -not_before
# and -not_after). Checked in; the interoperability script (interop.sh) and tests use these files,
# never a PKI made at run time. ECDSA P-256 keys (our provider signs with P-256 and Ed25519).
#   root.pem          the root CA (CN=st test root), valid 2025-2125
#   inter.pem         an intermediate CA issued by the root
#   server.pem        localhost, 127.0.0.1, server2.test: issued by the intermediate (serverAuth);
#   server-chain.pem  server.pem then inter.pem
#   server2.pem       server2.test only (SNI tests)
#   client.pem        a client certificate (CN=st test client, clientAuth), issued by the intermediate
#   expired.pem       localhost, ended in 2020;   notyet.pem: localhost, starts in 2120
#   wronghost.pem     other.test only;            clientonly.pem: localhost with clientAuth only
#   selfsigned.pem    localhost, self-signed
#   other-root.pem    another root CA (unknown to the tests' trust)
# Each NAME.pem has its key in NAME-key.pem (PKCS#8). The SPKI pin of server.pem is written in
# tests/os/net/tls-client.st: update it after remaking the PKI. Usage: tests/tls/make-pki.sh
set -e
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
key() { openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$1-key.pem" 2>/dev/null; }
# NAME SUBJECT ISSUER(NAME or self) EXTENSIONS NOT_BEFORE NOT_AFTER
cert() {
  key "$1"
  printf '%s\n' "$4" >"$tmp/ext"
  if [ "$3" = self ]; then
    cat "$tmp/req" "$tmp/ext" >"$tmp/self"
    openssl req -new -x509 -key "$1-key.pem" -subj "$2" -out "$1.pem" -config "$tmp/self" -extensions v3 \
      -not_before "$5" -not_after "$6"
  else
    openssl req -new -key "$1-key.pem" -subj "$2" -out "$tmp/$1.csr"
    openssl x509 -req -in "$tmp/$1.csr" -CA "$3.pem" -CAkey "$3-key.pem" -set_serial "0x$(openssl rand -hex 8)" \
      -extfile "$tmp/ext" -extensions v3 -not_before "$5" -not_after "$6" -out "$1.pem" 2>/dev/null
  fi
}
printf '[req]\ndistinguished_name=dn\n[dn]\n' >"$tmp/req"
export OPENSSL_CONF="$tmp/req"
CA='[v3]
basicConstraints=critical,CA:true
keyUsage=critical,keyCertSign,cRLSign
subjectKeyIdentifier=hash'
leaf() {
  printf '[v3]\nbasicConstraints=critical,CA:false\nkeyUsage=critical,digitalSignature\nextendedKeyUsage=%s\nsubjectKeyIdentifier=hash\nauthorityKeyIdentifier=keyid\n%s\n' "$1" "$2"
}
FROM=20250101000000Z
TO=21250101000000Z
cert root '/CN=st test root' self "$CA" $FROM $TO
cert inter '/CN=st test intermediate' root "$CA
authorityKeyIdentifier=keyid" $FROM $TO
cert server '/CN=localhost' inter "$(leaf serverAuth 'subjectAltName=DNS:localhost,IP:127.0.0.1,DNS:server2.test')" $FROM $TO
cert server2 '/CN=server2.test' inter "$(leaf serverAuth 'subjectAltName=DNS:server2.test')" $FROM $TO
cert client '/CN=st test client' inter "$(leaf clientAuth 'subjectAltName=DNS:client.test')" $FROM $TO
cert expired '/CN=localhost' inter "$(leaf serverAuth 'subjectAltName=DNS:localhost,IP:127.0.0.1')" 20190101000000Z 20200101000000Z
cert notyet '/CN=localhost' inter "$(leaf serverAuth 'subjectAltName=DNS:localhost,IP:127.0.0.1')" 21200101000000Z 21250101000000Z
cert wronghost '/CN=other.test' inter "$(leaf serverAuth 'subjectAltName=DNS:other.test')" $FROM $TO
cert clientonly '/CN=localhost' inter "$(leaf clientAuth 'subjectAltName=DNS:localhost,IP:127.0.0.1')" $FROM $TO
cert selfsigned '/CN=localhost' self "$(leaf serverAuth 'subjectAltName=DNS:localhost,IP:127.0.0.1' | sed /authorityKeyIdentifier/d)" $FROM $TO
cert other-root '/CN=st other root' self "$CA" $FROM $TO
for n in server server2 client expired notyet wronghost clientonly; do cat "$n.pem" inter.pem >"$n-chain.pem"; done
echo "test PKI written in $(pwd)"
