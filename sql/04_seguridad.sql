SET client_min_messages = warning;

-- =====================================================================
-- Seguridad (se ejecuta en los 6 nodos, después de 01, 02 y 03).
-- Se puede correr varias veces sin problema.
--
-- 1. Las copias de los otros campus son de SOLO LECTURA (ni siquiera
--    el superusuario puede escribir en ellas; la replicación sí).
-- 2. El disparador de las vistas corre con los permisos de su dueño
--    (SECURITY DEFINER): así los usuarios escriben solo por las vistas.
-- 3. Roles sin privilegios de superusuario para el complemento:
--      sigtec_login  -> en el central, solo puede ejecutar login()
--      sigtec_editor -> en los campus, lee todo y edita solo por las vistas
-- =====================================================================


-- ---------------------------------------------------------------------
-- 1. Copias de solo lectura
-- ---------------------------------------------------------------------
-- La replicación lógica aplica los cambios con session_replication_role
-- = replica, y en ese modo este disparador NO se ejecuta: las copias se
-- siguen actualizando, pero nadie puede modificarlas a mano.
CREATE OR REPLACE FUNCTION public.bloquear_copia()
RETURNS trigger AS $$
BEGIN
    RAISE EXCEPTION 'La tabla %.% es una copia de solo consulta. Los datos se editan en el campus dueño.',
        TG_TABLE_SCHEMA, TG_TABLE_NAME;
END;
$$ LANGUAGE plpgsql;

DO $$
DECLARE
    mi_esq TEXT;
    t      RECORD;
BEGIN
    SELECT esquema INTO mi_esq FROM public.nodo_local;   -- 'central' en el central

    -- En un campus: los esquemas de los otros 4. En el central: los 5.
    FOR t IN
        SELECT n.nspname AS esq, c.relname AS tabla
        FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
        WHERE c.relkind = 'r'
          AND n.nspname IN (SELECT esquema FROM public.campus)
          AND n.nspname <> mi_esq
    LOOP
        EXECUTE format('DROP TRIGGER IF EXISTS trg_solo_lectura ON %I.%I', t.esq, t.tabla);
        EXECUTE format('CREATE TRIGGER trg_solo_lectura BEFORE INSERT OR UPDATE OR DELETE ON %I.%I
                        FOR EACH ROW EXECUTE FUNCTION public.bloquear_copia()', t.esq, t.tabla);
    END LOOP;
END $$;


-- ---------------------------------------------------------------------
-- 2. El disparador INSTEAD OF escribe con permisos del dueño
-- ---------------------------------------------------------------------
-- (Si se vuelve a correr 02_vistas.sql, hay que correr este archivo
--  otra vez, porque CREATE OR REPLACE FUNCTION quita esta opción.)
ALTER FUNCTION public.editar_capa() SECURITY DEFINER;
ALTER FUNCTION public.editar_capa() SET search_path = public, pg_temp;


-- ---------------------------------------------------------------------
-- 3. Roles para el complemento de QGIS
-- ---------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sigtec_login') THEN
        CREATE ROLE sigtec_login LOGIN PASSWORD 'sigtec_login';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'sigtec_editor') THEN
        CREATE ROLE sigtec_editor LOGIN PASSWORD 'sigtec_editor';
    END IF;
END $$;

-- login(): nadie la puede ejecutar salvo sigtec_login. Corre como su
-- dueño (SECURITY DEFINER), así que puede leer usuarios aunque
-- sigtec_login no tenga permiso sobre esa tabla.
REVOKE EXECUTE ON FUNCTION public.login(TEXT, TEXT) FROM PUBLIC;
GRANT  EXECUTE ON FUNCTION public.login(TEXT, TEXT) TO sigtec_login;
ALTER FUNCTION public.login(TEXT, TEXT) SET search_path = public, pg_temp;

DO $$
DECLARE
    mi_esq TEXT;
    e      TEXT;
    capa   TEXT;
BEGIN
    SELECT esquema INTO mi_esq FROM public.nodo_local;
    IF mi_esq = 'central' THEN
        RETURN;   -- en el central sigtec_editor no recibe permisos
    END IF;

    -- Leer las 8 capas de los 5 campus
    FOR e IN SELECT esquema FROM public.campus LOOP
        EXECUTE format('GRANT USAGE ON SCHEMA %I TO sigtec_editor', e);
        EXECUTE format('GRANT SELECT ON ALL TABLES IN SCHEMA %I TO sigtec_editor', e);
    END LOOP;

    -- QGIS pide el siguiente id (nextval) al abrir el formulario
    EXECUTE format('GRANT USAGE ON ALL SEQUENCES IN SCHEMA %I TO sigtec_editor', mi_esq);

    -- Editar SOLO a través de las vistas (el disparador decide qué se permite)
    FOREACH capa IN ARRAY ARRAY['edificios', 'carreteras', 'aceras', 'parqueos',
                                'zonas_verdes', 'puntos_interes', 'iluminacion', 'accesibilidad'] LOOP
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO sigtec_editor', capa);
    END LOOP;

    GRANT SELECT ON public.layer_styles, public.campus, public.nodo_local TO sigtec_editor;
END $$;
