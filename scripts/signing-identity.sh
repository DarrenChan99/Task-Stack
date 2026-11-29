#!/bin/zsh
# Makes sure a self-signed "Cosmo Dev" code-signing identity exists and is usable; prints the keychain to sign with.
# A stable identity keeps the Accessibility/Calendar grants across rebuilds (ad-hoc signatures change every build).
# It lives in its own keychain with a fixed password so codesign never needs a GUI prompt or the login password.
# ponytail: local dev identity only, the password guards nothing beyond this Mac's own TCC grants.
set -euo pipefail
name="Cosmo Dev" kc=~/Library/Keychains/cosmo-dev.keychain-db pw=cosmo-dev
[[ -f $kc ]] || security create-keychain -p $pw $kc
security unlock-keychain -p $pw $kc
security set-keychain-settings $kc          # no auto-lock
if ! security find-identity -p codesigning $kc | grep -q "\"$name\""; then
  tmp=$(mktemp -d)
  trap 'rm -rf $tmp' EXIT
  cat > $tmp/cfg <<CFG
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CFG
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -keyout $tmp/key.pem -out $tmp/cert.pem -config $tmp/cfg 2>/dev/null
  openssl pkcs12 -export -legacy -inkey $tmp/key.pem -in $tmp/cert.pem -out $tmp/id.p12 -passout pass:$pw 2>/dev/null \
    || openssl pkcs12 -export -inkey $tmp/key.pem -in $tmp/cert.pem -out $tmp/id.p12 -passout pass:$pw
  security import $tmp/id.p12 -k $kc -P $pw -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k $pw $kc >/dev/null
  echo "created signing identity: $name" >&2
fi
echo $kc
