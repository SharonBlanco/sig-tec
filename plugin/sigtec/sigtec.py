"""
Plugin SIG-TEC
1. Ventana de login (usuario / contraseña).
2. Valida contra el nodo central con la función login().
3. Se conecta al nodo del campus del usuario.
4. Agrega las 8 vistas (public.*) con el estilo predeterminado guardado en layer_styles.
"""
from qgis.PyQt.QtWidgets import QMessageBox
try:                                   # QGIS 4 / Qt6: QAction está en QtGui
    from qgis.PyQt.QtGui import QAction
except ImportError:                    # QGIS 3 / Qt5: QAction está en QtWidgets
    from qgis.PyQt.QtWidgets import QAction
from qgis.core import (QgsApplication, QgsProject, QgsProviderRegistry,
                       QgsDataSourceUri, QgsVectorLayer, QgsRasterLayer,
                       QgsCoordinateReferenceSystem, QgsCoordinateTransform,
                       QgsPointXY, QgsRectangle, Qgis)

# ---------------- Configuración ----------------
CENTRAL = {"host": "localhost", "port": "5440", "dbname": "sig"}
# Usuarios de PostgreSQL SIN privilegios de superusuario (sql/04_seguridad.sql):
#   sigtec_login  -> en el central, solo puede ejecutar login()
#   sigtec_editor -> en los campus, lee todo y edita solo a través de las vistas
LOGIN_USER,  LOGIN_PASS  = "sigtec_login",  "sigtec_login"
EDITOR_USER, EDITOR_PASS = "sigtec_editor", "sigtec_editor"
SRID = 5367                   # CRTM05

from .login_dialog import LoginDialog

# Centro de cada campus (latitud, longitud en WGS84) para el zoom inicial
CENTRO_CAMPUS = {
    "cartago":   (9.855542480892593, -83.91242185331632),
    "sanjose":   (9.938340721922957, -84.07538483292504),
    "sancarlos": (10.3626, -84.5104),
    "alajuela":  (10.011490661365611, -84.2062897445724),
    "limon":     (9.998581766248677, -83.03368488239973),
}
RADIO_ZOOM = 400   # metros alrededor del centro

# Mapas base (XYZ). El primero queda visible.
MAPAS_BASE = [
    ("Satélite (Esri)",
     "https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}"),
    ("OpenStreetMap",
     "https://tile.openstreetmap.org/{z}/{x}/{y}.png"),
]

# Orden de dibujo: lo primero queda arriba (puntos sobre líneas sobre polígonos)
CAPAS = [
    ("puntos_interes", "Puntos de interés"),
    ("iluminacion",    "Iluminación"),
    ("accesibilidad",  "Accesibilidad"),
    ("aceras",         "Aceras"),
    ("carreteras",     "Carreteras"),
    ("parqueos",       "Parqueos"),
    ("edificios",      "Edificios"),
    ("zonas_verdes",   "Zonas verdes"),
]


def literal(texto):
    """Escapa un texto para usarlo dentro de SQL ('O''Brien')."""
    return "'" + texto.replace("'", "''") + "'"


def uri_conexion(host, port, dbname, usuario, clave):
    uri = QgsDataSourceUri()
    uri.setConnection(host, str(port), dbname, usuario, clave)
    return uri


