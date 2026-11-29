#!/usr/bin/env bash
# =====================================================================
# Simula la pérdida total de un nodo de campus: borra el contenedor y su
# volumen de datos (como si se dañara el disco). El archivo de WAL
# (volumen <campus>_wal) se conserva, como si estuviera en otro disco.
#
#   ./simular_falla.sh <campus>
#
# Después se recupera con una de estas dos opciones:
#   ./restaurar_nodo.sh <campus>          respaldo físico + WAL archivado
#   ./recuperar_desde_central.sh <campus> sin respaldo: usando la copia
#                                         que el central tiene por replicación
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

C=${1:-}
es_campus "$C" || { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

VOL=$(docker inspect "sig_$C" --format '{{range .Mounts}}{{if eq .Destination "/var/lib/postgresql/data"}}{{.Name}}{{end}}{{end}}')
titulo "FALLA SIMULADA en $C"
echo "Antes de la falla, $C tiene $(sql "$C" "SELECT count(*) FROM $C.edificios") edificios propios."
aviso "Los cambios de los últimos ~60 s que no se hayan archivado se pierden, como en una falla real."
read -rp "Escriba el nombre del campus para confirmar: " r
[[ $r == "$C" ]] || { echo "Cancelado"; exit 1; }

docker rm -f "sig_$C" >/dev/null
docker volume rm "$VOL" >/dev/null
ok "Contenedor sig_$C y volumen $VOL eliminados"
echo "Compruebe: el central sigue teniendo la copia de $C:"
echo "  docker exec sig_central psql -U postgres -d sig -c \"SELECT id, nombre FROM $C.edificios\""
