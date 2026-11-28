#!/usr/bin/env bash
# Instala y activa el plugin SIG-TEC en QGIS (3 o 4). Cerrar QGIS antes de correrlo.
set -e

ORIGEN="$(cd "$(dirname "$0")" && pwd)/plugin/sigtec"
[ -d "$ORIGEN" ] || { echo "No se encontró $ORIGEN"; exit 1; }

if pgrep -x qgis >/dev/null 2>&1; then
  echo "Cerrá QGIS antes de instalar (si no, QGIS sobrescribe la activación al salir)."
  exit 1
fi

instalado=0
# Instalación normal y Flatpak
for base in "$HOME/.local/share/QGIS" "$HOME/.var/app/org.qgis.qgis/data/QGIS"; do
  for version in QGIS4 QGIS3; do
    perfil="$base/$version/profiles/default"
    [ -d "$perfil" ] || continue

    # 1. Enlazar la carpeta del repo dentro de los plugins de QGIS
    mkdir -p "$perfil/python/plugins"
    ln -sfn "$ORIGEN" "$perfil/python/plugins/sigtec"

    # 2. Marcarlo como activado en la configuración del perfil
    ini="$perfil/QGIS/$version.ini"
    mkdir -p "$(dirname "$ini")"
    touch "$ini"
    python3 - "$ini" <<'EOF'
import sys
ruta = sys.argv[1]
lineas = open(ruta, encoding="utf-8").read().splitlines()
if "[PythonPlugins]" in lineas:
    i = lineas.index("[PythonPlugins]") + 1
    fin = next((j for j in range(i, len(lineas)) if lineas[j].startswith("[")), len(lineas))
    seccion = [l for l in lineas[i:fin] if l.strip() and not l.startswith("sigtec=")]
    lineas = lineas[:i] + seccion + ["sigtec=true", ""] + lineas[fin:]
else:
    lineas += ["", "[PythonPlugins]", "sigtec=true"]
open(ruta, "w", encoding="utf-8").write("\n".join(lineas) + "\n")
EOF
    echo "Plugin instalado y activado en $perfil"
    instalado=1
  done
done

if [ "$instalado" = 0 ]; then
  echo "No se encontró el perfil de QGIS. Abrí QGIS una vez, cerralo y volvé a correr este script."
  exit 1
fi
echo "Listo. Abrí QGIS: Database -> SIG-TEC -> Ingresar"
