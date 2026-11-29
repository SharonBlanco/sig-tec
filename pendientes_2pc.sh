#!/usr/bin/env bash
# =====================================================================
# Recuperación de transacciones distribuidas incompletas.
# Busca transacciones preparadas (pg_prepared_xacts) en los 5 campus y
# las termina según la decisión anotada en la bitácora del central:
#   CONFIRMANDO / TERMINADA  -> COMMIT PREPARED   (el coordinador ya decidió confirmar)
#   cualquier otro estado    -> ROLLBACK PREPARED (nunca se decidió confirmar)
# Uso:  ./pendientes_2pc.sh
# =====================================================================
set -uo pipefail
source "$(dirname "$0")/scripts/comun.sh"

titulo "Bitácora del coordinador (últimas 10)"
docker exec sig_central psql -U postgres -d sig -c \
  "SELECT gid, capa, id_origen, id_destino, origen, destino, estado, inicio::time(0), fin::time(0)
   FROM public.bitacora_2pc ORDER BY inicio DESC LIMIT 10" 2>/dev/null \
  || { aviso "Todavía no hay bitácora (no se ha corrido transferir.sh)"; exit 0; }

titulo "Transacciones preparadas en los nodos"
hubo=0
for n in $CAMPUS_LISTA; do
  for gid in $(sql "$n" "SELECT gid FROM pg_prepared_xacts WHERE gid LIKE 'sigtec_%'"); do
    hubo=1
    estado=$(sql central "SELECT estado FROM public.bitacora_2pc WHERE gid='$gid'")
    if [[ $estado == CONFIRMANDO || $estado == TERMINADA ]]; then
      sql "$n" "COMMIT PREPARED '$gid'" >/dev/null && ok "$n: $gid -> COMMIT PREPARED (bitácora: $estado)"
    else
      sql "$n" "ROLLBACK PREPARED '$gid'" >/dev/null && ok "$n: $gid -> ROLLBACK PREPARED (bitácora: ${estado:-sin registro})"
    fi
  done
done
[[ $hubo == 1 ]] || ok "No hay transacciones pendientes"

# Las que estaban confirmando y ya no tienen nada pendiente quedan terminadas
for gid in $(sql central "SELECT gid FROM public.bitacora_2pc WHERE estado='CONFIRMANDO'"); do
  pend=0
  for n in $CAMPUS_LISTA; do
    [[ $(sql "$n" "SELECT count(*) FROM pg_prepared_xacts WHERE gid='$gid'") == 0 ]] || pend=1
  done
  [[ $pend == 0 ]] && sql central "UPDATE public.bitacora_2pc SET estado='TERMINADA', fin=now() WHERE gid='$gid'" >/dev/null \
    && ok "Bitácora: $gid marcada como TERMINADA"
done