class SigTec:
    def __init__(self, iface):
        self.iface = iface
        self.accion = None
        self.accion_campus = None
        self.mi_campus = None      # esquema del campus del usuario conectado

    # --- QGIS llama a estos dos al activar / desactivar el plugin ---
    def initGui(self):
        icono = QgsApplication.getThemeIcon("/mActionAddPostgisLayer.svg")
        self.accion = QAction(icono, "SIG-TEC: Ingresar", self.iface.mainWindow())
        self.accion.triggered.connect(self.ingresar)
        self.iface.addToolBarIcon(self.accion)
        self.iface.addPluginToDatabaseMenu("SIG-TEC", self.accion)

        # Botón para volver a centrar el mapa en el campus del usuario
        icono_campus = QgsApplication.getThemeIcon("/mActionZoomFullExtent.svg")
        self.accion_campus = QAction(icono_campus, "SIG-TEC: Ir a mi campus", self.iface.mainWindow())
        self.accion_campus.setEnabled(False)          # se activa al iniciar sesión
        self.accion_campus.triggered.connect(lambda: self.zoom_campus(self.mi_campus))
        self.iface.addToolBarIcon(self.accion_campus)
        self.iface.addPluginToDatabaseMenu("SIG-TEC", self.accion_campus)

        # Mostrar el login automáticamente cuando QGIS termina de abrir
        self.iface.initializationCompleted.connect(self.ingresar)

    def unload(self):
        try:
            self.iface.initializationCompleted.disconnect(self.ingresar)
        except (TypeError, RuntimeError):
            pass
        for a in (self.accion, self.accion_campus):
            self.iface.removeToolBarIcon(a)
            self.iface.removePluginDatabaseMenu("SIG-TEC", a)

    # --- Flujo principal ---
    def ingresar(self):
        # La ventana valida por dentro: si falla, muestra el error y sigue abierta
        dlg = LoginDialog(self.autenticar, self.iface.mainWindow())
        if not (dlg.exec() if hasattr(dlg, "exec") else dlg.exec_()):
            return
        datos = dlg.datos
        usuario = dlg.usuario.text().strip()

        # 2. Cargar las capas del nodo del campus
        cargadas = self.cargar_capas(datos)
        self.cargar_mapa_base()
        self.mi_campus = datos["esquema"]
        self.accion_campus.setEnabled(True)
        self.zoom_campus(self.mi_campus)

        # Todo vive en la base de datos: no hace falta guardar el proyecto
        proyecto = QgsProject.instance()
        if not proyecto.fileName():
            proyecto.setTitle(f"SIG-TEC - {datos['campus']}")
        proyecto.setDirty(False)
        self.iface.messageBar().pushMessage(
            "SIG-TEC",
            f"Bienvenido {usuario}: conectado a {datos['campus']} "
            f"({datos['host']}:{datos['puerto']}), {cargadas} capas cargadas. "
            f"Solo puede editar objetos de su campus.",
            level=Qgis.MessageLevel.Success, duration=8)

    def autenticar(self, usuario, clave):
        """Ejecuta login() en el central. Devuelve un dict o None si falla."""
        md = QgsProviderRegistry.instance().providerMetadata("postgres")
        uri = uri_conexion(CENTRAL["host"], CENTRAL["port"], CENTRAL["dbname"],
                           LOGIN_USER, LOGIN_PASS)
        conn = md.createConnection(uri.uri(False), {})
        filas = conn.executeSql(
            f"SELECT campus_id, campus, esquema, host, puerto, dbname "
            f"FROM public.login({literal(usuario)}, {literal(clave)})")
        if not filas:
            return None
        campus_id, campus, esquema, host, puerto, dbname = filas[0]
        return {"campus_id": campus_id, "campus": campus, "esquema": esquema,
                "host": host, "puerto": puerto, "dbname": dbname}

    def cargar_capas(self, d):
        proyecto = QgsProject.instance()
        proyecto.setCrs(QgsCoordinateReferenceSystem(f"EPSG:{SRID}"))

        # QGIS pide a PostgreSQL los valores por defecto (id con nextval, campus_id)
        # al abrir el formulario, en vez de dejarlos en NULL
        try:
            proyecto.setFlag(Qgis.ProjectFlag.EvaluateDefaultValuesOnProviderSide, True)
        except AttributeError:                       # QGIS 3 viejo
            proyecto.setEvaluateDefaultValues(True)

        # Un solo grupo SIG-TEC: se borran los de sesiones anteriores (de cualquier campus)
        raiz = proyecto.layerTreeRoot()
        nombre_grupo = f"SIG-TEC - {d['campus']}"
        for viejo in [g for g in raiz.children()
                      if hasattr(g, "findLayerIds") and g.name().startswith("SIG-TEC - ")]:
            proyecto.removeMapLayers(viejo.findLayerIds())
            raiz.removeChildNode(viejo)
        grupo = raiz.insertGroup(0, nombre_grupo)

        cargadas = 0
        for vista, titulo in CAPAS:
            uri = uri_conexion(d["host"], d["puerto"], d["dbname"], EDITOR_USER, EDITOR_PASS)
            # esquema, tabla, columna geométrica, filtro, clave primaria
            uri.setDataSource("public", vista, "geom", "", "id")
            uri.setSrid(str(SRID))
            capa = QgsVectorLayer(uri.uri(False), titulo, "postgres")
            if not capa.isValid():
                self.iface.messageBar().pushMessage(
                    "SIG-TEC", f"No se pudo cargar la capa {vista}", level=Qgis.MessageLevel.Warning)
                continue
            capa.loadDefaultStyle()            # estilo guardado en layer_styles
            proyecto.addMapLayer(capa, False)  # False: no la agrega a la raíz
            grupo.addLayer(capa)
            cargadas += 1
        return cargadas

    def cargar_mapa_base(self):
        """Agrega los mapas base al fondo (una sola vez por proyecto)."""
        proyecto = QgsProject.instance()
        raiz = proyecto.layerTreeRoot()
        if raiz.findGroup("Mapa base"):
            return
        grupo = raiz.addGroup("Mapa base")   # addGroup: queda al fondo
        for i, (nombre, url) in enumerate(MAPAS_BASE):
            fuente = f"type=xyz&url={url.replace('&', '%26')}&zmin=0&zmax=19"
            capa = QgsRasterLayer(fuente, nombre, "wms")
            if not capa.isValid():
                continue
            proyecto.addMapLayer(capa, False)
            nodo = grupo.addLayer(capa)
            nodo.setItemVisibilityChecked(i == 0)

    def zoom_campus(self, esquema):
        if esquema not in CENTRO_CAMPUS:
            return
        lat, lon = CENTRO_CAMPUS[esquema]
        transf = QgsCoordinateTransform(QgsCoordinateReferenceSystem("EPSG:4326"),
                                        QgsCoordinateReferenceSystem(f"EPSG:{SRID}"),
                                        QgsProject.instance())
        c = transf.transform(QgsPointXY(lon, lat))
        canvas = self.iface.mapCanvas()
        canvas.setExtent(QgsRectangle(c.x() - RADIO_ZOOM, c.y() - RADIO_ZOOM,
                                      c.x() + RADIO_ZOOM, c.y() + RADIO_ZOOM))
        canvas.refresh()
