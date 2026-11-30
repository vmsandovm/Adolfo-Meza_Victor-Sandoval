# Validacion del QSYS en la tarjeta por UART. Uso: python qsys_test.py  o  python qsys_test.py manual
import sys
import time
import random
import datetime
import serial
import serial.tools.list_ports

PORT  = "COM3"      # puerto del adaptador USB-UART
BAUD  = 115200
M     = 16          # colas de entrada
N     = 8           # colas de salida y arbitros
DEPTH = 16          # datos por FIFO
LOG   = "qsys_log.txt"

ALEATORIAS = 200    # pruebas al azar al final de la lista
BITS_FRAME = 12     # start + 8 datos + paridad + 2 stop
ESPERA     = 0.5    # s que se espera un byte que falta antes de darlo por perdido
SILENCIO   = 0.1    # s sin recibir nada para dar por terminada la respuesta de la tarjeta

HABILITAR = (0xE0, 0xE1, 0xE2, 0xE4, 0xE8)
COMANDOS  = HABILITAR + (0x55, 0xEE) + tuple(range(0xF1, 0x100))


# Modelo de referencia: hace lo mismo que el QSYS, byte por byte
class ModeloQSYS:
    def __init__(self):
        self.ififo  = [[] for _ in range(M)]    # cada dato es (dst, byte)
        self.ofifo  = [[] for _ in range(N)]
        self.ptr    = [0] * N                   # apuntador de cada arbitro
        self.mask   = M - 1                     # colas de entrada habilitadas - 1
        self.enable = False                     # arbitros encendidos (0x55)
        self.estado = "IDLE"
        self.src    = 0
        self.dst    = 0
        self.faltan = 0
        self.cov    = set()                     # puntos de cobertura que toco esta prueba

    # Los arbitros mueven datos hasta que ya nadie pide
    def arbitrar(self):
        while self.enable:
            ganadores = []
            for j in range(N):
                ganador = -1
                for k in range(M):
                    idx = (self.ptr[j] + k) % M
                    if self.ififo[idx] and self.ififo[idx][0][0] == j:
                        ganador = idx
                        break
                ganadores.append(ganador)

            if all(g == -1 for g in ganadores):
                break

            self.muestrea_arbitros(ganadores)
            for j in range(N):
                g = ganadores[j]
                if g != -1:
                    dst, dato = self.ififo[g].pop(0)
                    if len(self.ofifo[j]) < DEPTH:      # con la oFIFO llena el dato se pierde
                        self.ofifo[j].append(dato)
                    self.ptr[j] = (g + 1) % M

    # Procesa un byte. Si fue un flush (0xEE) regresa lo que debe salir por Tx, si no regresa None
    def byte(self, b):
        self.muestrea_byte(b)
        salida = None
        if self.estado == "IDLE":
            if b == 0xE0:
                self.mask = M - 1
            elif b in (0xE1, 0xE2, 0xE4, 0xE8):
                self.mask = min((b & 0x0F) - 1, M - 1)
            elif b == 0x55:
                self.enable = True
            elif b == 0xEE:
                self.enable = False
                salida = []
                for j in range(N):                      # oFIFO 0 completa, luego la 1, ...
                    salida += self.ofifo[j]
                    self.ofifo[j] = []
            elif (b & 0xF0) == 0xF0 and (b & 0x0F) != 0:
                self.faltan = b & 0x0F
                self.estado = "SRC"
        elif self.estado == "SRC":
            self.src = b & self.mask                    # modulo con las colas habilitadas
            self.estado = "DST"
        elif self.estado == "DST":
            self.dst = b % N
            self.estado = "DATA"
        else:
            if len(self.ififo[self.src]) < DEPTH:       # con la iFIFO llena el dato se ignora
                self.ififo[self.src].append((self.dst, b))
            self.faltan -= 1
            if self.faltan == 0:
                self.estado = "IDLE"
        self.arbitrar()
        return salida

    # Cobertura de un byte: se anota con el estado que tiene el modelo antes de procesarlo
    def muestrea_byte(self, b):
        if self.estado == "IDLE":
            if b in COMANDOS:
                self.cov.add(("comando", b))
            else:
                self.cov.add(("comando", "otro byte"))
            if b == 0xEE:
                self.cov.add(("salidas con datos en el flush", sum(1 for cola in self.ofifo if cola)))
                for cola in self.ofifo:
                    for dato in cola:
                        self.cov.add(("dato", dato))
            return

        if b in COMANDOS:
            self.cov.add(("comando dentro de un mensaje", (self.estado, b)))
        if self.estado == "SRC":
            self.cov.add(("colas habilitadas", (self.mask, b & self.mask)))
            if b > M - 1:
                self.cov.add(("redireccion", "src mayor a M-1"))
        elif self.estado == "DST":
            if b > N - 1:
                self.cov.add(("redireccion", "dst mayor a N-1"))
        else:
            self.cov.add(("dato con arbitros encendidos", self.enable))
            if len(self.ififo[self.src]) == DEPTH:
                self.cov.add(("iFIFO llena", self.src))

    # Cobertura de un paso de arbitraje: se anota antes de mover los datos
    def muestrea_arbitros(self, ganadores):
        self.cov.add(("arbitros a la vez", N - ganadores.count(-1)))
        for j in range(N):
            g = ganadores[j]
            if g != -1:
                piden = sum(1 for cola in self.ififo if cola and cola[0][0] == j)
                self.cov.add(("colas pidiendo al mismo arbitro", piden))
                self.cov.add(("apuntador del arbitro", (j, self.ptr[j])))
                self.cov.add(("cola a salida", (g, j)))
                if g < self.ptr[j]:
                    self.cov.add(("arbitro da la vuelta", j))
                if len(self.ofifo[j]) == DEPTH:
                    self.cov.add(("oFIFO llena", j))


