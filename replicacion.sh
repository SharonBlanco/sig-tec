#!/usr/bin/env bash
# Configura la replicación lógica en 2 niveles (correr UNA vez, con los contenedores arriba)
#   Nivel 1: cada campus publica su esquema  -> central se suscribe
#   Nivel 2: central publica los otros campus + estilos -> cada campus se suscribe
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
  # Espera a que terminen los scripts de sql/ (la función login() es lo último que se crea).
  # -h localhost: mientras inicializa, Postgres no acepta conexiones TCP.
  until docker exec "sig_$n" psql -h localhost -U postgres -d sig -tAc \
        "SELECT to_regprocedure('public.login(text,text)') IS NOT NULL" 2>/dev/null | grep -q t; do
    sleep 2
  done
  echo "  $n listo"
done

# Estilos de QGIS guardados en el repo (se cargan en el central y se replican a los campus)
ESTILOS="$(dirname "$0")/estilos/layer_styles.sql"
if [ -f "$ESTILOS" ]; then
  docker exec -i sig_central psql -v ON_ERROR_STOP=1 -U postgres -d sig -q < "$ESTILOS"
  echo "== Estilos cargados en el central =="
fi

# Datos de cada campus guardados en el repo (se cargan en su nodo y luego se replican)
for c in $CAMPUS; do
  DATOS="$(dirname "$0")/datos/$c.sql"
  if [ -f "$DATOS" ]; then
    docker exec -i "sig_$c" psql -v ON_ERROR_STOP=1 -U postgres -d sig -q < "$DATOS" >/dev/null
    echo "== Datos cargados en $c =="
  fi
done

# Huella de los archivos cargados: exportar_datos.sh la usa para no pisar datos de otros
HUELLA=$(cat "$(dirname "$0")"/datos/*.sql "$(dirname "$0")"/estilos/layer_styles.sql 2>/dev/null | sha256sum | cut -d' ' -f1)
sql central "CREATE TABLE IF NOT EXISTS public.sync_datos (id INT PRIMARY KEY DEFAULT 1, huella TEXT, fecha TIMESTAMP DEFAULT now());
             INSERT INTO public.sync_datos (id, huella) VALUES (1, '$HUELLA')
             ON CONFLICT (id) DO UPDATE SET huella = EXCLUDED.huella, fecha = now();"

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
  # + los estilos de QGIS (layer_styles), que se definen solo en el central
  sql central "CREATE PUBLICATION pub_para_$c FOR TABLES IN SCHEMA $otros, TABLE public.layer_styles;"
  sql "$c" "CREATE SUBSCRIPTION sub_central_$c CONNECTION '$(conn central)' PUBLICATION pub_para_$c;"
  echo "  central -> $c ($otros) OK"
done

echo "Listo. Verificar con:  docker exec sig_central psql -U postgres -d sig -c 'SELECT subname, latest_end_time FROM pg_stat_subscription;'"
