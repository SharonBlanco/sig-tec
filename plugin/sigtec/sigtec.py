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
                       QgsDataSourceUri, QgsVectorLayer,
                       QgsCoordinateReferenceSystem, Qgis)

# ---------------- Configuración ----------------
CENTRAL = {"host": "localhost", "port": "5440", "dbname": "sig"}
DB_USER = "postgres"          # usuario de PostgreSQL (el de docker-compose)
DB_PASS = "postgres"
SRID = 5367                   # CRTM05

from .login_dialog import LoginDialog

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


def uri_conexion(host, port, dbname):
    uri = QgsDataSourceUri()
    uri.setConnection(host, str(port), dbname, DB_USER, DB_PASS)
    return uri


class SigTec:
    def __init__(self, iface):
        self.iface = iface
        self.accion = None

    # --- QGIS llama a estos dos al activar / desactivar el plugin ---
    def initGui(self):
        icono = QgsApplication.getThemeIcon("/mActionAddPostgisLayer.svg")
        self.accion = QAction(icono, "SIG-TEC: Ingresar", self.iface.mainWindow())
        self.accion.triggered.connect(self.ingresar)
        self.iface.addToolBarIcon(self.accion)
        self.iface.addPluginToDatabaseMenu("SIG-TEC", self.accion)

        # Mostrar el login automáticamente cuando QGIS termina de abrir
        self.iface.initializationCompleted.connect(self.ingresar)

    def unload(self):
        try:
            self.iface.initializationCompleted.disconnect(self.ingresar)
        except (TypeError, RuntimeError):
            pass
        self.iface.removeToolBarIcon(self.accion)
        self.iface.removePluginDatabaseMenu("SIG-TEC", self.accion)

    # --- Flujo principal ---
    def ingresar(self):
        dlg = LoginDialog(self.iface.mainWindow())
        if not (dlg.exec() if hasattr(dlg, "exec") else dlg.exec_()):
            return

        usuario, clave = dlg.usuario.text().strip(), dlg.clave.text()

        # 1. Autenticación contra el central
        try:
            datos = self.autenticar(usuario, clave)
        except Exception as e:
            QMessageBox.critical(self.iface.mainWindow(), "SIG-TEC",
                                 f"No se pudo conectar al servidor central:\n{e}")
            return

        if datos is None:
            QMessageBox.warning(self.iface.mainWindow(), "SIG-TEC",
                                "Usuario o contraseña incorrectos.")
            return

        # 2. Cargar las capas del nodo del campus
        cargadas = self.cargar_capas(datos)
        self.iface.messageBar().pushMessage(
            "SIG-TEC",
            f"Bienvenido {usuario}: conectado a {datos['campus']} "
            f"({datos['host']}:{datos['puerto']}), {cargadas} capas cargadas. "
            f"Solo puede editar objetos de su campus.",
            level=Qgis.MessageLevel.Success, duration=8)

    def autenticar(self, usuario, clave):
        """Ejecuta login() en el central. Devuelve un dict o None si falla."""
        md = QgsProviderRegistry.instance().providerMetadata("postgres")
        uri = uri_conexion(CENTRAL["host"], CENTRAL["port"], CENTRAL["dbname"])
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

        # Un grupo por sesión; si ya existía se reemplaza
        raiz = proyecto.layerTreeRoot()
        nombre_grupo = f"SIG-TEC - {d['campus']}"
        viejo = raiz.findGroup(nombre_grupo)
        if viejo:
            proyecto.removeMapLayers(viejo.findLayerIds())
            raiz.removeChildNode(viejo)
        grupo = raiz.insertGroup(0, nombre_grupo)

        cargadas = 0
        for vista, titulo in CAPAS:
            uri = uri_conexion(d["host"], d["puerto"], d["dbname"])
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
