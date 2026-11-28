SET client_min_messages = warning;

-- =====================================================================
-- Vistas distribuidas + disparadores INSTEAD OF
-- QGIS ve UNA capa por tipo (public.edificios, public.aceras, ...)
-- que junta los 5 campus. Solo se puede editar lo del campus local.
-- =====================================================================

-- ¿Qué nodo soy? Se lee del hostname del contenedor (definido en el yml)
CREATE TABLE IF NOT EXISTS public.nodo_local (
    esquema   TEXT PRIMARY KEY,     -- 'sancarlos', 'central', ...
    campus_id INT                   -- NULL en el central (no edita)
);

INSERT INTO public.nodo_local (esquema, campus_id)
SELECT h, (SELECT campus_id FROM public.campus WHERE esquema = h)
FROM (SELECT trim(both E'\n ' FROM pg_read_file('/etc/hostname')) AS h) x
ON CONFLICT DO NOTHING;


-- Disparador genérico: sirve para las 8 capas (usa el nombre de la vista)
CREATE OR REPLACE FUNCTION public.editar_capa()
RETURNS trigger AS $$
DECLARE
    capa      TEXT := TG_TABLE_NAME;          -- 'edificios', 'aceras', ...
    mi_campus INT;
    mi_esq    TEXT;
    dueno     INT;
    fila      JSONB;
    cols      TEXT;
BEGIN
    SELECT campus_id, esquema INTO mi_campus, mi_esq FROM public.nodo_local;

    IF mi_campus IS NULL THEN
        RAISE EXCEPTION 'Este nodo (%) es solo de consulta', mi_esq;
    END IF;

    -- campus dueño del registro que se quiere tocar
    IF TG_OP = 'INSERT' THEN
        dueno := COALESCE(NEW.campus_id, mi_campus);
    ELSE
        dueno := OLD.campus_id;
    END IF;

    IF dueno <> mi_campus THEN
        RAISE EXCEPTION 'No puede editar datos de %. Solo puede editar %',
            (SELECT nombre FROM public.campus WHERE campus_id = dueno),
            (SELECT nombre FROM public.campus WHERE campus_id = mi_campus);
    END IF;

    -- ---------- DELETE ----------
    IF TG_OP = 'DELETE' THEN
        EXECUTE format('DELETE FROM %I.%I WHERE id = $1', mi_esq, capa) USING OLD.id;
        RETURN OLD;
    END IF;

    -- ---------- INSERT ----------
    IF TG_OP = 'INSERT' THEN
        fila := to_jsonb(NEW) || jsonb_build_object('campus_id', mi_campus);
        IF NEW.id IS NULL THEN   -- QGIS no manda id: usar la secuencia del campus
            EXECUTE format('SELECT nextval(%L)', mi_esq || '.seq_id') INTO NEW.id;
            fila := fila || jsonb_build_object('id', NEW.id);
        END IF;
        EXECUTE format('INSERT INTO %1$I.%2$I SELECT * FROM jsonb_populate_record(NULL::%1$I.%2$I, $1)',
                       mi_esq, capa) USING fila;
        NEW.campus_id := mi_campus;
        RETURN NEW;
    END IF;

    -- ---------- UPDATE ----------
    IF NEW.campus_id IS DISTINCT FROM OLD.campus_id OR NEW.id IS DISTINCT FROM OLD.id THEN
        RAISE EXCEPTION 'No se permite cambiar id ni campus_id';
    END IF;

    SELECT string_agg(quote_ident(attname), ', ') INTO cols
    FROM pg_attribute
    WHERE attrelid = format('%I.%I', mi_esq, capa)::regclass
      AND attnum > 0 AND NOT attisdropped AND attname NOT IN ('id', 'campus_id');

    EXECUTE format('UPDATE %1$I.%2$I t SET (%3$s) = (SELECT %3$s FROM jsonb_populate_record(NULL::%1$I.%2$I, $1)) WHERE t.id = $2',
                   mi_esq, capa, cols) USING to_jsonb(NEW), OLD.id;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- Crea la vista de una capa (UNION de los 5 esquemas) y su disparador
CREATE OR REPLACE FUNCTION public.crear_vista(capa TEXT)
RETURNS void AS $$
DECLARE
    consulta  TEXT;
    mi_campus INT;
    mi_esq    TEXT;
BEGIN
    SELECT campus_id, esquema INTO mi_campus, mi_esq FROM public.nodo_local;

    SELECT string_agg(format('SELECT * FROM %I.%I', esquema, capa), ' UNION ALL ' ORDER BY campus_id)
    INTO consulta
    FROM public.campus;

    EXECUTE format('CREATE OR REPLACE VIEW public.%I AS %s', capa, consulta);

    -- Valores por defecto en la vista: QGIS ve que id y campus_id se generan solos
    -- (si no, marca id como obligatorio y no deja guardar)
    IF mi_campus IS NOT NULL THEN
        EXECUTE format('ALTER VIEW public.%I ALTER COLUMN id SET DEFAULT nextval(%L)',
                       capa, mi_esq || '.seq_id');
        EXECUTE format('ALTER VIEW public.%I ALTER COLUMN campus_id SET DEFAULT %s',
                       capa, mi_campus);
    END IF;

    EXECUTE format('DROP TRIGGER IF EXISTS trg_editar ON public.%I', capa);
    EXECUTE format('CREATE TRIGGER trg_editar INSTEAD OF INSERT OR UPDATE OR DELETE
                    ON public.%I FOR EACH ROW EXECUTE FUNCTION public.editar_capa()', capa);
END;
$$ LANGUAGE plpgsql;

SELECT public.crear_vista(c) FROM unnest(ARRAY[
    'edificios', 'carreteras', 'aceras', 'parqueos',
    'zonas_verdes', 'puntos_interes', 'iluminacion', 'accesibilidad'
]) AS c;