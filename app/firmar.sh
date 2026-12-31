#!/bin/bash
# Firma Upload-it.app con un certificado propio que se crea una sola vez en este Mac.
# Así macOS reconoce la app como la misma tras cada actualización y no vuelve a pedir permisos.
APP="$1"
[ -d "$APP/Contents/MacOS" ] || exit 1
DIR="$HOME/Library/Application Support/Upload-it/firma"
KC="$DIR/firma.keychain-db"
mkdir -p "$DIR" && chmod 700 "$DIR"
if [ ! -f "$KC" ] || [ ! -f "$DIR/huella" ]; then
  rm -f "$KC" "$DIR"/*
  PW=$(openssl rand -hex 16); echo -n "$PW" > "$DIR/clave"; chmod 600 "$DIR/clave"
  cat > "$DIR/c.cnf" <<'CNF'
[req]
distinguished_name=dn
prompt=no
x509_extensions=ext
[dn]
CN=Upload-it (este Mac)
[ext]
basicConstraints=critical,CA:false
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
CNF
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "$DIR/k.pem" -out "$DIR/c.pem" -days 7300 -config "$DIR/c.cnf" >/dev/null 2>&1 &&
  openssl pkcs12 -export -inkey "$DIR/k.pem" -in "$DIR/c.pem" -out "$DIR/f.p12" -passout pass:"$PW" >/dev/null 2>&1 &&
  security create-keychain -p "$PW" "$KC" >/dev/null 2>&1 &&
  security set-keychain-settings "$KC" &&
  security import "$DIR/f.p12" -k "$KC" -P "$PW" -T /usr/bin/codesign >/dev/null 2>&1 &&
  security set-key-partition-list -S apple-tool:,apple: -s -k "$PW" "$KC" >/dev/null 2>&1 &&
  openssl x509 -in "$DIR/c.pem" -noout -fingerprint -sha1 | sed 's/.*=//;s/://g' > "$DIR/huella"
  rm -f "$DIR/k.pem" "$DIR/f.p12" "$DIR/c.cnf"
fi
if [ -s "$DIR/huella" ]; then
  security unlock-keychain -p "$(cat "$DIR/clave")" "$KC" 2>/dev/null
  if codesign --force --deep --keychain "$KC" -s "$(cat "$DIR/huella")" "$APP" 2>/dev/null; then exit 0; fi
fi
codesign --force --deep -s - "$APP"   # si algo falla, firma normal
