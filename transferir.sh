#!/usr/bin/env bash
# =====================================================================
# Transacción distribuida en dos fases (2PC) entre dos nodos de campus.
#
# Caso de uso: TRANSFERIR un objeto geográfico de un campus a otro
# (por ejemplo, un edificio que se registró en el campus equivocado).
#   - En el nodo ORIGEN se borra el objeto.
#   - En el nodo DESTINO se inserta con un id nuevo del rango del destino.
# Las dos cosas pasan juntas o no pasa ninguna.
#
# El nodo central actúa como COORDINADOR y anota cada paso en
# public.bitacora_2pc (así se puede terminar una transacción si un nodo
# se cae a la mitad: ver pendientes_2pc.sh).
#
# Uso:
#   ./transferir.sh <capa> <id> <campus_destino> [opción]
#   ./transferir.sh edificios 3000003 cartago
#
# Opciones para la demostración:
#   --pausa              se detiene después de la fase 1 para mostrar
#                        las transacciones preparadas (pg_prepared_xacts)
#   --simular-falla      apaga el nodo destino antes de su fase 1:
#                        el origen se revierte (ROLLBACK PREPARED)
#   --caida-en-fase2     confirma el origen y "se cae" el destino antes
#                        de confirmar: la transacción queda preparada y se
#                        termina después con ./pendientes_2pc.sh
# =====================================================================
set -euo pipefail
source "$(dirname "$0")/scripts/comun.sh"

