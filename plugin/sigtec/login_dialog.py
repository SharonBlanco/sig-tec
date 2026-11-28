"""Ventana de ingreso de SIG-TEC (degradado rosado -> celeste)."""
try:
    from qgis.PyQt.QtCore import Qt, QSettings, QSize
    from qgis.PyQt.QtGui import QPixmap, QFont, QIcon
    try:
        from qgis.PyQt.QtGui import QAction
    except ImportError:
        from qgis.PyQt.QtWidgets import QAction
    from qgis.PyQt.QtWidgets import (QDialog, QVBoxLayout, QHBoxLayout, QLabel,
                                     QLineEdit, QPushButton, QCheckBox, QMessageBox,
                                     QWidget)
except ImportError:  # para probar la ventana fuera de QGIS
    from PyQt5.QtCore import Qt, QSettings, QSize
    from PyQt5.QtGui import QPixmap, QFont, QIcon
    try:
        from PyQt5.QtGui import QAction
    except ImportError:
        from PyQt5.QtWidgets import QAction
    from PyQt5.QtWidgets import (QDialog, QVBoxLayout, QHBoxLayout, QLabel,
                                 QLineEdit, QPushButton, QCheckBox, QMessageBox,
                                     QWidget)

AZUL = "#33649a"

ICONO_USUARIO = """<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 64 64' fill='none'
 stroke='white' stroke-width='3'><circle cx='32' cy='20' r='12'/>
 <path d='M10 58 v-6 a14 14 0 0 1 14 -14 h16 a14 14 0 0 1 14 14 v6 z'/></svg>"""

ICONO_USUARIO_PEQ = f"""<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='{AZUL}'>
 <circle cx='12' cy='7' r='5'/><path d='M3 22 a9 7 0 0 1 18 0 z'/></svg>"""

ICONO_CANDADO = f"""<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='{AZUL}'>
 <path d='M7 10 V7 a5 5 0 0 1 10 0 v3 h-2.2 V7 a2.8 2.8 0 0 0 -5.6 0 v3 z'/>
 <rect x='4' y='10' width='16' height='12' rx='2'/></svg>"""

ICONO_OJO = f"""<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none'
 stroke='{AZUL}' stroke-width='2'><path d='M1 12 C4 6 8 4 12 4 C16 4 20 6 23 12 C20 18 16 20 12 20 C8 20 4 18 1 12 z'/>
 <circle cx='12' cy='12' r='3.5'/></svg>"""

ICONO_OJO_TACHADO = f"""<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24' fill='none'
 stroke='{AZUL}' stroke-width='2'><path d='M1 12 C4 6 8 4 12 4 C16 4 20 6 23 12 C20 18 16 20 12 20 C8 20 4 18 1 12 z'/>
 <circle cx='12' cy='12' r='3.5'/><line x1='3' y1='21' x2='21' y2='3'/></svg>"""

ESTILO = f"""
QDialog#login {{
    background: qlineargradient(x1:0, y1:0, x2:0, y2:1,
                                stop:0 #eda8f5, stop:0.5 #cfc8ee, stop:1 #ade8e6);
}}
QLabel {{ background: transparent; color: {AZUL}; }}
QLabel#titulo {{ color: white; }}
QLineEdit {{
    background: transparent;
    border: none;
    border-bottom: 1px solid {AZUL};
    padding: 6px 4px;
    font-size: 14px;
    color: #24466e;
}}
QLineEdit:focus {{ border-bottom: 2px solid {AZUL}; }}
QCheckBox {{ color: {AZUL}; font-size: 11px; background: transparent; spacing: 8px; }}
QCheckBox::indicator {{ width: 13px; height: 13px; border: 1px solid {AZUL};
                        border-radius: 2px; background: rgba(255,255,255,0.4); }}
QCheckBox::indicator:checked {{ background: {AZUL}; }}
QPushButton#ingresar {{
    background: {AZUL};
    color: white;
    border: none;
    padding: 12px;
    font-size: 12px;
    font-weight: bold;
    letter-spacing: 2px;
}}
QPushButton#ingresar:hover   {{ background: #2a5482; }}
QPushButton#ingresar:pressed {{ background: #1f4068; }}
"""


def svg(codigo, lado):
    pix = QPixmap()
    pix.loadFromData(codigo.encode(), "SVG")
    return pix.scaled(QSize(lado, lado), Qt.AspectRatioMode.KeepAspectRatio, Qt.TransformationMode.SmoothTransformation)


