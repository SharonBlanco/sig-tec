#!/usr/bin/env bash
# =====================================================================
# Recupera un campus SIN respaldo, usando la replicación lógica:
# el central tiene una copia de los datos originales de cada campus
# (Nivel 1), así que se vuelve a crear el nodo vacío y se copian de ahí.
#
#   ./recuperar_desde_central.sh <campus>
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

C=${1:-}
es_campus "$C" || { sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

titulo "Recuperando $C desde la copia del central"
if ! docker exec "sig_$C" true 2>/dev/null; then
  docker compose up -d "$C" >/dev/null 2>&1      # nodo nuevo: los scripts de sql/ crean la estructura
  ok "Nodo $C creado de nuevo (vacío)"
fi
# esperar a que terminen los scripts de inicialización (login() es lo último que se crea)
for i in $(seq 1 120); do
  [[ $(docker exec "sig_$C" psql -h localhost -U postgres -d sig -tAc "SELECT to_regprocedure('public.login(text,text)') IS NOT NULL" 2>/dev/null) == t ]] && break
  sleep 1
done

# Suscripción temporal: el nodo copia SU esquema desde el central
sql central "DROP PUBLICATION IF EXISTS pub_recuperar_$C" >/dev/null
sql central "CREATE PUBLICATION pub_recuperar_$C FOR TABLES IN SCHEMA $C" >/dev/null
sql "$C" "CREATE SUBSCRIPTION sub_recuperar_$C CONNECTION '$(conn central)' PUBLICATION pub_recuperar_$C" >/dev/null
for i in $(seq 1 120); do
  [[ $(sql "$C" "SELECT count(*) FROM pg_subscription_rel r JOIN pg_subscription s ON s.oid = r.srsubid
                 WHERE s.subname='sub_recuperar_$C' AND r.srsubstate <> 'r'") == 0 ]] && break
  sleep 1
done
sql "$C" "DROP SUBSCRIPTION sub_recuperar_$C" >/dev/null
sql central "DROP PUBLICATION pub_recuperar_$C" >/dev/null
ok "$C recuperó $(sql "$C" "SELECT count(*) FROM $C.edificios") edificios propios desde el central"

# La secuencia sigue después del id más alto recuperado
MAXID=$(sql "$C" "SELECT max(m) FROM ($(for c in $CAPAS; do printf 'SELECT max(id) m FROM %s.%s UNION ALL ' "$C" "$c"; done | sed 's/ UNION ALL $//')) x")
[[ -n $MAXID ]] && sql "$C" "SELECT setval('$C.seq_id', $MAXID)" >/dev/null && ok "Secuencia $C.seq_id ajustada a $MAXID"

./resincronizar.sh "$C"
