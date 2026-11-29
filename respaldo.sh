#!/usr/bin/env bash
# =====================================================================
# Respaldos de los nodos.
#
#   ./respaldo.sh logico [nodo|todos]   pg_dump de la base y del esquema propio
#   ./respaldo.sh fisico [nodo|todos]   pg_basebackup (copia física completa)
#   ./respaldo.sh lista                 muestra los respaldos existentes
#
# Los archivos quedan en la carpeta respaldos/ del proyecto (fuera de Docker).
# El WAL se archiva continuamente en el volumen <nodo>_wal (/archivo_wal);
# junto con un respaldo físico permite la recuperación a un instante (PITR).
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

TIPO=${1:-}; QUIEN=${2:-todos}
if [[ $QUIEN == todos ]]; then NODOS="central $CAMPUS_LISTA"; else NODOS=$QUIEN; fi
FECHA=$(date +%Y%m%d_%H%M%S)

case $TIPO in
logico)
  DIR="respaldos/logico/$FECHA"; mkdir -p "$DIR"
  titulo "Respaldo lógico (pg_dump) -> $DIR"
  for n in $NODOS; do
    # Base de datos completa, formato personalizado (se restaura con pg_restore)
    docker exec "sig_$n" pg_dump -U postgres -d sig -Fc > "$DIR/$n.dump"
    ok "$n: base completa      -> $DIR/$n.dump ($(du -h "$DIR/$n.dump" | cut -f1))"
    # Solo el esquema con los datos originales del campus, en SQL legible
    if es_campus "$n"; then
      docker exec "sig_$n" pg_dump -U postgres -d sig -n "$n" > "$DIR/${n}_esquema.sql"
      ok "$n: esquema $n -> $DIR/${n}_esquema.sql"
    fi
  done
  ;;
fisico)
  mkdir -p respaldos/fisico
  titulo "Respaldo físico (pg_basebackup) -> respaldos/fisico/"
  for n in $NODOS; do
    f="respaldos/fisico/${n}_$FECHA.tar"
    # -Ft: formato tar  -X fetch: incluye el WAL necesario  -c fast: checkpoint inmediato
    docker exec "sig_$n" pg_basebackup -U postgres -D - -Ft -X fetch -c fast > "$f"
    ok "$n -> $f ($(du -h "$f" | cut -f1))   hora: $(date '+%Y-%m-%d %H:%M:%S')"
  done
  ;;
lista)
  titulo "Respaldos lógicos";  ls -1 respaldos/logico 2>/dev/null || echo "(ninguno)"
  titulo "Respaldos físicos";  ls -lh respaldos/fisico 2>/dev/null | tail -n +2 || echo "(ninguno)"
  titulo "WAL archivado por nodo"
  for n in central $CAMPUS_LISTA; do
    echo "$n: $(docker exec "sig_$n" sh -c 'ls /archivo_wal | wc -l') archivos   último: $(docker exec "sig_$n" sh -c 'ls /archivo_wal | tail -1')"
  done
  ;;
*)
  sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
