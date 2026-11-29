# mac-release-lib.sh — Gemeinsames für die Mac-Releases. Zum Einbinden mit
# `source`, nicht zum Ausführen.
#
# Die DMG-App («SetCraft», Sparkle) und die App-Store-Fassung («SetCraft DJ»)
# bauen dieselben Quellen und teilen Version und Build-Nummer
# (docs/DISTRIBUTION.md §4). Veröffentlicht werden sie immer zusammen über
# scripts/release-mac.sh. Die beiden Einzelskripte rufen hier `mac_versions`
# und `mac_require_combined` auf, damit kein Kanal allein oder mit anderer
# Nummer hinausgeht.
#
# Erwartet: aktuelles Verzeichnis = Projektwurzel, DEVELOPER_DIR gesetzt.

# Wert eines Build-Settings aus der Ausgabe von `-showBuildSettings` (stdin).
# Exakter Schlüssel: „MARKETING_VERSION" soll nicht auch
# „INFOPLIST_KEY_…MARKETING_VERSION" treffen.
_mac_setting() {
    awk -F' = ' -v key="$1" '{ k = $1; gsub(/^ +| +$/, "", k) } k == key { print $2; exit }' \
        | tr -d ' '
}

# Liest Version und Build-Nummer beider Mac-Targets (Release-Konfiguration)
# und setzt MAC_VERSION und MAC_BUILD. Gibt 1 zurück, wenn sie nicht lesbar
# sind oder voneinander abweichen — dann liefe ein Kanal mit einer anderen
# Nummer hinaus als der andere.
mac_versions() {
    local dmg mas dmg_version dmg_build mas_version mas_build
    dmg="$(xcodebuild -project SetCraft.xcodeproj -scheme SetCraft \
        -configuration Release -showBuildSettings 2>/dev/null)"
    mas="$(xcodebuild -project SetCraft.xcodeproj -scheme "SetCraft DJ" \
        -configuration Release -showBuildSettings 2>/dev/null)"
    dmg_version="$(_mac_setting MARKETING_VERSION <<<"$dmg")"
    dmg_build="$(_mac_setting CURRENT_PROJECT_VERSION <<<"$dmg")"
    mas_version="$(_mac_setting MARKETING_VERSION <<<"$mas")"
    mas_build="$(_mac_setting CURRENT_PROJECT_VERSION <<<"$mas")"

    if [ -z "$dmg_version" ] || [ -z "$dmg_build" ] || [ -z "$mas_version" ] || [ -z "$mas_build" ]; then
        printf '\033[1;31m✖ Version der Mac-Targets nicht lesbar – xcodebuild -showBuildSettings lieferte nichts (DEVELOPER_DIR?).\033[0m\n' >&2
        return 1
    fi
    if [ "$dmg_version" != "$mas_version" ] || [ "$dmg_build" != "$mas_build" ]; then
        printf '\033[1;31m✖ Die beiden Mac-Fassungen laufen auseinander:\n   SetCraft (DMG):          %s (%s)\n   SetCraft DJ (App Store): %s (%s)\n   Angleichen mit scripts/bump-mac-build.sh, committen, pushen.\033[0m\n' \
            "$dmg_version" "$dmg_build" "$mas_version" "$mas_build" >&2
        return 1
    fi
    MAC_VERSION="$dmg_version"
    MAC_BUILD="$dmg_build"
}

# Sperre für die Einzelskripte: Sie laufen nur aus scripts/release-mac.sh
# (SETCRAFT_MAC_RELEASE=combined). Bewusst einzeln nur im Notfall mit
# ALLOW_SINGLE_MAC_RELEASE=1 — dann muss der andere Kanal nachziehen.
mac_require_combined() {
    [ "${SETCRAFT_MAC_RELEASE:-}" = "combined" ] && return 0
    if [ "${ALLOW_SINGLE_MAC_RELEASE:-0}" = "1" ]; then
        printf '\033[1;33mWARNUNG: %s veröffentlicht nur eine der beiden Mac-Fassungen (ALLOW_SINGLE_MAC_RELEASE=1). Der andere Kanal muss mit derselben Build-Nummer nachziehen.\033[0m\n' "$1" >&2
        return 0
    fi
    printf '\033[1;31m✖ %s veröffentlicht nur eine der beiden Mac-Fassungen.\n   Mac-Releases laufen über ./scripts/release-mac.sh (DMG und App Store zusammen).\n   Bewusst einzeln, nur im Notfall: ALLOW_SINGLE_MAC_RELEASE=1 %s\033[0m\n' "$1" "$1" >&2
    return 1
}
