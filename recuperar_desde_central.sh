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
if [[ $(docker inspect -f '{{.State.Running}}' "sig_$C" 2>/dev/null) != true ]]; then
  # Nodo caído o inexistente: se crea de cero (contenedor y volumen de datos nuevos)
  docker rm -f "sig_$C" >/dev/null 2>&1 || true
  for v in $(docker volume ls -q --filter "label=com.docker.compose.volume=${C}_data"); do
    docker volume rm "$v" >/dev/null
  done
  # La base nueva es OTRO sistema de base de datos: el WAL archivado de la
  # anterior ya no le sirve y, si se queda, choca con el WAL nuevo (mismos
  # nombres de archivo). Se aparta a una subcarpeta en vez de borrarlo.
  docker compose run --rm --no-deps -T --entrypoint bash "$C" -c '
    cd /archivo_wal && d=anterior_$(date +%Y%m%d_%H%M%S) && mkdir -p "$d" &&
    find . -maxdepth 1 -type f -exec mv {} "$d"/ \; ' >/dev/null 2>&1
  docker compose up -d "$C" >/dev/null 2>&1      # los scripts de sql/ crean la estructura vacía
  ok "Nodo $C creado de nuevo (vacío) y WAL archivado anterior apartado"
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

# Los respaldos físicos anteriores son de la base vieja: se saca uno nuevo
# para que la recuperación a un instante (PITR) vuelva a funcionar.
./respaldo.sh fisico "$C"
