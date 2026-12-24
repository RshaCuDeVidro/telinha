#!/usr/bin/env python3
"""Proxy da sala (TCP e UDP na mesma porta, só local) que engole o UDP do servidor
pro cliente por um tempo: SIGUSR1 = some por MS milissegundos.
Uso: udpproxy.py PORTA PORTA_DO_SERVIDOR MS"""
import select
import signal
import socket
import sys
import threading
import time

porta, destino, ms = (int(x) for x in sys.argv[1:4])
some_ate = 0.0


def apagao(*_):
    global some_ate
    some_ate = time.monotonic() + ms / 1000
    print(f"apagão de {ms} ms", flush=True)


signal.signal(signal.SIGUSR1, apagao)


def copia(a, b):
    try:
        while d := a.recv(65536):
            b.sendall(d)
    except OSError:
        pass
    for x in (a, b):
        try:
            x.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass


def tcp():
    l = socket.create_server(("127.0.0.1", porta))
    while True:
        c, _ = l.accept()
        s = socket.create_connection(("127.0.0.1", destino))
        for x in (c, s):
            x.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        threading.Thread(target=copia, args=(c, s), daemon=True).start()
        threading.Thread(target=copia, args=(s, c), daemon=True).start()


threading.Thread(target=tcp, daemon=True).start()
frente = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
frente.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
frente.bind(("127.0.0.1", porta))
idas = {}  # endereço do cliente -> socket pro servidor
voltas = {}
while True:
    for s in select.select([frente, *voltas], [], [], 0.5)[0]:
        try:
            if s is frente:
                d, de = s.recvfrom(4096)
                if de not in idas:
                    u = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
                    u.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 4 << 20)
                    u.connect(("127.0.0.1", destino))
                    idas[de] = u
                    voltas[u] = de
                idas[de].send(d)
            else:
                d = s.recv(4096)
                if time.monotonic() >= some_ate:
                    frente.sendto(d, voltas[s])
        except OSError:
            pass
