#!/usr/bin/env bash
# Exporta los datos de cada campus y los estilos de QGIS a archivos del repo.
#
# Protección: solo exporta si tu base se cargó con los MISMOS archivos que hay
# ahora en el repo. Si alguien subió datos nuevos (git pull) y tu base no los
# tiene, se cancela para no borrar el trabajo de otra persona.
#   ./exportar_datos.sh            -> exporta (con la verificación)
#   ./exportar_datos.sh --forzar   -> exporta sin verificar (sobrescribe el repo)
set -e
cd "$(dirname "$0")"
mkdir -p datos estilos

huella_repo() { cat datos/*.sql estilos/layer_styles.sql 2>/dev/null | sha256sum | cut -d' ' -f1; }
central()     { docker exec -i sig_central psql -U postgres -d sig -qAt -c "$1"; }

central "CREATE TABLE IF NOT EXISTS public.sync_datos (id INT PRIMARY KEY DEFAULT 1, huella TEXT, fecha TIMESTAMP DEFAULT now())" >/dev/null

if [ "$1" != "--forzar" ] && ls datos/*.sql >/dev/null 2>&1; then
  base=$(central "SELECT huella FROM public.sync_datos WHERE id = 1")
  repo=$(huella_repo)
  if [ "$base" != "$repo" ]; then
    echo "✋ NO se exportó: el repo tiene datos que tu base no tiene"
    echo "   (alguien subió cambios, o tu base se creó antes de esos datos)."
    echo ""
    echo "   Para traerlos sin perder nada:"
    echo "     1. Si dibujaste algo nuevo, anotá qué es (se va a borrar al reiniciar)."
    echo "     2. git pull"
    echo "     3. docker compose down -v && docker compose up -d && ./replicacion.sh"
    echo "     4. Volvé a dibujar lo tuyo en QGIS y exportá de nuevo."
    echo ""
    echo "   Si estás seguro de que TU base es la correcta: ./exportar_datos.sh --forzar"
    exit 1
  fi
fi

# Cada campus guarda SOLO su esquema original (las copias se replican solas)
for c in cartago sanjose sancarlos alajuela limon; do
  docker exec "sig_$c" pg_dump -U postgres -d sig --data-only --column-inserts -n "$c" > "datos/$c.sql"
  echo "  datos/$c.sql  ($(grep -c '^INSERT' "datos/$c.sql") objetos)"
done

docker exec sig_central pg_dump -U postgres -d sig --data-only --column-inserts -t public.layer_styles \
  > estilos/layer_styles.sql
echo "  estilos/layer_styles.sql  ($(grep -c '^INSERT' estilos/layer_styles.sql) estilos)"

# Tu base y los archivos ahora coinciden: guardar la nueva huella
central "INSERT INTO public.sync_datos (id, huella) VALUES (1, '$(huella_repo)')
         ON CONFLICT (id) DO UPDATE SET huella = EXCLUDED.huella, fecha = now()" >/dev/null

echo "Listo. Ahora: git add datos estilos && git commit -m \"Actualizar datos y estilos\" && git push"
