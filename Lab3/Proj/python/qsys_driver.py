# Driver del QSYS por UART, al estilo del driver del Lab 2. Uso: python -i qsys_driver.py
# Cada comando manda sus bytes, explica lo que hizo la tarjeta segun el modelo y en el flush compara.
import qsys_test
from qsys_test import ModeloQSYS, M, N, DEPTH, ALEATORIAS, abrir_puerto, sincronizar, ejecutar, mensaje, texto_hex


# El modelo de qsys_test, pero anotando lo que pasa para poder explicarlo
class Modelo(ModeloQSYS):
    def __init__(self):
        super().__init__()
        self.limpia()

    def limpia(self):
        self.movidos   = []     # (iFIFO, oFIFO, dato) en el orden en que los movieron los arbitros
        self.perdidos  = []     # (iFIFO, oFIFO, dato) que no cupieron en la oFIFO
        self.ignorados = []     # (iFIFO, dato) que no cupieron en la iFIFO
        self.flushes   = []     # contenido de las oFIFO justo antes de cada 0xEE

    def muestrea_byte(self, b):
        if self.estado == "IDLE" and b == 0xEE:
            self.flushes.append([list(cola) for cola in self.ofifo])
        elif self.estado == "DATA" and len(self.ififo[self.src]) == DEPTH:
            self.ignorados.append((self.src, b))
        super().muestrea_byte(b)

    def muestrea_arbitros(self, ganadores):
        for j, g in enumerate(ganadores):
            if g != -1:
                dato = self.ififo[g][0][1]
                if len(self.ofifo[j]) < DEPTH:
                    self.movidos.append((g, j, dato))
                else:
                    self.perdidos.append((g, j, dato))
        super().muestrea_arbitros(ganadores)


