#!/usr/bin/env bash
# Configura la replicación lógica en 2 niveles (correr UNA vez, con los contenedores arriba)
#   Nivel 1: cada campus publica su esquema  -> central se suscribe
#   Nivel 2: central publica los otros campus -> cada campus se suscribe
set -e

CAMPUS="cartago sanjose sancarlos alajuela limon"

sql() {  # sql <contenedor> "<sentencias>"
  docker exec -i "sig_$1" psql -v ON_ERROR_STOP=1 -U postgres -d sig -q -c "$2"
}

conn() { # cadena de conexión entre contenedores (nombre del servicio, puerto interno)
  echo "host=$1 port=5432 dbname=sig user=postgres password=postgres"
}

echo "Esperando que los 6 nodos estén listos..."
for n in central $CAMPUS; do
  until docker exec "sig_$n" pg_isready -U postgres -d sig -q; do sleep 1; done
done

echo "== Nivel 1: campus -> central =="
for c in $CAMPUS; do
  # El campus comparte SOLO su propio esquema (los originales)
  sql "$c" "CREATE PUBLICATION pub_$c FOR TABLES IN SCHEMA $c;"
  # El central recibe la copia en su esquema con el mismo nombre
  sql central "CREATE SUBSCRIPTION sub_$c CONNECTION '$(conn "$c")' PUBLICATION pub_$c;"
  echo "  $c -> central OK"
done

echo "== Nivel 2: central -> campus =="
for c in $CAMPUS; do
  # Esquemas de los OTROS campus (no se le reenvía su propio esquema)
  otros=$(echo $CAMPUS | tr ' ' '\n' | grep -vx "$c" | paste -sd, -)
  sql central "CREATE PUBLICATION pub_para_$c FOR TABLES IN SCHEMA $otros;"
  sql "$c" "CREATE SUBSCRIPTION sub_central_$c CONNECTION '$(conn central)' PUBLICATION pub_para_$c;"
  echo "  central -> $c ($otros) OK"
done

echo "Listo. Verificar con:  docker exec sig_central psql -U postgres -d sig -c 'SELECT subname, latest_end_time FROM pg_stat_subscription;'"