#!/bin/bash
# bash linux_make_deb.sh [chemin/vers/le/binaire/chronomodel]
#
# Construit le paquet Debian de ChronoModel à partir d'un binaire Release déjà compilé.
# Auteur: Philippe Dufresne
#
# Compatibilité : le paquet dépend du Qt 6 du système (pas de Qt embarqué).
# Construit sur Debian 13 (trixie, Qt 6.8.2, glibc 2.41), il s'installe sur :
#   - Debian 13 et suivantes
#   - Ubuntu 25.04 (Qt 6.8.3), 25.10 et 26.04 LTS (Qt 6.9.x)
# Il NE s'installe PAS sur Ubuntu 24.04 LTS (Qt 6.4.2, glibc 2.39) : apt refusera
# l'installation car les dépendances ne sont pas satisfaites.
#
# Prérequis : sudo apt install dpkg-dev binutils lintian

set -euo pipefail

# ---------------------------------------------------------------------------
# Variables à mettre à jour à chaque version
# ---------------------------------------------------------------------------
VERSION=4.0.0
DEB_REVISION=3              # à incrémenter si on refait un paquet pour la même VERSION
QT_VERSION=6.8.2            # Qt du système utilisé pour compiler (Debian 13 : 6.8.2)
TARGET_LABEL="deb13_ubuntu25"

SOURCES_PATH="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # racine du dépôt
DEPLOY_PATH="$SOURCES_PATH/deploy/linux"
OUTPUT_DIR="${OUTPUT_DIR:-$SOURCES_PATH/build/deb}"

MAINTAINER_NAME="Dufresne Philippe"
MAINTAINER_EMAIL="philippe.dufresne@univ-rennes.fr"

DATE_FILE=$(date '+%Y%m%d')
DEB_VERSION="${VERSION}-${DEB_REVISION}"
QT_MIN="${QT_VERSION%.*}.0"   # 6.8.2 -> 6.8.0 : version minimale de Qt exigée à l'exécution
PACKAGE_NAME="chronomodel_v${DEB_VERSION}_qt${QT_VERSION}_amd64_${TARGET_LABEL}_${DATE_FILE}"   # en minuscules
WORKING_PATH="$OUTPUT_DIR/$PACKAGE_NAME"
DEB_FILE="$OUTPUT_DIR/$PACKAGE_NAME.deb"
CHANGES_MESSAGE="Package build ${VERSION} for Qt ${QT_VERSION} (Debian 13, Ubuntu 25.04 and later)."

die() { echo "ERREUR : $*" >&2; exit 1; }

# ---------------------------------------------------------------------------
echo " 0 - Contrôles préalables"
for tool in dpkg-deb dpkg-shlibdeps objdump readelf strip; do
    command -v "$tool" >/dev/null 2>&1 || die "$tool introuvable (sudo apt install dpkg-dev binutils)"
done

# Binaire : argument, sinon build Release de Qt Creator (shadow build), sinon ancien emplacement
if [ $# -ge 1 ]; then
    BINARY="$1"
else
    BINARY=""
    for candidate in \
        "$SOURCES_PATH/build/qt_${QT_VERSION//./_}-Release/build/release/chronomodel" \
        "$SOURCES_PATH/build/release/chronomodel"; do
        if [ -f "$candidate" ]; then BINARY="$candidate"; break; fi
    done
fi
if [ -z "$BINARY" ] || [ ! -f "$BINARY" ]; then
    echo "Binaires chronomodel trouvés dans build/ :"
    find "$SOURCES_PATH/build" -type f -name chronomodel 2>/dev/null | sed 's/^/   /' || true
    die "binaire Release introuvable. Compiler en Release ou passer le chemin en argument."
fi
echo "   Binaire : $BINARY"
case "$BINARY" in
    *[Dd]ebug*) die "c'est un binaire Debug (-O0, qDebug actif). Compiler en Release." ;;
esac

# Le binaire doit utiliser le Qt du système, sinon le paquet est inutilisable ailleurs
RPATH=$(readelf -d "$BINARY" | grep -E 'R(UN)?PATH' || true)
if [ -n "$RPATH" ]; then
    echo "   RPATH/RUNPATH présent : $RPATH"
    die "le binaire a été lié avec un Qt hors système (ex. ~/Qt/${QT_VERSION}). Utiliser le kit Qt du système (qmake6, paquet qt6-base-dev)."