class LoginDialog(QDialog):
    def __init__(self, autenticar=None, parent=None):
        """autenticar(usuario, clave) -> dict con los datos del campus, o None."""
        super().__init__(parent)
        self.autenticar = autenticar
        self.datos = None
        self.setObjectName("login")
        self.setWindowTitle("SIG-TEC")
        self.setFixedSize(520, 560)
        self.setStyleSheet(ESTILO)

        # Ícono y título
        icono = QLabel()
        icono.setPixmap(svg(ICONO_USUARIO, 56))
        icono.setAlignment(Qt.AlignmentFlag.AlignCenter)

        titulo = QLabel("Iniciar Sesión")
        titulo.setObjectName("titulo")
        fuente = QFont()
        fuente.setPointSize(26)
        fuente.setWeight(QFont.Weight.Light)
        fuente.setLetterSpacing(QFont.SpacingType.AbsoluteSpacing, 4)
        titulo.setFont(fuente)
        titulo.setAlignment(Qt.AlignmentFlag.AlignCenter)

        sub = QLabel("Sistema de Información Geográfica del TEC")
        sub.setAlignment(Qt.AlignmentFlag.AlignCenter)
        sub.setStyleSheet("color: white; font-size: 11px;")

        # Campos
        self.usuario = QLineEdit()
        self.usuario.setPlaceholderText("Usuario")
        self.clave = QLineEdit()
        self.clave.setPlaceholderText("Contraseña")
        self.clave.setEchoMode(QLineEdit.EchoMode.Password)

        # Ojo dentro del campo para ver / ocultar la contraseña
        self.ver_clave = QAction(QIcon(svg(ICONO_OJO, 20)), "Mostrar contraseña", self)
        self.ver_clave.triggered.connect(self.alternar_clave)
        self.clave.addAction(self.ver_clave, QLineEdit.ActionPosition.TrailingPosition)

        # Recordarme / olvidó contraseña
        self.recordar = QCheckBox("Recordarme")
        olvido = QLabel("<i><a href='#' style='color:%s; text-decoration:none'>"
                        "¿Olvidó su contraseña?</a></i>" % AZUL)
        olvido.setStyleSheet("font-size: 11px;")
        olvido.linkActivated.connect(lambda _: QMessageBox.information(
            self, "SIG-TEC", "Contacte al administrador del sistema de su campus."))

        opciones = QHBoxLayout()
        opciones.addWidget(self.recordar)
        opciones.addStretch()
        opciones.addWidget(olvido)

        boton = QPushButton("INGRESAR")
        boton.setObjectName("ingresar")
        boton.setCursor(Qt.CursorShape.PointingHandCursor)
        boton.setDefault(True)
        boton.clicked.connect(self.validar)
        self.clave.returnPressed.connect(self.validar)

        # Armado
        cuerpo = QVBoxLayout()
        cuerpo.addWidget(self.fila(ICONO_USUARIO_PEQ, self.usuario))
        cuerpo.addSpacing(18)
        cuerpo.addWidget(self.fila(ICONO_CANDADO, self.clave))
        cuerpo.addSpacing(18)
        cuerpo.addLayout(opciones)
        cuerpo.addSpacing(18)
        cuerpo.addWidget(boton)

        centro = QHBoxLayout()
        centro.addSpacing(80)
        centro.addLayout(cuerpo)
        centro.addSpacing(80)

        raiz = QVBoxLayout(self)
        raiz.addStretch(2)
        raiz.addWidget(icono)
        raiz.addWidget(titulo)
        raiz.addWidget(sub)
        raiz.addSpacing(30)
        raiz.addLayout(centro)
        raiz.addStretch(3)

        # Usuario recordado
        guardado = QSettings().value("sigtec/usuario", "")
        if guardado:
            self.usuario.setText(guardado)
            self.recordar.setChecked(True)
            self.clave.setFocus()

    def fila(self, icono_svg, campo):
        """Ícono a la izquierda + campo con línea abajo."""
        icono = QLabel()
        icono.setPixmap(svg(icono_svg, 18))
        caja = QHBoxLayout()
        caja.setContentsMargins(0, 0, 0, 0)
        caja.addWidget(icono)
        caja.addSpacing(14)
        caja.addWidget(campo)
        campo.setMinimumHeight(36)
        contenedor = QWidget()
        contenedor.setLayout(caja)
        return contenedor

    def alternar_clave(self):
        visible = self.clave.echoMode() == QLineEdit.EchoMode.Normal
        if visible:
            self.clave.setEchoMode(QLineEdit.EchoMode.Password)
            self.ver_clave.setIcon(QIcon(svg(ICONO_OJO, 20)))
            self.ver_clave.setToolTip("Mostrar contraseña")
        else:
            self.clave.setEchoMode(QLineEdit.EchoMode.Normal)
            self.ver_clave.setIcon(QIcon(svg(ICONO_OJO_TACHADO, 20)))
            self.ver_clave.setToolTip("Ocultar contraseña")

    def validar(self):
        if not self.usuario.text().strip() or not self.clave.text():
            QMessageBox.warning(self, "SIG-TEC", "Ingrese usuario y contraseña.")
            return
        usuario, clave = self.usuario.text().strip(), self.clave.text()

        if self.autenticar is not None:
            try:
                self.datos = self.autenticar(usuario, clave)
            except Exception as e:
                QMessageBox.critical(self, "SIG-TEC",
                                     f"No se pudo conectar al servidor central:\n{e}")
                return                      # la ventana sigue abierta
            if self.datos is None:
                QMessageBox.warning(self, "SIG-TEC", "Usuario o contraseña incorrectos.")
                self.clave.clear()
                self.clave.setFocus()
                return                      # la ventana sigue abierta

        QSettings().setValue("sigtec/usuario", usuario if self.recordar.isChecked() else "")
        self.accept()
