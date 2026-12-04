#!/usr/bin/env bash
# Le serveur FTPS d'o2switch n'envoie pas son certificat intermédiaire.
# On le récupère, on vérifie qu'il remonte à une autorité reconnue, puis on
# l'écrit dans un fichier à ajouter aux autorités de confiance.
# Usage : ftps-ca-chain.sh <serveur> <fichier-sortie> [autorités-racines]
set -euo pipefail
host=$1 out=$2 roots=${3:-/etc/ssl/certs/ca-certificates.crt}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

echo QUIT | openssl s_client -connect "$host:21" -starttls ftp -servername "$host" 2>/dev/null \
  | openssl x509 > "$tmp/leaf.pem"

: > "$tmp/chain.pem"
cert="$tmp/leaf.pem"
for i in 1 2 3; do
  url=$(openssl x509 -in "$cert" -noout -text | sed -n 's/.*CA Issuers - URI://p' | head -1)
  [ -n "$url" ] || break
  curl -fsSL --max-time 20 "$url" -o "$tmp/$i.der"
  openssl x509 -inform DER -in "$tmp/$i.der" -out "$tmp/$i.pem"
  cat "$tmp/$i.pem" >> "$tmp/chain.pem"
  cert="$tmp/$i.pem"
  if openssl verify -CAfile "$roots" -untrusted "$tmp/chain.pem" \
      -verify_hostname "$host" "$tmp/leaf.pem" >/dev/null 2>&1; then
    # Chaque certificat ajouté doit lui-même être validé par une racine connue
    for pem in "$tmp"/[0-9].pem; do
      openssl verify -CAfile "$roots" -untrusted "$tmp/chain.pem" "$pem" >/dev/null
    done
    cp "$tmp/chain.pem" "$out"
    echo "Certificat de $host validé."
    exit 0
  fi
done
echo "Certificat de $host impossible à valider." >&2
exit 1
