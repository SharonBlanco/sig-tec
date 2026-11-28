def classFactory(iface):
    from .sigtec import SigTec
    return SigTec(iface)