if [[ $# -lt 3 ]]; then
  sed -n '2,30p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
fi
CAPA=$1; ID=$2; DESTINO=$3; OPCION=${4:-}

es_capa "$CAPA"     || { error "Capa inválida: $CAPA. Opciones: $CAPAS"; exit 1; }
es_campus "$DESTINO" || { error "Campus inválido: $DESTINO. Opciones: $CAMPUS_LISTA"; exit 1; }
[[ $ID =~ ^[0-9]+$ ]] || { error "El id debe ser un número"; exit 1; }

ORIGEN=${CAMPUS_NOMBRE[$((ID / 1000000))]:-}
es_campus "$ORIGEN"  || { error "El id $ID no corresponde a ningún campus"; exit 1; }
[[ $ORIGEN != "$DESTINO" ]] || { error "El objeto ya pertenece a $DESTINO"; exit 1; }
ID_DESTINO_CAMPUS=${CAMPUS_ID[$DESTINO]}
GID="sigtec_${CAPA}_${ID}_$(date +%s)"

# ---------- Bitácora del coordinador (central) ----------------------
sql central "CREATE TABLE IF NOT EXISTS public.bitacora_2pc (
  gid        TEXT PRIMARY KEY,
  capa       TEXT, id_origen BIGINT, id_destino BIGINT,
  origen     TEXT, destino TEXT,
  estado     TEXT,          -- INICIADA, PREPARADA, CONFIRMANDO, TERMINADA, CANCELADA
  detalle    TEXT,
  inicio     TIMESTAMPTZ DEFAULT now(),
  fin        TIMESTAMPTZ)" >/dev/null
bitacora() {  # bitacora <estado> [detalle]
  local d=${2:-}; d=${d//\'/\'\'}
  sql central "UPDATE public.bitacora_2pc SET estado='$1', detalle=NULLIF('$d', ''),
               fin = CASE WHEN '$1' IN ('TERMINADA','CANCELADA') THEN now() END WHERE gid='$GID'" >/dev/null
}

# ---------- Validaciones previas ------------------------------------
titulo "Transferir $CAPA $ID: $ORIGEN -> $DESTINO   (gid $GID)"
[[ $(sql "$ORIGEN" "SELECT count(*) FROM $ORIGEN.$CAPA WHERE id=$ID") == 1 ]] \
  || { error "No existe $ORIGEN.$CAPA con id $ID en el nodo $ORIGEN"; exit 1; }
[[ $(sql "$DESTINO" "SELECT count(*) FROM $ORIGEN.$CAPA WHERE id=$ID") == 1 ]] \
  || { error "El nodo $DESTINO todavía no tiene la copia del objeto (espere la replicación)"; exit 1; }

# Columnas a copiar (todas menos id y campus_id, que cambian)
COLS=$(sql "$DESTINO" "SELECT string_agg(quote_ident(column_name), ', ' ORDER BY ordinal_position)
                       FROM information_schema.columns
                       WHERE table_schema='$DESTINO' AND table_name='$CAPA'
                         AND column_name NOT IN ('id','campus_id')")

sql central "INSERT INTO public.bitacora_2pc (gid, capa, id_origen, origen, destino, estado)
             VALUES ('$GID', '$CAPA', $ID, '$ORIGEN', '$DESTINO', 'INICIADA')" >/dev/null

# ---------- FASE 1: preparar en los dos nodos -----------------------
titulo "Fase 1 (preparar)"

if ! sql_stdin "$ORIGEN" >/dev/null <<SQL
BEGIN;
DO \$\$
DECLARE n INT;
BEGIN
  DELETE FROM $ORIGEN.$CAPA WHERE id = $ID;
  GET DIAGNOSTICS n = ROW_COUNT;
  IF n <> 1 THEN RAISE EXCEPTION 'No se pudo borrar el objeto % en $ORIGEN', $ID; END IF;
END \$\$;
PREPARE TRANSACTION '$GID';
SQL
then
  bitacora CANCELADA "falló la fase 1 en $ORIGEN"
  error "Fase 1 falló en $ORIGEN: no se hizo ningún cambio"; exit 1
fi
ok "$ORIGEN: DELETE preparado (PREPARE TRANSACTION '$GID')"

if [[ $OPCION == --simular-falla ]]; then
  aviso "SIMULACIÓN: se apaga el nodo $DESTINO antes de que prepare su parte"
  docker stop "sig_$DESTINO" >/dev/null
fi

NUEVO_ID=""
if NUEVO_ID=$(sql_stdin "$DESTINO" 2>&1 <<SQL
BEGIN;
SELECT nextval('$DESTINO.seq_id') AS nuevo \gset
INSERT INTO $DESTINO.$CAPA (id, campus_id, $COLS)
SELECT :nuevo, $ID_DESTINO_CAMPUS, $COLS FROM $ORIGEN.$CAPA WHERE id = $ID;
PREPARE TRANSACTION '$GID';
SELECT :nuevo;
SQL
); then
  NUEVO_ID=$(echo "$NUEVO_ID" | tail -1)
  ok "$DESTINO: INSERT preparado con id nuevo $NUEVO_ID"
else
  error "Fase 1 falló en $DESTINO: $(echo "$NUEVO_ID" | tail -1)"
  aviso "Decisión del coordinador: ABORTAR -> ROLLBACK PREPARED en $ORIGEN"
  sql "$ORIGEN" "ROLLBACK PREPARED '$GID'" >/dev/null
  bitacora CANCELADA "falló la fase 1 en $DESTINO"
  ok "$ORIGEN revertido: el objeto $ID sigue en $ORIGEN"
  if [[ $OPCION == --simular-falla ]]; then
    docker start "sig_$DESTINO" >/dev/null && esperar_nodo "$DESTINO" && ok "Nodo $DESTINO encendido de nuevo"
  fi
  exit 1
fi
sql central "UPDATE public.bitacora_2pc SET id_destino=$NUEVO_ID WHERE gid='$GID'" >/dev/null
bitacora PREPARADA

if [[ $OPCION == --pausa ]]; then
  titulo "Transacciones preparadas (esperando la decisión del coordinador)"
  for n in "$ORIGEN" "$DESTINO"; do
    echo "-- nodo $n"
    docker exec "sig_$n" psql -U postgres -d sig -c "SELECT gid, prepared, owner FROM pg_prepared_xacts"
  done
  read -rp "Presione Enter para confirmar (fase 2)... "
fi

# ---------- FASE 2: confirmar ---------------------------------------
titulo "Fase 2 (confirmar)"
# La decisión se anota ANTES de confirmar: si algo se cae a partir de
# aquí, pendientes_2pc.sh sabe que la transacción debe terminar en COMMIT.
bitacora CONFIRMANDO

sql "$ORIGEN" "COMMIT PREPARED '$GID'" >/dev/null
ok "$ORIGEN: COMMIT PREPARED"

if [[ $OPCION == --caida-en-fase2 ]]; then
  aviso "SIMULACIÓN: el nodo $DESTINO se cae antes de recibir el COMMIT"
  docker restart "sig_$DESTINO" >/dev/null && esperar_nodo "$DESTINO"
  aviso "El nodo $DESTINO volvió. Su transacción sigue PREPARADA (sobrevive al reinicio):"
  docker exec "sig_$DESTINO" psql -U postgres -d sig -c "SELECT gid, prepared FROM pg_prepared_xacts"
  aviso "Termínela con:  ./pendientes_2pc.sh"
  exit 0
fi

sql "$DESTINO" "COMMIT PREPARED '$GID'" >/dev/null
ok "$DESTINO: COMMIT PREPARED"
bitacora TERMINADA

titulo "Resultado"
echo "El objeto $ID ($ORIGEN) ahora es $NUEVO_ID ($DESTINO)."
echo "La replicación lógica lleva el cambio al central y a los demás campus."