# Todo lo que se quiere ver pasar por la tarjeta, como los bins de un covergroup
def puntos_de_cobertura():
    p = {}
    p["comando"]                         = COMANDOS + ("otro byte",)
    p["comando dentro de un mensaje"]    = [(campo, c) for campo in ("SRC", "DST", "DATA") for c in COMANDOS]
    p["colas habilitadas"]               = [(min(k, M) - 1, i) for k in (1, 2, 4, 8, M) for i in range(min(k, M))]
    p["redireccion"]                     = ["src mayor a M-1", "dst mayor a N-1"]
    p["dato"]                            = range(256)
    p["dato con arbitros encendidos"]    = [False, True]
    p["iFIFO llena"]                     = range(M)
    p["oFIFO llena"]                     = range(N)
    p["cola a salida"]                   = [(i, j) for i in range(M) for j in range(N)]
    p["apuntador del arbitro"]           = [(j, a) for j in range(N) for a in range(M)]
    p["arbitro da la vuelta"]            = range(N)
    p["colas pidiendo al mismo arbitro"] = range(1, M + 1)
    p["arbitros a la vez"]               = range(1, N + 1)
    p["salidas con datos en el flush"]   = range(N + 1)
    return p


# Escribe cuantos puntos de cada grupo se tocaron y regresa el porcentaje total
def reporte_cobertura(cobertura, escribe):
    total = 0
    tocados = 0
    escribe("Cobertura funcional (solo cuenta lo que paso en pruebas con PASS)")
    for grupo, puntos in puntos_de_cobertura().items():
        puntos = list(dict.fromkeys(puntos))            # sin repetidos
        faltan = [p for p in puntos if (grupo, p) not in cobertura]
        escribe(f"   {grupo:<32}: {len(puntos) - len(faltan):3d}/{len(puntos)}")
        if len(faltan) > 0:
            escribe(f"      falta: {faltan[:10]}")
        total += len(puntos)
        tocados += len(puntos) - len(faltan)
    escribe(f"   {'TOTAL':<32}: {tocados:3d}/{total}")
    return 100 * tocados / total


def mensaje(src, dst, datos):
    return [0xF0 + len(datos), src, dst] + datos


