#!/usr/bin/env bash
# =====================================================================
# Aplica sql/04_seguridad.sql en los 6 nodos que YA están levantados
# (los nodos nuevos lo ejecutan solos al crearse) y marca los estilos
# como predeterminados. No borra datos. Se puede correr varias veces.
#
#   ./aplicar_seguridad.sh
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

titulo "Seguridad (sql/04_seguridad.sql) en los 6 nodos"
for n in central $CAMPUS_LISTA; do
  sql_stdin "$n" < sql/04_seguridad.sql >/dev/null
  ok "$n"
done

titulo "Estilos como predeterminados (se replican a los campus)"
sql central "UPDATE public.layer_styles SET useasdefault = true WHERE NOT useasdefault" >/dev/null
sleep 2
for n in central sancarlos; do
  ok "$n: $(sql "$n" "SELECT count(*) FILTER (WHERE useasdefault) || ' de ' || count(*) FROM public.layer_styles") estilos predeterminados"
done

titulo "Comprobaciones"
CLAVE() { docker exec -i -e PGPASSWORD="$2" "sig_$1" psql -h localhost -U "$2" -d sig -qAt -c "$3" 2>&1 | tail -1; }
echo "sigtec_login ejecuta login():            $(CLAVE central sigtec_login "SELECT campus FROM login('sancarlos','sancarlos123')")"
echo "sigtec_login lee la tabla usuarios:      $(CLAVE central sigtec_login "SELECT count(*) FROM usuarios")"
echo "sigtec_editor lee las vistas:            $(CLAVE sancarlos sigtec_editor "SELECT count(*) || ' edificios' FROM edificios")"
echo "sigtec_editor escribe directo en tabla:  $(CLAVE sancarlos sigtec_editor "DELETE FROM sancarlos.edificios WHERE false")"
echo "postgres escribe en una copia:           $(sql sancarlos "INSERT INTO cartago.puntos_interes (nombre, geom) VALUES ('x', ST_SetSRID(ST_MakePoint(0,0),5367))" 2>&1 | grep -m1 ERROR)"
