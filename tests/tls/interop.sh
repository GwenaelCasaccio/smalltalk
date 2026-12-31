#!/bin/sh
# Interoperability of the VM's TLS with OpenSSL (epic #587, step 10), on the checked-in test PKI
# (tests/tls/make-pki.sh): our client against openssl s_server (TLS 1.3, chain, mutual TLS, ALPN,
# TLS 1.2 by the compatible policy, and the refusals: expired, not yet valid, wrong host, unknown
# CA, self-signed, client-only certificate, TLS 1.2 under the strict policy), then openssl
# s_client against our server (verified chain and host name, mutual TLS), each with both providers
# (ring, and ST_TLS_PROVIDER=rust). Needs openssl (3.0 or later) and a built st.
# Usage: tests/tls/interop.sh [path/to/st]   (default target/release/st)
cd "$(dirname "$0")/../.."
st=${1:-target/release/st}
dir=$(pwd)/tests/tls
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"; kill $(jobs -p) 2>/dev/null' EXIT
fail=0
port=47700
export TLS_DIR="$dir" HOME="$tmp"

# $1 case, $2 expected reason (empty: success), then s_server arguments
client() {
  case=$1 expect=$2
  shift 2
  port=$((port + 1))
  openssl s_server -accept "127.0.0.1:$port" -rev -naccept 1 -quiet "$@" >"$tmp/server.out" 2>&1 &
  srv=$!
  sleep 0.3
  out=$(TLS_PORT=$port TLS_CASE=$case TLS_EXPECT=$expect timeout 60 "$st" --no-extensions tests/tls/interop.st 2>&1 | tail -1)
  kill $srv 2>/dev/null
  wait $srv 2>/dev/null
  report "$provider $case${expect:+ ($expect)}" "$out"
}

# $1 case, then s_client arguments; the answer must be the line reversed
server() {
  case=$1
  shift
  port=$((port + 1))
  TLS_PORT=$port TLS_CASE=$case timeout 60 "$st" --no-extensions tests/tls/interop.st >"$tmp/st.out" 2>&1 &
  stp=$!
  i=0
  while ! grep -q '^ready' "$tmp/st.out" 2>/dev/null && [ $i -lt 300 ]; do sleep 0.1; i=$((i + 1)); done
  answer=$(printf 'hello\n' | timeout 30 openssl s_client -connect "127.0.0.1:$port" -servername localhost \
    -CAfile "$dir/root.pem" -verify_return_error -verify_hostname localhost -quiet "$@" 2>"$tmp/client.err")
  wait $stp
  out=$(tail -1 "$tmp/st.out")
  if [ "$answer" != olleh ]; then
    out="FAIL s_client answered '$answer': $(grep -i -m1 'error\|verify' "$tmp/client.err")"
  fi
  report "$provider s_client -> $case" "$out"
}

report() {
  case "$2" in
    ok*) echo "ok   $1: ${2#ok }" ;;
    *) echo "FAIL $1: $2"; fail=1 ;;
  esac
}

for provider in ring rust; do
  export TLS_PROVIDER=$provider ST_TLS_PROVIDER=$provider
  # TLS 1.2 is the ring provider's only (public servers): refused by ours
  if [ $provider = ring ]; then tls12=''; else tls12=protocolVersion; fi
  s="-cert $dir/server.pem -key $dir/server-key.pem -cert_chain $dir/inter.pem"
  client ok '' $s -tls1_3
  client mtls '' $s -tls1_3 -Verify 1 -verify_return_error -CAfile "$dir/root.pem"
  client alpn '' $s -tls1_3 -alpn st-chat/1
  client tls12 "$tls12" $s -tls1_2
  client strict12 protocolVersion $s -tls1_2
  client expired expired -cert "$dir/expired.pem" -key "$dir/expired-key.pem" -cert_chain "$dir/inter.pem"
  client notyet notYetValid -cert "$dir/notyet.pem" -key "$dir/notyet-key.pem" -cert_chain "$dir/inter.pem"
  client wronghost hostMismatch -cert "$dir/wronghost.pem" -key "$dir/wronghost-key.pem" -cert_chain "$dir/inter.pem"
  client selfsigned unknownCa -cert "$dir/selfsigned.pem" -key "$dir/selfsigned-key.pem"
  client otherca unknownCa -cert "$dir/server.pem" -key "$dir/server-key.pem"
  client clientonly wrongUsage -cert "$dir/clientonly.pem" -key "$dir/clientonly-key.pem" -cert_chain "$dir/inter.pem"
  client nocert noCertificate $s -tls1_3 -Verify 1 -verify_return_error -CAfile "$dir/root.pem"
  server server -tls1_3
  server server-mtls -tls1_3 -cert "$dir/client.pem" -key "$dir/client-key.pem" -cert_chain "$dir/inter.pem"
done
[ $fail = 0 ] && echo "interop: all passed" || echo "interop: FAILED"
exit $fail
