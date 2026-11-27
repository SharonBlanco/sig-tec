SET client_min_messages = warning;

-- =====================================================================
-- 1. ESTILOS DE QGIS (layer_styles)
--    Misma estructura que crea QGIS. Existe en todos los nodos:
--    en el central es la original, en los campus es una copia replicada.
-- =====================================================================
CREATE TABLE IF NOT EXISTS public.layer_styles (
    id                SERIAL PRIMARY KEY,
    f_table_catalog   VARCHAR,
    f_table_schema    VARCHAR,
    f_table_name      VARCHAR,
    f_geometry_column VARCHAR,
    stylename         TEXT,
    styleqml          XML,
    stylesld          XML,
    useasdefault      BOOLEAN,
    description       TEXT,
    owner             VARCHAR(63) DEFAULT CURRENT_USER,
    ui                XML,
    update_time       TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    type              VARCHAR,
    r_raster_column   TEXT
);

-- En los campus los estilos son solo lectura (se editan en el central).
-- La replicación no dispara este trigger, así que las copias sí llegan.
CREATE OR REPLACE FUNCTION public.estilos_solo_central()
RETURNS trigger AS $$
BEGIN
    IF (SELECT esquema FROM public.nodo_local) <> 'central' THEN
        RAISE EXCEPTION 'Los estilos solo se guardan en el nodo central';
    END IF;
    RETURN COALESCE(NEW, OLD);
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_estilos ON public.layer_styles;
CREATE TRIGGER trg_estilos BEFORE INSERT OR UPDATE OR DELETE ON public.layer_styles
FOR EACH ROW EXECUTE FUNCTION public.estilos_solo_central();


-- =====================================================================
-- 2. AUTENTICACIÓN (solo en el central)
-- =====================================================================
DO $central$
BEGIN
    IF (SELECT esquema FROM public.nodo_local) <> 'central' THEN
        RETURN;   -- los campus no guardan usuarios
    END IF;

    CREATE EXTENSION IF NOT EXISTS pgcrypto;

    -- Cómo conectarse a cada nodo desde la PC (QGIS)
    CREATE TABLE IF NOT EXISTS public.nodos (
        campus_id INT PRIMARY KEY REFERENCES public.campus,
        host      TEXT NOT NULL,
        puerto    INT  NOT NULL,
        dbname    TEXT NOT NULL DEFAULT 'sig'
    );

    INSERT INTO public.nodos (campus_id, host, puerto) VALUES
        (1, 'localhost', 5441),
        (2, 'localhost', 5442),
        (3, 'localhost', 5443),
        (4, 'localhost', 5444),
        (5, 'localhost', 5445)
    ON CONFLICT DO NOTHING;

    CREATE TABLE IF NOT EXISTS public.usuarios (
        username      TEXT PRIMARY KEY,
        password_hash TEXT NOT NULL,               -- bcrypt, nunca texto plano
        nombre        TEXT,
        campus_id     INT  NOT NULL REFERENCES public.campus,
        activo        BOOLEAN NOT NULL DEFAULT TRUE
    );

    -- Usuarios de prueba (contraseña = usuario + '123')
    INSERT INTO public.usuarios (username, password_hash, nombre, campus_id) VALUES
        ('cartago',   crypt('cartago123',   gen_salt('bf')), 'Usuario Cartago',    1),
        ('sanjose',   crypt('sanjose123',   gen_salt('bf')), 'Usuario San José',   2),
        ('sancarlos', crypt('sancarlos123', gen_salt('bf')), 'Usuario San Carlos', 3),
        ('alajuela',  crypt('alajuela123',  gen_salt('bf')), 'Usuario Alajuela',   4),
        ('limon',     crypt('limon123',     gen_salt('bf')), 'Usuario Limón',      5)
    ON CONFLICT DO NOTHING;
END
$central$;

-- login('sancarlos', 'sancarlos123') -> campus y datos de conexión
-- Si las credenciales son incorrectas no devuelve filas.
CREATE OR REPLACE FUNCTION public.login(p_usuario TEXT, p_clave TEXT)
RETURNS TABLE (campus_id INT, campus TEXT, esquema TEXT, host TEXT, puerto INT, dbname TEXT) AS $$
#variable_conflict use_column
BEGIN
    -- plpgsql: la tabla usuarios se busca al ejecutar, no al crear
    -- (en los campus la función existe pero no se usa)
    RETURN QUERY
    SELECT c.campus_id, c.nombre, c.esquema, n.host, n.puerto, n.dbname
    FROM public.usuarios u
    JOIN public.campus c ON c.campus_id = u.campus_id
    JOIN public.nodos  n ON n.campus_id = u.campus_id
    WHERE u.username = p_usuario
      AND u.activo
      AND u.password_hash = crypt(p_clave, u.password_hash);
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
