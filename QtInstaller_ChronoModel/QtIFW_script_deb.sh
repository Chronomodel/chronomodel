#!/bin/bash
# Construction de l'installeur Linux (Qt Installer Framework) de ChronoModel
# Usage : bash ~/chronomodel/chronomodel/QtInstaller_ChronoModel/QtIFW_script_deb.sh
#   (le script se place lui-même dans son dossier ; compiler en Release avant)
# Variables surchargeables : BUILD_DIR=... IFW_BIN=... bash QtIFW_script_deb.sh
# Project ChronoModel Team - https://chronomodel.com/
# author email: philippe.dufresne@univ-rennes.fr
# date 2026-12-04
set -euo pipefail

# ---------- Paramètres ----------
VERSION=4.0.0
QT_VERSION=$(qmake6 -query QT_VERSION 2>/dev/null || echo 6.8.2)   # Qt système Debian
CM=~/chronomodel/chronomodel
IFW_BIN=${IFW_BIN:-$(ls -d ~/Qt/Tools/QtInstallerFramework/*/bin/binarycreator 2>/dev/null | sort -V | tail -n1)}
DATA=installer-packages-deb/chronomodel_QtIFW.composant1/data
DATESTR=$(date '+%Y%m%d')
OUTPUT=ChronoModel_v${VERSION}_Qt${QT_VERSION}_deb_${DATESTR}_Installer

cd "$(dirname "$(readlink -f "$0")")"
clear
echo "Build Linux installer - ChronoModel ${VERSION} (Qt ${QT_VERSION})"

# ---------- Exécutable Release ----------
# Par défaut : le plus récent trouvé dans les dossiers de build Qt Creator ($CM/build/...)
# ou de la ligne de commande (~/chronomodel/build-release)
if [[ -z "${BUILD_DIR:-}" ]]; then
  BIN=$(find "$CM/build" ~/chronomodel/build-release -type f -executable -name chronomodel \
          -path '*release*' -printf '%T@ %p\n' 2>/dev/null | sort -nr | head -n1 | cut -d' ' -f2-)
  BUILD_DIR=$(dirname "${BIN:-/nonexistent/x}")
fi

# ---------- Vérifications ----------
[[ -x "$BUILD_DIR/chronomodel" ]] || { echo "ERREUR : chronomodel introuvable (compiler en Release, ou préciser BUILD_DIR=...)"; exit 1; }
[[ -n "$IFW_BIN" && -x "$IFW_BIN" ]] || { echo "ERREUR : binarycreator introuvable (installer Qt Installer Framework, ou préciser IFW_BIN=...)"; exit 1; }
mkdir -p "$DATA"
echo "     exécutable : $BUILD_DIR/chronomodel"
echo "     binarycreator : $IFW_BIN"

echo " 1 - Copy icon"
cp "$CM/icon/Chronomodel.ico" "$DATA/"
# Icône pour le raccourci .desktop sous Linux
[[ -f "$CM/deploy/Chronomodel.png" ]] && cp "$CM/deploy/Chronomodel.png" "$DATA/"

echo " 2 - Copy ABOUT.html"
cp "$CM/deploy/ABOUT.html" "$DATA/"

echo " 3 - Copy chronomodel executable"
cp "$BUILD_DIR/chronomodel" "$DATA/"
echo "     $(stat -c '%y' "$DATA/chronomodel" | cut -d. -f1)  $(du -h "$DATA/chronomodel" | cut -f1)"

echo " 4 - Contrôle des bibliothèques Qt"
# Signale les bibliothèques Qt dont dépend l'exécutable et qui ne sont pas dans data/lib
MISSING=0
while read -r lib; do
  if [[ ! -f "$DATA/lib/$lib" ]]; then
    echo "     ATTENTION : $lib n'est pas dans $DATA/lib"
    MISSING=1
  fi
done < <(ldd "$DATA/chronomodel" | awk '/libQt6|libicu/ {print $1}')
[[ -f "$DATA/plugins/platforms/libqxcb.so" ]] || { echo "     ATTENTION : plugins/platforms/libqxcb.so absent"; MISSING=1; }
if [[ $MISSING -eq 0 ]]; then
  echo "     OK : Qt embarqué dans data/"
else
  echo "     -> l'installeur ne fonctionnera que sur une machine où Qt ${QT_VERSION} est installée"
fi

echo " 5 - Execution de binarycreator"
"$IFW_BIN" --offline-only -c installer-config/config.xml -p installer-packages-deb "$OUTPUT"

echo " 6 - Terminé : $(pwd)/$OUTPUT"
