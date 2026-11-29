# SIG-TEC

**Sistema Distribuido de Gestión de Información Geográfica de los Campus del TEC**
Tercer Proyecto — Bases de Datos II — Instituto Tecnológico de Costa Rica

Sistema de 6 nodos PostgreSQL + PostGIS (un central y cinco campus) con replicación lógica en dos niveles, vistas distribuidas con disparadores `INSTEAD OF`, autenticación centralizada, estilos de QGIS compartidos y un complemento PyQGIS para trabajar desde QGIS.

---

## Índice

1. [Requisitos](#1-requisitos)
2. [Instalación rápida](#2-instalación-rápida)
3. [Estructura del repositorio](#3-estructura-del-repositorio)
4. [Arquitectura](#4-arquitectura)
5. [Cómo funciona cada parte](#5-cómo-funciona-cada-parte)
6. [Usar el sistema en QGIS](#6-usar-el-sistema-en-qgis)
7. [Compartir datos entre el grupo](#7-compartir-datos-entre-el-grupo)
8. [Pruebas y verificación](#8-pruebas-y-verificación)
9. [Problemas comunes](#9-problemas-comunes)
10. [Referencia rápida](#10-referencia-rápida)
11. [Transacciones distribuidas, respaldos y recuperación](#11-transacciones-distribuidas-respaldos-y-recuperación)

---

## 1. Requisitos

| Programa                  | Versión                             | Para qué                     |
| ------------------------- | ----------------------------------- | ---------------------------- |
| Linux (probado en Ubuntu) | —                                   | Los scripts son de Bash      |
| Docker + Docker Compose   | Compose v2 (`docker compose`)       | Los 6 nodos de base de datos |
| QGIS                      | 3.16 o superior (probado en QGIS 4) | Interfaz de usuario          |
| Git                       | cualquiera                          | Control de versiones         |

> En Windows, correr los scripts desde **WSL** o **Git Bash**.

Puertos que deben estar libres: **5440 a 5445**.

---

## 2. Instalación rápida

Desde la carpeta del repositorio:

```bash
# 1. Permisos de ejecución (solo la primera vez)
chmod +x *.sh scripts/*.sh

# 2. Levantar los 6 nodos (crean esquemas, tablas, vistas y usuarios solos)
docker compose up -d

# 3. Configurar la replicación y cargar datos y estilos del repo
./replicacion.sh

# 4. Instalar el complemento en QGIS (con QGIS CERRADO)
./instalar_plugin.sh

# 5. Abrir QGIS → aparece la ventana de login
#    Usuario: sancarlos   Contraseña: sancarlos123
```

`replicacion.sh` espera solo a que los nodos terminen de inicializarse; muestra `central listo`, `cartago listo`, etc.

### Empezar de cero

Borra **todos** los datos de tu Docker y vuelve a crear todo desde los archivos del repo:

```bash
docker compose down -v && docker compose up -d && ./replicacion.sh
```

> ⚠️ Si dibujaste algo que no exportaste (ver [sección 7](#7-compartir-datos-entre-el-grupo)), se pierde.

---

## 3. Estructura del repositorio

```
sig-tec/
├── docker-compose.yml        # Los 6 nodos PostgreSQL/PostGIS
├── replicacion.sh            # Publicaciones/suscripciones + carga de datos y estilos
├── exportar_datos.sh         # Guarda datos y estilos de tu Docker en el repo
├── instalar_plugin.sh        # Instala y activa el plugin en QGIS
├── transferir.sh             # Transacción distribuida 2PC: pasa un objeto de un campus a otro
├── pendientes_2pc.sh         # Termina transacciones 2PC que quedaron a medias
├── respaldo.sh               # Respaldos lógico (pg_dump) y físico (pg_basebackup)
├── restaurar_logico.sh       # Restaura un .dump en una base aparte para revisarlo
├── restaurar_nodo.sh         # Restaura un campus (respaldo físico + WAL, con PITR opcional)
├── resincronizar.sh          # Reconecta la replicación de un campus restaurado
├── simular_falla.sh          # Destruye un campus (contenedor + volumen) para la prueba
├── recuperar_desde_central.sh# Recupera un campus sin respaldo, desde la copia del central
├── verificar.sh              # Estado de todo: objetos por nodo, suscripciones, 2PC pendientes
├── demo.sh                   # Corre todas las pruebas en orden (para el video)
├── scripts/comun.sh          # Funciones compartidas por los scripts anteriores
├── respaldos/                # Se crea al respaldar (no se sube al repo)
├── sql/                      # Se ejecutan SOLOS al crear cada nodo (en orden)
│   ├── 01_esquemas_tablas.sql   # Esquemas por campus, 8 capas, secuencias, índices GIST
│   ├── 02_vistas.sql            # Vistas distribuidas + disparador INSTEAD OF
│   └── 03_central.sql           # layer_styles, usuarios, nodos y función login()
├── plugin/sigtec/            # Complemento PyQGIS
│   ├── __init__.py
│   ├── metadata.txt
│   ├── sigtec.py                # Login, carga de capas, mapa base, zoom al campus
│   └── login_dialog.py          # Ventana de inicio de sesión
├── datos/                    # Datos de cada campus (generado por exportar_datos.sh)
├── estilos/                  # Estilos de QGIS (generado por exportar_datos.sh)
└── .githooks/pre-commit      # Exporta datos automáticamente al hacer commit (opcional)
```

---

## 4. Arquitectura

### Nodos

| Nodo       | Contenedor      | Puerto (desde tu PC) | `campus_id` | Rango de ids |
| ---------- | --------------- | -------------------- | ----------- | ------------ |
| Central    | `sig_central`   | **5440**             | —           | —            |
| Cartago    | `sig_cartago`   | **5441**             | 1           | 1 000 001 …  |
| San José   | `sig_sanjose`   | **5442**             | 2           | 2 000 001 …  |
| San Carlos | `sig_sancarlos` | **5443**             | 3           | 3 000 001 …  |
| Alajuela   | `sig_alajuela`  | **5444**             | 4           | 4 000 001 …  |
| Limón      | `sig_limon`     | **5445**             | 5           | 5 000 001 …  |

Todos usan base `sig`, usuario `postgres`, contraseña `postgres`.
Entre contenedores se conectan por nombre de servicio y puerto 5432 (por ejemplo `host=sancarlos port=5432`).

### Replicación en dos niveles

PostgreSQL no tiene replicación lógica multimaestro, así que cada dato tiene **un solo dueño** (su campus) y los demás reciben copias de solo consulta.

```mermaid
flowchart LR
    subgraph N1["Nivel 1: campus → central"]
        CA[Cartago] -->|pub_cartago| C((Central))
        SJ[San José] -->|pub_sanjose| C
        SC[San Carlos] -->|pub_sancarlos| C
        AL[Alajuela] -->|pub_alajuela| C
        LI[Limón] -->|pub_limon| C
    end
    subgraph N2["Nivel 2: central → campus"]
        C -->|pub_para_X: los otros 4 campus + estilos| X[Cada campus]
    end
```

- **Nivel 1:** cada campus publica **solo su esquema** (`FOR TABLES IN SCHEMA sancarlos`). El central se suscribe a los 5 y guarda cada uno en su propio esquema.
- **Nivel 2:** el central crea una publicación por campus con los esquemas de los **otros 4** campus más `layer_styles`. No le reenvía a un campus su propio esquema, porque ahí está el original y habría conflicto.

### Modelo de datos

Cada nodo tiene los 5 esquemas (`cartago`, `sanjose`, `sancarlos`, `alajuela`, `limon`) con las mismas 8 capas. En cada nodo, el esquema propio tiene los originales y los demás son copias.

| Capa             | Geometría  | Atributos                               |
| ---------------- | ---------- | --------------------------------------- |
| `edificios`      | Polygon    | nombre, codigo, area, pisos             |
| `carreteras`     | LineString | nombre, tipo, superficie                |
| `aceras`         | LineString | material, ancho, condicion              |
| `parqueos`       | Polygon    | nombre, capacidad, tipo, disponibilidad |
| `zonas_verdes`   | Polygon    | nombre, area, tipo_vegetacion           |
| `puntos_interes` | Point      | nombre, tipo, descripcion               |
| `iluminacion`    | Point      | codigo, potencia, estado                |
| `accesibilidad`  | LineString | tipo, descripcion                       |

Todas las capas tienen además:

- `id`: identificador global. Cada campus usa su propia secuencia, que empieza en `campus_id × 1 000 000 + 1`, así que los ids nunca chocan entre campus.
- `campus_id`: campus dueño, con un `CHECK` que impide poner otro valor.
- `geom`: geometría en **EPSG:5367 (CRTM05)**, el sistema oficial de Costa Rica, con índice espacial GIST.

---

## 5. Cómo funciona cada parte

### `docker-compose.yml`

- Imagen `postgis/postgis:16-3.4`.
- Parámetros para replicación:
  - `wal_level=logical`: el WAL guarda qué fila cambió, que es lo que necesita la replicación lógica.
  - `max_replication_slots`, `max_wal_senders`, `max_logical_replication_workers` y `max_worker_processes`: límites de conexiones y procesos de replicación.
- `max_prepared_transactions=10`: habilita transacciones distribuidas en dos fases (2PC).
- `hostname`: cada contenedor sabe qué campus es; `02_vistas.sql` lo lee.
- Monta los archivos de `sql/` en `/docker-entrypoint-initdb.d/`. Se ejecutan **una sola vez**, cuando se crea el volumen.

### `sql/02_vistas.sql`: vistas distribuidas

- `public.nodo_local`: el nodo guarda quién es (`sancarlos | 3`), leído del hostname.
- `public.edificios`, `public.aceras`, etc.: **vistas** que unen las 5 tablas con `UNION ALL`. QGIS ve una sola capa con los datos de todos los campus.
- Las vistas tienen valores por defecto: `id` usa la secuencia del campus y `campus_id` el campus local. Así QGIS sabe que se generan solos.
- **Disparador `INSTEAD OF`** (`editar_capa`), que se ejecuta cuando QGIS inserta, actualiza o borra en la vista:
  - Si el objeto es **del campus local**, hace el cambio en el esquema propio y la replicación lo lleva al resto.
  - Si es **de otro campus**, da el error _"No puede editar datos de Campus …"_.
  - En el **central**, todo es de solo consulta.
  - No permite cambiar el `id` ni el `campus_id` de un objeto.

### `sql/03_central.sql`: autenticación y estilos

- `public.layer_styles`: la tabla donde QGIS guarda los estilos. En los campus un disparador la deja de solo lectura; los estilos se editan en el central y llegan por replicación.
- Solo en el central:
  - `usuarios`: contraseñas cifradas con **bcrypt** (`pgcrypto`).
  - `nodos`: host y puerto de cada campus.
  - `login(usuario, clave)`: devuelve el campus y los datos de conexión, o nada si las credenciales son incorrectas.

**Usuarios de prueba** (la contraseña es el usuario + `123`):

| Usuario     | Contraseña     | Campus     |
| ----------- | -------------- | ---------- |
| `cartago`   | `cartago123`   | Cartago    |
| `sanjose`   | `sanjose123`   | San José   |
| `sancarlos` | `sancarlos123` | San Carlos |
| `alajuela`  | `alajuela123`  | Alajuela   |
| `limon`     | `limon123`     | Limón      |

### `replicacion.sh`

1. Espera a que los 6 nodos terminen de inicializarse.
2. Carga `estilos/layer_styles.sql` en el central y `datos/<campus>.sql` en cada campus, si existen.
3. Guarda una "huella" de esos archivos para proteger la exportación (ver sección 7).
4. Crea las publicaciones y suscripciones del nivel 1 y del nivel 2.

Se corre **una vez** después de `docker compose up -d` con volúmenes nuevos.

### Plugin PyQGIS (`plugin/sigtec/`)

Al abrir QGIS:

1. Aparece la ventana de login. Si la contraseña es incorrecta, la ventana sigue abierta para reintentar.
2. Valida con `login()` en el central (puerto 5440).
3. Se conecta al nodo del campus del usuario.
4. Agrega las 8 vistas en un grupo _"SIG-TEC - Campus …"_ con los estilos guardados en la base.
5. Agrega el mapa base: satélite de Esri y OpenStreetMap, este último apagado.
6. Hace zoom al campus.

En el menú **Database → SIG-TEC** están:

- **Ingresar**: cambiar de usuario.
- **Ir a mi campus**: volver a centrar el mapa.

No hace falta guardar el proyecto de QGIS: todo se vuelve a armar al iniciar sesión. Al cerrar QGIS se puede elegir **Discard**.

---

## 6. Usar el sistema en QGIS

### Dibujar un objeto

1. En el panel **Layers**, seleccioná la capa, por ejemplo _Carreteras_.
2. Activá la edición con el **lápiz** (_Toggle Editing_).
3. Elegí la herramienta según la capa:

   | Capas                             | Herramienta           | Cómo se termina |
   | --------------------------------- | --------------------- | --------------- |
   | Carreteras, Aceras, Accesibilidad | _Add Line Feature_    | Clic derecho    |
   | Edificios, Parqueos, Zonas verdes | _Add Polygon Feature_ | Clic derecho    |
   | Iluminación, Puntos de interés    | _Add Point Feature_   | Un clic         |

4. En el formulario, **no toques `id` ni `campus_id`**: ya vienen llenos. Completá el resto y dale **OK**.
5. **Guardá** con **Save Layer Edits**, el disquete al lado del lápiz.
   > Mientras no guardes, los cambios quedan pendientes en QGIS y **no llegan a la base**.

Atajos útiles:

- **Backspace** borra el último punto mientras dibujás.
- **Ctrl+Z** deshace.
- Arrastrar con la **rueda del mouse** mueve el mapa.

### Cambiar estilos

Los estilos se editan **en el central**:

1. Conectate al central por _Layer → Add Layer → Add PostgreSQL Layer_: `localhost`, puerto `5440`, base `sig`, usuario y contraseña `postgres`.
2. Agregá la vista y cambiale la simbología.
3. En Propiedades, botón **Style → Save Style… → In datasource database**, y marcá _Use as default style_.
4. Corré `./exportar_datos.sh` para guardarlo en el repo.

---

## 7. Compartir datos entre el grupo

Los datos viven en el Docker de **cada persona**. Para pasarlos se usan archivos del repo (`datos/` y `estilos/`).

### Quien dibuja

```bash
./exportar_datos.sh
git add datos estilos
git commit -m "Actualizar datos y estilos"
git push
```

### Quien recibe

```bash
git pull
docker compose down -v && docker compose up -d && ./replicacion.sh
```

### Protección contra sobrescribir datos

`exportar_datos.sh` **solo exporta si tu base se cargó con los mismos archivos que hay ahora en el repo**. Si alguien subió datos y tu base no los tiene, se cancela con un mensaje ✋. Así no pisás el trabajo de otro.

- Para traer los datos nuevos: `git pull`, después reiniciá con el comando de arriba y volvé a dibujar lo tuyo.
- Si estás **seguro** de que tu base es la correcta: `./exportar_datos.sh --forzar`.
- Si igual se pisó algo, git lo guarda en el historial:
  ```bash
  git log --oneline -- datos/
  git checkout <commit> -- datos/
  ```

> Recomendación: que **una sola persona** dibuje y exporte.

### Exportar automáticamente al hacer commit (opcional)

Solo para **quien dibuja**:

```bash
git config core.hooksPath .githooks
```

Desde ese momento, cada `git commit` exporta y agrega `datos/` y `estilos/`. Si Docker está apagado, el commit sigue normal sin exportar.

---

## 8. Pruebas y verificación

### Estado de la replicación

```bash
# Suscripciones del central (deben ser 5)
docker exec sig_central psql -U postgres -d sig -c "SELECT subname FROM pg_subscription;"

# Estado en vivo
docker exec sig_central psql -U postgres -d sig -c "SELECT subname, latest_end_time FROM pg_stat_subscription;"
```

### Login

```bash
docker exec sig_central psql -U postgres -d sig -c "SELECT * FROM login('sancarlos','sancarlos123');"  # 1 fila
docker exec sig_central psql -U postgres -d sig -c "SELECT * FROM login('sancarlos','mala');"          # 0 filas
```

### Replicación de un dato (San Carlos → central → Limón)

```bash
docker exec sig_sancarlos psql -U postgres -d sig -c "INSERT INTO edificios(nombre) VALUES ('Prueba');"
docker exec sig_central   psql -U postgres -d sig -c "SELECT id, nombre FROM sancarlos.edificios;"
docker exec sig_limon     psql -U postgres -d sig -c "SELECT id, nombre FROM sancarlos.edificios;"
```

### Restricción de edición

```bash
# Desde Limón intentar borrar algo de San Carlos → debe dar error
docker exec sig_limon psql -U postgres -d sig -c "DELETE FROM edificios WHERE campus_id = 3;"
```

### Estilos replicados

```bash
docker exec sig_sancarlos psql -U postgres -d sig -c "SELECT f_table_name, stylename FROM layer_styles;"
```

### Prueba para el video

1. Entrar como `sancarlos` y dibujar un edificio: se guarda.
2. Cambiar de usuario a `cartago`: el edificio de San Carlos se ve.
3. Intentar mover o borrar ese edificio desde Cartago: QGIS muestra el error del disparador.

---

## 9. Problemas comunes

| Problema                                                        | Causa / solución                                                                                                                |
| --------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------- |
| `replicacion.sh`: `schema "cartago" does not exist`             | Usaste una versión vieja del script. La actual espera a que los nodos terminen de inicializarse.                                |
| `replicacion.sh`: `... already exists`                          | Ya se había corrido. Para repetir, empezá de cero: `docker compose down -v && docker compose up -d && ./replicacion.sh`.        |
| `Permission denied` al correr un `.sh`                          | `chmod +x *.sh scripts/*.sh`                                                                                                    |
| El plugin no aparece en QGIS                                    | Cerrá QGIS y corré `./instalar_plugin.sh`. Revisá que `plugin/sigtec/` tenga `__init__.py` (con dos guiones bajos a cada lado). |
| El plugin sale en rojo (_broken_)                               | Hacé clic sobre él en _Plugins → Manage_ para ver el error. También en _View → Panels → Log Messages → Python_.                 |
| En el formulario, `id` sale en NULL y **OK** está deshabilitado | Las vistas no tienen los valores por defecto. Aplicá `02_vistas.sql` de nuevo (ver abajo) y reiniciá QGIS.                      |
| Dibujé pero no aparece en la base                               | Faltó **Save Layer Edits** (el disquete).                                                                                       |
| QGIS pregunta si guardar el proyecto                            | No hace falta: dale **Discard**.                                                                                                |
| Cambié un `.sql` y no se aplica                                 | Los archivos de `sql/` solo corren al crear los nodos. Empezá de cero, o aplicalo encima (ver abajo).                           |

### Aplicar `02_vistas.sql` sin borrar datos

Se puede correr varias veces sin problema:

```bash
for n in central cartago sanjose sancarlos alajuela limon; do
  docker exec -i sig_$n psql -v ON_ERROR_STOP=1 -U postgres -d sig -q < sql/02_vistas.sql && echo "$n OK"
done
```

### Ver errores de un nodo

```bash
docker logs sig_sancarlos 2>&1 | grep -iE "error|fatal" | tail
```

---

## 10. Referencia rápida

```bash
# Levantar / apagar (los datos se conservan)
docker compose up -d
docker compose stop

# Empezar de cero (BORRA los datos de tu Docker)
docker compose down -v && docker compose up -d && ./replicacion.sh

# Consola SQL de un nodo
docker exec -it sig_sancarlos psql -U postgres -d sig

# Guardar datos y estilos en el repo
./exportar_datos.sh

# Reinstalar el plugin (con QGIS cerrado)
./instalar_plugin.sh
```

### Pendiente

- [x] Transacciones distribuidas (2PC) entre campus (sección 11).
- [x] Respaldos: `pg_dump`, `pg_basebackup`, PITR con WAL y prueba de recuperación ante una falla simulada (sección 11).
- [ ] Documentación final y video (máximo 10 min).

---

## 11. Transacciones distribuidas, respaldos y recuperación

### Configuración que lo habilita (`docker-compose.yml`)

| Parámetro                             | Para qué                                                                                |
| ------------------------------------- | --------------------------------------------------------------------------------------- |
| `max_prepared_transactions=10`        | Permite `PREPARE TRANSACTION` (2PC)                                                     |
| `archive_mode=on` + `archive_command` | Cada segmento de WAL lleno se copia a `/archivo_wal`                                    |
| `archive_timeout=60`                  | Fuerza el archivado al menos cada minuto, aunque haya poca actividad                    |
| volumen `<nodo>_wal`                  | El archivo de WAL vive en un volumen aparte: sobrevive si se pierde el volumen de datos |
| `timezone=America/Costa_Rica`         | Las horas de la base (y del PITR) son las de Costa Rica                                 |

> Si ya tenían los nodos levantados, basta `docker compose up -d`: Docker recrea los contenedores con la nueva configuración y **conserva los datos**.

### Transacción distribuida en dos fases (2PC)

**Caso de uso:** transferir un objeto de un campus a otro, por ejemplo un edificio que se registró en el campus equivocado. Hay que **borrarlo en el nodo origen e insertarlo en el nodo destino**, que son dos bases de datos distintas. Si solo una de las dos operaciones se hiciera, el objeto se perdería o quedaría duplicado.

```bash
./transferir.sh edificios 3000003 cartago        # capa, id, campus destino
```

| Paso                 | Qué hace                                                                                                                |
| -------------------- | ----------------------------------------------------------------------------------------------------------------------- |
| Bitácora             | El central (coordinador) anota la transacción en `public.bitacora_2pc`                                                  |
| Fase 1 en el origen  | `BEGIN; DELETE …; PREPARE TRANSACTION 'gid'`                                                                            |
| Fase 1 en el destino | `BEGIN; INSERT …` (con un id nuevo del rango del destino) `; PREPARE TRANSACTION 'gid'`                                 |
| Decisión             | Si las dos prepararon bien, se anota `CONFIRMANDO` en la bitácora. Si una falló, se hace `ROLLBACK PREPARED` en la otra |
| Fase 2               | `COMMIT PREPARED 'gid'` en los dos nodos                                                                                |

Después, la replicación lógica lleva el cambio al central y a los demás campus.

Opciones para la demostración:

```bash
./transferir.sh edificios 3000003 cartago --pausa           # se detiene tras la fase 1 y muestra pg_prepared_xacts
./transferir.sh edificios 3000003 cartago --simular-falla   # el destino se apaga: el origen hace ROLLBACK PREPARED
./transferir.sh edificios 3000003 cartago --caida-en-fase2  # el destino se cae antes del COMMIT: queda preparado…
./pendientes_2pc.sh                                         # …y esto lo termina según la bitácora
```

Una transacción preparada **sobrevive a un reinicio** del servidor. `pendientes_2pc.sh` consulta la bitácora y aplica la decisión del coordinador:

- `CONFIRMANDO`: hace `COMMIT PREPARED`.
- Cualquier otro estado: hace `ROLLBACK PREPARED`.

### Respaldos

```bash
./respaldo.sh logico          # pg_dump de los 6 nodos -> respaldos/logico/<fecha>/
./respaldo.sh fisico          # pg_basebackup de los 6 nodos -> respaldos/fisico/
./respaldo.sh fisico sancarlos   # solo un nodo
./respaldo.sh lista           # respaldos existentes y WAL archivado por nodo
```

| Mecanismo          | Implementación                                                                                                    |
| ------------------ | ----------------------------------------------------------------------------------------------------------------- |
| Respaldo lógico    | `pg_dump -Fc` de la base completa (`<nodo>.dump`) y del esquema propio del campus en SQL (`<campus>_esquema.sql`) |
| Respaldo físico    | `pg_basebackup -Ft -X fetch`: copia binaria de todo el nodo                                                       |
| WAL                | Archivado continuo en el volumen `<nodo>_wal`                                                                     |
| PITR               | `restaurar_nodo.sh --hasta "fecha hora"`                                                                          |
| Replicación lógica | `resincronizar.sh` y `recuperar_desde_central.sh`                                                                 |
| Pruebas            | `simular_falla.sh` y las secciones de abajo                                                                       |

Para comprobar un respaldo lógico sin tocar la base en uso:

```bash
./restaurar_logico.sh respaldos/logico/<fecha>/sancarlos.dump   # lo restaura en la base sig_restaurada
```

### Prueba 1: recuperación a un instante (PITR)

Escenario: alguien borra por error todos los edificios de San Carlos.

```bash
./respaldo.sh fisico sancarlos
# … se dibujan más cosas en QGIS …
docker exec sig_sancarlos psql -U postgres -d sig -c "SELECT now()"            # anotar la hora
docker exec sig_sancarlos psql -U postgres -d sig -c "DELETE FROM edificios WHERE campus_id = 3"   # el "error"
./verificar.sh                                                                 # los 6 nodos perdieron los edificios
./restaurar_nodo.sh sancarlos --hasta "2026-11-28 10:05:00"                    # la hora anotada
./verificar.sh                                                                 # los edificios volvieron en los 6 nodos
```

`restaurar_nodo.sh` hace lo siguiente:

1. Detiene el nodo y borra su carpeta de datos.
2. Extrae el respaldo físico.
3. Configura `restore_command`, `recovery_target_time` y `recovery.signal`.
4. Arranca el nodo. PostgreSQL reaplica el WAL archivado **hasta esa hora** y se promueve en una nueva _timeline_.
5. Llama a `resincronizar.sh`.

### Prueba 2: pérdida total de un nodo

```bash
./simular_falla.sh sancarlos        # borra el contenedor y el volumen de datos
./verificar.sh                      # sancarlos aparece caído; los demás siguen funcionando
```

Hay dos formas de recuperarlo:

```bash
./restaurar_nodo.sh sancarlos           # A) respaldo físico + todo el WAL archivado (sin --hasta)
./recuperar_desde_central.sh sancarlos  # B) sin respaldo: copia sus datos desde el central
```

La opción B aprovecha la replicación lógica. Por el Nivel 1, el central tiene una copia de los datos originales de cada campus, así que:

1. Se crea un nodo nuevo y vacío.
2. Se le suscribe temporalmente al esquema `sancarlos` del central.
3. Se ajusta la secuencia de ids.
4. Se reconecta la replicación normal.

### ¿Qué hace `resincronizar.sh`?

Después de restaurar un nodo, su replicación queda rota por dos motivos:

- Un respaldo físico **no incluye los _slots_ de replicación**.
- El nodo volvió a un punto del pasado.

Para arreglarlo, el script hace dos cosas:

1. **Campus → central:** recrea `sub_<campus>` en el central. Primero vacía la copia del campus en el central y luego la vuelve a copiar desde el nodo restaurado. El `TRUNCATE` y la copia nueva también se replican a los otros 4 campus.
2. **Central → campus:** recrea `sub_central_<campus>`. Primero vacía en el campus las copias de los otros 4 campus y los estilos, y luego las vuelve a copiar desde el central.

Así los 6 nodos vuelven a coincidir, lo que se puede comprobar con `./verificar.sh`.

### Demostración completa

`demo.sh` corre todas las pruebas en orden, con una pausa entre cada una (para el video y las capturas):

```bash
./demo.sh          # pruebas 1 a 11
./demo.sh 8        # empieza en la prueba 8 (para repetir una toma)
```

---

**Fuentes de datos:** mapa base satelital de © Esri (World Imagery) y © colaboradores de OpenStreetMap.