fi
QTCORE_LIB=$(ldd "$BINARY" | awk '/libQt6Core\.so/ {print $3}')
[ -n "$QTCORE_LIB" ] || die "libQt6Core introuvable par ldd (Qt 6 du système installé ?)"
case "$QTCORE_LIB" in
    /lib/*|/usr/lib/*) echo "   Qt du système : $QTCORE_LIB" ;;
    *) die "libQt6Core est chargée depuis $QTCORE_LIB, pas depuis le système." ;;
esac
SYS_QT=$(dpkg-query -W -f='${Version}' libqt6core6t64 2>/dev/null || dpkg-query -W -f='${Version}' libqt6core6 2>/dev/null || echo "?")
echo "   Paquet Qt du système : $SYS_QT (attendu : ${QT_VERSION})"
case "$SYS_QT" in
    "${QT_VERSION}"*) ;;
    *) echo "   ATTENTION : le Qt du système ne correspond pas à QT_VERSION=${QT_VERSION}" ;;
esac

echo " 1 - RAZ du dossier de travail : $WORKING_PATH"
mkdir -p "$OUTPUT_DIR"
rm -rf "$WORKING_PATH" 2>/dev/null || sudo rm -rf "$WORKING_PATH"   # anciens dossiers en root
rm -f "$DEB_FILE"

echo " 2 - Construction de la structure"
mkdir -p "$WORKING_PATH/DEBIAN" \
         "$WORKING_PATH/usr/bin" \
         "$WORKING_PATH/usr/share/applications" \
         "$WORKING_PATH/usr/share/doc/chronomodel" \
         "$WORKING_PATH/usr/share/icons/hicolor/scalable/apps" \
         "$WORKING_PATH/usr/share/pixmaps" \
         "$WORKING_PATH/usr/share/man/man1"

echo " 3 - Copie de l'application dans /usr/bin"
cp "$BINARY" "$WORKING_PATH/usr/bin/chronomodel"
strip --strip-unneeded --remove-section=.comment --remove-section=.note "$WORKING_PATH/usr/bin/chronomodel"

echo " 4 - Copie des icônes"
cp "$SOURCES_PATH/icon/icon_svg.svg" "$WORKING_PATH/usr/share/icons/hicolor/scalable/apps/chronomodel.svg"
cp "$SOURCES_PATH/icon/Chronomodel.png" "$WORKING_PATH/usr/share/pixmaps/chronomodel.png"

echo " 5 - Mise à jour du changelog Debian"
# Source unique : deploy/linux/changelog. Une entrée n'est ajoutée que si la version n'y est pas encore.
CHANGELOG="$DEPLOY_PATH/changelog"
if ! grep -q "^chronomodel (${DEB_VERSION})" "$CHANGELOG"; then
    tmpfile=$(mktemp)
    {
        echo "chronomodel (${DEB_VERSION}) unstable; urgency=medium"
        echo
        echo "  * ${CHANGES_MESSAGE}"
        echo
        echo " -- ${MAINTAINER_NAME} <${MAINTAINER_EMAIL}>  $(LC_ALL=C date -R)"
        echo
        cat "$CHANGELOG"
    } > "$tmpfile"
    mv "$tmpfile" "$CHANGELOG"
    echo "   Entrée ${DEB_VERSION} ajoutée dans $CHANGELOG"
else
    echo "   Entrée ${DEB_VERSION} déjà présente"
fi
mkdir -p "$SOURCES_PATH/debian"
cp "$CHANGELOG" "$SOURCES_PATH/debian/changelog"
cp "$CHANGELOG" "$WORKING_PATH/usr/share/doc/chronomodel/changelog.Debian"
gzip -9n "$WORKING_PATH/usr/share/doc/chronomodel/changelog.Debian"

echo " 6 - Documentation et page man"
cp "$SOURCES_PATH/README" "$WORKING_PATH/usr/share/doc/chronomodel/README"
cp "$DEPLOY_PATH/copyright" "$WORKING_PATH/usr/share/doc/chronomodel/copyright"
cp "$DEPLOY_PATH/chronomodel.1" "$WORKING_PATH/usr/share/man/man1/chronomodel.1"
gzip -9n "$WORKING_PATH/usr/share/man/man1/chronomodel.1"

echo " 7 - Copie du fichier .desktop"
cp "$DEPLOY_PATH/chronomodel.desktop" "$WORKING_PATH/usr/share/applications/chronomodel.desktop"

echo " 8 - Calcul des dépendances (dpkg-shlibdeps)"
SHLIB_TMP=$(mktemp -d)
mkdir -p "$SHLIB_TMP/debian"
printf 'Source: chronomodel\n\nPackage: chronomodel\nArchitecture: amd64\n' > "$SHLIB_TMP/debian/control"
SHLIBS=$(cd "$SHLIB_TMP" && dpkg-shlibdeps -O -e"$WORKING_PATH/usr/bin/chronomodel" 2>/dev/null | sed -n 's/^shlibs:Depends=//p')
rm -rf "$SHLIB_TMP"
[ -n "$SHLIBS" ] || die "dpkg-shlibdeps n'a renvoyé aucune dépendance"
# Qt ne garantit que la compatibilité ascendante : on exige au moins le Qt de compilation
SHLIBS=$(echo "$SHLIBS" | sed -E "s/(libqt6[a-z0-9]+)( \([^)]*\))?/\1 (>= ${QT_MIN})/g")
# Greffons chargés à l'exécution (invisibles pour dpkg-shlibdeps) :
#   qt6-qpa-plugins : plateforme xcb/X11, indispensable pour ouvrir une fenêtre
#   qt6-wayland     : session Wayland (GNOME/KDE récents)
#   qt6-svg-plugins : icônes et images SVG
DEPENDS="${SHLIBS}, qt6-qpa-plugins"
RECOMMENDS="qt6-wayland, qt6-svg-plugins"
echo "   Depends    : $DEPENDS"
echo "   Recommends : $RECOMMENDS"

echo " 9 - Fichier DEBIAN/control"
INSTALLED_SIZE=$(du -sk --exclude=DEBIAN "$WORKING_PATH" | cut -f1)
{
    echo "Package: chronomodel"
    echo "Version: ${DEB_VERSION}"
    echo "Section: science"
    echo "Priority: optional"
    echo "Architecture: amd64"
    echo "Installed-Size: ${INSTALLED_SIZE}"
    echo "Depends: ${DEPENDS}"
    echo "Recommends: ${RECOMMENDS}"
    grep -E '^(Maintainer|Homepage):' "$DEPLOY_PATH/control"
    sed -n '/^Description:/,$p' "$DEPLOY_PATH/control"
} > "$WORKING_PATH/DEBIAN/control"
cat "$WORKING_PATH/DEBIAN/control" | sed 's/^/   /'

echo " 10 - Droits des fichiers"
find "$WORKING_PATH" -type d -exec chmod 0755 {} +
find "$WORKING_PATH" -type f -exec chmod 0644 {} +
chmod 0755 "$WORKING_PATH/usr/bin/chronomodel"
# Sommes de contrôle (vérification avec debsums)
(cd "$WORKING_PATH" && find usr -type f -exec md5sum {} + | sort -k2 > DEBIAN/md5sums)
chmod 0644 "$WORKING_PATH/DEBIAN/md5sums"

echo " 11 - Construction du paquet"
# --root-owner-group : fichiers en root:root dans le paquet sans sudo chown
# -Zxz : compression lisible par toutes les versions de dpkg (Debian et Ubuntu)
dpkg-deb --root-owner-group -Zxz --build "$WORKING_PATH" "$DEB_FILE"

echo " 12 - Contrôle avec lintian"
if command -v lintian >/dev/null 2>&1; then
    lintian "$DEB_FILE" || true
else
    echo "   lintian non installé (sudo apt install lintian)"
fi

GLIBC_MIN=$(objdump -T "$WORKING_PATH/usr/bin/chronomodel" | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)
echo
echo "Paquet : $DEB_FILE"
echo "  Qt minimum : ${QT_MIN}   ${GLIBC_MIN} minimum"
echo "  Compatible : Debian 13+, Ubuntu 25.04 / 25.10 / 26.04 LTS"
echo "  Non compatible : Ubuntu 24.04 LTS et antérieures (Qt 6.4)"
echo
echo "Pour installer (résout les dépendances) :"
echo "  sudo apt install ./$(basename "$DEB_FILE")"
echo
echo "Pour désinstaller :"
echo "  sudo apt remove chronomodel"
