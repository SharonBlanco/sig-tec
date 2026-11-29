#!/usr/bin/env bash
# =====================================================================
# Vuelve a conectar la replicación lógica de un campus después de
# restaurarlo (PITR, respaldo físico o recuperación desde el central).
#
# Por qué hace falta: un respaldo físico no incluye los "slots" de
# replicación y el nodo vuelve a un punto del pasado, así que:
#   1. El central deja de poder leer al campus  -> se recrea sub_<campus>
#      y el central vuelve a copiar los datos ORIGINALES del campus
#      (que ahora son los restaurados) y los reenvía a los otros campus.
#   2. El campus perdió cambios de los otros campus -> se borran sus
#      copias y se vuelven a copiar desde el central.
#
#   ./resincronizar.sh <campus>
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

C=${1:-}
es_campus "$C" || { sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

# Quita una suscripción sin depender de que el slot remoto exista
quitar_suscripcion() {  # quitar_suscripcion <nodo> <suscripcion>
  if [[ $(sql "$1" "SELECT count(*) FROM pg_subscription WHERE subname='$2'") == 1 ]]; then
    sql "$1" "ALTER SUBSCRIPTION $2 DISABLE" >/dev/null
    sql "$1" "ALTER SUBSCRIPTION $2 SET (slot_name = NONE)" >/dev/null
    sql "$1" "DROP SUBSCRIPTION $2" >/dev/null
  fi
}
quitar_slot() {         # quitar_slot <nodo> <slot>
  sql "$1" "SELECT pg_drop_replication_slot(slot_name) FROM pg_replication_slots WHERE slot_name='$2'" >/dev/null
}
esperar_copia() {       # esperar_copia <nodo> <suscripcion>
  local i
  for i in $(seq 1 120); do
    [[ $(sql "$1" "SELECT count(*) FROM pg_subscription_rel r JOIN pg_subscription s ON s.oid = r.srsubid
                   WHERE s.subname='$2' AND r.srsubstate <> 'r'") == 0 ]] && return 0
    sleep 1
  done
  aviso "La copia inicial de $2 sigue en proceso; revise con ./verificar.sh"
}

titulo "Resincronizando $C"

# ---------- 1. Campus -> central (los datos originales del campus) ----
quitar_suscripcion central "sub_$C"
quitar_slot "$C" "sub_$C"
[[ $(sql "$C" "SELECT count(*) FROM pg_publication WHERE pubname='pub_$C'") == 1 ]] \
  || sql "$C" "CREATE PUBLICATION pub_$C FOR TABLES IN SCHEMA $C" >/dev/null
# El TRUNCATE en el central también se replica a los otros campus
sql central "TRUNCATE $(for c in $CAPAS; do printf '%s.%s,' "$C" "$c"; done | sed 's/,$//')" >/dev/null
sql central "CREATE SUBSCRIPTION sub_$C CONNECTION '$(conn "$C")' PUBLICATION pub_$C" >/dev/null
esperar_copia central "sub_$C"
ok "Central: copia de $C rehecha desde el nodo $C ($(sql central "SELECT count(*) FROM $C.edificios") edificios)"

# ---------- 2. Central -> campus (los datos de los otros 4) -----------
quitar_suscripcion "$C" "sub_central_$C"
quitar_slot central "sub_central_$C"
OTROS=""; for o in $CAMPUS_LISTA; do [[ $o == "$C" ]] || OTROS+="$o "; done
TABLAS=$(for o in $OTROS; do for c in $CAPAS; do printf '%s.%s,' "$o" "$c"; done; done)public.layer_styles
sql "$C" "TRUNCATE $TABLAS" >/dev/null
sql "$C" "CREATE SUBSCRIPTION sub_central_$C CONNECTION '$(conn central)' PUBLICATION pub_para_$C" >/dev/null
esperar_copia "$C" "sub_central_$C"
ok "$C: copias de los otros campus y estilos rehechas desde el central"

ok "Replicación de $C restablecida. Verifique con ./verificar.sh"
