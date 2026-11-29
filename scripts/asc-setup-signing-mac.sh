#!/usr/bin/env bash
#
# asc-setup-signing-mac.sh — richtet die Signatur fuer die Mac-App-Store-Fassung
# ein (Target „SetCraft DJ", Bundle-ID der iPhone-App, siehe DISTRIBUTION.md §10):
#
#   1. „Apple Distribution" muss vorhanden sein – signiert die App. Dasselbe
#      Zertifikat wie fuer iOS; legt asc-setup-signing.sh an.
#   2. „Mac Installer Distribution" – signiert das .pkg, das hochgeladen wird.
#      Wird hier angelegt (CSR lokal, ueber die ASC-API signiert, als PKCS#12 in
#      den Login-Schluesselbund importiert).
#   3. Profil „SetCraft DJ Mac App Store" (MAC_APP_STORE) fuer die Bundle-ID,
#      gebunden an „Apple Distribution", lokal installiert.
#
# Idempotent: was schon existiert, wird uebersprungen.
#
# Usage:
#   scripts/asc-setup-signing-mac.sh          # einrichten bzw. vervollstaendigen
#   scripts/asc-setup-signing-mac.sh --list   # nur den Ist-Zustand zeigen

set -euo pipefail

readonly CERT_DIR="$HOME/.appstoreconnect/certificates"
readonly PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
readonly APP_CERT_TYPE="DISTRIBUTION"                    # „Apple Distribution"
readonly INSTALLER_CERT_TYPE="MAC_INSTALLER_DISTRIBUTION" # „Mac Installer Distribution"
readonly PROFILE_TYPE="MAC_APP_STORE"
readonly PROFILE_NAME="SetCraft DJ Mac App Store"
readonly BUNDLE_ID="ch.buehler.beat.SetCraft.iOS"

log()  { printf '\n\033[1;34m> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m%s\033[0m\n' "$*"; }
fail() { printf '\033[1;31m%s\033[0m\n' "$*" >&2; exit 1; }

# shellcheck source=scripts/asc-auth.sh
source "$(dirname "${BASH_SOURCE[0]}")/asc-auth.sh"

show_state() {
    log "Zertifikate im Account"
    asc_api "/v1/certificates?limit=200" \
        | jq -r '.data[] | "   \(.attributes.certificateType)  \(.attributes.name)  laeuft ab \(.attributes.expirationDate[:10])"'
    log "Profile im Account"
    asc_api "/v1/profiles?limit=200" \
        | jq -r 'if (.data|length) == 0 then "   (keine)" else (.data[] | "   \(.attributes.profileType)  \(.attributes.name)  [\(.attributes.profileState)]") end'
    log "Lokale Identitaeten (Signieren und Installer)"
    security find-identity -v -p codesigning | grep -E "Apple Distribution" || true
    security find-identity -v -p basic | grep -E "Installer" || true
}

if [ "${1:-}" = "--list" ]; then
    show_state
    exit 0
fi

certs="$(asc_api "/v1/certificates?limit=200")" || fail "Abfrage fehlgeschlagen."

# ---------- 1) Apple Distribution (muss schon da sein) -----------------------

log "Apple Distribution pruefen"
app_cert_id="$(jq -r --arg t "$APP_CERT_TYPE" 'first(.data[] | select(.attributes.certificateType == $t) | .id) // empty' <<<"$certs")"
[ -n "$app_cert_id" ] || fail "Kein „Apple Distribution"-Zertifikat – zuerst scripts/asc-setup-signing.sh laufen lassen."
security find-identity -v -p codesigning | grep -q "Apple Distribution" \
    || fail "„Apple Distribution" ist im Account, aber nicht im Schluesselbund (privater Schluessel fehlt)."
echo "   vorhanden (id $app_cert_id)."

# ---------- 2) Mac Installer Distribution -----------------------------------

log "Mac Installer Distribution pruefen"
installer_id="$(jq -r --arg t "$INSTALLER_CERT_TYPE" 'first(.data[] | select(.attributes.certificateType == $t) | .id) // empty' <<<"$certs")"

if [ -n "$installer_id" ]; then
    echo "   vorhanden (id $installer_id) — Anlegen uebersprungen."
    security find-identity -v -p basic | grep -q "Installer" \
        || warn "   ACHTUNG: im Schluesselbund fehlt die passende Identitaet (privater Schluessel)."
