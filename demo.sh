#!/usr/bin/env bash
# =====================================================================
# Demostración completa del sistema, en orden, con pausas entre pruebas
# (para grabar el video y tomar las capturas de la documentación).
#
#   ./demo.sh            todas las pruebas, desde la 1
#   ./demo.sh 7          empieza en la prueba 7 (para repetir una toma)
#   ./demo.sh 1 --rapido sin pausas (solo para probar que todo corre)
#
#  1 Estado inicial              7 Respaldo lógico y su restauración
#  2 Autenticación (login)       8 PITR: borrado accidental y vuelta atrás
#  3 Replicación en dos niveles  9 Falla total + respaldo físico y WAL
#  4 2PC: transferencia normal  10 Falla total + recuperación desde el central
#  5 Restricción de edición     11 Estado final
#  6 2PC: falla y recuperación
# =====================================================================
set -uo pipefail
source "$(dirname "$0")/scripts/comun.sh"

DESDE=${1:-1}; RAPIDO=${2:-}
pausa() {
  [[ $RAPIDO == --rapido ]] && return
  printf '\n\033[1;35m[ Captura / explicación ]  Enter para continuar... \033[0m'; read -r _
}
prueba() { printf '\n\n\033[1;45;97m  PRUEBA %s: %s  \033[0m\n' "$1" "$2"; }
cmd() {    # muestra el comando y lo ejecuta (se ve igual que tecleado)
  printf '\033[1;36m$ %s\033[0m\n' "$*"; eval "$@"
}
# consulta en un nodo con encabezados (más legible en el video)
ver() { docker exec -i "sig_$1" psql -U postgres -d sig -c "$2"; }
# id actual del edificio de la demo: el destino de la última transferencia terminada
estado_demo() { sql central "SELECT id_destino FROM public.bitacora_2pc WHERE estado='TERMINADA' ORDER BY fin DESC LIMIT 1"; }

# Un edificio cerca de los de San Carlos (para que se vea en QGIS)
GEOM_SC="coalesce((SELECT ST_Translate(geom, 40, 40) FROM sancarlos.edificios ORDER BY id LIMIT 1),
          ST_Transform(ST_Buffer(ST_SetSRID(ST_MakePoint(-84.5104, 10.3626), 4326)::geography, 15)::geometry, 5367))"
GEOM_SC="ST_Envelope($GEOM_SC)"

p1() { prueba 1 "Estado inicial: 6 nodos, replicación activa"
  cmd docker compose ps --format "'table {{.Name}}\t{{.Status}}\t{{.Ports}}'"
  cmd ./verificar.sh; pausa; }

p2() { prueba 2 "Autenticación centralizada (bcrypt) en el nodo central"
  ver central "SELECT username, left(password_hash, 20) || '...' AS clave_cifrada, campus_id FROM usuarios"
  ver central "SELECT * FROM login('sancarlos', 'sancarlos123')"
  ver central "SELECT * FROM login('sancarlos', 'clave_mala')"
  pausa; }

p3() { prueba 3 "Replicación: San Carlos -> central -> demás campus"
  ver sancarlos "INSERT INTO edificios (nombre, pisos, geom) VALUES ('DEMO replicación', 2, $GEOM_SC) RETURNING id, campus_id, nombre"
  mkdir -p respaldos; sql sancarlos "SELECT max(id) FROM sancarlos.edificios WHERE nombre = 'DEMO replicación'" > respaldos/.demo_id
  cmd sleep 3
  ver central "SELECT id, nombre FROM sancarlos.edificios WHERE nombre LIKE 'DEMO%'"
  ver limon   "SELECT id, nombre FROM sancarlos.edificios WHERE nombre LIKE 'DEMO%'"
  pausa; }

p4() { prueba 4 "Transacción distribuida 2PC: transferir el edificio a Cartago"
  local id; id=$(cat respaldos/.demo_id 2>/dev/null)
  [[ -n $id ]] || { error "Corra antes la prueba 3"; return; }
  cmd ./transferir.sh edificios "$id" cartago $([[ $RAPIDO == --rapido ]] || echo --pausa)
  cmd sleep 3
  ver limon "SELECT id, campus_id, nombre FROM edificios WHERE nombre = 'DEMO replicación'"
  pausa; }

p5() { prueba 5 "Restricción de edición: San Carlos intenta tocar el edificio de Cartago"
  local id; id=$(estado_demo)
  [[ -n $id ]] || { error "Corra antes la prueba 4"; return; }
  ver sancarlos "UPDATE edificios SET nombre = 'hackeado' WHERE id = $id"
  ver sancarlos "DELETE FROM edificios WHERE id = $id"
  ver cartago   "UPDATE edificios SET pisos = 3 WHERE id = $id RETURNING id, nombre, pisos"
  pausa; }

p6() { prueba 6 "2PC con fallas: nodo caído en la fase 1 y en la fase 2"
  local id; id=$(estado_demo)
  cmd ./transferir.sh edificios "$id" limon --simular-falla
  pausa
  id=$(estado_demo)
  cmd ./transferir.sh edificios "$id" sanjose --caida-en-fase2
  pausa
  cmd ./pendientes_2pc.sh
  pausa; }

p7() { prueba 7 "Respaldo lógico (pg_dump) y su restauración"
  cmd ./respaldo.sh logico
  local d; d=$(ls -1 respaldos/logico | tail -1)
  cmd ./restaurar_logico.sh "respaldos/logico/$d/sancarlos.dump"
  pausa; }

p8() { prueba 8 "PITR: borrado accidental en San Carlos y recuperación a un instante"
  cmd ./respaldo.sh fisico sancarlos
  ver sancarlos "INSERT INTO edificios (nombre, pisos, geom) VALUES ('DEMO PITR (creado después del respaldo)', 1, $GEOM_SC) RETURNING id, nombre"
  cmd sleep 2
  T=$(sql sancarlos "SELECT to_char(now(), 'YYYY-MM-DD HH24:MI:SS')")
  printf '\033[1;33mHora antes del error: %s\033[0m\n' "$T"
  cmd sleep 2
  ver sancarlos "DELETE FROM edificios WHERE campus_id = 3"
  cmd sleep 3; cmd ./verificar.sh
  pausa
  cmd ./restaurar_nodo.sh sancarlos --hasta "'$T'"
  cmd sleep 3; cmd ./verificar.sh
  ver limon "SELECT id, nombre FROM sancarlos.edificios ORDER BY id"
  pausa; }

p9() { prueba 9 "Falla total del nodo San Carlos + respaldo físico y WAL"
  cmd ./respaldo.sh fisico sancarlos
  cmd "echo sancarlos | ./simular_falla.sh sancarlos"
  cmd ./verificar.sh
  pausa
  cmd ./restaurar_nodo.sh sancarlos
  cmd sleep 3; cmd ./verificar.sh
  pausa; }

p10() { prueba 10 "Falla total sin respaldo: recuperación por replicación lógica"
  cmd "echo sancarlos | ./simular_falla.sh sancarlos"
  ver central "SELECT id, nombre FROM sancarlos.edificios ORDER BY id"
  pausa
  cmd ./recuperar_desde_central.sh sancarlos
  cmd sleep 3; cmd ./verificar.sh
  pausa; }

p11() { prueba 11 "Estado final"
  cmd ./respaldo.sh lista
  cmd ./verificar.sh
  printf '\n\033[1;32mFin de la demostración.\033[0m\n'; }

for n in $(seq "$DESDE" 11); do "p$n"; done
