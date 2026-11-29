#!/usr/bin/env bash
# Funciones comunes de los scripts de transacciones, respaldos y recuperación.
# No se ejecuta solo: lo cargan los demás scripts con "source".

# En Git Bash (Windows) evita que rutas como /archivo_wal se conviertan a C:\...
export MSYS_NO_PATHCONV=1

RAIZ="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$RAIZ"

CAMPUS_LISTA="cartago sanjose sancarlos alajuela limon"
declare -A CAMPUS_ID=([cartago]=1 [sanjose]=2 [sancarlos]=3 [alajuela]=4 [limon]=5)
CAMPUS_NOMBRE=("" cartago sanjose sancarlos alajuela limon)   # índice = campus_id
CAPAS="edificios carreteras aceras parqueos zonas_verdes puntos_interes iluminacion accesibilidad"

# sql <nodo> "<consulta>"  -> resultado sin encabezados (una fila por línea, columnas con |)
sql() {
  docker exec -i -e PGOPTIONS="-c client_min_messages=warning" "sig_$1" psql -U postgres -d sig -v ON_ERROR_STOP=1 -qAt -c "$2"
}

# sql_stdin <nodo>  -> ejecuta lo que llegue por la entrada estándar
sql_stdin() {
  docker exec -i -e PGOPTIONS="-c client_min_messages=warning" "sig_$1" psql -U postgres -d sig -v ON_ERROR_STOP=1 -qAt
}

# Cadena de conexión entre contenedores (nombre de servicio, puerto interno)
conn() { echo "host=$1 port=5432 dbname=sig user=postgres password=postgres"; }

es_campus() { [[ " $CAMPUS_LISTA " == *" $1 "* ]]; }
es_capa()   { [[ " $CAPAS " == *" $1 "* ]]; }

# Espera a que el nodo acepte conexiones y ya no esté en recuperación
esperar_nodo() {
  local n=$1 i
  for i in $(seq 1 120); do
    if [[ $(docker exec "sig_$n" psql -h localhost -U postgres -d sig -tAc "SELECT NOT pg_is_in_recovery()" 2>/dev/null) == t ]]; then
      return 0
    fi
    sleep 1
  done
  echo "El nodo $n no respondió a tiempo. Revise: docker logs sig_$n" >&2
  return 1
}

titulo() { printf '\n\033[1;34m== %s ==\033[0m\n' "$*"; }
ok()     { printf '\033[1;32m✔ %s\033[0m\n' "$*"; }
aviso()  { printf '\033[1;33m! %s\033[0m\n' "$*"; }
error()  { printf '\033[1;31m✘ %s\033[0m\n' "$*" >&2; }