# Cada prueba es (nombre, lista de bytes). Lo esperado lo calcula el modelo
def lista_de_pruebas():
    pruebas = []

    p = [0xE0]
    p += mensaje(0, 0, [0xA1, 0xA2, 0xA3])
    p += mensaje(1, 0, [0xB1, 0xB2, 0xB3])
    p += mensaje(2, 0, [0xC1, 0xC2, 0xC3])
    p += [0x55, 0xEE]
    pruebas.append(("round robin: 3 colas piden la misma salida", p))

    p = mensaje(1, 1, [0x11, 0x12]) + mensaje(0, 1, [0x21]) + [0xEE, 0x55, 0xEE]
    pruebas.append(("sin 0x55 no sale nada, con 0x55 si", p))

    p = [0x55] + mensaje(2, 6, [0x71, 0x72]) + mensaje(9, 1, [0x73]) + [0xEE]
    pruebas.append(("datos que llegan despues del 0x55", p))

    p = [0x55, 0xEE] + mensaje(0, 0, [0x33]) + [0xEE, 0x55, 0xEE]
    pruebas.append(("el 0xEE apaga los arbitros", p))

    p = [0xE1] + mensaje(5, 0, [0x51]) + mensaje(9, 0, [0x52]) + mensaje(2, 0, [0x53]) + [0x55, 0xEE]
    pruebas.append(("0xE1: todo cae en la cola 0", p))

    p = [0xE2] + mensaje(3, 0, [0x31, 0x32]) + mensaje(2, 0, [0x41]) + [0x55, 0xEE]
    pruebas.append(("0xE2: src % 2", p))

    p = [0xE4] + mensaje(6, 1, [0x61]) + mensaje(5, 1, [0x51]) + mensaje(4, 1, [0x41]) + [0x55, 0xEE]
    pruebas.append(("0xE4: src % 4", p))

    p = [0xE8] + mensaje(15, 2, [0xF1]) + mensaje(12, 2, [0xC1]) + mensaje(8, 2, [0x81]) + [0x55, 0xEE]
    pruebas.append(("0xE8: src % 8", p))

    p = [0xE1, 0xE0] + mensaje(15, 3, [0xF1]) + mensaje(8, 3, [0x81]) + [0x55, 0xEE]
    pruebas.append(("0xE0: regresan todas las colas", p))

    p = [0xE0] + mensaje(0x1F, 0, [0x1F]) + mensaje(0xF3, 0, [0xF3]) + mensaje(0x10, 0, [0x10]) + [0x55, 0xEE]
    pruebas.append(("src mayor a M-1 se redirige", p))

    p = mensaje(0, N, [0x08]) + mensaje(1, N + 3, [0x0B]) + mensaje(2, 0xFF, [0xFF]) + [0x55, 0xEE]
    pruebas.append(("dst mayor a N-1 se redirige", p))

    p = mensaje(3, 3, [0x55, 0xEE, 0xE1, 0xF2, 0x00]) + [0x55, 0xEE]
    pruebas.append(("0x55 y 0xEE dentro de un mensaje son datos", p))

    p = [0x00, 0x12, 0xF0, 0xE3, 0xAA] + mensaje(0, 0, [0x01]) + [0x55, 0xEE]
    pruebas.append(("bytes que no son comando se ignoran", p))

    p = mensaje(7, 7, list(range(0x10, 0x1F))) + mensaje(6, 7, [0x99]) + [0x55, 0xEE]
    pruebas.append(("mensaje de 15 bytes y de 1 byte", p))

    p = mensaje(4, 4, list(range(0x40, 0x4F))) + mensaje(4, 4, list(range(0x60, 0x6F))) + [0x55, 0xEE]
    pruebas.append(("iFIFO llena: lo que sobra se ignora", p))

    p = mensaje(0, 5, list(range(0x80, 0x8A))) + mensaje(1, 5, list(range(0x90, 0x9A))) + [0x55, 0xEE]
    pruebas.append(("oFIFO llena: lo que sobra se pierde", p))

    p = []
    for j in range(N):
        p += mensaje(j, j, [0x10 * j + 1, 0x10 * j + 2])
    p += [0x55, 0xEE]
    pruebas.append(("todas las salidas a la vez", p))

    p = []
    for i in range(M):
        p += mensaje(i, 0, [0xD0 + i])
    p += [0x55, 0xEE]
    pruebas.append(("todas las colas piden la misma salida", p))

    p = mensaje(0, 0, [0x0A]) + mensaje(1, 0, [0x1A]) + mensaje(2, 0, [0x2A]) + [0x55, 0xEE]
    p += mensaje(1, 0, [0x1B]) + mensaje(5, 0, [0x5B]) + [0x55, 0xEE]
    pruebas.append(("el arbitro recuerda de quien es el turno", p))

    p = mensaje(0, 0, [0xA0]) + mensaje(0, 1, [0xB0]) + mensaje(0, 0, [0xA1]) + [0x55, 0xEE]
    pruebas.append(("una cola con datos para 2 salidas", p))

    # --- barridos: recorren todos los casos para completar la cobertura ---

    p = []
    for c in COMANDOS:
        p += mensaje(c, c, [c])
    p += [0x55, 0xEE]
    pruebas.append(("cada comando usado como src, dst y dato", p))

    for largos in (range(1, 9), range(9, 16)):
        p = []
        for n in largos:
            p += mensaje(n, n, [0x10 * n + k for k in range(n)])
        p += [0x55, 0xEE]
        pruebas.append((f"mensajes de {largos[0]} a {largos[-1]} bytes", p))

    p = []
    for c in HABILITAR:
        p += [c]
        for s in range(M):
            p += mensaje(s, 0, [s])
        p += [0x55, 0xEE]
    pruebas.append(("cada comando de habilitacion con todos los src", p))

    p = [0xEE]
    for k in range(1, N + 1):
        for j in range(k):
            p += mensaje(j, j, [0x10 * k + j])
        p += [0x55, 0xEE]
    pruebas.append(("flush con 0, 1, 2, ... N salidas con datos", p))

    # la segunda vez el apuntador ya paso la cola 0: el arbitro tiene que dar la vuelta
    p = []
    for vuelta in range(2):
        for j in range(N):
            p += mensaje(0, j, [0x10 * vuelta + j])
        p += [0x55, 0xEE]
    pruebas.append(("cada arbitro da la vuelta", p))

    valores = list(range(256))
    while len(valores) > 0:
        nombre = f"todos los valores de dato, desde 0x{valores[0]:02X}"
        p = []
        for j in range(N):
            bloque = valores[:DEPTH]
            valores = valores[DEPTH:]
            for k in range(0, len(bloque), 15):
                p += mensaje(j, j, bloque[k:k + 15])
        p += [0x55, 0xEE]
        pruebas.append((nombre, p))

    p = []
    for i in range(M):
        for j in range(N):
            p += mensaje(i, j, [i * N + j])
    p += [0x55, 0xEE]
    pruebas.append(("cada cola manda a cada salida", p))

    p = []
    for i in range(M):
        datos = [(0x10 * i + k) % 256 for k in range(DEPTH + 1)]
        for k in range(0, DEPTH + 1, 15):
            p += mensaje(i, i, datos[k:k + 15])
    p += [0x55, 0xEE]
    pruebas.append(("cada iFIFO llena", p))

    # con los arbitros encendidos la iFIFO no se llena y el dato de sobra se pierde en la oFIFO
    p = [0x55]
    for j in range(N):
        datos = [(0x10 * j + k) % 256 for k in range(DEPTH + 1)]
        for k in range(0, DEPTH + 1, 15):
            p += mensaje(j, j, datos[k:k + 15])
    p += [0xEE]
    pruebas.append(("cada oFIFO llena", p))

    # mensajes al azar (misma semilla siempre, para poder repetir la corrida)
    random.seed(3)
    for i in range(ALEATORIAS):
        p = [random.choice([0xE0, 0xE0, 0xE1, 0xE2, 0xE4, 0xE8])]
        for _ in range(random.randint(2, 8)):
            datos = [random.randint(0, 255) for _ in range(random.randint(1, 15))]
            p += mensaje(random.randint(0, 255), random.randint(0, 255), datos)
            azar = random.randint(0, 7)
            if azar == 0:
                p += [0x55]
            elif azar == 1:
                p += [0xEE]
        p += [0x55, 0xEE]
        pruebas.append((f"aleatoria {i}", p))

    return pruebas


