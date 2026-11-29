#!/usr/bin/env bash
# =====================================================================
# Restaura un nodo de campus desde un respaldo físico + WAL archivado.
#
#   ./restaurar_nodo.sh <campus>                        recupera hasta el último WAL
#   ./restaurar_nodo.sh <campus> --hasta "2026-11-28 10:05:00"
#                                                       PITR: vuelve a ese instante
#   ... --respaldo respaldos/fisico/sancarlos_X.tar     usa un respaldo específico
#                                                       (por defecto, el más reciente)
#
# La hora es la de Costa Rica (los nodos usan timezone America/Costa_Rica)
# y debe ser POSTERIOR al respaldo físico que se usa.
# Al final llama a ./resincronizar.sh para reconectar la replicación.
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

C=${1:-}; shift || true
es_campus "$C" || { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }
HASTA=""; RESPALDO=""
while [[ $# -gt 0 ]]; do
  case $1 in
    --hasta)    HASTA=$2; shift 2 ;;
    --respaldo) RESPALDO=$2; shift 2 ;;
    *) error "Opción desconocida: $1"; exit 1 ;;
  esac
done
[[ -n $RESPALDO ]] || RESPALDO=$(ls -1 respaldos/fisico/"${C}"_*.tar 2>/dev/null | tail -1 || true)
[[ -f $RESPALDO ]] || { error "No hay respaldo físico de $C. Corra primero: ./respaldo.sh fisico $C"; exit 1; }

titulo "Restaurando $C desde $RESPALDO ${HASTA:+hasta $HASTA}"

# Si el nodo sigue vivo, se fuerza el archivado del WAL actual para no perder nada
if docker exec "sig_$C" true 2>/dev/null; then
  sql "$C" "SELECT pg_switch_wal()" >/dev/null 2>&1 || true
  sleep 2
fi
docker compose stop "$C" >/dev/null 2>&1 || true
ok "Nodo $C detenido"

# Contenedor temporal con los mismos volúmenes del nodo (datos + archivo de WAL):
# borra los datos, extrae el respaldo y deja la configuración de recuperación.
docker compose run --rm --no-deps -T -e HASTA="$HASTA" --entrypoint bash "$C" -c '
  set -e
  rm -rf "$PGDATA"/* "$PGDATA"/.[!.]* 2>/dev/null || true
  tar -xf - -C "$PGDATA"
  echo "restore_command = '"'"'cp /archivo_wal/%f %p'"'"'" >> "$PGDATA/postgresql.auto.conf"
  if [ -n "$HASTA" ]; then
    echo "recovery_target_time = '"'"'$HASTA'"'"'"   >> "$PGDATA/postgresql.auto.conf"
    echo "recovery_target_action = '"'"'promote'"'"'" >> "$PGDATA/postgresql.auto.conf"
  fi
  touch "$PGDATA/recovery.signal"
  chown -R postgres:postgres "$PGDATA" && chmod 700 "$PGDATA"
' < "$RESPALDO"
ok "Respaldo extraído y recuperación configurada"

docker compose up -d "$C" >/dev/null 2>&1
esperar_nodo "$C"
ok "Nodo $C recuperado ${HASTA:+al instante $HASTA}"
docker logs "sig_$C" 2>&1 | grep -E "recovery stopping|redo done|archive recovery complete|selected new timeline" | tail -3 | sed 's/^/   log: /'

# Limpia la configuración de recuperación (ya no se necesita)
sql "$C" "ALTER SYSTEM RESET restore_command" >/dev/null
sql "$C" "ALTER SYSTEM RESET recovery_target_time" >/dev/null
sql "$C" "ALTER SYSTEM RESET recovery_target_action" >/dev/null
sql "$C" "SELECT pg_reload_conf()" >/dev/null

./resincronizar.sh "$C"
