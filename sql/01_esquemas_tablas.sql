-- Extensión geográfica (por si no se instaló automáticamente)
CREATE EXTENSION IF NOT EXISTS postgis;

-- Catálogo de campus (igual en todos los nodos)
CREATE TABLE IF NOT EXISTS public.campus (
    campus_id INT PRIMARY KEY,
    nombre    TEXT NOT NULL,
    esquema   TEXT NOT NULL
);

INSERT INTO public.campus VALUES
    (1, 'Campus Tecnológico Central Cartago', 'cartago'),
    (2, 'Campus Tecnológico Local San José',   'sanjose'),
    (3, 'Campus Tecnológico Local San Carlos', 'sancarlos'),
    (4, 'Campus Tecnológico Local Alajuela',   'alajuela'),
    (5, 'Campus Tecnológico Local Limón',      'limon')
ON CONFLICT DO NOTHING;

-- Crea las 8 capas de un campus dentro de su esquema
CREATE OR REPLACE FUNCTION public.crear_capas(esq TEXT, cid INT)
RETURNS void AS $$
BEGIN
    EXECUTE format('CREATE SCHEMA IF NOT EXISTS %I', esq);

    -- secuencia propia: cada campus genera ids en su propio rango
    -- (San Carlos 3000001, 3000002...) para que el id sea global
    EXECUTE format('CREATE SEQUENCE IF NOT EXISTS %I.seq_id START %s', esq, cid * 1000000 + 1);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.edificios (
            id        BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            nombre    TEXT,
            codigo    TEXT,
            area      NUMERIC,
            pisos     INT,
            geom      geometry(Polygon, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.carreteras (
            id         BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id  INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            nombre     TEXT,
            tipo       TEXT,
            superficie TEXT,
            geom       geometry(LineString, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.aceras (
            id        BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            material  TEXT,
            ancho     NUMERIC,
            condicion TEXT,
            geom      geometry(LineString, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.parqueos (
            id             BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id      INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            nombre         TEXT,
            capacidad      INT,
            tipo           TEXT,
            disponibilidad TEXT,
            geom           geometry(Polygon, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.zonas_verdes (
            id              BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id       INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            nombre          TEXT,
            area            NUMERIC,
            tipo_vegetacion TEXT,
            geom            geometry(Polygon, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.puntos_interes (
            id          BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id   INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            nombre      TEXT,
            tipo        TEXT,      -- cajero, laboratorio, soda...
            descripcion TEXT,
            geom        geometry(Point, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.iluminacion (
            id        BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            codigo    TEXT,
            potencia  NUMERIC,     -- watts
            estado    TEXT,
            geom      geometry(Point, 5367)
        )$f$, esq, cid);

    EXECUTE format($f$
        CREATE TABLE IF NOT EXISTS %1$I.accesibilidad (
            id          BIGINT PRIMARY KEY DEFAULT nextval('%1$I.seq_id'),
            campus_id   INT NOT NULL DEFAULT %2$s CHECK (campus_id = %2$s),
            tipo        TEXT,      -- rampa, paso accesible...
            descripcion TEXT,
            geom        geometry(LineString, 5367)
        )$f$, esq, cid);

    -- índice espacial GIST en cada capa (acelera búsquedas por ubicación en QGIS)
    EXECUTE format('CREATE INDEX IF NOT EXISTS edificios_geom_idx      ON %I.edificios      USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS carreteras_geom_idx     ON %I.carreteras     USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS aceras_geom_idx         ON %I.aceras         USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS parqueos_geom_idx       ON %I.parqueos       USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS zonas_verdes_geom_idx   ON %I.zonas_verdes   USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS puntos_interes_geom_idx ON %I.puntos_interes USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS iluminacion_geom_idx    ON %I.iluminacion    USING GIST(geom)', esq);
    EXECUTE format('CREATE INDEX IF NOT EXISTS accesibilidad_geom_idx  ON %I.accesibilidad  USING GIST(geom)', esq);
END;
$$ LANGUAGE plpgsql;

SELECT public.crear_capas('cartago',   1);
SELECT public.crear_capas('sanjose',   2);
SELECT public.crear_capas('sancarlos', 3);
SELECT public.crear_capas('alajuela',  4);
SELECT public.crear_capas('limon',     5);