else
    mkdir -p "$CERT_DIR"; chmod 700 "$CERT_DIR"
    stamp="$(date +%Y%m%d)"
    key_file="$CERT_DIR/mac-installer-distribution-$stamp.key"
    csr_file="$CERT_DIR/mac-installer-distribution-$stamp.csr"
    cer_file="$CERT_DIR/mac-installer-distribution-$stamp.cer"
    p12_file="$CERT_DIR/mac-installer-distribution-$stamp.p12"
    [ -f "$key_file" ] && fail "Es gibt schon einen Schluessel von heute: $key_file"

    echo "   Privaten Schluessel + CSR erzeugen (RSA 2048)."
    openssl genrsa -out "$key_file" 2048 2>/dev/null
    chmod 600 "$key_file"
    openssl req -new -key "$key_file" -out "$csr_file" \
        -subj "/CN=Mac Installer Distribution/O=Beat Buehler/C=CH" 2>/dev/null

    echo "   Zertifikat bei App Store Connect anfordern."
    response="$(jq -n --arg csr "$(cat "$csr_file")" --arg type "$INSTALLER_CERT_TYPE" \
        '{data: {type: "certificates", attributes: {csrContent: $csr, certificateType: $type}}}' \
        | curl -sS -X POST "$ASC_API/v1/certificates" \
            -H "Authorization: Bearer $ASC_TOKEN" -H "Content-Type: application/json" -d @-)"
    jq -e '.data.id' >/dev/null 2>&1 <<<"$response" || {
        jq -r '.errors[]? | "   \(.title)\n   \(.detail)"' <<<"$response" 2>/dev/null || echo "$response"
        fail "Anlegen fehlgeschlagen."
    }
    installer_id="$(jq -r '.data.id' <<<"$response")"
    jq -r '.data.attributes.certificateContent' <<<"$response" | base64 -d > "$cer_file"
    echo "   $(jq -r '.data.attributes.name' <<<"$response") — laeuft ab $(jq -r '.data.attributes.expirationDate[:10]' <<<"$response")"

    echo "   Als PKCS#12 buendeln und in den Login-Schluesselbund importieren."
    openssl x509 -inform DER -in "$cer_file" -out "$cer_file.pem" 2>/dev/null
    p12_pass="$(openssl rand -base64 18)"
    openssl pkcs12 -export -legacy -inkey "$key_file" -in "$cer_file.pem" \
        -name "Mac Installer Distribution" -out "$p12_file" -passout "pass:$p12_pass" 2>/dev/null
    chmod 600 "$p12_file"
    # productbuild/productsign signieren das .pkg. Beim ersten Mal fragt der
    # Schluesselbund trotzdem einmal nach — „Immer erlauben".
    security import "$p12_file" -k "$HOME/Library/Keychains/login.keychain-db" \
        -P "$p12_pass" -T /usr/bin/productbuild -T /usr/bin/productsign \
        -T /usr/bin/xcodebuild -T /usr/bin/security
fi

# ---------- 3) Mac-App-Store-Profil -----------------------------------------

log "Mac-App-Store-Profil pruefen"
profiles="$(asc_api "/v1/profiles?limit=200")" || fail "Abfrage fehlgeschlagen."
profile_id="$(jq -r --arg n "$PROFILE_NAME" 'first(.data[] | select(.attributes.name == $n) | .id) // empty' <<<"$profiles")"

if [ -n "$profile_id" ]; then
    echo "   „$PROFILE_NAME\" existiert (id $profile_id) — Anlegen uebersprungen."
    profile_response="$(asc_api "/v1/profiles/$profile_id")"
else
    bundle_uid="$(asc_api "/v1/bundleIds?limit=200" \
        | jq -r --arg b "$BUNDLE_ID" 'first(.data[] | select(.attributes.identifier == $b) | .id) // empty')"
    [ -n "$bundle_uid" ] || fail "Bundle-ID $BUNDLE_ID ist im Account nicht registriert."
    echo "   Anlegen fuer $BUNDLE_ID (id $bundle_uid), gebunden an Zertifikat $app_cert_id."
    profile_response="$(jq -n \
        --arg name "$PROFILE_NAME" --arg type "$PROFILE_TYPE" \
        --arg bundle "$bundle_uid" --arg cert "$app_cert_id" \
        '{data: {type: "profiles",
                 attributes: {name: $name, profileType: $type},
                 relationships: {bundleId: {data: {type: "bundleIds", id: $bundle}},
                                 certificates: {data: [{type: "certificates", id: $cert}]}}}}' \
        | curl -sS -X POST "$ASC_API/v1/profiles" \
            -H "Authorization: Bearer $ASC_TOKEN" -H "Content-Type: application/json" -d @-)"
    jq -e '.data.id' >/dev/null 2>&1 <<<"$profile_response" || {
        jq -r '.errors[]? | "   \(.title)\n   \(.detail)"' <<<"$profile_response" 2>/dev/null || echo "$profile_response"
        fail "Profil anlegen fehlgeschlagen."
    }
    echo "   laeuft ab $(jq -r '.data.attributes.expirationDate[:10]' <<<"$profile_response")"
fi

# ---------- 4) Profil lokal installieren ------------------------------------

log "Profil lokal ablegen"
mkdir -p "$PROFILE_DIR"
tmp_profile="$(mktemp -t setcraft-mas-profile)"
jq -r '.data.attributes.profileContent' <<<"$profile_response" | base64 -d > "$tmp_profile"
tmp_plist="$(mktemp -t setcraft-mas-profile-plist)"
security cms -D -i "$tmp_profile" > "$tmp_plist" 2>/dev/null
uuid="$(/usr/libexec/PlistBuddy -c "Print :UUID" "$tmp_plist")"
rm -f "$tmp_plist"
[ -n "$uuid" ] || fail "UUID aus dem Profil nicht lesbar."
# macOS-Profile tragen die Endung .provisionprofile (iOS: .mobileprovision).
mv "$tmp_profile" "$PROFILE_DIR/$uuid.provisionprofile"
echo "   $PROFILE_DIR/$uuid.provisionprofile"

show_state

cat <<NOTE

   Schluessel und Zertifikat liegen unter $CERT_DIR (chmod 600) – mitsichern,
   gehoert NICHT ins Repo.

   scripts/ExportOptions-MAS.plist signiert manuell gegen „$PROFILE_NAME".
   Naechster Schritt: ./scripts/release-mac.sh (App Store und DMG zusammen)
NOTE