class QSYS:
    def __init__(self):
        self.ser = abrir_puerto()
        self.reset()
        self.ayuda()

    def ayuda(self):
        print(f"QSYS con M={M} iFIFO, N={N} oFIFO y DEPTH={DEPTH}. Comandos:")
        print(f"   q.habilitar(n)              E0+n: solo quedan n iFIFO (n = 1, 2, 4, 8 o {M} = todas)")
        print("   q.mensaje(src, dst, datos)  F0+n src dst datos: de 1 a 15 datos a la iFIFO src para la oFIFO dst")
        print("   q.arbitrar()                55: los arbitros pasan los datos de las iFIFO a las oFIFO")
        print("   q.flush()                   EE: la tarjeta manda las oFIFO y se compara con el modelo")
        print("   q.estado()                  contenido de las colas segun el modelo (no manda nada)")
        print("   q.reset()                   deja la tarjeta como recien reseteada")
        print(f"   q.auto(n)                   pruebas de qsys_test.py con cobertura y n aleatorias ({ALEATORIAS} si no pones n)")
        print("Ejemplo: q.mensaje(2, 5, [0xAA, 0xBB]); q.arbitrar(); q.flush()")

    def reset(self):
        self.modelo = Modelo()
        if sincronizar(self.ser):
            print("Tarjeta sincronizada: colas vacias, todas las iFIFO habilitadas y arbitros apagados")
        else:
            print("La tarjeta no contesto: revisa que este programada, el cableado y el puerto")

    def habilitar(self, n=M):
        if n in (1, 2, 4, 8):
            b = 0xE0 + n
        elif n == M or n == 0:
            b = 0xE0
        else:
            print(f"   n debe ser 1, 2, 4, 8 o {M}")
            return
        self._manda([b])
        k = self.modelo.mask + 1
        if k == 1:
            print("   Solo la iFIFO 0: todos los mensajes caen ahi")
        else:
            print(f"   iFIFO 0 a {k - 1} habilitadas: el src se toma modulo {k}")

    def mensaje(self, src, dst, datos):
        if isinstance(datos, int):
            datos = [datos]
        datos = list(datos)
        if not 1 <= len(datos) <= 15:
            print("   el mensaje lleva de 1 a 15 datos")
            return
        if any(not 0 <= x <= 255 for x in [src, dst] + datos):
            print("   src, dst y datos van de 0 a 255")
            return
        m = self.modelo
        cola = src & m.mask
        salida = dst % N
        texto = f"   {len(datos)} dato(s) a la iFIFO {cola} con destino oFIFO {salida}"
        if cola != src:
            texto += f"  (src {src} -> {cola})"
        if salida != dst:
            texto += f"  (dst {dst} -> {salida})"
        self._manda(mensaje(src, dst, datos), texto)
        print(f"   iFIFO {cola}: {len(m.ififo[cola])}/{DEPTH}   oFIFO {salida}: {len(m.ofifo[salida])}/{DEPTH}")

    def arbitrar(self):
        self._manda([0x55], "   Arbitros encendidos hasta el siguiente flush")
        if not self.modelo.movidos and not self.modelo.perdidos:
            print("   No habia datos en las iFIFO: lo que llegue despues se mueve en cuanto entra")

    def flush(self):
        self._manda([0xEE], f"   La tarjeta manda la oFIFO 0, luego la 1, ... hasta la {N - 1} y apaga los arbitros")

    def estado(self):
        m = self.modelo
        print("Segun el modelo (la tarjeta no deja leer sus colas, solo las manda en el flush):")
        print(f"   iFIFO habilitadas: 0 a {m.mask}   arbitros: {'encendidos' if m.enable else 'apagados'}")
        vacias = True
        for i, cola in enumerate(m.ififo):
            if cola:
                if vacias:
                    print("   (en las iFIFO cada dato va como dato>oFIFO destino)")
                vacias = False
                datos = " ".join(f"{dato:02X}>{dst}" for dst, dato in cola)
                print(f"   iFIFO {i:2d} ({len(cola):2d}/{DEPTH}): {datos}")
        for j, cola in enumerate(m.ofifo):
            if cola:
                vacias = False
                print(f"   oFIFO {j:2d} ({len(cola):2d}/{DEPTH}): {texto_hex(cola)}")
        if vacias:
            print("   todas las colas vacias")
        print(f"   turno de cada arbitro (iFIFO con prioridad): {m.ptr}")

    def auto(self, aleatorias=ALEATORIAS):
        if not isinstance(aleatorias, int) or aleatorias < 0:
            print("   aleatorias es un entero desde 0")
            return
        qsys_test.ALEATORIAS = aleatorias
        self.ser.close()
        try:
            qsys_test.main()
        finally:
            self.ser.open()
            self.reset()

    def _manda(self, comandos, texto=None):
        m = self.modelo
        m.limpia()
        print(f"TX: {texto_hex(comandos)}")
        if texto is not None:
            print(texto)
        esperado, recibido = ejecutar(self.ser, m, comandos)

        ignorados = {}
        for i, dato in m.ignorados:
            ignorados.setdefault(i, []).append(dato)
        for i, datos in ignorados.items():
            print(f"   iFIFO {i} llena, datos ignorados: {texto_hex(datos)}")

        if m.movidos:
            print("   Movidos por los arbitros, en orden (entre parentesis la iFIFO de donde salio):")
            por_salida = {}
            for i, j, dato in m.movidos:
                por_salida.setdefault(j, []).append(f"{dato:02X}({i})")
            for j in sorted(por_salida):
                print(f"      oFIFO {j} <- {' '.join(por_salida[j])}")
        perdidos = {}
        for i, j, dato in m.perdidos:
            perdidos.setdefault(j, []).append(dato)
        for j, datos in perdidos.items():
            print(f"   oFIFO {j} llena, datos perdidos: {texto_hex(datos)}")

        if m.flushes:
            self._compara(m.flushes[0], esperado, recibido)

    # Separa lo recibido por oFIFO usando lo que el modelo tenia en cada una
    def _compara(self, grupos, esperado, recibido):
        k = 0
        if not any(grupos):
            print("   Todas las oFIFO estaban vacias: la tarjeta no debe mandar nada")
        for j, cola in enumerate(grupos):
            if cola:
                llego = recibido[k:k + len(cola)]
                k += len(cola)
                if llego == cola:
                    print(f"   oFIFO {j}: {texto_hex(cola):<{3 * DEPTH}} OK")
                else:
                    print(f"   oFIFO {j}: {texto_hex(cola):<{3 * DEPTH}} FALLA, llego: {texto_hex(llego)}")
        if len(recibido) > k:
            print(f"   La tarjeta mando de mas: {texto_hex(recibido[k:])}")

        if recibido == esperado:
            print(f"PASS: {len(recibido)} byte(s) recibidos, igual que el modelo")
        else:
            print("FAIL: lo que mando la tarjeta no es igual al modelo")
            print(f"   esperado: {texto_hex(esperado)}")
            print(f"   recibido: {texto_hex(recibido)}")
            self.reset()


if __name__ == "__main__":
    q = QSYS()
