#!/bin/bash
# Prueba de variantes de certificado (solo CI)
APPB="$1"; T="$RUNNER_TEMP/v"; mkdir -p "$T"; cd "$T"
SSL=/usr/bin/openssl
try() {
  N=$1; EXT=$2; KEY=$3
  printf '[req]\ndistinguished_name=dn\nprompt=no\nx509_extensions=ext\n[dn]\nCN=Prueba %s\n[ext]\n%b\n' "$N" "$EXT" > $N.cnf
  if [ "$KEY" = ec ]; then $SSL ecparam -name prime256v1 -genkey -noout -out $N.k 2>/dev/null; $SSL req -x509 -new -key $N.k -out $N.c -days 100 -config $N.cnf 2>/dev/null
  else $SSL req -x509 -newkey rsa:2048 -nodes -keyout $N.k -out $N.c -days 100 -config $N.cnf 2>/dev/null; fi
  $SSL pkcs12 -export -inkey $N.k -in $N.c -out $N.p12 -passout pass:x 2>/dev/null
  KC="$T/$N.keychain-db"; security create-keychain -p x "$KC"; security set-keychain-settings "$KC"; security unlock-keychain -p x "$KC"
  security import $N.p12 -k "$KC" -P x -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k x "$KC" >/dev/null 2>&1
  eval "OLD=($(security list-keychains -d user))"; security list-keychains -d user -s "$KC" "${OLD[@]}"
  H=$($SSL x509 -in $N.c -noout -fingerprint -sha1 | sed 's/.*=//;s/://g')
  [ "$4" = trust ] && sudo security add-trusted-cert -d -r trustRoot -p codeSign -k "$KC" $N.c && echo "confianza puesta"
  cp "$APPB" $N.bin
  if codesign --force -s "$H" $N.bin 2>$N.err; then echo "$N: OK"; else echo "$N: FALLA $(cat $N.err)"; fi
  security list-keychains -d user -s "${OLD[@]}"
}
try sinbc 'keyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning' rsa
try ca 'basicConstraints=critical,CA:true\nkeyUsage=critical,digitalSignature,keyCertSign\nextendedKeyUsage=critical,codeSigning' rsa
try nocrit 'basicConstraints=CA:false\nkeyUsage=digitalSignature\nextendedKeyUsage=codeSigning\nsubjectKeyIdentifier=hash' rsa
try ec 'keyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning' ec
try trusted 'keyUsage=critical,digitalSignature\nextendedKeyUsage=critical,codeSigning' rsa trust
codesign -dvv $T/trusted.bin 2>&1 | grep -E "Authority|Signature"; codesign -d -r- $T/trusted.bin 2>&1 | tail -1