def texto_hex(datos):
    return " ".join(f"{b:02X}" for b in datos)


def abrir_puerto():
    try:
        return serial.Serial(PORT, BAUD, bytesize=8, parity=serial.PARITY_ODD,
                             stopbits=serial.STOPBITS_TWO)
    except serial.SerialException:
        print(f"No se pudo abrir {PORT}. Puertos disponibles:")
        for p in serial.tools.list_ports.comports():
            print(f"   {p.device}: {p.description}")
        sys.exit(1)


def enviar(ser, datos):
    ser.write(bytes(datos))
    ser.flush()
    # el adaptador USB regresa antes de que los bytes salgan: se espera lo que tardan en la linea
    time.sleep(len(datos) * BITS_FRAME / BAUD)


# Lee hasta juntar los bytes esperados y luego revisa que la tarjeta se quede callada
def recibir(ser, esperados):
    datos = []
    while len(datos) < esperados + N * DEPTH:       # tope por si la linea tiene ruido
        faltan = esperados - len(datos)
        if faltan > 0:
            ser.timeout = ESPERA
        else:
            ser.timeout = SILENCIO
        nuevos = ser.read(max(faltan, 1))
        if len(nuevos) == 0:
            break
        datos += list(nuevos)
    return datos


# Deja la tarjeta igual que despues del reset, sin tener que presionar KEY0
def sincronizar(ser):
    recibir(ser, 0)                                 # tira lo que haya quedado de antes
    # 17 bytes que no son comando: si el decoder se quedo a medio mensaje, con esto lo termina
    # 0x55 vacia las colas de entrada y 0xEE las de salida
    enviar(ser, [0x00] * 17 + [0x55, 0xEE])
    recibir(ser, 0)
    # un dato de la cola M-1 a cada salida: cada arbitro deja su apuntador en 0
    comandos = [0xE0, 0x55]
    for j in range(N):
        comandos += mensaje(M - 1, j, [0xC0 + j])
    enviar(ser, comandos + [0xEE])
    return recibir(ser, N) == [0xC0 + j for j in range(N)]


