#!/usr/bin/env bash
# =====================================================================
# Restaura un respaldo lógico (.dump) en una base APARTE del mismo nodo
# (sig_restaurada), sin tocar la base en uso ni la replicación.
# Sirve para comprobar el respaldo o para recuperar objetos borrados.
#
#   ./restaurar_logico.sh respaldos/logico/20261128_100500/sancarlos.dump
#
# Luego, para recuperar un objeto borrado por error (ejemplo):
#   docker exec -it sig_sancarlos psql -U postgres -d sig_restaurada
#   SELECT * FROM sancarlos.edificios;    -- y copiarlo con INSERT por la vista
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

ARCHIVO=${1:-}
[[ -f $ARCHIVO ]] || { sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
NODO=$(basename "$ARCHIVO" .dump)
[[ $NODO == central ]] || es_campus "$NODO" || { error "No se reconoce el nodo en el nombre del archivo"; exit 1; }

titulo "Restaurando $ARCHIVO en sig_$NODO / base sig_restaurada"
docker exec "sig_$NODO" psql -U postgres -qc "DROP DATABASE IF EXISTS sig_restaurada" -c "CREATE DATABASE sig_restaurada"
# Sin publicaciones ni suscripciones: es una copia de consulta, no debe replicar
docker exec -i "sig_$NODO" pg_restore -U postgres -d sig_restaurada --no-owner \
  --no-publications --no-subscriptions < "$ARCHIVO"
ok "Restaurado"

titulo "Comparación: respaldo vs. base actual (objetos por capa del campus)"
ESQ=$NODO; [[ $NODO == central ]] && ESQ=sancarlos
for c in $CAPAS; do
  r=$(docker exec "sig_$NODO" psql -U postgres -d sig_restaurada -Atc "SELECT count(*) FROM $ESQ.$c")
  a=$(sql "$NODO" "SELECT count(*) FROM $ESQ.$c")
  printf '  %-16s respaldo: %-4s actual: %s\n' "$c" "$r" "$a"
done
