#!/usr/bin/env bash
# =====================================================================
# Estado general del sistema (útil para el video):
#   - objetos por campus que ve cada nodo (deben coincidir en los 6)
#   - estado de las suscripciones
#   - transacciones distribuidas pendientes
#   ./verificar.sh
# =====================================================================
set -uo pipefail
source "$(dirname "$0")/scripts/comun.sh"

SUMA=$(for c in $CAPAS; do printf 'SELECT campus_id FROM public.%s UNION ALL ' "$c"; done | sed 's/ UNION ALL $//')
titulo "Objetos por campus que ve cada nodo (todas las capas)"
printf '%-10s %8s %8s %10s %9s %6s\n' nodo cartago sanjose sancarlos alajuela limon
for n in central $CAMPUS_LISTA; do
  fila=$(sql "$n" "SELECT string_agg(coalesce(t.n,0)::text, ' ' ORDER BY c.campus_id)
                   FROM public.campus c LEFT JOIN (SELECT campus_id, count(*) n FROM ($SUMA) x GROUP BY 1) t
                   USING (campus_id)" 2>/dev/null) || fila="(nodo caído)"
  printf '%-10s %8s %8s %10s %9s %6s\n' "$n" $fila
done

titulo "Suscripciones (activa = tiene proceso de replicación corriendo)"
for n in central $CAMPUS_LISTA; do
  sql "$n" "SELECT '$n', s.subname, CASE WHEN st.pid IS NOT NULL THEN 'activa' ELSE 'DETENIDA' END,
                   coalesce(to_char(st.latest_end_time, 'HH24:MI:SS'), '-')
            FROM pg_subscription s LEFT JOIN pg_stat_subscription st ON st.subid = s.oid AND st.relid IS NULL" 2>/dev/null \
    | awk -F'|' '{printf "%-10s %-22s %-9s último mensaje %s\n", $1, $2, $3, $4}'
done

titulo "Transacciones distribuidas pendientes"
p=0
for n in $CAMPUS_LISTA; do
  for g in $(sql "$n" "SELECT gid FROM pg_prepared_xacts" 2>/dev/null); do echo "$n: $g"; p=1; done
done
[[ $p == 0 ]] && ok "Ninguna"