# Manda los comandos y regresa (esperado, recibido)
def ejecutar(ser, modelo, comandos):
    esperado = []
    recibido = []
    tramo = []
    for b in comandos:
        tramo.append(b)
        salida = modelo.byte(b)
        # la UART de la tarjeta no recibe mientras transmite: tras cada flush se espera la respuesta
        if salida is not None:
            enviar(ser, tramo)
            tramo = []
            esperado += salida
            recibido += recibir(ser, len(salida))
    if len(tramo) > 0:
        enviar(ser, tramo)
    return esperado, recibido


def main():
    passed = 0
    failed = 0
    cobertura = set()

    with abrir_puerto() as ser, open(LOG, "w") as log:

        def escribe(linea):
            print(linea)
            log.write(linea + "\n")

        escribe("QSYS: prueba por UART con verificacion automatica")
        escribe(f"Fecha: {datetime.datetime.now():%Y-%m-%d %H:%M:%S}")
        escribe(f"Puerto: {PORT}, {BAUD} baud, 8 datos, paridad impar, 2 stop")
        escribe(f"Parametros: M={M}, N={N}, DEPTH={DEPTH}")
        escribe("")

        for nombre, comandos in lista_de_pruebas():
            if not sincronizar(ser):
                failed += 1
                escribe(f"FAIL: {nombre} (la tarjeta no contesto la sincronizacion)")
                continue

            modelo = ModeloQSYS()
            esperado, recibido = ejecutar(ser, modelo, comandos)

            if recibido == esperado:
                passed += 1
                cobertura |= modelo.cov
                escribe(f"PASS: {nombre} ({len(recibido)} bytes)")
            else:
                failed += 1
                escribe(f"FAIL: {nombre}")
            escribe(f"   enviado:  {texto_hex(comandos)}")
            escribe(f"   esperado: {texto_hex(esperado)}")
            escribe(f"   recibido: {texto_hex(recibido)}")

        escribe("")
        porcentaje = reporte_cobertura(cobertura, escribe)
        escribe("")
        escribe("======================================")
        escribe(f" Total    : {passed + failed}")
        escribe(f" Passed   : {passed}")
        escribe(f" Failed   : {failed}")
        escribe(f" Coverage : {porcentaje:.1f} %")
        escribe("======================================")
        escribe(" RESULT: ALL TESTS PASSED" if failed == 0 else " RESULT: TEST FAILED")


# Modo manual: se escriben los bytes en hex y se compara lo que contesta la tarjeta con el modelo
def manual():
    with abrir_puerto() as ser:
        if not sincronizar(ser):
            print("La tarjeta no contesto la sincronizacion")
            return
        modelo = ModeloQSYS()
        print("Bytes en hex separados por espacio (ejemplo: F2 00 01 AA BB 55 EE). Enter vacio para salir")
        while True:
            linea = input("qsys> ").strip()
            if linea == "":
                break
            try:
                comandos = [int(x, 16) & 0xFF for x in linea.split()]
            except ValueError:
                print("   solo bytes en hex")
                continue
            esperado, recibido = ejecutar(ser, modelo, comandos)
            print(f"   esperado: {texto_hex(esperado)}")
            print(f"   recibido: {texto_hex(recibido)}")
            if recibido == esperado:
                print("   PASS")
            else:
                print("   FAIL, se vuelve a sincronizar la tarjeta")
                sincronizar(ser)
                modelo = ModeloQSYS()


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "manual":
        manual()
    else:
        main()
