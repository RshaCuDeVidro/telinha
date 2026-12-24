#!/usr/bin/env python3
"""Testes de interface do telinha (ver telinha_qa.py).

    python3 tools/qa/run_qa.py            roda todos
    python3 tools/qa/run_qa.py volume     só os que têm "volume" no nome
    python3 tools/qa/run_qa.py -l         lista

Antes: zig build -Dnative-only=true (usa zig-out/bin/telinha).
"""
import hashlib
import json
import os
import random
import re
import shutil
import signal
import subprocess
import sys
import threading
import time
import traceback
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

sys.path.insert(0, os.path.dirname(__file__))
from telinha_qa import APP, EXE, ROOT, App, QAError, Session, log  # noqa: E402

TESTS = []


def test(fn):
    TESTS.append(fn)
    return fn


SERVER = os.environ.get("QA_SERVER") or os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "zig-out", "bin", "telinha-server-x86_64")


def invite_addrs(clip, pw):
    """Os endereços de um convite telinha://end1,end2[/canal][!impressão]#senha (None se não bater)."""
    m = re.fullmatch(r"telinha://([^/!#]+)(/[^!#]+)?(![a-z2-7]{24})?#" + re.escape(pw), clip)
    return m.group(1).split(",") if m else None


def port():
    return random.randint(42000, 46000)


def host_path(app, label):
    """Clica num dos caminhos de "Chamando a galera de fora" (atrás de "Escolher o caminho"; rola o palco até eles)."""
    if app.find(contains=label, need=False, timeout=0.6) is None:
        achar_rolando(app, label="##hostadv")
        app.click("##hostadv")
        time.sleep(0.3)
    achar_rolando(app, contains=label)
    app.click(contains=label)


def expect(cond, msg):
    if not cond:
        raise QAError(msg)


def center(r):
    return ((r[0] + r[2]) / 2, (r[1] + r[3]) / 2)


# ---------------------------------------------------------------------------


@test
def volume_da_transmissao():
    """Controles por cima da transmissão: volume, mudo, destacar e parar de assistir."""
    with Session("volume", audio=True) as s:
        s.play_tone()
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir"])
        bruno = s.app("bruno", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bruno.member_id("Ana")
        bruno.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a tela da Ana")
        bruno.wait(lambda st: any(v["stream"] == aid and v["audio"] for v in st["views"]), 20, "ouvir o áudio da Ana")
        tile = bruno.tile(aid)
        mid = center(tile)
        # volume: arrasta o slider até ~50%
        bruno.drag("##vol", 0.5, 0.25, within=tile, hover_first=mid)
        st = bruno.wait(lambda st: abs(next(v for v in st["views"] if v["stream"] == aid)["volume"] - 0.5) < 0.12, 3, "volume em ~50%")
        log(f"volume depois de arrastar: {next(v for v in st['views'] if v['stream'] == aid)['volume']}")
        # mudo e de volta
        bruno.click("##mute", within=tile, hover_first=mid)
        bruno.wait(lambda st: next(v for v in st["views"] if v["stream"] == aid)["muted"], 3, "mudo ligado")
        bruno.click("##mute", within=tile, hover_first=mid)
        bruno.wait(lambda st: not next(v for v in st["views"] if v["stream"] == aid)["muted"], 3, "mudo desligado")
        # destacar e voltar pra grade
        bruno.click("##focus", within=tile, hover_first=mid)
        bruno.wait(lambda st: st["focused"] == aid, 3, "transmissão em destaque")
        tile = bruno.tile(aid)
        bruno.click("##focus", within=tile, hover_first=center(tile))
        bruno.wait(lambda st: st["focused"] is None, 3, "voltar pra grade")
        # parar de assistir
        tile = bruno.tile(aid)
        bruno.click("##close", within=tile, hover_first=center(tile))
        bruno.wait(lambda st: not st["views"], 3, "parar de assistir")


@test
def destaque_e_diagnostico():
    """Duas telas, uma em destaque: esconder e mostrar as miniaturas de baixo; clicar na bolinha de saúde abre o diagnóstico."""
    with Session("destaque") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        bruno = s.app("bruno", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir", "--transmitir", "--software"])
        aid = bruno.member_id("Ana")
        bruno.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a tela da Ana")
        bruno.wait(lambda st: len(st["tiles"]) >= 2, 20, "a própria tela do Bruno no palco")
        if bruno.state()["hide_strip"]:
            bruno.click("##strip_show")
        tile = bruno.tile(aid)
        bruno.click("##focus", within=tile, hover_first=center(tile))
        bruno.wait(lambda st: st["focused"] == aid and len(st["tiles"]) >= 2, 3, "destaque com a miniatura embaixo")
        bruno.click("##strip_hide")
        bruno.wait(lambda st: st["hide_strip"] and len(st["tiles"]) == 1, 3, "esconder as miniaturas")
        bruno.screenshot(os.path.join(s.base, "sem_miniaturas.png"))
        bruno.click("##strip_show")
        bruno.wait(lambda st: not st["hide_strip"] and len(st["tiles"]) >= 2, 3, "mostrar as miniaturas de novo")
        # diagnóstico pela bolinha de saúde no nome
        tile = bruno.tile(aid)
        bruno.click("##diag", within=tile, hover_first=center(tile))
        bruno.wait(lambda st: st["diag"] == aid, 3, "abrir o diagnóstico")
        time.sleep(2.5)  # o primeiro resumo dos tempos sai em 2 s
        bruno.screenshot(os.path.join(s.base, "diagnostico.png"))
        bruno.click("##diagclose")
        bruno.wait(lambda st: st["diag"] is None, 3, "fechar o diagnóstico")
        ana.stop()


@test
def tela_cheia():
    """Botão de tela cheia no quadro (separado do destacar); com o mouse parado os controles e a seta somem, mexer traz de volta; Esc sai."""
    with Session("telacheia") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        bruno = s.app("bruno", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bruno.member_id("Ana")
        bruno.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a tela da Ana")
        tile = bruno.tile(aid)
        bruno.click("##fullscreen", within=tile, hover_first=center(tile))
        bruno.wait(lambda st: st["fullscreen"] and st["theater"] and st["focused"] == aid, 3, "entrar em tela cheia")
        bruno.wait(lambda st: st["controls_hidden"], 5, "esconder os controles com o mouse parado")
        tile = bruno.tile(aid)
        bruno.move(*center(tile))
        bruno.move(center(tile)[0] + 20, center(tile)[1] + 10)
        bruno.wait(lambda st: not st["controls_hidden"], 3, "mostrar de novo ao mexer o mouse")
        bruno.key("Escape")
        bruno.wait(lambda st: not st["fullscreen"] and not st["theater"], 3, "sair com Esc")


@test
def fechar_sala():
    """Dono fecha a sala (com confirmação): quem estava fica sabendo e não fica tentando reconectar."""
    with Session("fechar") as s:
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}"])
        conv.wait(lambda st: st["status"] == "connected", 10, "o convidado entrar")
        dono.wait(lambda st: len(st["members"]) == 2, 10, "o dono ver o convidado")
        dono.click("##leave")
        dono.wait(lambda st: st["leave_confirm"], 3, "a confirmação de fechar a sala")
        dono.click("Fechar a sala", window="Fechar a sala")
        dono.wait(lambda st: st["screen"] == "home", 5, "o dono voltar pro início")
        st = conv.wait(lambda st: st["final"] and st["status"] == "failed", 5, "o convidado saber que a sala fechou")
        expect(st["deny"] == 3 and "fechou a sala" in st["error"], f"motivo errado: {st['deny']} {st['error']!r}")
        time.sleep(3)
        st = conv.state()
        expect(st["reconnect"]["attempt"] == 0, f"tentou reconectar numa sala fechada: {st['reconnect']}")
        conv.click("Voltar ao início")
        conv.wait(lambda st: st["screen"] == "home", 3, "voltar pro início")


@test
def link_publico():
    """Link público (túnel de mentira local): o convidado entra por ele, aparece como 'link público', e 'Desligar' tira ele da sala."""
    import subprocess
    with Session("link") as s:
        p, ctl = port(), port()
        s.spawn("mockbore", [sys.executable, os.path.join(os.path.dirname(__file__), "mockbore.py"), str(ctl)], dict(os.environ))
        time.sleep(0.5)
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p), "--senha", "segredo1"], config={"tunnel_host": f"127.0.0.1:{ctl}"})
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        host_path(dono, "Criar link público")
        st = dono.wait(lambda st: st["tunnel"] and st["tunnel"]["state"] == "ready", 10, "o link público ficar pronto")
        pub = int(st["tunnel"]["addr"].rsplit(":", 1)[1])
        expect(pub != p, "o link público tem que ser outra porta")
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{pub}", "--senha", "segredo1"])
        st = conv.wait(lambda st: st["status"] == "connected", 10, "o convidado entrar pelo link")
        expect(st["route"] == 5, f"o convidado deveria estar 'via link público', está na rota {st['route']}")
        cid = st["my_id"]
        dono.wait(lambda st: any(m["id"] == cid and m["route"] == 5 for m in st["members"]), 5, "o dono ver o convidado vindo pelo link")
        dono.click(contains="Desligar")
        st = conv.wait(lambda st: st["final"], 6, "o convidado sair quando o link é desligado")
        expect(st["deny"] == 4, f"motivo errado: {st['deny']} {st['error']!r}")
        dono.wait(lambda st: len(st["members"]) == 1 and st["tunnel"] is None, 5, "o dono ficar sozinho e sem link")


@test
def admin_menu():
    """Menu de admin (clique direito): silenciar, liberar, dar admin, trancar a sala, expulsar, banir e desbanir."""
    with Session("admin") as s:
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}"])
        cid = conv.wait(lambda st: st["status"] == "connected", 10, "o convidado entrar")["my_id"]

        def menu(item, who=cid):
            dono.click_rect(dono.member_row(who), button=3)
            dono.click(contains=item)

        menu("Silenciar o microfone")
        conv.wait(lambda st: st["admin_muted"], 5, "o convidado ser silenciado")
        dono.wait(lambda st: any(m["id"] == cid and m["muted"] for m in st["members"]), 5, "o dono ver o convidado silenciado")
        menu("Liberar o microfone")
        conv.wait(lambda st: not st["admin_muted"], 5, "o microfone ser liberado")
        menu("Dar admin")
        conv.wait(lambda st: st["admin"], 5, "o convidado virar admin")
        menu("Tirar o admin")
        conv.wait(lambda st: not st["admin"], 5, "o convidado perder o admin")
        # tranca a sala (menu da sala): ninguém novo entra
        menu_sala(dono, "###lockroom")
        dono.wait(lambda st: st["locked"], 5, "a sala trancar")
        outro = s.app("outro", 93, ["--nome", "Outro", "--entrar", f"127.0.0.1:{p}"])
        outro.wait(lambda st: st["screen"] == "home" and "trancada" in st["home_error"], 10, "a entrada ser recusada")
        menu_sala(dono, "###lockroom")
        dono.wait(lambda st: not st["locked"], 5, "a sala destrancar")
        menu("Expulsar da sala")
        st = conv.wait(lambda st: st["final"], 5, "o convidado ser expulso")
        expect(st["deny"] == 1, f"motivo errado: {st['deny']}")
        # banir: não volta pela chave do app; o dono vê quem está banido e desbane
        key = {"client_key": "5eed0000abcd1"}
        vis = s.app("vis", 94, ["--nome", "Visita", "--entrar", f"127.0.0.1:{p}"], config=key)
        vid = vis.wait(lambda st: st["status"] == "connected", 10, "a visita entrar")["my_id"]
        dono.wait(lambda st: any(m["id"] == vid for m in st["members"]), 5, "o dono ver a visita")
        expect(not tem_no_menu_sala(dono, "###bans"), "banidos no menu sem ninguém banido")
        menu("Banir", vid)
        st = vis.wait(lambda st: st["final"], 5, "a visita ser banida")
        expect(st["deny"] == 2, f"motivo errado: {st['deny']}")
        de_novo = s.app("vis2", 95, ["--nome", "Outro Nome", "--entrar", f"127.0.0.1:{p}"], config=key)
        de_novo.wait(lambda st: st["screen"] == "home" and "banido" in st["home_error"], 10, "a visita não voltar com outro nome")
        menu_sala(dono, "###bans")
        dono.click("Desbanir")
        dono.wait(lambda st: any("desbaniu Visita" in c["text"] for c in st["chat"]), 5, "o aviso de desbanido")
        volta = s.app("vis3", 96, ["--nome", "Visita", "--entrar", f"127.0.0.1:{p}"], config=key)
        volta.wait(lambda st: st["status"] == "connected", 10, "a visita voltar depois de desbanida")


@test
def camera():
    """Câmera (de teste, no PipeWire isolado): liga, aparece pra sala, quem assiste vê."""
    import subprocess
    with Session("camera", audio=True) as s:
        s.fake_camera()
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        did = dono.state()["my_id"]
        dono.click("##camera")
        st = dono.wait(lambda st: st["camera"] and st["camera"]["state"] == "live", 15, "a câmera ficar ao vivo")
        log(f"câmera: {st['camera']}")
        cam = did | 0x80000000
        conv.wait(lambda st: any(m["id"] == did and m["camera"] for m in st["members"]), 10, "a sala ver a câmera ligada")
        conv.wait(lambda st: any(v["stream"] == cam and v["shown"] for v in st["views"]), 15, "o convidado ver a câmera")
        # configurações: a câmera aparece na lista; trocar a resolução com ela ligada reinicia
        dono.click("##gear")
        dono.wait(lambda st: st["cfg"]["cameras"] >= 1, 5, "a lista de câmeras ter a de teste")
        dono.click("##cfg-camera")
        dono.click("##camdev")
        dono.click(contains="Camera de teste", window="##Combo")
        dono.wait(lambda st: st["cfg"]["camera_device"] != "", 5, "escolher a câmera de teste")
        dono.click("##camres")
        dono.click("480p", window="##Combo")
        st = dono.wait(lambda st: st["cfg"]["camera_res"] == 0 and st["camera"] and st["camera"]["state"] == "live" and 0 < st["camera"]["h"] <= 480, 15, "a câmera voltar em 480p")
        log(f"câmera em 480p: {st['camera']}")
        conv.wait(lambda st: any(m["id"] == did and m["camera"] and m.get("cam_h", 480) <= 480 for m in st["members"]), 10, "a sala ver a câmera de novo")
        conv.wait(lambda st: any(v["stream"] == cam and v["shown"] for v in st["views"]), 15, "o convidado continuar vendo a câmera")
        dono.key("Escape")
        dono.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        dono.click("##camera")
        dono.wait(lambda st: st["camera"] is None, 5, "a câmera desligar")
        conv.wait(lambda st: not any(v["stream"] == cam for v in st["views"]), 10, "o quadro da câmera sumir pro convidado")


@test
def tela_inicial():
    """Tela inicial: abas, campos, opções avançadas, erros de endereço/porta, criar sala."""
    with Session("inicio") as s:
        a = s.app("a", 91, [])
        a.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        a.fill("##name", "Testador")
        a.wait(lambda st: st["cfg"]["name"] == "Testador", 3, "o nome mudar")
        # entrar sem endereço / com endereço sem porta / porta fechada
        a.fill("##addr", "")
        a.click("Entrar##go")
        a.wait(lambda st: "porta" in st["home_error"], 3, "pedir o endereço com a porta")
        a.fill("##addr", "127.0.0.1:1")
        a.click("Entrar##go")
        a.wait(lambda st: st["screen"] == "home" and "recusada" in st["home_error"], 10, "conexão recusada")
        # convite colado no campo de endereço: separa senha
        a.fill("##addr", "telinha://127.0.0.1:1#segredo")
        a.click("Entrar##go")
        a.wait(lambda st: st["cfg"]["join_pass"] == "segredo" and st["cfg"]["join_addr"] == "127.0.0.1:1", 10, "o convite virar endereço + senha")
        # opções avançadas
        a.click("##adv")
        a.wait(lambda st: st["show_advanced"], 3, "abrir as opções avançadas")
        a.find("##tok")
        a.click("##adv")
        a.wait(lambda st: not st["show_advanced"], 3, "fechar as opções avançadas")
        # aba criar sala
        a.click("Criar sala")
        a.wait(lambda st: st["home_tab"] == 1, 3, "a aba criar sala")
        a.fill("##room", "Sala QA")
        a.fill("##port", "abc")
        a.click("Criar sala##go")
        a.wait(lambda st: "inválida" in st["home_error"], 3, "porta inválida")
        p = port()
        a.fill("##port", str(p))
        a.fill("##hpass", "s3nha")
        a.click("Criar sala##go")
        st = a.wait(lambda st: st["screen"] == "room" and st["status"] == "connected", 10, "a sala abrir")
        expect(st["hosting"] and st["room"] == "Sala QA" and st["admin"], f"sala errada: {st['room']}")
        expect(st["cfg"]["host_pass"] == "s3nha", "senha não guardada")


def ocioso(app, secs=5.0):
    """Quadros desenhados e CPU (% de um núcleo) do app parado por `secs`."""
    tick = os.sysconf("SC_CLK_TCK")

    def cpu():
        f = open(f"/proc/{app.proc.pid}/stat").read().rsplit(")", 1)[1].split()
        return (int(f[11]) + int(f[12])) / tick
    def threads():
        out = {}
        for t in os.listdir(f"/proc/{app.proc.pid}/task"):
            try:
                st = open(f"/proc/{app.proc.pid}/task/{t}/stat").read()
            except OSError:
                continue
            name = st[st.index("(") + 1:st.rindex(")")]
            f = st.rsplit(")", 1)[1].split()
            out[f"{name}/{t}"] = (int(f[11]) + int(f[12])) / tick
        return out
    f0, c0, th0, t0 = app.state()["frames"], cpu(), threads(), time.monotonic()
    time.sleep(secs)
    f1, c1, th1, t1 = app.state()["frames"], cpu(), threads(), time.monotonic()
    busy = sorted(((v - th0.get(k, 0), k) for k, v in th1.items()), reverse=True)[:4]
    log("  threads: " + ", ".join(f"{k} {100 * d / (t1 - t0):.1f}%" for d, k in busy if d > 0))
    # o desenho no Xvfb é o llvmpipe (GL pela CPU): esse custo já é medido pelos
    # quadros por segundo; a CPU que conta é a do resto do app
    gl = sum(v - th0.get(k, 0) for k, v in th1.items() if k.startswith("llvmpipe"))
    return (f1 - f0) / (t1 - t0), 100 * (c1 - c0 - gl) / (t1 - t0)


@test
def interface_dorme():
    """Regra número 1: parado, o app não gasta. Tela inicial e sala aberta sem ninguém
    transmitindo, com o laço dormindo como fora dos testes (TELINHA_QA_OCIOSO): no máximo
    alguns quadros por segundo (o redesenho de segurança) e quase nada de CPU."""
    with Session("ocioso") as s:
        a = s.app("a", 91, [], extra_env={"TELINHA_QA_OCIOSO": "1"}, config={"name": "Ana"})
        a.wait(lambda st: st["screen"] == "home", 15, "a tela inicial")
        # a vitrine anima por 12 s depois do último movimento (e ao abrir): depois disso, dorme
        time.sleep(13.0)
        fps, cpu = ocioso(a)
        log(f"tela inicial parada: {fps:.1f} quadros/s, {cpu:.1f}% de CPU fora o desenho")
        expect(fps <= 3.0, f"tela inicial parada redesenhando {fps:.1f} vezes por segundo")
        expect(cpu <= 3.0, f"tela inicial parada gastando {cpu:.1f}% de CPU")
        a.click("Criar sala")
        a.wait(lambda st: st["home_tab"] == 1, 5, "a aba criar sala")
        a.fill("##port", str(port()))
        a.click("Criar sala##go")
        a.wait(lambda st: st["screen"] == "room" and st["status"] == "connected", 15, "a sala abrir")
        time.sleep(3.0)
        fps, cpu = ocioso(a)
        log(f"sala aberta parada: {fps:.1f} quadros/s, {cpu:.1f}% de CPU fora o desenho")
        expect(fps <= 5.0, f"sala parada redesenhando {fps:.1f} vezes por segundo")
        expect(cpu <= 3.0, f"sala parada gastando {cpu:.1f}% de CPU")
        # um bot com painel na sala (o título dele embaixo do nome): continua dormindo
        a.click("##invite")
        inv = a.wait(lambda st: st["clipboard"].startswith("telinha://"), 3, "o convite")["clipboard"]
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        s.spawn("bot", [sys.executable, os.path.join(root, "tools", "qa", "bot_painel.py"), inv], {"HOME": s.base, "PATH": os.environ["PATH"]})
        a.wait(lambda st: any(pn["title"] == "Painel 0" for pn in st["panels"]), 15, "o painel do bot chegar")
        a.move(5, 5)
        time.sleep(3.0)
        fps, cpu = ocioso(a)
        log(f"sala com o painel do bot parada: {fps:.1f} quadros/s, {cpu:.1f}% de CPU")
        expect(fps <= 5.0, f"sala com painel de bot redesenhando {fps:.1f} vezes por segundo")


@test
def tela_inicial_parada():
    """Tela inicial com as animações desligadas: o cartão (aba criar sala) não treme entre quadros (a altura medida decidia a posição e vice-versa)."""
    try:
        from PIL import Image, ImageChops
    except ImportError:
        log("sem PIL: pulei")
        return
    with Session("parada") as s:
        for w, h in ((1440, 860), (1000, 700), (1366, 768)):
            a = s.app(f"a{w}", 91 if w == 1440 else (92 if w == 1000 else 93), [], size=(w, h), config={"name": "Ana", "animations": 0})
            a.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
            a.click("Criar sala")
            a.wait(lambda st: st["home_tab"] == 1, 3, "a aba criar sala")
            time.sleep(1.0)
            frames = []
            for i in range(8):
                frames.append(Image.open(a.screenshot(os.path.join(s.base, f"parada_{w}_{i}.png"))).convert("RGB").crop((0, 0, w, h)))
                time.sleep(0.08)
            moved = [i for i, f in enumerate(frames[1:], 1) if ImageChops.difference(frames[0], f).getbbox()]
            expect(not moved, f"{w}x{h}: a tela mudou parada nos quadros {moved}")
            a.stop()


@test
def canais():
    """Canais: a aba (e o /join) leva pro canal inteiro, o chat e a call, e a transmissão vai junto; clique direito na aba: só ler o chat (a call continua) e sair da call; fora da call, o Entrar da barra volta; quem assistia na call velha para; entrar pela tela inicial num canal já põe na call dele; o convite leva o canal; o + cria; canal vazio continua na lista (some depois de dias)."""
    with Session("canais") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw"])
        st = a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a sala com canais")
        expect(st["channel"] == "geral" and st["call"] == "geral", f"canal/call iniciais: {st['channel']} / {st['call']}")
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}#pw", "--transmitir", "--software"])
        b.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "o Bruno entrar")
        bid = b.state()["my_id"]
        a.wait(lambda st: any(m["id"] == bid and m["streaming"] for m in st["members"]), 15, "o Bruno ao vivo no geral")
        # /join no chat (como o clique na aba): vai pro jogos inteiro, o chat e a call (a transmissão vai junto)
        b.click("##chatin")
        time.sleep(0.2)
        b.type("/join Jogos\n")
        b.wait(lambda st: st["channel"] == "jogos" and st["call"] == "jogos" and not any(l["text"].startswith("/join") for l in st["chat"]), 5, "o Bruno no jogos (chat e call)")
        a.wait(lambda st: bid not in st["chan_members"] and not any(m["id"] == bid for m in st["members"]) and any(c["name"] == "jogos" and c["in_call"] == 1 and c["live"] for c in st["channels"]), 10, "o Bruno ao vivo no jogos, fora do geral")
        # chat de um canal não vaza pro outro
        a.click("##chatin")
        time.sleep(0.2)
        a.type("so no geral\n")
        a.wait(lambda st: any(l["text"] == "so no geral" for l in st["chat"]), 5, "a mensagem no geral")
        # Carol entra direto no jogos pela tela inicial (chat e call) e assiste o Bruno
        c = s.app("c", 93, [], config={"name": "Carol"})
        c.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        c.fill("##addr", f"127.0.0.1:{p}")
        c.fill("##pass", "pw")
        c.fill("##chan", "#jogos")
        c.click("Entrar##go")
        c.wait(lambda st: st["status"] == "connected" and st["channel"] == "jogos" and st["call"] == "jogos", 10, "a Carol no jogos")
        c.wait(lambda st: any(m["id"] == bid and m["streaming"] for m in st["members"]), 10, "a Carol ver o Bruno ao vivo")
        c.show_people()
        c.click("live")
        c.wait(lambda st: any(v["stream"] == bid and v["shown"] for v in st["views"]), 20, "a Carol assistindo o Bruno")
        expect(not any(l["text"] == "so no geral" for l in b.state()["chat"]), "o chat do geral apareceu no jogos")
        # o convite de quem está no jogos leva pro jogos
        c.click("##invite")
        c.wait(lambda st: st["clipboard"].startswith("telinha://") and "/jogos" in st["clipboard"] and st["clipboard"].endswith("#pw"), 3, "o convite com o canal")
        # o Bruno vai só ler o geral (clique direito na aba): a Carol continua assistindo (a call é a mesma)
        time.sleep(1.0)
        b.click("#geral", button=3)
        time.sleep(0.3)
        b.click("###cread")
        b.wait(lambda st: st["channel"] == "geral" and st["call"] == "jogos", 5, "o Bruno lendo o geral, na call do jogos")
        time.sleep(1.0)
        expect(c.state()["views"], "a Carol parou de assistir só porque o Bruno trocou o chat")
        # sai da call (clique direito na aba do jogos): a Carol para de ver
        b.click("#jogos", button=3)
        time.sleep(0.3)
        b.click("###cleave")
        b.wait(lambda st: st["call"] == "", 5, "o Bruno fora da call")
        c.wait(lambda st: not st["views"], 10, "a Carol parar de assistir (o Bruno saiu da call)")
        # fora da call, a barra de baixo tem o Entrar no lugar do Ouvir: volta pra call do geral
        time.sleep(1.0)
        b.click("##callbtn")
        b.wait(lambda st: st["call"] == "geral" and st["channel"] == "geral", 5, "o Bruno de volta na call do geral")
        # + das abas: cria um canal; voltando, o canal vazio continua na lista
        c.click("##newchan")
        time.sleep(0.3)
        c.click("##chanin")
        c.type("Filmes\n")
        c.wait(lambda st: st["channel"] == "filmes" and st["call"] == "filmes", 5, "a Carol no filmes")
        a.wait(lambda st: any(ch["name"] == "filmes" for ch in st["channels"]), 5, "o filmes na lista")
        time.sleep(1.0)  # limite de troca
        c.click("#geral")
        c.wait(lambda st: st["channel"] == "geral" and st["call"] == "geral", 5, "a Carol no geral")
        a.wait(lambda st: any(ch["name"] == "filmes" and ch["people"] == 0 for ch in st["channels"]), 5, "o canal vazio continuar na lista")


@test
def ao_vivo_em_outro_canal():
    """Quem chega no canal errado: o Bruno transmite na call do #jogos; a Ana, na call do #geral, vê 'tem gente ao vivo no #jogos', clica e já está na call de lá assistindo (sem procurar)."""
    with Session("aovivooutro") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}#pw", "--transmitir", "--software"])
        b.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "o Bruno ao vivo")
        b.click("##chatin")
        b.type("/join Jogos\n")
        b.wait(lambda st: st["channel"] == "jogos" and st["call"] == "jogos", 5, "o Bruno no jogos (chat e call)")
        a.wait(lambda st: any(c["name"] == "jogos" and c["live"] for c in st["channels"]) and not st["views"], 10, "a Ana ver o jogos ao vivo")
        a.screenshot(os.path.join(s.base, "ao_vivo_em_outro.png"))
        a.click(contains="ao vivo no #jogos")
        a.wait(lambda st: st["call"] == "jogos" and any(v["shown"] for v in st["views"]), 20, "a Ana na call do jogos assistindo o Bruno")


@test
def canais_admin():
    """Canais pelo admin: senha (quem tenta entrar recebe o campo de senha), trancar, tópico (aparece no chat), levar alguém pro canal pelo menu da pessoa."""
    with Session("canaisadm") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        b.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a Bia entrar")
        bid = b.state()["my_id"]
        # a Ana cria o #vip e põe senha e tópico pelo menu do canal
        a.click("##chatin")
        time.sleep(0.2)
        a.type("/join vip\n")
        a.wait(lambda st: st["channel"] == "vip", 5, "a Ana no vip")
        idx = next(i for i, ch in enumerate(a.state()["channels"]) if ch["name"] == "vip")
        a.click(f"#vip###ch{idx}", button=3)
        a.click(contains="###cpw")
        a.click("##chanedit")
        a.type("abc\n")
        a.click(f"#vip###ch{idx}", button=3)
        time.sleep(0.5)  # o menu reabre no quadro seguinte (com a máquina carregada demora)
        a.click(contains="###ctopic")
        a.click("##chanedit")
        a.type("bem-vindos\n")
        b.wait(lambda st: any(ch["name"] == "vip" and ch["password"] and ch["topic"] == "bem-vindos" for ch in st["channels"]), 5, "a Bia ver a senha e o tópico")
        # a Bia tenta entrar: o painel pergunta a senha
        b.click("#vip")
        b.wait(lambda st: st["chan_pw_for"] == "vip", 5, "o campo de senha aparecer")
        b.click("##chanpw")
        b.type("abc\n")
        b.wait(lambda st: st["channel"] == "vip", 5, "a Bia entrar com a senha")
        # trancar o geral: a Bia não volta; a Ana leva ela pelo menu
        a.click("#geral###ch0", button=3)
        a.click(contains="###clock")
        a.wait(lambda st: any(ch["name"] == "geral" and ch["locked"] for ch in st["channels"]), 5, "o geral trancado")
        time.sleep(1.0)
        b.click("#geral")
        b.wait(lambda st: any("trancado" in t for t in st["toasts"]), 5, "a Bia barrada no geral trancado")
        # as duas no vip (a aba leva o chat e a call): a Ana leva a Bia pelo menu dela
        a.wait(lambda st: any(m["id"] == bid for m in st["members"]), 5, "a Bia no vip com a Ana")
        a.click_rect(a.member_row(bid), button=3)
        a.click(contains="###amove")
        time.sleep(0.4)
        a.click(contains="###mv0")
        b.wait(lambda st: st["channel"] == "geral" and st["call"] == "geral" and any("levou" in t for t in st["toasts"]), 5, "a Bia levada pro geral")


@test
def canal_do_dono():
    """Quem criou o canal (sem ser admin): põe senha pelo menu e, pra voltar, digita a senha como todo mundo; apaga o canal pelo menu (com confirmação) e quem estava nele volta pro #geral avisado; quem não criou não vê as opções de dono."""
    with Session("canaldono") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        b.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a Bia entrar")
        b.click("##chatin")
        time.sleep(0.2)
        b.type("/join zika\n")
        b.wait(lambda st: st["channel"] == "zika", 5, "a Bia criar o zika")
        idx = next(i for i, ch in enumerate(b.state()["channels"]) if ch["name"] == "zika")
        b.click(f"#zika###ch{idx}", button=3)
        b.click(contains="###cpw")
        b.click("##chanedit")
        b.type("abc\n")
        a.wait(lambda st: any(ch["name"] == "zika" and ch["password"] for ch in st["channels"]), 5, "o zika com senha")
        # sai e volta: o painel pede a senha (antes quem criou passava direto)
        time.sleep(1.0)
        b.click("#geral")
        b.wait(lambda st: st["channel"] == "geral", 5, "a Bia no geral")
        time.sleep(1.0)
        b.click(f"#zika###ch{idx}")
        b.wait(lambda st: st["chan_pw_for"] == "zika", 5, "pedir a senha pra quem criou")
        expect(b.state()["channel"] == "geral", "entrou sem a senha")
        b.click("##chanpw")
        b.type("abc\n")
        b.wait(lambda st: st["channel"] == "zika", 5, "a Bia entrar com a senha")
        # a Ana (admin da sala) entra sem senha e fica lá
        time.sleep(0.2)
        aidx = next(i for i, ch in enumerate(a.state()["channels"]) if ch["name"] == "zika")
        a.click(f"#zika###ch{aidx}")
        a.wait(lambda st: st["channel"] == "zika", 5, "a Ana (admin) entrar sem senha")
        # apagar: o primeiro clique só arma, o segundo apaga
        b.click(f"#zika###ch{idx}", button=3)
        b.click(contains="###cdel")
        time.sleep(0.4)
        expect(any(ch["name"] == "zika" for ch in a.state()["channels"]), "apagou no primeiro clique")
        b.click(contains="###cdel")
        a.wait(lambda st: st["channel"] == "geral" and not any(ch["name"] == "zika" for ch in st["channels"]) and any("apagou" in t for t in st["toasts"]), 5, "a Ana de volta no geral, avisada")
        b.wait(lambda st: st["channel"] == "geral" and not any(ch["name"] == "zika" for ch in st["channels"]), 5, "a Bia no geral sem o zika")
        # o geral: quem não é admin nem abre o menu dele
        b.click("#geral###ch0", button=3)
        expect(b.find(contains="###cdel", timeout=0.8, need=False) is None, "menu de apagar no geral pra quem não é admin")


@test
def op_do_canal():
    """OP de canal: quem cria é OP (coroa azul na lista), dá OP pra outra pessoa pelo menu dela; a OP deixa o canal invisível pelo menu do canal e leva gente pro #geral pelo menu da pessoa (em quem criou ela não mexe); quem criou tira o OP."""
    with Session("opcanal") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}"])
        d = s.app("d", 94, ["--nome", "Dani", "--entrar", f"127.0.0.1:{p}"])
        for x, who in ((b, "Bia"), (c, "Caio"), (d, "Dani")):
            x.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, f"{who} entrar")
        bid, cid, did = b.state()["my_id"], c.state()["my_id"], d.state()["my_id"]
        b.click("##chatin")
        time.sleep(0.2)
        b.type("/join zika\n")
        b.wait(lambda st: st["channel"] == "zika" and any(ch["name"] == "zika" and ch["mine"] and ch["creator"] for ch in st["channels"]), 5, "a Bia criar o zika (OP)")
        for x in (c, d):
            x.click("##chatin")
            time.sleep(0.2)
            x.type("/join zika\n")
            x.wait(lambda st: st["channel"] == "zika", 5, "entrar no zika")
        c.wait(lambda st: st["chan_ops"] == [bid], 5, "a Bia com a coroa de OP pro Caio")
        expect(not any(ch["name"] == "zika" and ch["mine"] for ch in c.state()["channels"]), "o Caio já é OP")
        # sem OP, o menu do Caio na Dani não tem ação de OP
        c.click_rect(c.member_row(did), button=3)
        expect(c.find(contains="###cop", timeout=0.8, need=False) is None, "dar OP sem ser OP")
        c.key("Escape")
        # a Bia dá OP pro Caio pelo menu dele
        b.click_rect(b.member_row(cid), button=3)
        b.click(contains="###cop")
        c.wait(lambda st: any(ch["name"] == "zika" and ch["mine"] and not ch["creator"] for ch in st["channels"]), 5, "o Caio virar OP")
        b.wait(lambda st: sorted(st["chan_ops"]) == sorted([bid, cid]), 5, "a coroa do Caio na lista da Bia")
        b.screenshot(os.path.join(s.base, "coroas.png"))
        # a OP deixa invisível pelo menu do canal
        cidx = next(i for i, ch in enumerate(c.state()["channels"]) if ch["name"] == "zika")
        c.click(f"#zika###ch{cidx}", button=3)
        time.sleep(0.3)
        c.screenshot(os.path.join(s.base, "menu_canal_op.png"))
        c.click(contains="###chide")
        b.wait(lambda st: any(ch["name"] == "zika" and ch["hidden"] for ch in st["channels"]), 5, "o zika invisível")
        # em quem criou a OP não mexe; na Dani, leva pro #geral
        c.click_rect(c.member_row(bid), button=3)
        expect(c.find(contains="###cmove", timeout=0.8, need=False) is None, "a OP pode levar quem criou")
        c.key("Escape")
        time.sleep(0.3)
        c.click_rect(c.member_row(did), button=3)
        c.click(contains="###cmove")
        time.sleep(0.4)
        c.screenshot(os.path.join(s.base, "menu_pessoa_op.png"))
        c.click(contains="###omv0")
        d.wait(lambda st: st["channel"] == "geral" and any("levou" in t for t in st["toasts"]), 5, "a Dani levada pro geral")
        d.wait(lambda st: not any(ch["name"] == "zika" for ch in st["channels"]), 5, "o zika sumir da lista da Dani (invisível)")
        # quem criou tira o OP
        b.click_rect(b.member_row(cid), button=3)
        b.click(contains="###cop")
        c.wait(lambda st: not any(ch["name"] == "zika" and ch["mine"] for ch in st["channels"]), 5, "o Caio perder o OP")
        b.wait(lambda st: st["chan_ops"] == [bid], 5, "a coroa do Caio sumir")


@test
def estatisticas_servidor():
    """Estatísticas do servidor: o item do menu da sala só aparece pra quem entrou com o token de admin; abre, chegam números (pessoas, canais, CPU), fecha e para de pedir."""
    with Session("estat") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}"])
        b.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "o Bruno entrar")
        a.wait(lambda st: len(st["members"]) == 2, 5, "os dois na sala")
        expect(not tem_no_menu_sala(b, "###srvstats"), "quem não é dono vê as estatísticas no menu da sala")
        menu_sala(a, "###srvstats")
        st = a.wait(lambda st: st["stats_open"] and st["stats_gen"] >= 2, 8, "as estatísticas chegarem")
        expect(st["stats"]["conns"] == 2 and st["stats"]["people"] == 2 and st["stats"]["channels"] == 1, f"números errados: {st['stats']}")
        expect(st["stats"]["hosted"] and st["stats"]["rss_kb"] > 0, f"memória/sala dentro do app: {st['stats']}")
        a.click("##statsclose")
        a.wait(lambda st: not st["stats_open"], 3, "fechar")
        g = a.state()["stats_gen"]
        time.sleep(4.5)
        expect(a.state()["stats_gen"] == g, "continuou recebendo estatística depois de fechar")


@test
def chat_markdown():
    """Chat com markdown: Shift+Enter quebra linha (Enter manda), bloco de código com o botão de copiar, `código`, **negrito** e link clicável; clique direito copia ou responde a mensagem; a caixa cresce com o texto e não perde o foco depois do Enter."""
    with Session("markdown") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        a.click("##chatin")
        time.sleep(0.2)
        a.type("olha isso:")
        a.key("Return", shift=True)
        a.type("```zig")
        a.key("Return", shift=True)
        a.type("const x = 1;")
        a.key("Return", shift=True)
        a.type("```")
        a.key("Return", shift=True)
        a.type("e **isso** com `x` aqui https://example.com/teste\n")
        want = "olha isso:\n```zig\nconst x = 1;\n```\ne **isso** com `x` aqui https://example.com/teste"
        st = b.wait(lambda st: any(l["text"] == want for l in st["chat"]), 5, "a mensagem com quebras de linha")
        mid = next(l["id"] for l in st["chat"] if l["text"] == want)
        # Enter mandou e a caixa continuou ativa: digitar logo depois funciona
        a.type("de novo\n")
        a.wait(lambda st: any(l["text"] == "de novo" for l in st["chat"]), 5, "a segunda mensagem (sem clicar na caixa de novo)")
        # copiar o bloco
        b.click(f"##cpcode{mid}_1")
        b.wait(lambda st: st["clipboard"] == "const x = 1;", 3, "o código copiado")
        # clique direito numa mensagem: copiar o texto e responder (barra da citação em cima da caixa)
        mid2 = next(l["id"] for l in b.state()["chat"] if l["text"] == "de novo")
        for y in range(90, 740, 10):
            b.move(1150, y)
            if b.state()["react_hover"] == mid2:
                break
        expect(b.state()["react_hover"] == mid2, "achar a mensagem 'de novo' com o mouse")
        b.click_at(1150, y, button=3)
        b.click("###mcopy")
        b.wait(lambda st: st["clipboard"] == "de novo", 3, "o texto da mensagem copiado")
        b.click_at(1150, y, button=3)
        b.click("###mreply")
        b.wait(lambda st: st["reply_to"] == mid2, 3, "a barra de resposta")
        # link: clicar abre (no teste só registra)
        b.screenshot(os.path.join(s.base, "markdown.png"))


def hover_msg(app, mid):
    """Passa o mouse pelo chat até ficar em cima da mensagem `mid` (devolve o y)."""
    for y in range(90, 740, 10):
        app.move(1150, y)
        if app.state()["react_hover"] == mid:
            return y
    raise QAError(f"[{app.name}] não achei a mensagem {mid} no chat")


@test
def chat_resposta_privada():
    """Responder citando (clique direito → Responder: barra em cima da caixa, a citação chega em todo mundo) e mensagem privada (pelo menu da mensagem e com /msg): só os dois veem."""
    with Session("resposta") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}"])
        for x in (b, c):
            x.wait(lambda st: st["status"] == "connected", 10, "entrar")
        bid = a.member_id("Bia")
        aid = b.member_id("Ana")
        b.click("##chatin")
        b.type("alguem viu o jogo ontem?\n")
        st = a.wait(lambda st: any(l["text"] == "alguem viu o jogo ontem?" for l in st["chat"]), 5, "a mensagem da Bia")
        mid = next(l["id"] for l in st["chat"] if l["text"] == "alguem viu o jogo ontem?")
        # responder citando
        y = hover_msg(a, mid)
        a.click_at(1150, y, button=3)
        a.click("###mreply")
        a.wait(lambda st: st["reply_to"] == mid, 3, "a barra de resposta")
        a.type("vi sim, foi demais\n")
        st = c.wait(lambda st: any(l["text"] == "vi sim, foi demais" for l in st["chat"]), 5, "a resposta chegar")
        r = next(l for l in st["chat"] if l["text"] == "vi sim, foi demais")
        expect(r["reply_id"] == mid and r["reply_name"] == "Bia" and r["reply_snip"] == "alguem viu o jogo ontem?", f"citação errada: {r}")
        expect(a.state()["reply_to"] == 0, "a resposta devia ser uma vez só")
        # privada pelo menu da mensagem
        y = hover_msg(a, mid)
        a.click_at(1150, y, button=3)
        a.click("###mdm")
        a.wait(lambda st: st["dm_to"] == bid, 3, "a caixa em privado pra Bia")
        a.screenshot(os.path.join(s.base, "privada_caixa.png"))
        a.type("tenho um segredo\n")
        st = b.wait(lambda st: any(l["text"] == "tenho um segredo" for l in st["chat"]), 5, "a privada chegar")
        dm = next(l for l in st["chat"] if l["text"] == "tenho um segredo")
        expect(dm["to"] == bid and dm["from"] == aid, f"privada errada: {dm}")
        # /msg do Caio pra Ana (sem mudar a caixa dele)
        c.click("##chatin")
        c.type("/msg Ana oi so pra voce\n")
        a.wait(lambda st: any(l["text"] == "oi so pra voce" and l["to"] == aid for l in st["chat"]), 5, "o /msg chegar")
        # o Caio nunca viu a privada da Ana, e a Bia nunca viu a do Caio
        time.sleep(0.5)
        expect(not any(l["text"] == "tenho um segredo" for l in c.state()["chat"]), "o Caio viu a privada")
        expect(not any(l["text"] == "oi so pra voce" for l in b.state()["chat"]), "a Bia viu a privada do Caio")
        time.sleep(0.4)
        a.screenshot(os.path.join(s.base, "privada.png"))
        # fechar a privada: volta pro canal
        a.click("##dmclose")
        a.wait(lambda st: st["dm_to"] == 0, 3, "fechar a privada")
        a.click("##chatin")
        a.type("de volta pro canal\n")
        b.wait(lambda st: any(l["text"] == "de volta pro canal" and l["to"] == 0 for l in st["chat"]), 5, "mensagem pública depois da privada")


@test
def arquivo_na_sala():
    """Arquivo na sala: /arquivo sobe (barra de progresso), aparece como cartão no chat de quem está no canal, Baixar grava igualzinho na pasta de downloads (do teste); quem transmite continua transmitindo enquanto isso; privada com arquivo só pros dois."""
    with Session("arquivo") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        c.wait(lambda st: st["status"] == "connected", 10, "o Caio entrar")
        # 3 MB de bytes aleatórios (nada comprime)
        src = os.path.join(s.base, "relatorio de teste.bin")
        data = os.urandom(3 * 1024 * 1024 + 123)
        open(src, "wb").write(data)
        a.click("##chatin")
        a.type(f"/arquivo {src}\n")
        st = b.wait(lambda st: any(l["file_id"] for l in st["chat"]), 30, "o cartão do arquivo chegar")
        line = next(l for l in st["chat"] if l["file_id"])
        expect(line["file_name"] == "relatorio de teste.bin" and line["file_size"] == len(data), f"anexo errado: {line}")
        fid = line["file_id"]
        time.sleep(0.3)
        b.screenshot(os.path.join(s.base, "cartao.png"))
        b.click(contains=f"##dl{fid}")
        st = b.wait(lambda st: any(t["file_id"] == fid and t["state"] in ("done", "failed") for t in st["transfers"]), 60, "baixar")
        t = next(t for t in st["transfers"] if t["file_id"] == fid)
        expect(t["state"] == "done", f"o download falhou: {t}")
        got = open(t["path"], "rb").read()
        expect(got == data, f"o arquivo baixado é diferente ({len(got)} bytes)")
        expect(os.path.dirname(t["path"]) == os.path.join(b.dir, "downloads"), f"baixou fora da pasta do teste: {t['path']}")
        time.sleep(0.3)
        b.screenshot(os.path.join(s.base, "baixado.png"))
        # a transmissão da Ana continuou chegando enquanto o arquivo andava
        v = next(v for v in b.state()["views"] if v["stream"] == aid)
        expect(v["shown"] and v["fps"] > 0, f"a transmissão parou: {v}")
        # privada com arquivo: só a Bia vê
        small = os.path.join(s.base, "segredo.txt")
        open(small, "w").write("só pra Bia")
        bid = a.member_id("Bia")
        a.type(f"/msg Bia ok\n")
        a.wait(lambda st: any(l["text"] == "ok" and l["to"] == bid for l in st["chat"]), 5, "a privada")
        st = a.state()
        mid = next(l["id"] for l in st["chat"] if l["text"] == "ok" and l["to"] == bid)
        y = hover_msg(a, mid)
        a.click_at(1150, y, button=3)
        a.click("###mreply")
        a.wait(lambda st: st["dm_to"] == bid, 3, "a caixa em privado")
        a.click("##chatin")
        a.type(f"/arquivo {small}\n")
        b.wait(lambda st: any(l["file_name"] == "segredo.txt" and l["to"] == bid for l in st["chat"]), 15, "o arquivo privado chegar")
        time.sleep(1)
        expect(not any(l["file_name"] == "segredo.txt" for l in c.state()["chat"]), "o Caio viu o arquivo privado")


@test
def navegador_assiste():
    """Assistir pelo navegador: servidor dedicado com --web; um Chromium headless (perfil descartável, sem janela) abre a página com a senha no link, entra como membro, assiste a tela da Ana e decodifica os quadros de verdade pelo WebCodecs (avisa no chat); aparece na lista com a rota 'navegador'."""
    if not shutil.which("chromium"):
        log("sem chromium: pulado")
        return
    with Session("navegador") as s:
        p, wp = port(), port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--web", str(wp), "--web-link", "https://sala-teste.trycloudflare.com"], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        # algo mudando na tela da Ana (senão não sai quadro novo)
        s.display(91, "1600x900")
        s.spawn("xterm", ["xterm", "-geometry", "120x40+0+0", "-e", "sh", "-c", "while :; do head -c 600 /dev/urandom | base64; sleep 0.05; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--janela", "1240,620,360,280"], size=(1600, 900))
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        # o menu da sala tem o copiar o link do navegador (com a senha e o canal depois do #)
        menu_sala(b, "###weblink")
        b.wait(lambda st: st["clipboard"] == "https://sala-teste.trycloudflare.com/#s=pw&c=geral", 3, "copiar o link do navegador")
        a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        # o navegador: headless, tudo dentro da pasta do teste (nunca o perfil/chaveiro de verdade)
        home = os.path.join(s.base, "chrome-home")
        os.makedirs(home)
        env = {"HOME": home, "PATH": os.environ["PATH"], "XDG_CONFIG_HOME": os.path.join(home, ".config"), "XDG_CACHE_HOME": os.path.join(home, ".cache"), "LANG": "pt_BR.UTF-8"}
        chrome = s.spawn("chromium", ["chromium", "--headless=new", "--no-first-run", "--no-default-browser-check", "--password-store=basic",
                                      "--disable-extensions", "--mute-audio", f"--user-data-dir={os.path.join(home, 'perfil')}", "--remote-debugging-port=0",
                                      f"http://127.0.0.1:{wp}/#s=pw&n=Navegador&qa=1"], env)
        try:
            st = b.wait(lambda st: any(m["name"] == "Navegador" for m in st["members"]), 30, "o navegador entrar na sala")
            web = next(m for m in st["members"] if m["name"] == "Navegador")
            expect(web["route"] == 6, f"rota errada pro navegador: {web}")
            st = b.wait(lambda st: any(l["text"].startswith("[qa]") and "quadros decodificados" in l["text"] for l in st["chat"]), 45, "o navegador decodificar a transmissão")
            line = next(l for l in st["chat"] if "quadros decodificados" in l["text"])
            log(f"navegador: {line['text']}")
            expect(line["name"] == "Navegador", f"quem mandou: {line}")
            # e a Ana vê que o navegador está assistindo
            aid = b.member_id("Ana")
            a.wait(lambda st: any(m["name"] == "Navegador" and aid in m["watching"] for m in st["members"]), 10, "a Ana ver o navegador assistindo")
        finally:
            try:
                os.killpg(chrome.pid, signal.SIGTERM)  # só o grupo do Chromium deste teste
            except OSError:
                pass


@test
def navegador_sem_webcodecs():
    """Navegador sem WebCodecs (o Firefox do Android): a página monta MP4 fragmentado e toca num <video> pelo MSE. Firefox headless (perfil descartável, sem janela, mudo) com #mse=1 força esse caminho; o vídeo tem que tocar de verdade (imagem com tamanho, tempo andando) e com pouco atraso."""
    if not shutil.which("firefox"):
        log("sem firefox: pulado")
        return
    with Session("navegador-mse") as s:
        p, wp = port(), port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--web", str(wp)], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        s.display(91, "1600x900")
        s.spawn("xterm", ["xterm", "-geometry", "120x40+0+0", "-e", "sh", "-c", "while :; do head -c 600 /dev/urandom | base64; sleep 0.05; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--janela", "1240,620,360,280"], size=(1600, 900))
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        home = os.path.join(s.base, "ff-home")
        prof = os.path.join(home, "perfil")
        os.makedirs(prof)
        with open(os.path.join(prof, "user.js"), "w") as f:
            f.write('user_pref("media.autoplay.default", 0);\nuser_pref("browser.shell.checkDefaultBrowser", false);\n'
                    'user_pref("datareporting.policy.dataSubmissionEnabled", false);\nuser_pref("toolkit.telemetry.enabled", false);\n'
                    'user_pref("app.update.enabled", false);\nuser_pref("media.volume_scale", "0.0");\n')
        env = {"HOME": home, "PATH": os.environ["PATH"], "XDG_CONFIG_HOME": os.path.join(home, ".config"), "XDG_CACHE_HOME": os.path.join(home, ".cache"),
               "MOZ_HEADLESS": "1", "LANG": "pt_BR.UTF-8"}
        ff = s.spawn("firefox", ["firefox", "--headless", "--no-remote", "--profile", prof, f"http://127.0.0.1:{wp}/#s=pw&n=Navegador&qa=1&mse=1&debug=1"], env)
        try:
            try:
                st = b.wait(lambda st: any(l["text"].startswith("[qa]") and "pelo MSE" in l["text"] for l in st["chat"]), 40, "o navegador tocar pelo MSE")
            except QAError:
                for l in b.state()["chat"]:
                    if l["text"].startswith("[qa"):
                        log(f"navegador: {l['text']}")
                raise
            line = next(l for l in st["chat"] if "pelo MSE" in l["text"])
            log(f"navegador: {line['text']}")
            late = float(line["text"].rsplit(" ", 1)[1])
            expect(0 <= late < 0.6, f"atraso demais no <video>: {line['text']}")
            # #debug=1: o painel de diagnóstico da página
            st = b.wait(lambda st: any(l["text"].startswith("[qa-painel]") for l in st["chat"]), 15, "o painel de diagnóstico (#debug=1)")
            painel = next(l["text"] for l in st["chat"] if l["text"].startswith("[qa-painel]"))
            log(f"painel: {painel}")
            expect("caminho: MSE" in painel and "IDR pedidos" in painel, f"painel incompleto: {painel}")
        finally:
            try:
                os.killpg(ff.pid, signal.SIGTERM)
            except OSError:
                pass


@test
def navegador_som():
    """Som no navegador: a Ana transmite com som (um tom no áudio privado do teste); o Chromium headless (tocando no PipeWire privado, mudo) decodifica o Opus pelo WebCodecs e o pico do sinal confere que não é silêncio."""
    if not shutil.which("chromium"):
        log("sem chromium: pulado")
        return
    with Session("navegador-som", audio=True) as s:
        s.play_tone()
        p, wp = port(), port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--web", str(wp)], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["audio"], 20, "a Ana transmitir com som")
        home = os.path.join(s.base, "chrome-home")
        os.makedirs(home)
        env = s.audio_env({"HOME": home, "XDG_CONFIG_HOME": os.path.join(home, ".config"), "XDG_CACHE_HOME": os.path.join(home, ".cache")})
        chrome = s.spawn("chromium", ["chromium", "--headless=new", "--no-first-run", "--no-default-browser-check", "--password-store=basic",
                                      "--disable-extensions", "--mute-audio", "--autoplay-policy=no-user-gesture-required",
                                      f"--user-data-dir={os.path.join(home, 'perfil')}", f"http://127.0.0.1:{wp}/#s=pw&n=Navegador&qa=1"], env)
        try:
            st = b.wait(lambda st: any(l["text"].startswith("[qa] som decodificado") for l in st["chat"]), 45, "o navegador decodificar o som")
            line = next(l for l in st["chat"] if l["text"].startswith("[qa] som decodificado"))
            log(f"navegador: {line['text']}")
            peak = float(line["text"].rsplit(" ", 1)[1])
            expect(peak > 0.05, f"o som chegou mudo: {line['text']}")
        finally:
            try:
                os.killpg(chrome.pid, signal.SIGTERM)
            except OSError:
                pass


@test
def bot_de_musica():
    """Bot de música (bots/musica, feito com o sdk/python) num servidor dedicado: aparece na lista com a etiqueta BOT, a Bia pede `!play tom` pelo chat do app, o bot responde com o cartão NOW PLAYING e o app dela toca a voz do bot (som de verdade decodificado no PipeWire privado); o botão Pause do cartão pausa e o cartão muda no lugar."""
    if not shutil.which("ffmpeg"):
        log("sem ffmpeg: pulado")
        return
    with Session("botmusica", audio=True) as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        musicas = os.path.join(s.base, "musicas")
        os.makedirs(musicas)
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "sine=frequency=330:duration=8", os.path.join(musicas, "Tom de teste.flac")], check=True)
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        s.spawn("bot", [sys.executable, os.path.join(root, "bots", "musica", "musica.py"), f"telinha://127.0.0.1:{p}#pw", "--pasta", musicas, "--volume", "100"],
                {"HOME": s.base, "PATH": os.environ["PATH"]})
        # QA_IDIOMA=en: o print sai em inglês (o da página de bots do site)
        lang_env = {"TELINHA_IDIOMA": os.environ["QA_IDIOMA"]} if os.environ.get("QA_IDIOMA") else None
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"], extra_env=lang_env)
        st = b.wait(lambda st: st["status"] == "connected" and any(m["name"] == "Música" for m in st["members"]), 20, "o bot entrar na sala")
        bot = next(m for m in st["members"] if m["name"] == "Música")
        expect(bot["bot"] and not bot["admin"], f"o bot devia vir marcado como bot: {bot}")
        b.click("##chatin")
        b.type("!play tom\n")
        st = b.wait(lambda st: any(l["name"] == "Música" and l["embed"] and l["embed"]["kicker"] == "NOW PLAYING" for l in st["chat"]), 10, "o cartão NOW PLAYING")
        card = next(l for l in st["chat"] if l["name"] == "Música" and l["embed"])
        expect(card["embed"]["title"] == "Tom de teste" and card["embed"]["buttons"] == 5 and card["embed"]["progress"], f"cartão errado: {card['embed']}")
        b.wait(lambda st: any(m["id"] == bot["id"] and m["speaking"] for m in st["members"]), 10, "o app da Bia tocar a voz do bot")
        b.wait(lambda st: any(m["id"] == bot["id"] and m["flags"] & 8 for m in st["members"]), 5, "o microfone do bot aparecer ligado")
        time.sleep(1)
        b.screenshot(os.path.join(s.base, "bot_musica.png"))
        b.click(f"##eb{card['id']}_0")  # Pause
        b.wait(lambda st: any(l["id"] == card["id"] and l["embed"] and l["embed"]["kicker"] == "PAUSED" and l["embed"]["paused"] for l in st["chat"]), 5, "o cartão pausar")
        b.wait(lambda st: not any(m["id"] == bot["id"] and m["speaking"] for m in st["members"]), 5, "o som parar")
        log("o app tocando a música do bot, cartão e pausa pelo botão; print em bot_musica.png")


@test
def cartao_de_bot():
    """Cartão de bot (embed) no app: capa, título, campos, barra de progresso que anda sozinha e botões; clicar num botão chega no bot, que edita o cartão no lugar e responde."""
    if not shutil.which("ffmpeg"):
        log("sem ffmpeg: pulado")
        return
    with Session("cartao") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        capa = os.path.join(s.base, "capa.png")
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=480x480", "-frames:v", "1", capa], check=True)
        lang_env = {"TELINHA_IDIOMA": os.environ["QA_IDIOMA"]} if os.environ.get("QA_IDIOMA") else None
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"], extra_env=lang_env)
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        s.spawn("bot", [sys.executable, os.path.join(root, "tools", "qa", "bot_cartao.py"), f"telinha://127.0.0.1:{p}#pw", capa], {"HOME": s.base, "PATH": os.environ["PATH"]})
        st = b.wait(lambda st: any(l["embed"] and l["img_ready"] for l in st["chat"]), 20, "o cartão chegar com a capa")
        line = next(l for l in st["chat"] if l["embed"])
        em = line["embed"]
        expect(em["title"] == "Popular Monster" and em["buttons"] == 4 and em["fields"] == 3 and em["progress"], f"cartão errado: {em}")
        p0 = em["position_ms"]
        time.sleep(1.2)
        p1 = next(l for l in b.state()["chat"] if l["id"] == line["id"])["embed"]["position_ms"]
        expect(p1 - p0 >= 900, f"a barra não andou sozinha ({p0} → {p1})")
        b.screenshot(os.path.join(s.base, "cartao.png"))
        b.click(f"##eb{line['id']}_1")
        st = b.wait(lambda st: any(l["text"].startswith("clicou: Skip") for l in st["chat"]), 10, "o bot receber o clique")
        expect(any("Bia em #geral" in l["text"] for l in st["chat"]), "o bot não soube de onde veio o clique")
        st = b.wait(lambda st: any(l["id"] == line["id"] and l["embed"] and l["embed"]["kicker"] == "SKIPPED" and l["embed"]["paused"] for l in st["chat"]), 5, "o cartão mudar no lugar")
        b.screenshot(os.path.join(s.base, "cartao_editado.png"))
        log("cartão desenhado, clique chegou no bot e o cartão foi editado no lugar")


@test
def bot_telao():
    """Bot de tela (bots/telao): !watch com um link de vídeo H.264 com quadros B e som; o bot transmite sem recodificar, quem assiste vê a ~30 q/s até no openh264, e o painel do bot (cartão marcado como painel) aparece encaixado embaixo da transmissão; o Pause do painel pausa o vídeo."""
    if not shutil.which("ffmpeg") or not shutil.which("ffprobe"):
        log("sem ffmpeg: pulado")
        return
    with Session("telao") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw"], {k: os.environ[k] for k in ("HOME", "PATH")})
        www = os.path.join(s.base, "www")
        os.makedirs(www)
        # o jeito do YouTube: High com quadros B (pirâmide), som separado no mesmo arquivo aqui
        subprocess.run(["ffmpeg", "-nostdin", "-loglevel", "error", "-f", "lavfi", "-i", "testsrc2=s=1280x720:r=30", "-f", "lavfi", "-i", "sine=f=440:r=48000",
                        "-t", "30", "-c:v", "libx264", "-preset", "veryfast", "-profile:v", "high", "-bf", "3", "-g", "60", "-b:v", "2500k",
                        "-c:a", "aac", "-shortest", "-movflags", "+faststart", os.path.join(www, "filme.mp4")], check=True)
        hp = port()
        s.spawn("www", [sys.executable, "-m", "http.server", str(hp), "--bind", "127.0.0.1", "--directory", www], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        s.spawn("bot", [sys.executable, os.path.join(root, "bots", "telao", "telao.py"), f"telinha://127.0.0.1:{p}#pw"], {"HOME": s.base, "PATH": os.environ["PATH"]})
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"],
                  extra_env={"TELINHA_SEM_NVDEC": "1", "TELINHA_SEM_HWDEC_ALT": "1"})
        b.wait(lambda st: st["status"] == "connected" and any(m["name"] == "Telão" for m in st["members"]), 15, "a Bia e o Telão entrarem")
        b.click("##chatin")
        time.sleep(0.2)
        b.type("!join\n")
        b.wait(lambda st: any("Joined the call" in l["text"] for l in st["chat"]), 10, "o Telão entrar na call")
        b.type(f"!watch http://127.0.0.1:{hp}/filme.mp4\n")
        st = b.wait(lambda st: any(v["shown"] for v in st["views"]), 25, "a tela do Telão aparecer")
        fps = []
        for _ in range(12):
            time.sleep(1)
            v = next(v for v in b.state()["views"] if v["shown"])
            fps.append(round(v["fps"]))
        log(f"q/s a cada segundo: {fps}")
        expect(v["decoder"] == "openh264", f"decoder: {v['decoder']}")
        expect(v["fps"] >= 24, f"o vídeo com quadros B está engasgando: {v['fps']:.1f} q/s")
        st = b.wait(lambda st: any(l["embed"] and l["embed"]["kicker"] == "NOW SHOWING" for l in st["chat"]), 10, "o painel do Telão")
        line = next(l for l in st["chat"] if l["embed"] and l["embed"]["kicker"] == "NOW SHOWING")
        _, items = b.items()
        on_stage = [it for it in items if it["label"] == f"##eb{line['id']}_0" and "main" in it["window"]]
        expect(on_stage, f"o painel não apareceu embaixo da transmissão ({[it['window'] for it in items if it['label'].startswith('##eb')]})")
        b.screenshot(os.path.join(s.base, "telao.png"))
        b.click_rect((on_stage[0]["x0"], on_stage[0]["y0"], on_stage[0]["x1"], on_stage[0]["y1"]))
        b.wait(lambda st: any(l["id"] == line["id"] and l["embed"]["kicker"] == "PAUSED" and l["embed"]["paused"] for l in st["chat"]), 5, "o Pause do painel pausar")
        log(f"Telão: {v['fps']:.0f} q/s no openh264 com quadros B, painel embaixo da transmissão, Pause funcionou")


@test
def painel_do_bot_e_barra():
    """Painel do bot (set_panel): o título aparece embaixo do nome na lista, clicar no bot abre os controles e o botão chega nele (que muda o painel); de outro canal também, e pelo clique direito → "Abrir os controles"; o bot sai e o painel some. E a barra de controles: a alça leva pra esquerda e pra direita, recolhe e abre."""
    with Session("painel") as s:
        shots = os.environ.get("QA_SHOTS", s.base)
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        bot = s.spawn("bot", [sys.executable, os.path.join(root, "tools", "qa", "bot_painel.py"), f"telinha://127.0.0.1:{p}#pw"], {"HOME": s.base, "PATH": os.environ["PATH"]})
        st = b.wait(lambda st: any(pn["title"] == "Painel 0" for pn in st["panels"]), 15, "o painel do bot chegar")
        bid = st["panels"][0]["bot"]
        expect(st["panels"][0]["buttons"] == 2, f"painel errado: {st['panels']}")
        b.click_rect(b.member_row(bid))
        b.wait(lambda st: st["panel_open"], 5, "os controles abrirem com o clique no bot")
        b.screenshot(os.path.join(shots, "painel_aberto.png"))
        b.click(f"##eb{bid ^ 0x5A000000}_0")
        b.wait(lambda st: any(pn["title"] == "Painel 1" and "Bia em #geral (painel: True)" in pn["description"] for pn in st["panels"]), 10, "o clique chegar no bot e o painel mudar")
        b.key("Escape")
        # de outro canal: o bot fica em "bots em outros canais" e o painel continua valendo
        b.click("##chatin")
        time.sleep(0.2)
        b.type("/join outro\n")
        b.wait(lambda st: st["channel"] == "outro", 5, "a Bia ir pro #outro")
        b.click_rect(b.member_row(bid), button=3)
        time.sleep(0.3)
        b.screenshot(os.path.join(shots, "menu_bot.png"))
        b.click(contains="###mbotpanel")
        b.wait(lambda st: st["panel_open"], 5, "os controles abrirem pelo menu")
        b.click(f"##eb{bid ^ 0x5A000000}_0")
        b.wait(lambda st: any(pn["title"] == "Painel 2" and "#outro" in pn["description"] for pn in st["panels"]), 10, "o clique de outro canal chegar")
        b.key("Escape")
        # a barra: esquerda, direita, recolhida, aberta, embaixo de novo
        b.click("##dockgrip")
        b.wait(lambda st: st["dock_side"] == 1, 5, "a barra ir pra esquerda")
        b.screenshot(os.path.join(shots, "barra_esquerda.png"))
        b.click("##dockgrip")
        b.wait(lambda st: st["dock_side"] == 2, 5, "a barra ir pra direita")
        b.click("##dockmini")
        b.wait(lambda st: st["dock_mini"], 5, "a barra recolher")
        b.screenshot(os.path.join(shots, "barra_recolhida.png"))
        b.click("##dockmini")
        b.wait(lambda st: not st["dock_mini"], 5, "a barra abrir")
        b.click("##dockgrip")
        b.wait(lambda st: st["dock_side"] == 0, 5, "a barra voltar pra baixo")
        b.screenshot(os.path.join(shots, "barra_embaixo.png"))
        # arrastando de verdade (as zonas acesas por cima de tudo: o 3.9.1 caía
        # aqui com SIGSEGV, o clique sozinho nunca desenhava as zonas)
        # o palco fica entre a lista (esquerda) e o chat (direita)
        split = b.find("##panelsplit")
        right_x = split["vx0"] - 40
        side_split = b.find("##sidesplit", need=False, timeout=0.5)
        left_x = (side_split["vx1"] + 30) if side_split else 30
        for side, tx in ((1, left_x), (2, right_x), (0, (left_x + right_x) / 2)):
            g = b.find("##dockgrip")
            gx, gy = (g["vx0"] + g["vx1"]) / 2, (g["vy0"] + g["vy1"]) / 2
            drag_abs(b, gx, gy, tx, 300, steps=12)
            b.wait(lambda st: st["dock_side"] == side, 5, f"a barra arrastada pro lado {side}")
        b.screenshot(os.path.join(shots, "barra_arrastada.png"))
        # o bot sai: o painel some
        bot.terminate()
        b.wait(lambda st: not st["panels"], 10, "o painel sumir quando o bot sai")
        log("painel do bot de qualquer canal (lista, clique e menu) e a barra de controles nos três lados")


@test
def bot_de_outro_canal():
    """Bot em outro canal aparece no painel ("bots em outros canais") e o clique direito → "Chamar pra minha call" traz ele (um /msg !join por baixo)."""
    with Session("botlonge") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw"], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..")
        s.spawn("bot", [sys.executable, os.path.join(root, "bots", "telao", "telao.py"), f"telinha://127.0.0.1:{p}#pw", "--channel", "cinema"], {"HOME": s.base, "PATH": os.environ["PATH"]})
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        st = b.wait(lambda st: st["status"] == "connected" and any(m["name"] == "Telão" for m in st["room_bots"]), 15, "o Telão na lista de bots de outros canais")
        bot = next(m for m in st["room_bots"] if m["name"] == "Telão")
        expect(not any(m["id"] == bot["id"] for m in st["members"]), "o bot de outro canal entrou na lista da call")
        b.screenshot(os.path.join(s.base, "bots_longe.png"))
        # o menu do clique direito tem a opção; o botão "Chamar" na linha faz o mesmo à vista
        b.click_rect(b.member_row(bot["id"]), button=3)
        b.find("###mbotjoin")
        b.key("Escape")
        b.click("##botcall", within=b.member_row(bot["id"]))
        b.wait(lambda st: any(m["id"] == bot["id"] and m["bot"] for m in st["members"]) and not st["room_bots"], 10, "o Telão vir pra call da Bia")
        log("bot de outro canal listado e chamado pra call pelo botão da linha")


@test
def identidade_servidor():
    """Identidade do servidor: o convite leva a impressão e quem entra por ele confere; convite com impressão errada não entra; num servidor dedicado, a primeira vez é lembrada e, se a chave mudar, o app avisa e só entra depois de confiar na nova."""
    with Session("identidade") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw"])
        st = a.wait(lambda st: st["status"] == "connected" and st["id_state"] == "verified", 10, "a sala com identidade")
        fp = st["server_fp"]
        a.click("##invite")
        st = a.wait(lambda st: st["clipboard"].startswith("telinha://") and f"!{fp}#pw" in st["clipboard"], 3, "o convite com a impressão")
        inv = st["clipboard"]
        b = s.app("b", 92, [], config={"name": "Bia"})
        b.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        b.fill("##addr", inv)
        b.click("Entrar##go")
        b.wait(lambda st: st["status"] == "connected" and st["id_state"] == "verified" and st["server_fp"] == fp, 10, "a Bia entrar conferindo a identidade")
        # convite com a impressão de outro servidor: não entra (e não mostra o botão de confiar)
        bad = inv.replace(f"!{fp}", "!" + ("a" * 24))
        c = s.app("c", 93, [], config={"name": "Caio"})
        c.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        c.fill("##addr", bad)
        c.click("Entrar##go")
        c.wait(lambda st: st["screen"] == "home" and "convite" in st["home_error"], 10, "recusar a identidade errada")
        expect(c.find("###trustid", timeout=0.5, need=False) is None, "botão de confiar com impressão errada no convite")

        # servidor dedicado: a primeira identidade fica lembrada; trocou a chave, avisa
        p2 = port()
        k1, k2 = os.path.join(s.base, "k1.key"), os.path.join(s.base, "k2.key")
        env = {k: os.environ[k] for k in ("HOME", "PATH")}
        srv = s.spawn("srv1", [SERVER, "--porta", str(p2), "--chave", k1], env)
        time.sleep(0.6)
        d = s.app("d", 94, [], config={"name": "Davi"})
        d.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        d.fill("##addr", f"127.0.0.1:{p2}")
        d.click("Entrar##go")
        st = d.wait(lambda st: st["status"] == "connected" and st["id_state"] == "verified", 10, "entrar e lembrar a identidade")
        fp1 = st["server_fp"]
        # logo depois de entrar a cápsula ainda está aparecendo: o clique pode cair antes do botão
        for tentativa in range(3):
            d.click("##leave")
            try:
                d.wait(lambda st: st["screen"] == "home", 3, "sair")
                break
            except QAError:
                if tentativa == 2:
                    raise
        s.stop_proc(srv)
        srv = s.spawn("srv2", [SERVER, "--porta", str(p2), "--chave", k2], env)
        time.sleep(0.6)
        d.click("Entrar##go")
        d.wait(lambda st: st["screen"] == "home" and "mudou" in st["home_error"], 10, "avisar que a identidade mudou")
        d.click(contains="###trustid")
        st = d.wait(lambda st: st["status"] == "connected" and st["id_state"] == "verified", 10, "entrar depois de confiar na nova")
        expect(st["server_fp"] != fp1, "a impressão devia ser outra")


@test
def sala_controles():
    """Sala: convite, chat (Enter e botão), esconder/mostrar chat, surdo, configurações, compartilhar tela, assistir pelas pílulas do topo e pelo card, modo cinema, F11."""
    with Session("controles") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw1"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--senha", "pw1"])
        bid = b.wait(lambda st: st["status"] == "connected", 10, "o Bruno entrar")["my_id"]
        aid = b.member_id("Ana")
        # convite: quem hospeda copia todos os caminhos que tem (rede local, IPv6 se tiver);
        # sem nenhum que chegue de fora, é avisado do link público
        a.click("##invite")
        st = a.wait(lambda st: st["clipboard"].startswith("telinha://") and st["clipboard"].endswith("#pw1") and st["toasts"], 3, "o convite de quem hospeda")
        expect(any("link público" in t or "caminhos" in t for t in st["toasts"]), f"aviso inesperado: {st['toasts']}")
        expect(f":{p}" in st["clipboard"], f"convite sem a porta da sala: {st['clipboard']}")
        b.click("##invite")
        b.wait(lambda st: invite_addrs(st["clipboard"], "pw1") == [f"127.0.0.1:{p}"], 3, "o convite na área de transferência")
        # chat: Enter e o botão de enviar
        b.click("##chatin")
        b.type("ola sala\n")
        a.wait(lambda st: any(c["text"] == "ola sala" and c["from"] == bid for c in st["chat"]), 5, "a mensagem chegar (Enter)")
        b.type("segunda")
        b.click("##send")
        a.wait(lambda st: any(c["text"] == "segunda" for c in st["chat"]), 5, "a mensagem chegar (botão)")
        b.wait(lambda st: st["chat_input"] == "", 3, "a caixa esvaziar")
        # esconder e mostrar o chat
        b.click("##hidechat")
        b.wait(lambda st: not st["chat_visible"] and not st["cfg"]["show_chat"], 3, "esconder o chat")
        a.click("##chatin")
        a.type("enquanto escondido\n")
        b.wait(lambda st: st["chat_unread"] >= 1, 5, "contar mensagem não lida")
        b.click("##chatbtn")
        b.wait(lambda st: st["chat_visible"] and st["chat_unread"] == 0, 3, "mostrar o chat")
        # surdo
        b.click("##deaf")
        b.wait(lambda st: st["deaf"], 3, "ficar surdo")
        a.wait(lambda st: any(m["id"] == bid and m["flags"] & 16 for m in st["members"]), 5, "a sala ver o surdo")
        b.click("##deaf")
        b.wait(lambda st: not st["deaf"], 3, "voltar a ouvir")
        # configurações
        b.click("##gear")
        b.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        before = b.state()["cfg"]
        for page, label, key in [("geral", "Mostrar estatísticas sempre", "stats_always"), ("voz", "Sons de aviso", "sounds"),
                                 ("voz", "Entrar na sala com o microfone ligado", "mic_on_join"), ("voz", "Supressão de ruído", "noise_suppression"),
                                 ("voz", "Cancelamento de eco", "echo_cancellation")]:
            b.click(f"##cfg-{page}")
            b.click(contains=label)
            b.wait(lambda st, k=key, v=before[key]: st["cfg"][k] != v, 3, f"marcar {label}")
        b.drag("##sens", 0.5, 0.9)
        b.wait(lambda st: st["cfg"]["voice_sensitivity"] > 70, 3, "a sensibilidade subir")
        b.click("##cfg-geral")
        b.fill("##sname", "Bruno2")
        settings_click(b, "Fechar")
        b.wait(lambda st: not st["settings_modal"] and st["cfg"]["name"] == "Bruno2", 3, "fechar as configurações")
        ini = open(os.path.join(b.cfg, "telinha", "config.ini")).read()
        expect("name=Bruno2" in ini and "stats_always=1" in ini, "configuração não foi salva no arquivo")
        # compartilhar tela: modal, opções, cancelar, ao vivo, aplicar, parar
        a.click(contains="Compartilhar tela##share")
        a.wait(lambda st: st["share_modal"], 3, "abrir o compartilhar tela")
        a.click("Jogo e vídeo")
        # resolução, q/s, qualidade, cursor e placa ficam no "Avançado" (dobrado)
        a.click("##shareadvbtn")
        time.sleep(0.3)  # o modal cresce e se recentraliza
        a.click("720p")
        a.click("15")
        a.wait(lambda st: st["cfg"]["mode"] == 1 and st["cfg"]["resolution"] == 2 and st["cfg"]["fps"] == 15, 3, "as opções mudarem")
        # a qualidade fica no fim da área que rola
        o = a.find("720p", window="Compartilhar")
        a.scroll(*a._abs(o, 0.5, 0.5), -3)
        time.sleep(0.3)
        a.drag("##q", 0.5, 0.95)
        a.wait(lambda st: st["cfg"]["quality"] > 85, 3, "a qualidade subir")
        c0 = a.state()["cfg"]
        # as opções rolam (os botões ficam fixos embaixo): desce até as caixas de marcar
        q = a.find("##q")
        a.scroll(*a._abs(q, 0.5, 0.5), -8)
        time.sleep(0.3)
        a.click(contains="Mostrar o cursor")
        a.click("##audio")
        a.click("Sem som", window="##Combo")
        a.click(contains="Usar a placa de vídeo")
        a.wait(lambda st: st["cfg"]["cursor"] != c0["cursor"] and st["cfg"]["audio"] != c0["audio"] and st["cfg"]["hardware"] != c0["hardware"], 3, "as caixas de marcar")
        a.click("Cancelar", window="Compartilhar")
        a.wait(lambda st: not st["share_modal"] and st["sharer"] is None, 3, "cancelar sem transmitir")
        a.click(contains="Compartilhar tela##share")
        a.click(contains="###golive", window="Compartilhar")
        a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 15, "ficar ao vivo")
        a.click("##share")
        a.click("Aplicar")
        a.toasted("Configurações aplicadas")
        # Bruno assiste pela lista de Pessoas e para; depois pelo card do palco
        b.show_people()
        b.click("live")
        b.wait(lambda st: any(v["stream"] == aid for v in st["views"]), 5, "assistir pela barra lateral")
        b.click("live")
        b.wait(lambda st: not st["views"], 5, "parar de assistir pela barra lateral")
        b.click("card")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 15, "assistir pelo card")
        # modo cinema (duplo clique) e Esc
        tile = b.tile(aid)
        b.click_at(*[int(x) for x in (b.items()[0][0] + (tile[0] + tile[2]) / 2, b.items()[0][1] + (tile[1] + tile[3]) / 2)], double=True)
        b.wait(lambda st: st["theater"] and st["fullscreen"], 3, "modo cinema")
        b.key("Escape")
        b.wait(lambda st: not st["theater"] and not st["fullscreen"], 3, "sair do modo cinema")
        b.key("F11")
        b.wait(lambda st: st["fullscreen"], 3, "tela cheia (F11)")
        b.key("F11")
        b.wait(lambda st: not st["fullscreen"], 3, "sair da tela cheia")
        # volume da voz de alguém, só pra mim
        b.click_rect(b.member_row(aid), button=3)
        b.click(contains="Silenciar pra mim")
        b.wait(lambda st: any(m["id"] == aid and m["voice_volume"] == 0 for m in st["members"]), 3, "silenciar a voz da Ana pra mim")
        b.click_rect(b.member_row(aid), button=3)
        b.click(contains="Voltar a ouvir")
        b.wait(lambda st: any(m["id"] == aid and m["voice_volume"] == 1 for m in st["members"]), 3, "voltar a ouvir a Ana")
        # parar a transmissão pelo modal
        a.click("##share")
        a.click("Parar")
        a.wait(lambda st: st["sharer"] is None, 5, "parar de transmitir")
        b.wait(lambda st: not st["views"], 5, "o Bruno parar de ver a Ana")


@test
def upnp_e_tunel_proprio():
    """Card 'galera de fora': porta no roteador (roteador de mentira), túnel próprio (copiar comandos e convite), link público que falha."""
    with Session("upnp") as s:
        udp, http = port(), port()
        s.spawn("igd", [sys.executable, os.path.join(os.path.dirname(__file__), "mockigd.py"), str(udp), str(http), os.path.join(s.base, "igd.log")], dict(os.environ))
        time.sleep(0.5)
        p, dead = port(), port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw2"], extra_env={"TELINHA_UPNP_SSDP": f"127.0.0.1:{udp}"},
                  config={"tunnel_host": f"127.0.0.1:{dead}"})
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        host_path(a, "Abrir porta no roteador")
        st = a.wait(lambda st: st["upnp"] and st["upnp"]["state"] == "ready", 10, "o roteador abrir a porta")
        expect(st["upnp"]["addr"] == f"203.0.113.7:{p}", f"endereço errado: {st['upnp']}")
        a.click(contains="Copiar convite##upnp")
        # o convite leva o IP de fora entre os caminhos (rede local primeiro: na mesma casa é o mais rápido)
        a.wait(lambda st: f"203.0.113.7:{p}" in (invite_addrs(st["clipboard"], "pw2") or []), 3, "o convite com o IP de fora")
        a.click(contains="Fechar porta")
        a.wait(lambda st: st["upnp"] is None, 3, "fechar a porta")
        time.sleep(1)
        expect("DeletePortMapping" in open(os.path.join(s.base, "igd.log")).read(), "a porta não foi fechada no roteador")
        # link público com o servidor do túnel fora do ar: falha, tenta de novo, fecha
        host_path(a, "Criar link público")
        a.wait(lambda st: st["tunnel"] and st["tunnel"]["state"] == "failed", 10, "o link público falhar")
        a.click(contains="Tentar de novo")
        a.wait(lambda st: st["tunnel"] is not None, 3, "tentar de novo")
        a.wait(lambda st: st["tunnel"]["state"] == "failed", 10, "falhar de novo")
        a.click("Fechar##tunel")
        a.wait(lambda st: st["tunnel"] is None, 3, "fechar o aviso")
        # túnel próprio: comandos e convite com o endereço digitado (embaixo, no palco que rola)
        achar_rolando(a, label="##own")
        a.click("##own")
        a.wait(lambda st: st["own_tunnel_open"], 3, "abrir o túnel próprio")
        time.sleep(0.3)
        achar_rolando(a, label="##cp")
        a.click("##cp")
        a.wait(lambda st: st["clipboard"].startswith("ngrok tcp ") or st["clipboard"].startswith("bore ") or st["clipboard"].startswith("ssh "), 3, "copiar um comando")
        achar_rolando(a, label="##pub")
        a.fill("##pub", "0.tcp.sa.ngrok.io:12345")
        achar_rolando(a, contains="Copiar convite##proprio")
        a.click(contains="Copiar convite##proprio")
        a.wait(lambda st: "0.tcp.sa.ngrok.io:12345" in (invite_addrs(st["clipboard"], "pw2") or []), 3, "o convite do túnel próprio")
        # o guia com os outros jeitos (no teste o link só é anotado)
        achar_rolando(a, label="###guia")
        a.click("###guia")
        a.wait(lambda st: "docs/CONNECTING" in st["opened"], 3, "abrir o guia de conexão")


@test
def natpmp_sem_upnp():
    """Roteador sem UPnP mas com NAT-PMP (de mentira): 'Abrir porta no roteador' cai pro NAT-PMP, abre TCP e UDP, o convite leva o IP de fora e fechar devolve a porta."""
    with Session("natpmp") as s:
        pmp, dead = port(), port()
        logf = os.path.join(s.base, "pmp.log")
        s.spawn("pmp", [sys.executable, os.path.join(os.path.dirname(__file__), "mockpmp.py"), str(pmp), logf], dict(os.environ))
        time.sleep(0.5)
        p = port()
        # o UPnP vai pra uma porta onde ninguém responde; o NAT-PMP, pro de mentira
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw3"], extra_env={"TELINHA_UPNP_SSDP": f"127.0.0.1:{dead}", "TELINHA_NATPMP": f"127.0.0.1:{pmp}"})
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        host_path(a, "Abrir porta no roteador")
        st = a.wait(lambda st: st["upnp"] and st["upnp"]["state"] != "working", 15, "abrir a porta (UPnP sem resposta, depois NAT-PMP)")
        expect(st["upnp"]["state"] == "ready" and st["upnp"]["addr"] == f"203.0.113.8:{p}", f"não abriu pelo NAT-PMP: {st['upnp']}")
        lines = open(logf).read()
        expect(f"mapeia tcp {p}->{p}" in lines and f"mapeia udp {p}->{p}" in lines, f"pedidos: {lines!r}")
        a.click(contains="Copiar convite##upnp")
        a.wait(lambda st: f"203.0.113.8:{p}" in (invite_addrs(st["clipboard"], "pw3") or []), 3, "o convite com o IP de fora")
        a.click(contains="Fechar porta")
        a.wait(lambda st: st["upnp"] is None, 3, "fechar a porta")
        for _ in range(30):
            if "apaga tcp" in open(logf).read():
                break
            time.sleep(0.2)
        expect("apaga tcp" in open(logf).read() and "apaga udp" in open(logf).read(), "a porta não foi devolvida ao roteador")


@test
def reconexao():
    """Servidor dedicado cai e volta: o app reconecta sozinho; 'Tentar agora' e 'Sair' na tela de queda."""
    import subprocess
    from telinha_qa import SERVER
    with Session("reconexao") as s:
        p = port()
        srv = s.spawn("srv", [SERVER, "-p", str(p), "-n", "Dedicado"], dict(os.environ))
        time.sleep(0.5)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}"])
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        s.stop_proc(srv)
        a.wait(lambda st: st["reconnect"]["attempt"] >= 1, 10, "começar a reconectar")
        a.click("Tentar agora")
        a.wait(lambda st: st["reconnect"]["attempt"] >= 2, 10, "tentar de novo na hora")
        s.spawn("srv2", [SERVER, "-p", str(p), "-n", "Dedicado"], dict(os.environ))
        a.wait(lambda st: st["status"] == "connected" and st["reconnect"]["attempt"] == 0, 30, "reconectar sozinho")
        a.toasted("Reconectado")
        # cai de novo e a pessoa desiste
        for name, pr in list(s.procs):
            if name == "srv2":
                s.stop_proc(pr)
        a.wait(lambda st: st["reconnect"]["waiting"], 10, "esperar a próxima tentativa")
        a.click("Sair")
        a.wait(lambda st: st["screen"] == "home", 5, "voltar pro início")


@test
def conectando_cancelar():
    """'Conectando...' numa sala que não responde: Cancelar volta pro início."""
    import socket
    with Session("conectando") as s:
        p = port()
        ls = socket.socket()
        ls.bind(("127.0.0.1", p))
        ls.listen(5)  # aceita a conexão e nunca responde
        try:
            a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}"])
            a.wait(lambda st: st["status"] == "connecting", 5, "ficar conectando")
            time.sleep(1)
            a.click("Cancelar")
            a.wait(lambda st: st["screen"] == "home", 5, "cancelar")
        finally:
            ls.close()


@test
def microfone():
    """Microfone (no áudio privado, entrada de mentira): botão, Ctrl+M, Ctrl+D, a sala vê o estado."""
    with Session("microfone", audio=True) as s:
        s.fake_mic()
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}"])
        aid = a.wait(lambda st: st["status"] == "connected", 10, "entrar")["my_id"]
        b.wait(lambda st: st["status"] == "connected", 10, "o Bruno entrar")
        a.click("##mic")
        a.wait(lambda st: st["mic"], 5, "ligar o microfone")
        b.wait(lambda st: any(m["id"] == aid and m["flags"] & 8 for m in st["members"]), 5, "a sala ver o microfone ligado")
        a.key("m", ctrl=True)
        a.wait(lambda st: not st["mic"], 3, "Ctrl+M desligar")
        a.key("m", ctrl=True)
        a.wait(lambda st: st["mic"], 3, "Ctrl+M ligar")
        a.key("d", ctrl=True)
        a.wait(lambda st: st["deaf"] and not st["mic"], 3, "Ctrl+D surdo (desliga o microfone)")
        a.click("##mic")
        a.wait(lambda st: not st["deaf"] and st["mic"], 3, "ligar o microfone tira o surdo")


@test
def ctrl_m_como_atalho():
    """Ctrl+M configurado também como atalho do microfone: um aperto liga uma vez só (o atalho e o Ctrl+M de sempre não se desfazem)."""
    with Session("ctrlm", audio=True) as s:
        s.fake_mic()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(port())], config={"hk_mic": "77,0,-1,1"})
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        expect(a.state()["cfg"]["hk_mic"] == 77, "o atalho Ctrl+M não foi lido da configuração")
        time.sleep(0.6)
        for quer in (True, False, True):
            a.key("m", ctrl=True)
            a.wait(lambda st: st["mic"] == quer, 3, f"Ctrl+M {'ligar' if quer else 'desligar'}")
            time.sleep(0.8)
            expect(a.state()["mic"] == quer, "o mesmo aperto ligou e desligou o microfone")


@test
def apertar_pra_falar():
    """Apertar pra falar: escolhe a tecla nas configurações; segurando, a voz sai (mesmo com o microfone em silêncio); soltando, para."""
    with Session("ptt", audio=True) as s:
        s.fake_mic()
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}"])
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        b.wait(lambda st: st["status"] == "connected", 10, "o Bruno entrar")
        a.click("##mic")
        a.wait(lambda st: st["mic"], 5, "ligar o microfone")
        time.sleep(1)
        expect(not a.state()["speaking"], "o portão abriu sozinho com o microfone em silêncio")
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-voz")
        a.click("Apertar pra falar")
        a.wait(lambda st: st["cfg"]["voice_ptt"], 3, "ligar o apertar pra falar")
        a.click("##pttkey")
        time.sleep(0.3)
        a.key("g")
        a.wait(lambda st: st["cfg"]["ptt_key"] == 71, 3, "escolher a tecla G")
        settings_click(a, "Fechar")
        a.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        time.sleep(0.5)
        expect(not a.state()["speaking"], "falando sem apertar a tecla")
        a.key_down("g")
        try:
            a.wait(lambda st: st["speaking"], 3, "a voz sair com a tecla apertada")
            time.sleep(1)
            expect(a.state()["speaking"], "parou de falar com a tecla ainda apertada")
        finally:
            a.key_up("g")
        a.wait(lambda st: not st["speaking"], 3, "parar de falar ao soltar")
        # sem o telinha em foco (como com o jogo na frente): o teclado não vai
        # pra janela nenhuma; só a leitura global (XQueryKeymap) vê a tecla
        from Xlib import X as XX
        a.d.set_input_focus(XX.NONE, XX.RevertToNone, XX.CurrentTime)
        a.d.sync()
        time.sleep(0.5)
        a.key_down("g")
        try:
            a.wait(lambda st: st["speaking"], 3, "a voz sair com outro programa em foco")
        finally:
            a.key_up("g")
        a.wait(lambda st: not st["speaking"], 3, "parar de falar ao soltar (sem foco)")
        ini = open(os.path.join(a.cfg, "telinha", "config.ini")).read()
        expect("voice_ptt=1" in ini and "ptt_key=71" in ini, "não salvou o apertar pra falar")


def drag_abs(app, x0, y0, x1, y1, steps=10):
    """Arrasta de (x0, y0) até (x1, y1), coordenadas da janela."""
    win, _ = app.items()
    app.move(win[0] + x0, win[1] + y0)
    app.press()
    for i in range(1, steps + 1):
        app.move(win[0] + x0 + (x1 - x0) * i / steps, win[1] + y0 + (y1 - y0) * i / steps)
    app.release()


@test
def recorte_e_desenho():
    """Transmitir só um pedaço da tela (arrastando na própria prévia) e desenhar por cima (quem assiste desenha, quem transmite vê)."""
    with Session("recorte") as s:
        p = port()
        # resolução conferida: sem o ajuste ao tamanho em que a Bia vê
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], config={"view_size": 0})
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        st = ana.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["w"] > 0, 10, "a Ana transmitindo")
        full_w, full_h = st["sharer"]["w"], st["sharer"]["h"]
        # recorte: a metade do meio
        t = ana.tile(0)  # a própria prévia
        ana.click("##crop", within=t, hover_first=center(t))
        time.sleep(0.8)
        t = ana.tile(0)
        w, h = t[2] - t[0], t[3] - t[1]
        drag_abs(ana, t[0] + w * 0.25, t[1] + h * 0.25, t[0] + w * 0.75, t[1] + h * 0.75)
        st = ana.wait(lambda st: st["sharer"]["w"] < full_w * 0.6 and st["crop"][0] > 0.2, 10, "a transmissão virar só o pedaço")
        log(f"recortado: {st['sharer']['w']}x{st['sharer']['h']} (era {full_w}x{full_h}), recorte {st['crop']}")
        bia.wait(lambda st: any(v["stream"] == aid and v["w"] < full_w * 0.6 for v in st["views"]), 10, "a Bia ver só o pedaço")
        # botão direito no modo recorte: tela inteira de novo
        t = ana.tile(0)
        ana.click("##crop", within=t, hover_first=center(t))
        time.sleep(1.5)
        # escolhendo de novo: a prévia da Ana mostra tudo, mas quem assiste continua só com o pedaço
        st = bia.state()
        vw = next(v for v in st["views"] if v["stream"] == aid)["w"]
        expect(vw < full_w * 0.6, f"a Bia viu a tela inteira enquanto a Ana escolhia o recorte: {vw}")
        t = ana.tile(0)
        ana.click_rect(t, button=3)
        ana.wait(lambda st: st["sharer"]["w"] == full_w and st["crop"] == [0, 0, 1, 1], 10, "voltar pra tela inteira")
        # desenho: a Bia risca, a Ana vê o traço da Bia na transmissão dela
        bid = ana.member_id("Bia")
        t = bia.tile(aid)
        bia.click("##draw", within=t, hover_first=center(t))
        t = bia.tile(aid)
        w, h = t[2] - t[0], t[3] - t[1]
        drag_abs(bia, t[0] + w * 0.3, t[1] + h * 0.5, t[0] + w * 0.7, t[1] + h * 0.6, steps=16)
        st = ana.wait(lambda st: any(x["from"] == bid and x["stream"] == aid and x["n"] >= 3 for x in st["strokes"]), 5, "a Ana ver o traço da Bia")
        log(f"traços na Ana: {st['strokes']}")
        bia.wait(lambda st: any(x["stream"] == aid for x in st["strokes"]), 2, "a Bia ver o próprio traço")
        # some sozinho
        ana.wait(lambda st: not st["strokes"], 10, "o traço sumir")


@test
def pincel():
    """Pincel: cor e espessura escolhidas na paleta chegam em quem vê; esconder os desenhos dos outros (só do meu lado); o admin tira o pincel (os traços somem, o botão para de funcionar, volta silenciado se reconectar) e devolve."""
    with Session("pincel") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        ana.wait(lambda st: st["status"] == "connected" and st["sharer"] and st["sharer"]["state"] == "live", 15, "a Ana ao vivo")
        aid = ana.state()["my_id"]
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        bid = ana.member_id("Bia")
        time.sleep(1.5)  # o quadro assentar (o tamanho muda logo depois de começar a assistir)
        t = bia.tile(aid)
        bia.click("##draw", within=t, hover_first=center(t))
        bia.wait(lambda st: st["drawing"], 3, "o pincel ligar")
        bia.click("##dcol3")
        bia.click("##dsize2")
        bia.wait(lambda st: st["draw_color"] == 3 and st["draw_size"] == 2, 3, "a cor e a espessura")
        t = bia.tile(aid)
        w, h = t[2] - t[0], t[3] - t[1]
        drag_abs(bia, t[0] + w * 0.3, t[1] + h * 0.3, t[0] + w * 0.6, t[1] + h * 0.4, steps=16)
        st = ana.wait(lambda st: any(x["from"] == bid and x["n"] >= 3 for x in st["strokes"]), 5, "a Ana ver o traço da Bia")
        x = next(x for x in st["strokes"] if x["from"] == bid)
        expect(x["color"] == 3 and x["size"] == 2, f"estilo errado: {x}")
        # a Ana esconde os desenhos dos outros: o traço continua guardado, mas não aparece
        ana.wait(lambda st: st["strokes_drawn"] > 0, 3, "o traço desenhado na Ana")
        t = ana.tile(0)
        ana.click("##draw", within=t, hover_first=center(t))
        ana.click("##dothers")
        ana.wait(lambda st: not st["show_drawings"] and st["strokes_drawn"] == 0 and st["strokes"], 3, "esconder os desenhos dos outros")
        ana.click("##dothers")
        ana.wait(lambda st: st["show_drawings"], 3, "mostrar de novo")
        ana.click("##draw", within=ana.tile(0), hover_first=center(ana.tile(0)))
        # o admin (a Ana) tira o pincel da Bia: o traço some na hora pra todo mundo
        drag_abs(bia, t[0] + w * 0.3, t[1] + h * 0.5, t[0] + w * 0.6, t[1] + h * 0.6, steps=8)
        ana.click_rect(ana.member_row(bid), button=3)
        ana.click(contains="###adraw")
        bia.wait(lambda st: not st["drawing"] and any("pincel" in x for x in st["toasts"]), 5, "a Bia perder o pincel")
        ana.wait(lambda st: not any(x["from"] == bid for x in st["strokes"]), 5, "os traços da Bia sumirem")
        # e não consegue mais desenhar
        t = bia.tile(aid)
        bia.click("##draw", within=t, hover_first=center(t))
        time.sleep(0.5)
        expect(not bia.state()["drawing"], "a Bia ligou o pincel sem permissão")
        # devolve
        ana.click_rect(ana.member_row(bid), button=3)
        ana.click(contains="###adraw")
        bia.wait(lambda st: any("devolveu" in x for x in st["toasts"]), 5, "a Bia ganhar o pincel de volta")
        bia.click("##draw", within=bia.tile(aid), hover_first=center(bia.tile(aid)))
        bia.wait(lambda st: st["drawing"], 3, "o pincel ligar de novo")


@test
def convite_colado():
    """Convite copiado (em outro app) já aparece preenchido em 'Entrar numa sala' ao abrir o telinha, com a impressão do servidor guardada; convite colado no campo do nome vai pro endereço (a senha não vira o nome)."""
    with Session("colar") as s:
        p = port()
        srv = s.app("srv", 91, ["--nome", "Dono", "--criar", str(p), "--senha", "abc123"])
        srv.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        a = s.app("a", 92, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "abc123"])
        a.wait(lambda st: st["status"] == "connected", 10, "a Ana entrar")
        a.click("##invite")
        a.wait(lambda st: invite_addrs(st["clipboard"], "abc123") == [f"127.0.0.1:{p}"], 3, "o convite copiado")
        # outro telinha abre na mesma tela (mesma área de transferência)
        inv = a.state()["clipboard"]
        fp = inv.split("!")[1].split("#")[0]
        b = s.app("b", 92, [])
        b.wait(lambda st: st["cfg"]["join_addr"] == f"127.0.0.1:{p}" and st["cfg"]["join_pass"] == "abc123" and st["cfg"]["join_fp"] == fp, 5, "o convite aparecer preenchido (com a impressão)")
        b.click("Entrar##go")
        b.wait(lambda st: st["status"] == "connected" and st["id_state"] == "verified", 10, "entrar conferindo a impressão")
        # convite colado no campo do nome: sai do nome e vai pro endereço
        c = s.app("c", 93, [])
        c.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        time.sleep(1.0)  # a tela inicial entra animada (e a janela recém-aberta às vezes perde as primeiras teclas)
        c.fill("##name", f"telinha://127.0.0.1:{p}#x")
        c.key("Tab")
        c.wait(lambda st: st["cfg"]["name"] == "" and st["cfg"]["join_addr"] == f"127.0.0.1:{p}" and st["cfg"]["join_pass"] == "x", 5, "o convite sair do nome e ir pro endereço")
        # não coube inteiro (o campo é curto): a senha cortada não é usada
        c.fill("##addr", "")
        c.fill("##name", f"telinha://127.0.0.1:{p}#abcdefgh")
        c.key("Tab")
        c.wait(lambda st: st["cfg"]["name"] == "" and st["cfg"]["join_addr"] == "" and st["cfg"]["join_pass"] == "x", 5, "o nome limpo sem usar o convite cortado")


@test
def zoom_e_ponteiro():
    """Zoom na transmissão (rodinha, seguir o cursor, voltar) e ponteiro 'olha aqui' chegando em quem transmite."""
    with Session("zoom") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        bid = b.state()["my_id"]
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 15, "ver a tela da Ana")
        tile = b.tile(aid)
        win = b.items()[0]
        cx, cy = win[0] + (tile[0] + tile[2]) / 2, win[1] + (tile[1] + tile[3]) / 2
        b.scroll(cx, cy, 3)
        st = b.wait(lambda st: next(t for t in st["tiles"] if t["stream"] == aid)["zoom"] > 1.8, 3, "aproximar com a rodinha")
        b.click("##follow", within=tile, hover_first=(cx - win[0], cy - win[1]))
        b.wait(lambda st: next(t for t in st["tiles"] if t["stream"] == aid)["follow"], 3, "seguir o cursor")
        b.click("##zoomreset", within=tile, hover_first=(cx - win[0], cy - win[1]))
        b.wait(lambda st: next(t for t in st["tiles"] if t["stream"] == aid)["zoom"] == 1, 3, "voltar sem zoom")
        # ponteiro: liga, aponta num canto e clica
        b.click("##pointer", within=tile, hover_first=(cx - win[0], cy - win[1]))
        b.wait(lambda st: st["pointer_tile"] == aid, 3, "ligar o ponteiro")
        px, py = win[0] + tile[0] + (tile[2] - tile[0]) * 0.25, win[1] + tile[1] + (tile[3] - tile[1]) * 0.75
        b.move(px, py)
        b.move(px + 3, py + 2)
        b.click_at(px + 3, py + 2)
        st = a.wait(lambda st: any(q["from"] == bid and q["stream"] == aid and q["flags"] & 1 and q["ping"] for q in st["pointers"]), 5, "a Ana ver o ponteiro e o clique do Bruno")
        q = next(q for q in st["pointers"] if q["from"] == bid)
        expect(abs(q["x"] / 65534 - 0.25) < 0.08 and abs(q["y"] / 65534 - 0.75) < 0.08, f"ponteiro no lugar errado: {q}")
        # clicar apontando não destaca o quadro
        expect(b.state()["focused"] is None, "o clique do ponteiro destacou o quadro")
        b.click("##pointer", within=tile, hover_first=(cx - win[0], cy - win[1]))
        b.wait(lambda st: st["pointer_tile"] == -1, 3, "desligar o ponteiro")
        a.wait(lambda st: all(not (q["from"] == bid and q["flags"] & 1) for q in st["pointers"]), 5, "o ponteiro sumir pra Ana")


@test
def notificacoes():
    """Notificação do sistema (D-Bus privado) com o telinha em segundo plano: chat, ao vivo; desligável."""
    with Session("notif", audio=True) as s:
        mon_log = os.path.join(s.base, "dbus.log")
        s.spawn("dbusmon", ["dbus-monitor", "--address", f"unix:path={s.runtime}/bus", "interface='org.freedesktop.Notifications'"], s.audio_env({}))
        time.sleep(0.5)
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}"])
        b.wait(lambda st: st["status"] == "connected", 10, "o Bruno entrar")
        expect(not b.state()["away"], "a janela começa em foco")
        # com foco: mensagem não notifica
        a.click("##chatin")
        a.type("com foco\n")
        b.wait(lambda st: any(c["text"] == "com foco" for c in st["chat"]), 5, "a mensagem chegar")
        time.sleep(0.4)
        expect(b.state()["notifications_sent"] == 0, "notificou com a janela em foco")
        b.unfocus()
        b.wait(lambda st: st["away"], 3, "o Bruno ir pra outra janela")
        time.sleep(2.1)
        a.click("##chatin")
        a.type("oi bruno\n")
        b.wait(lambda st: st["notifications_sent"] >= 1, 5, "notificar a mensagem")
        time.sleep(0.5)
        logtxt = open(os.path.join(s.base, "dbusmon.log"), errors="replace").read()
        expect('member=Notify' in logtxt and "oi bruno" in logtxt and "Ana" in logtxt, "a notificação não passou no D-Bus:\n" + logtxt[-800:])
        # Ana começa a transmitir: notifica
        n0 = b.state()["notifications_sent"]
        time.sleep(2.1)
        a.click(contains="Compartilhar tela##share")
        a.click(contains="###golive", window="Compartilhar")
        b.wait(lambda st: st["notifications_sent"] > n0, 10, "notificar o ao vivo")
        # desligada nas configurações: nada
        b.click("##gear")
        b.click(contains="Notificações com o telinha")
        b.wait(lambda st: not st["cfg"]["notifications"], 3, "desligar as notificações")
        settings_click(b, "Fechar")
        n1 = b.state()["notifications_sent"]
        time.sleep(2.1)
        a.click("##chatin")
        a.type("ninguem avisa\n")
        b.wait(lambda st: any(c["text"] == "ninguem avisa" for c in st["chat"]), 5, "a mensagem chegar")
        time.sleep(0.5)
        expect(b.state()["notifications_sent"] == n1, "notificou com as notificações desligadas")


def probe(path):
    """(quadros de vídeo, duração em s, tem som?) pelo ffprobe; erro de decodificação vira QAError."""
    import subprocess
    out = subprocess.run(["ffprobe", "-v", "error", "-count_frames", "-show_entries", "stream=codec_name,nb_read_frames:format=duration",
                          "-of", "json", path], capture_output=True, text=True, timeout=60)
    if out.returncode != 0:
        raise QAError(f"ffprobe falhou em {path}: {out.stderr[-400:]}")
    import json as _json
    j = _json.loads(out.stdout)
    frames = sum(int(st.get("nb_read_frames", 0)) for st in j["streams"] if st["codec_name"] == "h264")
    audio = any(st["codec_name"] == "opus" for st in j["streams"])
    dec = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-fps_mode", "passthrough", "-f", "null", "-"], capture_output=True, text=True, timeout=60)
    # o muxer nulo do ffmpeg põe vídeo de taxa variável num relógio grosso e
    # reclama de quadros próximos; isso não é erro do arquivo nem de decodificação
    errs = [ln for ln in dec.stderr.splitlines() if ln.strip() and "non monotonically increasing dts to muxer" not in ln and "Last message repeated" not in ln]
    if errs:
        raise QAError(f"ffmpeg reclamou de {path}: {chr(10).join(errs)[-400:]}")
    return frames, float(j["format"].get("duration", 0)), audio


@test
def clipes_e_gravacao():
    """Clipe dos últimos 30 s e gravação (de quem assiste e da própria transmissão), conferidos no ffprobe/ffmpeg."""
    with Session("clipes", audio=True) as s:
        s.play_tone()
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["clip_secs"] >= 3 for v in st["views"]), 20, "guardar uns segundos")
        tile = b.tile(aid)
        mid = center(tile)
        b.click("##clip", within=tile, hover_first=mid)
        st = b.wait(lambda st: st["last_saved"] and st["clip_jobs"] == 0 and os.path.exists(st["last_saved"]), 10, "salvar o clipe")
        frames, dur, has_audio = probe(st["last_saved"])
        log(f"clipe do Bruno: {frames} quadros, {dur:.1f} s, som={has_audio} ({os.path.basename(st['last_saved'])})")
        expect(frames >= 10 and dur >= 2.5 and has_audio, "clipe curto demais ou sem som")
        # gravação
        b.click("##rec", within=tile, hover_first=mid)
        b.wait(lambda st: any(v["stream"] == aid and v["recording"] for v in st["views"]), 3, "começar a gravar")
        time.sleep(4)
        b.click("##rec", within=tile, hover_first=mid)
        st = b.wait(lambda st: not any(v["recording"] for v in st["views"]), 3, "parar de gravar")
        rec = st["last_saved"]
        expect("_gravacao" in rec and os.path.exists(rec), f"gravação não apareceu: {rec}")
        frames, dur, has_audio = probe(rec)
        log(f"gravação do Bruno: {frames} quadros, {dur:.1f} s, som={has_audio}")
        # começa no clique (IDR pedido na hora): ~4 s, nada de antes
        expect(frames >= 10 and 3.0 <= dur <= 5.5 and has_audio, "gravação com duração errada ou sem som")
        # clipe da própria transmissão (quem transmite)
        atile = a.tile(0)
        a.click("##clip", within=atile, hover_first=center(atile))
        st = a.wait(lambda st: st["last_saved"] and st["clip_jobs"] == 0 and os.path.exists(st["last_saved"]), 10, "a Ana salvar o próprio clipe")
        frames, dur, has_audio = probe(st["last_saved"])
        log(f"clipe da Ana: {frames} quadros, {dur:.1f} s, som={has_audio}")
        expect(frames >= 10, "clipe da própria transmissão vazio")


@test
def clipe_curto():
    """Duração do clipe escolhida (15 s): com mais tempo guardado que isso, o clipe sai com ~15 s, não 30."""
    with Session("clipcurto") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"], config={"clip_secs": "15", "name": "Bruno"})
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a Ana")
        time.sleep(25)  # mais que os 15 s: o buffer tem que ficar perto de 15, não crescer até 30
        st = b.state()
        held = next(v for v in st["views"] if v["stream"] == aid)["clip_secs"]
        log(f"guardado depois de 25 s: {held:.1f} s")
        expect(12 <= held <= 27, f"guardando {held:.1f} s com o clipe em 15 s")
        tile = b.tile(aid)
        b.click("##clip", within=tile, hover_first=center(tile))
        st = b.wait(lambda st: st["last_saved"] and st["clip_jobs"] == 0 and os.path.exists(st["last_saved"]), 10, "salvar o clipe")
        frames, dur, _ = probe(st["last_saved"])
        log(f"clipe de 15 s: {frames} quadros, {dur:.1f} s")
        expect(14 <= dur <= 26, f"duração errada: {dur:.1f} s")


@test
def print_da_transmissao():
    """Print de uma transmissão: salva um PNG na resolução cheia (não a do quadradinho na tela)."""
    import struct
    with Session("print") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a Ana")
        # a Ana desce pro tamanho do quadro do Bruno logo no começo: espera assentar
        time.sleep(2.0)
        tile = b.tile(aid)
        b.click("##print", within=tile, hover_first=center(tile))
        st = b.wait(lambda st: st["last_saved"].endswith(".png") and os.path.exists(st["last_saved"]), 10, "salvar o print")
        v = next(v for v in st["views"] if v["stream"] == aid)
        with open(st["last_saved"], "rb") as f:
            head = f.read(24)
        expect(head[:8] == b"\x89PNG\r\n\x1a\n", "não é PNG")
        w, h = struct.unpack(">II", head[16:24])
        log(f"print: {w}x{h} ({os.path.basename(st['last_saved'])}), vídeo {v['w']}x{v['h']}")
        expect((w, h) == (v["w"], v["h"]), f"tamanho errado: {w}x{h}")
        b.toasted("Print salvo")


@test
def atalho_de_clipe():
    """Atalho global de clipe: escolhe a tecla nas configurações; apertando com outra janela em foco (o jogo), salva o clipe."""
    from Xlib import X as XX
    with Session("atalhoclipe") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["clip_secs"] >= 3 for v in st["views"]), 20, "guardar uns segundos")
        b.click("##gear")
        b.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        b.click("##cfg-atalhos")
        # com a máquina ocupada o clique às vezes chega depois da tecla: tenta de novo
        for tentativa in range(2):
            settings_click(b, "##clipkey")
            time.sleep(0.4)
            b.key("k")
            try:
                b.wait(lambda st: st["cfg"]["clip_key"] == 75, 3, "escolher a tecla K")
                break
            except QAError:
                if tentativa == 1:
                    raise
                b.key("Escape")
                time.sleep(0.3)
        settings_click(b, "Fechar")
        b.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        b.d.set_input_focus(XX.NONE, XX.RevertToNone, XX.CurrentTime)
        b.d.sync()
        time.sleep(0.5)
        b.key("k")
        st = b.wait(lambda st: st["last_saved"].endswith(".mp4") and st["clip_jobs"] == 0 and os.path.exists(st["last_saved"]), 10, "salvar o clipe pelo atalho")
        frames, dur, _ = probe(st["last_saved"])
        log(f"clipe pelo atalho: {frames} quadros, {dur:.1f} s")
        expect(frames >= 10, "clipe vazio")


@test
def atalhos_globais():
    """Página de atalhos: combinação com Ctrl+Shift, atalho de surdo valendo sem foco, a tecla que liga/desliga todos, duração livre do clipe."""
    from Xlib import X as XX
    with Session("atalhos") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)], config={"clips": 1, "clip_secs": 45})
        st = a.wait(lambda st: st["screen"] == "room", 10, "entrar na sala")
        expect(st["cfg"]["clip_secs"] == 45, f"duração livre do clipe não valeu: {st['cfg']['clip_secs']}")
        time.sleep(0.6)  # a sala acabou de abrir: deixa a interface assentar antes do clique
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-atalhos")
        # microfone: Ctrl+Shift+K
        settings_click(a, "##mickey")
        time.sleep(0.3)
        a.key("k", ctrl=True, shift=True)
        a.wait(lambda st: st["cfg"]["hk_mic"] == 75 and st["cfg"]["hk_mic_mods"] == 3, 3, "escolher Ctrl+Shift+K pro microfone")
        # surdo: D; liga/desliga todos: T
        settings_click(a, "##deafkey")
        time.sleep(0.3)
        a.key("d")
        a.wait(lambda st: st["cfg"]["hk_deaf"] == 68, 3, "escolher D pro surdo")
        settings_click(a, "##togglekey")
        time.sleep(0.3)
        a.key("t")
        a.wait(lambda st: st["cfg"]["hk_toggle"] == 84, 3, "escolher T pro liga/desliga")
        settings_click(a, "Fechar")
        a.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        ini = open(os.path.join(a.cfg, "telinha", "config.ini")).read()
        hk = " ".join(l for l in ini.splitlines() if l.startswith("hk_"))
        expect("hk_mic=75," in ini and "hk_deaf=68," in ini and "hk_toggle=84," in ini, f"atalhos não salvos: {hk}")
        # sem foco (o jogo na frente): D deixa surdo
        a.d.set_input_focus(XX.NONE, XX.RevertToNone, XX.CurrentTime)
        a.d.sync()
        time.sleep(0.5)
        a.key("d")
        a.wait(lambda st: st["deaf"], 3, "ficar surdo pelo atalho")
        time.sleep(0.5)
        a.key("d")
        a.wait(lambda st: not st["deaf"], 3, "voltar a ouvir pelo atalho")
        # T desliga todos: D não faz mais nada; T de novo liga
        time.sleep(0.5)
        a.key("t")
        a.wait(lambda st: not st["cfg"]["hotkeys_on"], 3, "desligar os atalhos pelo T")
        time.sleep(0.5)
        a.key("d")
        time.sleep(1.0)
        expect(not a.state()["deaf"], "o atalho de surdo valeu com os atalhos desligados")
        a.key("t")
        a.wait(lambda st: st["cfg"]["hotkeys_on"], 3, "ligar os atalhos de novo pelo T")
        time.sleep(0.5)
        a.key("d")
        a.wait(lambda st: st["deaf"], 3, "surdo de novo com os atalhos ligados")


@test
def transmissao_retoma_sozinha():
    """Transmissão que para sem a UI pedir (encoder morreu em silêncio, como no alt-tab do Windows): a UI percebe e retoma; 3 vezes por minuto, depois desiste com aviso."""
    with Session("retoma") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_TESTE_PARAR_SOZINHO": "3"})
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 15, "ver a Ana")
        a.toasted("retomando", 10)
        # depois da retomada a imagem volta pra quem assiste
        a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 10, "voltar ao vivo")
        a.toasted("parei de tentar", 30)
        st = a.wait(lambda st: st["sharer"] is None, 5, "desistir de retomar")
        log("retomou 3 vezes e desistiu na quarta")


@test
def minimizado_nao_sobe_miniatura():
    """Minimizado e transmitindo: a miniatura da própria tela não é pedida nem sobe pra placa (subir sem trocar a tela juntava centenas de MB no driver da AMD); a transmissão continua."""
    with Session("minimizado") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_TESTE_MINIMIZADO": "1"})
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "o Bruno ver a Ana")
        try:
            st = a.wait(lambda st: st["iconified"] and st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["frames"] >= 1, 10, "a Ana transmitindo minimizada")
        except QAError:
            x = a.state()
            log(f"iconified={x.get('iconified')} sharer={x.get('sharer')}")
            raise
        time.sleep(4)
        st = a.state()
        expect(st["preview_uploads"] <= 1, f"a miniatura subiu {st['preview_uploads']} vezes minimizada")
        log(f"minimizada: {st['sharer']['frames']} quadros enviados, {st['preview_uploads']} miniaturas subidas")


@test
def cursor_e_tamanho():
    """Cursor fora do vídeo (mexer o mouse com a tela parada não gera quadro; quem assiste recebe a posição) e transmissão no tamanho em que aparece (sobe na tela cheia, desce depois)."""
    with Session("cursortam") as s:
        p = port()
        # janela da Ana menor que a tela (1280x760): sobra um canto parado pra mexer o mouse
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], size=(900, 600))
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"], size=(900, 560))
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "ver a tela da Ana")
        st = b.wait(lambda st: any(v["stream"] == aid and v["cursor_apart"] for v in st["views"]), 10, "cursor fora do vídeo")
        # tamanho: a Ana (900 linhas de tela) manda no tamanho do quadradinho do Bruno
        v = next(v for v in st["views"] if v["stream"] == aid)
        st = a.wait(lambda st: st["sharer"] and 0 < st["sharer"]["h"] <= 540, 10, "a Ana mandar no tamanho do quadro do Bruno")
        expect(st["sharer"]["h"] < 760, "a Ana continuou mandando na resolução toda")
        log(f"Bruno mostra em até {v['view_sent_h']} linhas; a Ana manda {st['sharer']['w']}x{st['sharer']['h']}")
        # cursor: mexe o mouse fora da janela da Ana (tela parada ali). Antes, os
        # avisos somem (saindo, eles mudam a tela, e a tela da Ana aparece dentro
        # do quadro dela mesma: cada quadro da saída vira mais alguns)
        a.move(1000, 650)
        a.wait(lambda st: not st["toasts"], 20, "os avisos sumirem")
        time.sleep(1.5)
        f0 = a.state()["sharer"]["frames"]
        m0 = a.state()["sharer"]["cursor_msgs"]
        for i in range(20):
            a.move(1000 + i * 12, 650 + (i % 5) * 10)
        st = b.wait(lambda st: any(v["stream"] == aid and abs(v["cursor_x"] - int(1228 / 1279 * 65534)) < 1200 and abs(v["cursor_y"] - int(690 / 759 * 65534)) < 1200 for v in st["views"]), 5, "a posição do cursor chegar no Bruno")
        sh = a.state()["sharer"]
        log(f"20 movimentos do mouse: {sh['cursor_msgs'] - m0} posições mandadas, {sh['frames'] - f0} quadros codificados")
        if os.environ.get("QA_SHOTS"):
            time.sleep(0.5)
            b.screenshot(os.path.join(os.environ["QA_SHOTS"], "cursor_bruno.png"))
            a.screenshot(os.path.join(os.environ["QA_SHOTS"], "cursor_ana.png"))
        expect(sh["cursor_msgs"] - m0 >= 5, "a posição do cursor quase não foi mandada")
        expect(sh["frames"] - f0 <= 3, f"mexer o mouse com a tela parada gerou {sh['frames'] - f0} quadros")
        # tela cheia no Bruno: o quadro cresce e a Ana sobe junto, na hora
        h0 = a.state()["sharer"]["h"]
        b.key("F11")
        b.wait(lambda st: st["fullscreen"], 3, "o Bruno em tela cheia")
        st = b.wait(lambda st: any(v["stream"] == aid and v["view_sent_h"] > h0 for v in st["views"]), 3, "o Bruno pedir mais com o quadro maior")
        want = next(v for v in st["views"] if v["stream"] == aid)["view_sent_h"]
        st = a.wait(lambda st: st["sharer"]["h"] > h0, 3, "a Ana subir a resolução")
        log(f"tela cheia: o Bruno pede até {want} linhas; a Ana foi de {h0} pra {st['sharer']['h']}")
        expect(st["sharer"]["h"] <= want, "a Ana mandou mais do que o Bruno mostra")
        # sai da tela cheia: desce de novo, mas só depois de uns segundos (sem ficar trocando)
        b.key("F11")
        # quem assiste espera 3 s pra pedir menos; quem transmite, mais 10 s pra descer
        time.sleep(6)
        expect(a.state()["sharer"]["h"] > h0, "desceu antes da folga (3 s de quem assiste + 10 s de quem transmite)")
        a.wait(lambda st: st["sharer"]["h"] <= h0, 14, "a Ana descer de novo depois que o Bruno saiu da tela cheia")


@test
def janela_flutuante():
    """Janela flutuante: abre pelo quadro, mostra o vídeo, fecha pelo sistema, pelo botão dela e sozinha quando a transmissão some."""
    S = os.environ.get("QA_SHOTS")
    with Session("pip") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--assistir"], size=(1280, 760))
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 15, "ver a tela da Ana")
        tile = b.tile(aid)
        b.click("##pip", within=tile, hover_first=center(tile))
        st = b.wait(lambda st: any(q["stream"] == aid for q in st["pips"]), 5, "abrir a janela flutuante")
        expect(any(n == "telinha · Ana" for n, _ in b.x_windows()), f"janela não apareceu: {[n for n, _ in b.x_windows()]}")
        if S:
            time.sleep(1)
            b.screenshot(os.path.join(S, "pip.png"))
        # fechar pelo sistema (X da barra de título)
        b.close_x_window("telinha · Ana")
        b.wait(lambda st: not st["pips"], 5, "fechar pelo sistema")
        # de novo, e fechar pelo botão dela
        b.click("##pip", within=b.tile(aid), hover_first=center(b.tile(aid)))
        q = b.wait(lambda st: st["pips"], 5, "abrir de novo")["pips"][0]
        b.move(q["x"] + q["w"] / 2, q["y"] + q["h"] / 2)
        time.sleep(0.3)
        b.click_at(q["x"] + q["w"] - 20, q["y"] + 20)
        b.wait(lambda st: not st["pips"], 5, "fechar pelo botão da janelinha")
        # aberta e a Ana para de transmitir: fecha sozinha
        b.click("##pip", within=b.tile(aid), hover_first=center(b.tile(aid)))
        b.wait(lambda st: st["pips"], 5, "abrir de novo")
        a.click("##share")
        a.click("Parar")
        b.wait(lambda st: not st["pips"], 10, "fechar sozinha quando a transmissão acaba")


@test
def convite_varios_caminhos():
    """Convite com vários caminhos (rede local, porta no roteador, IPv6, link público): quem entra conecta pelo que responder."""
    with Session("caminhos") as s:
        udp, http, ctl = port(), port(), port()
        s.spawn("igd", [sys.executable, os.path.join(os.path.dirname(__file__), "mockigd.py"), str(udp), str(http), os.path.join(s.base, "igd.log")], dict(os.environ))
        s.spawn("mockbore", [sys.executable, os.path.join(os.path.dirname(__file__), "mockbore.py"), str(ctl)], dict(os.environ))
        time.sleep(0.5)
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "cam1"], extra_env={"TELINHA_UPNP_SSDP": f"127.0.0.1:{udp}"},
                  config={"tunnel_host": f"127.0.0.1:{ctl}"})
        a.wait(lambda st: st["status"] == "connected", 10, "entrar")
        host_path(a, "Abrir porta no roteador")
        a.wait(lambda st: st["upnp"] and st["upnp"]["state"] == "ready", 10, "a porta abrir")
        a.click(contains="Copiar convite##upnp")
        st = a.wait(lambda st: st["clipboard"].startswith("telinha://"), 3, "copiar o convite")
        inv = st["clipboard"]
        log(f"convite: {inv}")
        paths = inv[len("telinha://"):].split("#")[0].split(",")
        expect(f"203.0.113.7:{p}" in paths, "o convite não tem a porta do roteador")
        expect(inv.endswith("#cam1"), "o convite não tem a senha")
        expect(len(paths) >= 2, "o convite devia ter mais de um caminho (rede local + roteador)")
        a.toasted("caminhos")
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", inv])
        st = b.wait(lambda st: st["status"] == "connected", 15, "o Bruno entrar pelo convite")
        log(f"Bruno entrou pela rota {st['route']}")


def capture_links(s):
    """Quais nós estão ligados na entrada do telinha (pw-link no áudio privado)."""
    import subprocess
    out = subprocess.run(["pw-link", "-l", "-I"], env=s.audio_env({}), capture_output=True, text=True, timeout=10).stdout
    srcs, cur = set(), None
    for line in out.splitlines():
        if "|<-" not in line and "|->" not in line:
            cur = line.split()[-1] if line.strip() else None
        elif "|<-" in line and cur and cur.startswith("telinha-captura:"):
            srcs.add(line.split("|<-")[1].strip().split()[-1].split(":")[0])
    return srcs


@test
def som_de_um_programa():
    """Som de um programa só: dois programas tocando, escolhe um na janela de compartilhar (e troca com a transmissão rolando)."""
    with Session("somapp", audio=True) as s:
        s.play_tone("tom-a", freq=440, app="Tocador A")
        s.play_tone("tom-b", freq=880, app="Tocador B")
        time.sleep(1)
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p)])
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        ana.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        ana.click(contains="Compartilhar tela##share")
        ana.wait(lambda st: st["share_modal"], 5, "a janela de compartilhar")
        ana.click("##audio")
        ana.click(contains="Só o som do Tocador A", window="##Combo")
        ana.wait(lambda st: st["cfg"]["audio_app"] == "Tocador A", 3, "escolher o Tocador A")
        ana.click(contains="###golive", window="Compartilhar")
        st = ana.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["audio"], 20, "transmitir com som")
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["audio"] for v in st["views"]), 20, "a Bia ouvir o som da Ana")
        t0 = time.time()
        while time.time() - t0 < 10 and capture_links(s) != {"tom-a"}:
            time.sleep(0.3)
        links = capture_links(s)
        log(f"ligados na captura: {links}")
        expect(links == {"tom-a"}, f"só o Tocador A deveria estar ligado, está: {links}")
        # troca pra tudo com a transmissão rolando
        ana.click("##share")
        ana.wait(lambda st: st["share_modal"], 5, "abrir as configurações da transmissão")
        ana.click("##audio")
        ana.click(contains="Todo o som do computador", window="##Combo")
        ana.click(contains="Aplicar", window="Compartilhar")
        t0 = time.time()
        while time.time() - t0 < 10 and capture_links(s) != {"tom-a", "tom-b"}:
            time.sleep(0.3)
        links = capture_links(s)
        log(f"depois de trocar pra tudo: {links}")
        expect(links == {"tom-a", "tom-b"}, f"os dois deveriam estar ligados, está: {links}")
        expect(ana.state()["sharer"]["audio"], "o som parou depois de trocar")


@test
def excluir_programa_do_som():
    """Todo o som menos um programa (ex.: o Discord): exclui com a transmissão rolando, fica salvo, e tirar da lista volta a pegar."""
    with Session("somexcl", audio=True) as s:
        s.play_tone("tom-a", freq=440, app="Tocador A")
        s.play_tone("tom-b", freq=880, app="Discord")
        time.sleep(1)
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p)])
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        ana.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        ana.click(contains="Compartilhar tela##share")
        ana.wait(lambda st: st["share_modal"], 5, "a janela de compartilhar")
        ana.click(contains="###golive", window="Compartilhar")
        ana.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["audio"], 20, "transmitir com som")
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["audio"] for v in st["views"]), 20, "a Bia ouvir o som da Ana")
        t0 = time.time()
        while time.time() - t0 < 10 and capture_links(s) != {"tom-a", "tom-b"}:
            time.sleep(0.3)
        expect(capture_links(s) == {"tom-a", "tom-b"}, f"os dois deveriam estar ligados: {capture_links(s)}")
        # exclui o "Discord" com a transmissão rolando
        ana.click("##share")
        ana.wait(lambda st: st["share_modal"], 5, "abrir as configurações da transmissão")
        ana.click("##audioexcl")
        ana.click(contains="Discord###excl")
        ana.wait(lambda st: st["cfg"]["audio_exclude"] == "Discord", 3, "excluir o Discord")
        t0 = time.time()
        while time.time() - t0 < 10 and capture_links(s) != {"tom-a"}:
            time.sleep(0.3)
        links = capture_links(s)
        log(f"com o Discord excluído: {links}")
        expect(links == {"tom-a"}, f"só o Tocador A deveria estar ligado: {links}")
        expect(ana.state()["sharer"]["audio"], "o som parou depois de excluir")
        ini = open(os.path.join(ana.cfg, "telinha", "config.ini")).read()
        expect("audio_exclude=Discord" in ini, "a exclusão não foi salva")
        # tira da lista: volta a pegar os dois
        ana.click(contains="Discord###excl")
        ana.wait(lambda st: st["cfg"]["audio_exclude"] == "", 3, "tirar o Discord da lista")
        t0 = time.time()
        while time.time() - t0 < 10 and capture_links(s) != {"tom-a", "tom-b"}:
            time.sleep(0.3)
        expect(capture_links(s) == {"tom-a", "tom-b"}, f"os dois deveriam voltar: {capture_links(s)}")


def write_png(path, w, h):
    """PNG de teste (degradê com listras), sem depender de biblioteca de imagem."""
    import struct
    import zlib
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        for x in range(w):
            raw += bytes((x * 255 // w, y * 255 // h, 230 if (x // 8) % 2 else 40))
    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    with open(path, "wb") as f:
        f.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(bytes(raw), 6)) + chunk(b"IEND", b""))


@test
def chat_imagem_reacao_mencao():
    """Chat: @menção com Tab, imagem colada (Ctrl+V), abrir a imagem, reações e tudo isso no histórico de quem entra depois."""
    with Session("chatimg") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p)])
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        bia.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        ana.wait(lambda st: len(st["members"]) == 2, 10, "a Ana ver a Bia")
        # @menção: "@an" sugere Ana; Tab completa
        bia.click("##chatin")
        bia.type("@an")
        bia.wait(lambda st: st["mention_sugg"] == ["Ana"], 3, "sugerir a Ana")
        bia.key("Tab")
        bia.wait(lambda st: st["chat_input"] == "@Ana ", 3, "completar com @Ana")
        bia.type("olha isso\n")
        ana.wait(lambda st: any(l["text"] == "@Ana olha isso" for l in st["chat"]), 5, "a Ana receber a menção")
        # imagem colada: PNG na área de transferência da tela da Ana, Ctrl+V no chat
        png = os.path.join(s.base, "teste.png")
        write_png(png, 300, 200)
        s.spawn("xclip", ["xclip", "-quiet", "-selection", "clipboard", "-t", "image/png", "-i", png], dict(os.environ, DISPLAY=f":{ana.num}"))
        time.sleep(0.5)
        ana.click("##chatin")
        ana.key("v", ctrl=True)
        # a prévia pergunta antes de mandar: Esc desiste (nada sai)...
        ana.wait(lambda st: st["img_confirm"], 10, "a prévia da imagem")
        ana.screenshot(os.path.join(s.base, "previa_imagem.png"))
        ana.key("Escape")
        ana.wait(lambda st: not st["img_confirm"], 3, "cancelar a prévia")
        time.sleep(0.5)
        expect(not any(l["img"] for l in bia.state()["chat"]), "a imagem saiu mesmo cancelando")
        # ...colando de novo, Enter manda
        ana.key("v", ctrl=True)
        ana.wait(lambda st: st["img_confirm"], 10, "a prévia da imagem (colada fora do chat)")
        ana.key("Return")
        ana.wait(lambda st: not st["img_confirm"], 3, "mandar pela prévia")
        st = bia.wait(lambda st: any(l["img"] and l["img_ready"] for l in st["chat"]), 10, "a imagem aparecer pra Bia")
        img = next(l for l in st["chat"] if l["img"])
        log(f"imagem: {img['img_w']}x{img['img_h']}, {img['img_bytes']} bytes")
        expect((img["img_w"], img["img_h"]) == (300, 200), f"tamanho errado: {img['img_w']}x{img['img_h']}")
        # abre em tela cheia e fecha
        bia.click(f"##img{img['id']}")
        bia.wait(lambda st: st["img_view"] == img["id"], 3, "abrir a imagem")
        bia.key("Escape")
        bia.wait(lambda st: st["img_view"] is None, 3, "fechar a imagem")
        # reação pela barra que aparece com o mouse em cima
        it = bia.find(f"##img{img['id']}")
        bia.move(*bia._abs(it, 0.5, 0.5))
        bia.wait(lambda st: st["react_hover"] == img["id"], 3, "a barra de reações aparecer")
        it2 = bia.click(f"##r{img['id']}_1")
        if os.environ.get("QA_DEBUG"):
            log(f"clique em {it2}")
            time.sleep(0.5)
            bia.screenshot(os.path.join(s.base, "reacao.png"))
            log(f"bia: {[l['reacts'] for l in bia.state()['chat'] if l['img']]} hover={bia.state()['react_hover']}")
        ana.wait(lambda st: next(l for l in st["chat"] if l["id"] == img["id"])["reacts"][1] == 1, 5, "a Ana ver o coração")
        # a Ana clica no mesmo coração (embaixo da mensagem): 2
        ana.click(f"##chip{img['id']}_1")
        bia.wait(lambda st: next(l for l in st["chat"] if l["id"] == img["id"])["reacts"][1] == 2, 5, "dois corações")
        # quem entra depois vê a imagem e as reações
        cai = s.app("cai", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}"])
        st = cai.wait(lambda st: any(l["img"] and l["img_ready"] for l in st["chat"]), 10, "o Caio ver a imagem do histórico")
        h = next(l for l in st["chat"] if l["img"])
        expect(h["history"] and h["reacts"][1] == 2, f"histórico sem as reações: {h}")


@test
def hevc():
    """HEVC na placa: transmite em HEVC quando todo mundo decodifica; quem entra só com H.264 faz voltar pro H.264 (e quem já assistia continua vendo)."""
    with Session("hevc") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir"])
        st = ana.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["encoder"], 20, "a Ana transmitir")
        if "NVENC" not in st["sharer"]["encoder"]:
            log(f"sem NVENC aqui ({st['sharer']['encoder']}): pulando")
            return
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        st = bia.wait(lambda st: any(v["stream"] == aid and v["shown"] and v["codec"] == "HEVC" for v in st["views"]), 20, "a Bia ver em HEVC")
        log(f"Bia: {next(v for v in st['views'] if v['stream'] == aid)}")
        ana.wait(lambda st: st["sharer"]["encoder"] == "NVENC (HEVC)", 5, "a Ana codificar em HEVC")
        # quem não decodifica HEVC entra: tudo volta pro H.264
        caio = s.app("caio", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env={"TELINHA_SEM_HEVC": "1"})
        caio.wait(lambda st: any(v["stream"] == aid and v["shown"] and v["codec"] == "H.264" for v in st["views"]), 20, "o Caio ver em H.264")
        ana.wait(lambda st: st["sharer"]["encoder"] == "NVENC", 5, "a Ana voltar pro H.264")
        bia.wait(lambda st: any(v["stream"] == aid and v["codec"] == "H.264" for v in st["views"]), 10, "a Bia trocar pro H.264")
        f0 = next(v for v in bia.state()["views"] if v["stream"] == aid)
        time.sleep(1.5)
        f1 = next(v for v in bia.state()["views"] if v["stream"] == aid)
        expect(f1["shown"] and f1["fps"] > 0, f"a Bia parou de ver depois da troca: {f0} → {f1}")
        # o Caio sai: HEVC de novo
        caio.stop()
        ana.wait(lambda st: st["sharer"]["encoder"] == "NVENC (HEVC)", 15, "a Ana voltar pro HEVC")
        bia.wait(lambda st: any(v["stream"] == aid and v["codec"] == "HEVC" and v["shown"] for v in st["views"]), 10, "a Bia ver em HEVC de novo")


@test
def sala_aguenta_carga():
    """Carga do jeito que derrubou a sala em 02/11: a Ana transmite a 60 q/s por UDP (com 3% de perda: reenvio e repetição da última mensagem trabalhando) pra três pessoas, uma delas com o PC travando e soltando. O servidor (ReleaseSafe, como o publicado) não pode cair nem dar panic. QA_CARGA_SEG muda a duração (padrão 120 s; antes de lançar, 600)."""
    secs = int(os.environ.get("QA_CARGA_SEG", "120"))
    with Session("carga") as s:
        perda = {"TELINHA_UDP_PERDA": "3"}
        p = port()
        srv = s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], dict({k: os.environ[k] for k in ("HOME", "PATH")}, **perda))
        time.sleep(0.6)
        s.display(91, "1600x900")
        s.spawn("xterm", ["xterm", "-geometry", "160x50+0+0", "-e", "sh", "-c", "while :; do head -c 900 /dev/urandom | base64; sleep 0.016; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--fps", "60", "--janela", "0,0,960,540"], size=(1600, 900), extra_env=perda)
        st = a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        aid = st["my_id"]
        viewers = [s.app(n.lower(), d, ["--nome", n, "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"], extra_env=perda) for n, d in (("Bia", 92), ("Caio", 93), ("Kaio", 94))]
        for v in viewers:
            v.wait(lambda st: st["udp"] and st["udp"]["active"] and any(x["stream"] == aid and x["shown"] for x in st["views"]), 25, f"{v.name} ver a tela por UDP")
        log(f"transmitindo a 60 q/s por UDP pra 3, por {secs} s")
        k = viewers[2].proc.pid
        end = time.time() + secs
        try:
            while time.time() < end:
                os.kill(k, signal.SIGSTOP)
                time.sleep(1.5)
                os.kill(k, signal.SIGCONT)
                time.sleep(2.0)
                expect(srv.poll() is None, f"o servidor caiu (código {srv.returncode})")
        finally:
            os.kill(k, signal.SIGCONT)
        text = open(os.path.join(s.base, "srv.log"), errors="replace").read()
        expect("panic" not in text, "o servidor deu panic:\n" + "\n".join(l for l in text.splitlines() if "panic" in l or ".zig:" in l)[:3000])
        expect(srv.poll() is None, "o servidor caiu")
        for v in viewers[:2]:
            x = next(x for x in v.state()["views"] if x["stream"] == aid)
            log(f"{v.name}: {x['fps']} q/s, atraso {x['latency']} ms")
            expect(x["fps"] >= 10, f"{v.name} quase não vê nada: {x['fps']} q/s")
        u = a.state()["udp"]
        log(f"UDP da Ana: {u}")


@test
def transmissao_volta_do_apagao():
    """O UDP de quem transmite some por 0,8 s (TELINHA_UDP_APAGAO): os últimos quadros se perdem sem o servidor saber que existiam (nada veio depois deles), então nunca são confirmados. Até a 3.11.0 o transmissor achava que era congestionamento pra sempre, pulava todo quadro e quem assistia ficava em 0 q/s até parar e começar de novo (NEGONA, 08/12). Agora ele esquece esses quadros e recomeça num IDR."""
    with Session("apagao") as s:
        p = port()
        srv = s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        s.display(91, "1280x720")
        s.spawn("xterm", ["xterm", "-geometry", "160x50+0+0", "-e", "sh", "-c", "while :; do head -c 900 /dev/urandom | base64; sleep 0.03; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        apagao_s = 16
        t_app = time.time()
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--fps", "30", "--janela", "0,0,960,540"], size=(1280, 720),
                  extra_env={"TELINHA_UDP_APAGAO": f"{apagao_s}/800", "TELINHA_DEBUG": "1"})
        st = a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        aid = st["my_id"]
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"])
        b.wait(lambda st: st["udp"] and st["udp"]["active"] and any(x["stream"] == aid and x["shown"] for x in st["views"]), 25, "a Bia ver a tela por UDP")
        a.wait(lambda st: st["udp"] and st["udp"]["active"], 5, "a Ana mandar por UDP")
        expect(time.time() < t_app + apagao_s - 3, "a Bia demorou pra ver: o apagão ia cair antes")
        antes = a.state()["sharer"]["frames"]
        time.sleep(1.5)
        expect(a.state()["sharer"]["frames"] - antes >= 20, "a Ana não estava mandando quadros antes do apagão (a tela parou?)")
        fim = t_app + apagao_s + 0.8
        log(f"apagão do UDP da Ana daqui a {fim - 0.8 - time.time():.1f} s, por 0,8 s")
        time.sleep(max(0, fim - time.time()))
        # quadros que a Ana mandou (o q/s de quem assiste fica no último valor
        # quando para de chegar quadro: não serve pra ver o 0)
        sent = []
        t0 = time.time()
        while time.time() - t0 < 12:
            time.sleep(0.5)
            sent.append(a.state()["sharer"]["frames"])
        steps = [y - x for x, y in zip(sent, sent[1:])]
        log(f"quadros da Ana a cada 0,5 s depois do apagão: {steps}")
        for l in open(os.path.join(s.base, "a.log"), errors="replace").read().splitlines():
            if "sem confirmação" in l or "nada sai do encoder" in l or "UDP" in l:
                log("Ana: " + l)
        expect(srv.poll() is None, "o servidor caiu")
        expect(sum(steps[-8:]) >= 30, f"a transmissão não voltou depois do apagão (quadros a cada 0,5 s: {steps})")
        v = next((x for x in b.state()["views"] if x["stream"] == aid), None)
        expect(v and v["shown"], "a Bia não está vendo a tela")


@test
def jogo_pesado_nao_derruba_taxa():
    """Quem transmite com o PC no limite (jogo pesado): a confirmação do servidor é lida 150 ms atrasada a cada 4 s (TELINHA_SOLUCO). Até a 3.10.2 cada soluço cortava 7% de vez e a taxa ia pro mínimo em poucos minutos (a sala via mosaico até fechar o jogo); agora ela volta depois de cada soluço. QA_SOLUCO_SEG muda a duração (padrão 100 s)."""
    secs = int(os.environ.get("QA_SOLUCO_SEG", "100"))
    with Session("soluco") as s:
        p = port()
        srv = s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        s.display(91, "1280x720")
        s.spawn("xterm", ["xterm", "-geometry", "160x50+0+0", "-e", "sh", "-c", "while :; do head -c 900 /dev/urandom | base64; sleep 0.03; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--fps", "30", "--janela", "0,0,960,540"], size=(1280, 720), extra_env={"TELINHA_SOLUCO": "150/4"})
        st = a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        aid = st["my_id"]
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"])
        b.wait(lambda st: any(x["stream"] == aid and x["shown"] for x in st["views"]), 25, "a Bia ver a tela")
        start = a.state()["sharer"]["kbps"]
        log(f"Ana a {start} kbit/s; soluço de 150 ms a cada 4 s por {secs} s")
        low = start
        end = time.time() + secs
        while time.time() < end:
            time.sleep(5)
            low = min(low, a.state()["sharer"]["kbps"])
            expect(srv.poll() is None, "o servidor caiu")
        final = a.state()["sharer"]["kbps"]
        log(f"Ana: começou em {start}, menor {low}, terminou em {final} kbit/s")
        expect(final >= start * 0.8, f"a taxa escorregou com os soluços: {start} → {final} kbit/s")


@test
def udp_com_perda():
    """Vídeo por UDP com 5% de perda simulada nos dois sentidos: quem assiste continua vendo (reenvio do que falta), sem travar."""
    with Session("udp", audio=True) as s:
        s.play_tone()
        perda = {"TELINHA_UDP_PERDA": "5"}
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--fps", "30"], extra_env=perda)
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env=perda)
        aid = bia.member_id("Ana")
        bia.wait(lambda st: st["udp"] and st["udp"]["active"], 10, "a Bia abrir o UDP")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] and v["audio"] for v in st["views"]), 20, "a Bia ver e ouvir a Ana")
        # tela mexendo (a Ana abre e fecha o chat): quadros de verdade passando
        samples = []
        t0 = time.time()
        while time.time() - t0 < 12:
            ana.key("j", ctrl=True)  # abre e fecha o chat (o painel desliza)
            time.sleep(0.4)
            v = next((v for v in bia.state()["views"] if v["stream"] == aid), None)
            if v:
                samples.append((v["fps"], v["latency"]))
        st_a, st_b = ana.state()["udp"], bia.state()["udp"]
        log(f"Bia: fps/atraso {samples[-8:]}")
        log(f"UDP Ana {st_a} · Bia {st_b}")
        expect(st_a["active"] and st_b["active"], "o UDP caiu")
        expect(st_a["resent"] + st_b["resent"] > 0 and st_a["nacks"] + st_b["nacks"] > 0, "nenhum reenvio com 5% de perda?")
        expect(min(f for f, _ in samples[-10:]) > 0, f"a imagem travou: {samples}")


@test
def udp_ruim_volta_pro_tcp():
    """UDP com tanta perda que nem o reenvio dá conta (45% nos dois sentidos): quem assiste larga o UDP e o vídeo segue pelo TCP."""
    with Session("udp-ruim") as s:
        perda = {"TELINHA_UDP_PERDA": "45"}
        p = port()
        # a tela da Ana mexendo sempre: um terminal cuspindo texto do lado da janela dela
        s.display(91, "1280x760")
        s.spawn("xterm", ["xterm", "-geometry", "90x40+0+0", "-e", "sh", "-c", "while :; do head -c 600 /dev/urandom | base64; sleep 0.05; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--fps", "30", "--janela", "880,460,400,300"], size=(1280, 760), extra_env=perda)
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env=perda)
        aid = bia.member_id("Ana")
        bia.wait(lambda st: st["udp"] and st["udp"]["active"], 10, "a Bia abrir o UDP")
        # quadros de verdade (e perdidos) até a Bia largar o UDP
        bia.wait(lambda st: not st["udp"]["active"], 30, "a Bia largar o UDP")
        st = bia.state()
        log(f"UDP Bia {st['udp']}")
        # e o vídeo continua (pelo TCP)
        time.sleep(3.0)
        after = next(v for v in bia.state()["views"] if v["stream"] == aid)
        log(f"depois de largar o UDP: {after['fps']} q/s")
        expect(after["fps"] > 0, "o vídeo parou depois de largar o UDP")


@test
def udp_religado_fica_de_pe():
    """O UDP de quem assiste perde meio segundo de quadros (tools/qa/udpproxy.py): larga o UDP por 60 s e, na volta, ele tem que ficar. Na 3.11.2 e na 3.11.3 os quadros numerados que o servidor mandou nesse meio-tempo contavam como perda e o UDP caía de novo 10 s depois de voltar, pra sempre (a imagem congelava ~5 s a cada 70 s). Leva ~100 s (os 60 s são os do app)."""
    with Session("udpvolta") as s:
        p, px = port(), port() + 5000
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        proxy = s.spawn("proxy", [sys.executable, os.path.join(os.path.dirname(os.path.abspath(__file__)), "udpproxy.py"), str(px), str(p), "500"], dict(os.environ))
        time.sleep(0.6)
        s.display(91, "1280x720")
        s.spawn("xterm", ["xterm", "-geometry", "160x50+0+0", "-e", "sh", "-c", "while :; do head -c 900 /dev/urandom | base64; sleep 0.03; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--fps", "30", "--janela", "0,0,960,540"], size=(1280, 720))
        aid = a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")["my_id"]
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{px}", "--senha", "pw", "--assistir"], extra_env={"TELINHA_DEBUG": "1"})
        b.wait(lambda st: st["udp"] and st["udp"]["active"] and any(x["stream"] == aid and x["shown"] for x in st["views"]), 25, "a Bia ver a tela por UDP")
        time.sleep(3)
        antes = b.state()["udp"]["lost"]
        os.kill(proxy.pid, signal.SIGUSR1)
        b.wait(lambda st: not st["udp"]["active"], 15, "a Bia largar o UDP depois do apagão")
        perdidas = b.state()["udp"]["lost"]
        log(f"apagão de 0,5 s: {perdidas - antes} mensagens perdidas, UDP largado")
        b.wait(lambda st: st["udp"]["active"], 75, "o UDP voltar")
        fim = time.time() + 14
        while time.time() < fim:
            u = b.state()["udp"]
            expect(u["active"], f"o UDP caiu de novo logo depois de voltar ({u['lost'] - perdidas} 'perdidas' na volta)")
            time.sleep(0.5)
        log(f"14 s depois de voltar: {u['lost'] - perdidas} perdidas, UDP de pé")
        expect(u["lost"] - perdidas < 5, f"{u['lost'] - perdidas} mensagens contadas como perdidas na volta")


@test
def udp_bloqueado():
    """UDP bloqueado (firewall): fica no TCP e funciona igual."""
    with Session("udpblq") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir"])
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env={"TELINHA_UDP_PERDA": "100"})
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana pelo TCP")
        time.sleep(2)
        st = bia.state()
        expect(st["udp"] is not None and not st["udp"]["active"], f"o UDP não devia ter aberto: {st['udp']}")


@test
def versao_nova():
    """Aviso de versão nova: pelo GitHub (de mentira, local) na tela inicial (o aviso abre sozinho; sem assinatura, só o botão da página), e por alguém da sala que está numa versão mais nova."""
    with Session("versao") as s:
        gh = port()
        s.spawn("github", [sys.executable, os.path.join(os.path.dirname(__file__), "mockgithub.py"), str(gh), "v9.1.0"], dict(os.environ))
        time.sleep(0.5)
        a = s.app("a", 91, ["--nome", "Ana"], extra_env={"TELINHA_ATUALIZACAO_URL": f"http://127.0.0.1:{gh}/repos/teste/telinha/releases/latest"})
        st = a.wait(lambda st: st["update"] in ("newer", "current", "failed"), 10, "a checagem de versão")
        expect(st["update"] == "newer" and st["update_latest"] == "v9.1.0", f"checagem: {st['update']} {st['update_latest']}")
        # release sem SHA256SUMS assinado (um GitHub de mentira bem simples): o
        # aviso abre sozinho, sem o botão de atualizar, só o da página
        st = a.wait(lambda st: st["update_modal"], 5, "o aviso de versão nova")
        expect(not st["update_can"] and "SHA256SUMS" in st["update_why"], f"devia não instalar: {st['update_why']}")
        a.click("###updpage")
        a.wait(lambda st: st["opened"] == "https://github.com/teste/telinha/releases/tag/v9.1.0" and not st["update_modal"], 3, "abrir a página da release")
        # o aviso volta pelo botão da tela inicial
        a.click("Ver##update")
        a.wait(lambda st: st["update_modal"], 3, "reabrir o aviso pela tela inicial")
        a.click("###updlater")
        a.wait(lambda st: not st["update_modal"], 3, "fechar o aviso (depois)")
        expect("telinha" in open(os.path.join(s.base, "github.log")).read(), "o app não se identificou (user-agent)")
        # na sala: alguém com o telinha mais novo
        p = port()
        a.click("Criar sala")
        a.wait(lambda st: st["home_tab"] == 1, 3, "a aba criar sala")
        a.fill("##port", str(p))
        a.click("Criar sala##go")
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"], extra_env={"TELINHA_VERSAO_TESTE": "9.2.0"})
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        a.toasted("telinha 9.2.0")
        # quem está na versão mais nova não é avisado de nada
        time.sleep(1)
        expect(not any("versão nova" in t for t in b.state()["toasts"]), f"aviso errado pra quem está na nova: {b.state()['toasts']}")


@test
def idioma_ingles():
    """Interface em inglês (TELINHA_IDIOMA=en): tela inicial, recusa do servidor traduzida, sala, compartilhar, configurações; trocar o idioma nas configurações muda na hora."""
    with Session("idioma") as s:
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        a = s.app("a", 92, [], extra_env={"TELINHA_IDIOMA": "en"})
        st = a.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        expect(st["lang"] == "en", f"idioma errado: {st['lang']}")
        for label in ["Join a room", "Create room", "Join##go"]:
            a.find(label)
        expect(a.find("Entrar numa sala", timeout=0.5, need=False) is None, "texto em português na tela inicial em inglês")
        a.fill("##name", "Ana")
        # aba criar: erro em inglês
        a.click("Create room")
        a.wait(lambda st: st["home_tab"] == 1, 3, "a aba criar sala")
        a.fill("##port", "abc")
        a.click("Create room##go")
        a.wait(lambda st: st["home_error"] == "Invalid port.", 3, "o erro de porta em inglês")
        # sala trancada: o motivo vem do servidor em português e aparece em inglês
        menu_sala(dono, "###lockroom")
        dono.wait(lambda st: st["locked"], 5, "a sala trancar")
        a.click("Join a room")
        a.fill("##addr", f"127.0.0.1:{p}")
        a.click("Join##go")
        a.wait(lambda st: st["screen"] == "home" and st["home_error"] == "The room is locked: no one new can join right now.", 10, "a recusa em inglês")
        menu_sala(dono, "###lockroom")
        dono.wait(lambda st: not st["locked"], 5, "a sala destrancar")
        a.click("Join##go")
        a.wait(lambda st: st["screen"] == "room" and st["status"] == "connected", 10, "entrar na sala")
        # sala e compartilhar tela
        a.find(contains="Share screen##share")
        a.click(contains="Share screen##share")
        a.wait(lambda st: st["share_modal"], 3, "abrir o compartilhar tela")
        # resolução e afins ficam no "avançado" (dobrado)
        if a.find("Original", window="Share screen", timeout=1.0, need=False) is None:
            a.click("##shareadvbtn")
            time.sleep(0.3)
        for label in ["Game and video", "Original"]:
            a.find(label, window="Share screen")
        o = a.find("Original", window="Share screen")
        a.scroll(*a._abs(o, 0.5, 0.5), -8)
        time.sleep(0.3)
        a.find(contains="Show the mouse cursor", window="Share screen")
        a.click("Cancel", window="Share screen")
        a.wait(lambda st: not st["share_modal"], 3, "fechar o compartilhar tela")
        # configurações em inglês; trocar pra português muda tudo na hora (e fica salvo)
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.find("Close", window="Settings")
        a.find(contains="Always show statistics", window="Settings")
        a.click("##lang")
        a.click("Português", window="##Combo")
        a.wait(lambda st: st["lang"] == "pt" and st["cfg"]["language"] == "pt", 3, "trocar pra português")
        # (o nome guardado da janela aberta não muda; o ID "###configuracoes" é o mesmo)
        a.find("Fechar", window="###configuracoes")
        a.find(contains="Mostrar estatísticas sempre", window="###configuracoes")
        expect(a.find(contains="Always show statistics", timeout=0.5, need=False) is None, "ficou texto em inglês depois de trocar")
        ini = open(os.path.join(a.cfg, "telinha", "config.ini")).read()
        expect("language=pt" in ini, "o idioma não foi salvo no arquivo")
        # e de volta pro inglês
        a.click("##lang")
        a.click("English", window="##Combo")
        a.wait(lambda st: st["lang"] == "en" and st["cfg"]["language"] == "en", 3, "voltar pro inglês")
        settings_click(a, "Close")
        a.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        a.find(contains="Share screen##share")


def settings_find(a, label, tries=12):
    """Rola as configurações até achar o item (a janela é mais alta que a tela)."""
    for _ in range(tries):
        it = a.find(label, window="###configuracoes", timeout=0.4, need=False)
        if it is not None and it["vy1"] - it["vy0"] >= it["y1"] - it["y0"] - 1:
            return it
        win, _ = a.items()
        a.scroll(win[0] + a.size[0] / 2, win[1] + a.size[1] / 2, -4)
        time.sleep(0.2)
    raise QAError(f"[{a.name}] não achei {label!r} nas configurações")


def settings_top(a):
    win, _ = a.items()
    a.scroll(win[0] + a.size[0] / 2, win[1] + a.size[1] / 2, 30)
    time.sleep(0.3)


def settings_click(a, label):
    settings_find(a, label)
    a.click(label, window="###configuracoes")


def multipart_has_log(path):
    body = open(path, "rb").read()
    return b'name="file"' in body and b"telinha-debug.txt" in body and b"cpu app=" in body, body


@test
def log_pela_sala():
    """Log pela sala: a Bia manda o log de depuração 'pro dono da sala' e ele chega na Ana (que criou a sala): aviso e arquivo em logs-recebidos."""
    import glob
    with Session("logsala") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"], config={"debug_log": 1, "debug_send": 2})
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar")
        b.wait(lambda st: st["debug_on"] and st["debug_size"] > 0, 10, "o log da Bia ter alguma coisa")
        b.click("##gear")
        b.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        b.click("##cfg-depuracao")
        settings_click(b, "##dbgsend")
        st = b.wait(lambda st: st["debug_send"] in ("done", "failed"), 30, "o envio pela sala")
        expect(st["debug_send"] == "done", f"envio pela sala: {st['debug_send']} {st['debug_result']}")
        a.toasted("mandou um log", 10)
        files = glob.glob(os.path.join(a.cfg, "telinha", "logs-recebidos", "*_Bia_log.txt"))
        expect(len(files) == 1, f"o arquivo não apareceu: {files}")
        txt = open(files[0], errors="replace").read()
        expect("telinha" in txt and "config:" in txt, "o arquivo não parece o log da Bia")
        log(f"log da Bia chegou na Ana: {os.path.basename(files[0])} ({len(txt)} bytes)")


@test
def coleta_de_logs():
    """Servidor com --coletar-logs: quem entra é avisado e o log passa a gravar sozinho; a dona (token de admin) clica com o botão direito na Bia → "Pegar o log" e o log chega nela (logs-recebidos) e na pasta do servidor; o Caio desligou "Mandar meu log" e a dona é avisada que não vem; quem não é dono nem vê a opção. E a régua de volume do menu arrastada de verdade (recurso de arrastar ganha teste de arrastar)."""
    import glob
    with Session("coleta") as s:
        p = port()
        logs = os.path.join(s.base, "logs")
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--admin", "tok", "--coletar-logs", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--admin", "tok"])
        a.wait(lambda st: st["status"] == "connected" and st["collect_seen"], 10, "a Ana entrar (avisada)")
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"])
        b.wait(lambda st: st["status"] == "connected" and st["collect_seen"] and st["collect_auto_log"] and st["debug_on"], 10, "a Bia avisada e gravando o log")
        b.toasted("coleta logs", 5)
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"], config={"share_logs": 0})
        st = c.wait(lambda st: st["status"] == "connected" and st["collect_seen"], 10, "o Caio entrar")
        expect(not st["debug_on"], "o log do Caio ligou mesmo ele tendo desligado")
        bid, cid, aid = a.member_id("Bia"), a.member_id("Caio"), b.member_id("Ana")
        time.sleep(2.5)  # uma amostra no log da Bia
        # quem não é dono não vê "Pegar o log"
        b.click_rect(b.member_row(aid), button=3)
        expect(b.find("###alog", timeout=1.0, need=False) is None, "a Bia (sem coroa) vê 'Pegar o log'")
        b.key("Escape")
        # a dona pega o log da Bia
        a.click_rect(a.member_row(bid), button=3)
        # arrastar a régua de volume até o fim (200%)
        r = a.find("##vvol")
        drag_abs(a, r["vx0"] + (r["vx1"] - r["vx0"]) * 0.5, (r["vy0"] + r["vy1"]) / 2, r["vx1"] + 30, (r["vy0"] + r["vy1"]) / 2, steps=10)
        a.wait(lambda st: any(m["id"] == bid and m["voice_volume"] >= 1.9 for m in st["members"]), 5, "a régua arrastada até 200%")
        a.click(contains="###alog")
        b.toasted("pediu o seu log", 10)
        a.toasted("mandou um log", 30)
        files = glob.glob(os.path.join(a.cfg, "telinha", "logs-recebidos", "*_Bia_log.txt"))
        expect(len(files) == 1, f"o log da Bia não chegou na Ana: {files}")
        txt = open(files[0], errors="replace").read()
        expect("config:" in txt, "o arquivo não parece o log da Bia")
        on_srv = glob.glob(os.path.join(logs, "*_Bia_log.txt"))
        expect(len(on_srv) == 1, f"o servidor não guardou: {os.listdir(logs) if os.path.isdir(logs) else 'sem pasta'}")
        # o Caio desligou: a dona fica sabendo
        a.click_rect(a.member_row(cid), button=3)
        a.click(contains="###alog")
        a.toasted("não manda o log", 10)
        c.toasted("pediu o seu log", 5)
        log(f"log da Bia na dona ({len(txt)} bytes) e no servidor; o Caio recusou")


@test
def exigir_logs():
    """Servidor com --exigir-logs: o aviso ao entrar diz que a sala exige o log, o log do Caio (que desligou "Mandar meu log") grava e vai quando a dona pede, e pedir de novo logo depois também vem (o um por minuto não vale pro pedido)."""
    import glob
    with Session("exigir") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw", "--admin", "tok", "--exigir-logs", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--admin", "tok"])
        a.wait(lambda st: st["status"] == "connected" and st["collect_seen"], 10, "a Ana entrar")
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}", "--senha", "pw"], config={"share_logs": 0})
        c.wait(lambda st: st["status"] == "connected" and st["collect_seen"] and st["debug_on"], 10, "o log do Caio gravar mesmo desligado")
        c.toasted("exige o log", 5)
        cid = a.member_id("Caio")
        time.sleep(2.5)
        for i in (1, 2):
            a.click_rect(a.member_row(cid), button=3)
            a.click(contains="###alog")
            c.toasted("pediu o seu log", 10)
            a.wait(lambda st: len(glob.glob(os.path.join(a.cfg, "telinha", "logs-recebidos", "*_Caio_log.txt"))) >= i, 30, f"o {i}º log do Caio chegar")
            if i == 1:
                time.sleep(1.2)  # o segundo nome de arquivo muda de segundo
        log("dois logs do Caio em seguida, com o envio desligado nele")


@test
def servidor_avisa_queda():
    """O servidor cai (panic de teste): na volta, o motivo (com arquivo e linha) aparece no chat do canal padrão e fica em ultima-queda.txt; morto sem panic (SIGKILL), o chat diz que parou sem avisar."""
    with Session("queda") as s:
        p = port()
        env = {k: os.environ[k] for k in ("HOME", "PATH")}
        key = os.path.join(s.base, "srv.key")
        dead = s.spawn("srv0", [SERVER, "--porta", str(p), "--chave", key], dict(env, TELINHA_TESTE_QUEDA="1"))
        dead.wait(10)
        expect(os.path.exists(os.path.join(s.base, "queda.txt")), "o panic não gravou queda.txt")
        srv = s.spawn("srv1", [SERVER, "--porta", str(p), "--chave", key], env)
        time.sleep(0.8)
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
        st = b.wait(lambda st: any("reiniciou depois de uma queda" in l["text"] for l in st["chat"]), 10, "o aviso da queda no chat")
        line = next(l["text"] for l in st["chat"] if "reiniciou" in l["text"])
        log(f"no chat: {line}")
        expect("queda de teste" in line and ".zig:" in line, f"o aviso não diz o motivo e onde: {line}")
        expect(os.path.exists(os.path.join(s.base, "ultima-queda.txt")), "ultima-queda.txt não ficou")
        b.stop()
        os.kill(srv.pid, signal.SIGKILL)
        srv.wait(5)
        s.spawn("srv2", [SERVER, "--porta", str(p), "--chave", key], env)
        time.sleep(0.8)
        c = s.app("c", 93, ["--nome", "Caio", "--entrar", f"127.0.0.1:{p}"])
        c.wait(lambda st: any("parou sem avisar" in l["text"] for l in st["chat"]), 10, "o aviso de quem morreu sem panic")


@test
def log_depuracao():
    """Log de depuração: liga nas configurações, grava o sistema e as amostras, manda pro gofile (de mentira: devolve o link) e pro webhook (de mentira)."""
    with Session("debuglog") as s:
        gf, wh = port(), port()
        here = os.path.dirname(__file__)
        s.spawn("gofile", [sys.executable, os.path.join(here, "mockupload.py"), str(gf), "gofile", os.path.join(s.base, "gofile")], dict(os.environ))
        s.spawn("webhook", [sys.executable, os.path.join(here, "mockupload.py"), str(wh), "webhook", os.path.join(s.base, "webhook")], dict(os.environ))
        time.sleep(0.5)
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir"], extra_env={"TELINHA_GOFILE_URL": f"http://127.0.0.1:{gf}/uploadfile"})
        b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = b.member_id("Ana")
        b.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-depuracao")
        settings_click(a, "##debuglog")
        st = a.wait(lambda st: st["debug_on"], 3, "o log ligar")
        expect(st["cfg"].get("debug_log", True), "não salvou")
        logf = os.path.join(a.cfg, "telinha", "telinha-debug.log")
        t0 = time.time()
        txt = ""
        while time.time() - t0 < 12:
            txt = open(logf, errors="replace").read() if os.path.exists(logf) else ""
            if "cpu app=" in txt and "transmitindo" in txt:
                break
            time.sleep(0.3)
        log("log:\n" + "\n".join(txt.splitlines()[:40]))
        for part in ["OpenGL:", "config:", "cpu app=", "sala:", "transmitindo"]:
            expect(part in txt, f"faltou {part!r} no log")
        expect("senha" not in txt.lower() or "senha=" not in txt.lower(), "senha no log?")
        # gofile: devolve o link
        settings_click(a, "##dbgsend")
        st = a.wait(lambda st: st["debug_send"] in ("done", "failed"), 30, "o envio pro gofile")
        expect(st["debug_send"] == "done" and st["debug_result"] == "https://gofile.io/d/teste1", f"gofile: {st['debug_send']} {st['debug_result']}")
        ok, body = multipart_has_log(os.path.join(s.base, "gofile", "post1.bin"))
        expect(ok, f"o gofile não recebeu o log: {body[:300]!r}")
        settings_click(a, "##dbgcopy")
        a.wait(lambda st: st["clipboard"] == "https://gofile.io/d/teste1", 3, "copiar o link")
        settings_click(a, "##dbgopen")
        a.wait(lambda st: st["opened"] == "https://gofile.io/d/teste1", 3, "abrir o link")
        # webhook: link inválido não deixa mandar; o certo manda com a mensagem
        settings_click(a, "Webhook (Discord etc.)")
        a.wait(lambda st: st["cfg"]["debug_send"] == 1, 3, "escolher webhook")
        settings_find(a, "##dbghook")
        a.fill("##dbghook", "ftp://errado")
        a.key("Return")
        settings_click(a, "##dbgsend")  # desabilitado: não manda nada
        time.sleep(1)
        expect(not os.path.exists(os.path.join(s.base, "webhook", "post1.bin")), "mandou pra um link inválido")
        a.fill("##dbghook", f"http://127.0.0.1:{wh}/api/webhooks/1/abc")
        a.key("Return")
        a.wait(lambda st: st["cfg"]["debug_webhook"].startswith("http://127.0.0.1"), 3, "guardar o webhook")
        settings_click(a, "##dbgsend")
        st = a.wait(lambda st: st["debug_send"] == "done" and st["debug_result"] == "", 30, "o envio pro webhook")
        ok, body = multipart_has_log(os.path.join(s.base, "webhook", "post1.bin"))
        expect(ok and b'name="content"' in body and b"Ana" in body, f"o webhook não recebeu o log: {body[:300]!r}")
        # webhook fora do ar: avisa o erro
        a.fill("##dbghook", "http://127.0.0.1:1/x")
        a.key("Return")
        settings_click(a, "##dbgsend")
        st = a.wait(lambda st: st["debug_send"] == "failed", 30, "o erro do envio")
        log(f"erro: {st['debug_result']}")
        # desliga: para de gravar e fica salvo desligado
        a.click("##cfg-depuracao")
        settings_click(a, "##debuglog")
        a.wait(lambda st: not st["debug_on"], 3, "o log desligar")
        ini = open(os.path.join(a.cfg, "telinha", "config.ini")).read()
        expect("debug_log=0" in ini and "debug_send=1" in ini, "configuração não salva")
        size = os.path.getsize(logf)
        time.sleep(2.5)
        expect(os.path.getsize(logf) == size, "continuou gravando depois de desligar")


@test
def temas():
    """Temas: o Husky é o padrão de quem instala; troca nas configurações na hora (escuro, claro...), fica salvo e volta igual ao abrir de novo; quem estava no pwnd sem ter escolhido passa pro Husky, quem escolheu continua."""
    with Session("temas") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)])
        st = a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        expect(st["cfg"]["theme"] == "husky", f"tema inicial: {st['cfg']['theme']}")
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-aparencia")
        for t in ["escuro", "claro", "pwnd-claro", "nord", "dracula", "pwnd"]:
            a.click(f"##tema-{t}", window="###configuracoes")
            a.wait(lambda st: st["cfg"]["theme"] == t, 3, f"trocar pro tema {t}")
        ini = open(os.path.join(a.cfg, "telinha", "config.ini")).read()
        expect("theme=pwnd" in ini and "theme_picked=1" in ini, "o tema (escolhido) não foi salvo")
        # personalizado: cola o CSS do pwnd.blog e copia de volta
        css = os.path.join(s.base, "tema.css")
        with open(css, "w") as f:
            f.write(":root {\n  --neon-fuchsia: #d946ef;\n  --neon-purple: #9333ea;\n  --terminal-green: #22c55e;\n  --bg-dark: #050505;\n  --bg-card: #0a050f;\n  --text-main: #e5e7eb;\n}\n")
        s.spawn("xclip", ["xclip", "-quiet", "-selection", "clipboard", "-i", css], dict(os.environ, DISPLAY=f":{a.num}"))
        time.sleep(0.8)
        settings_click(a, "##tema-personalizado")
        a.wait(lambda st: st["cfg"]["theme"] == "personalizado", 3, "escolher o personalizado")
        settings_click(a, "##csspaste")
        a.wait(lambda st: st["cfg"]["custom_theme"].startswith("050505,0a050f,9333ea,d946ef,e5e7eb,22c55e"), 3, "montar o tema do CSS")
        settings_click(a, "##csscopy")
        a.wait(lambda st: "--bg: #050505" in st["clipboard"] and "--accent: #9333ea" in st["clipboard"], 3, "copiar o tema como CSS")
        # tamanho da interface e efeito CRT
        settings_click(a, "115%")
        a.wait(lambda st: st["cfg"]["ui_zoom"] == 115, 3, "zoom em 115%")
        settings_click(a, "##crt")
        a.wait(lambda st: st["cfg"]["crt"], 3, "ligar o CRT")
        settings_click(a, "100%")
        a.wait(lambda st: st["cfg"]["ui_zoom"] == 100, 3, "zoom de volta")
        settings_top(a)
        settings_click(a, "##tema-pwnd")
        a.wait(lambda st: st["cfg"]["theme"] == "pwnd", 3, "voltar pro pwnd")
        settings_click(a, "Fechar")
        a.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        a.stop()
        b = s.app("b", 92, ["--nome", "Ana"], config={"theme": "pwnd", "theme_picked": 1})
        st = b.wait(lambda st: st["screen"] == "home", 10, "abrir de novo")
        expect(st["cfg"]["theme"] == "pwnd", f"tema depois de abrir de novo: {st['cfg']['theme']}")
        b.stop()
        # o pwnd era o padrão até a 3.10: quem nunca escolheu vai pro Husky
        v = s.app("v", 94, ["--nome", "Ana"], config={"theme": "pwnd"})
        st = v.wait(lambda st: st["screen"] == "home", 10, "abrir com o pwnd de antes")
        expect(st["cfg"]["theme"] == "husky", f"quem estava no pwnd sem escolher devia ir pro Husky: {st['cfg']['theme']}")
        v.stop()
        # id desconhecido (config de versão futura): cai no padrão sem quebrar
        c2 = s.app("c", 93, ["--nome", "Ana"], config={"theme": "nao-existe"})
        c2.wait(lambda st: st["screen"] == "home", 10, "abrir com tema desconhecido")


@test
def qualidade_automatica():
    """PC lento (encoder de mentira lento): a transmissão desce a resolução sozinha até dar conta do fps e avisa; desligando nas configurações, volta pra escolhida."""
    with Session("autoq") as s:
        p = port()
        # resolução conferida: sem o ajuste ao tamanho em que a Bia vê
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_ENCODE_LENTO": "100"}, config={"view_size": 0})
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        st = ana.wait(lambda st: st["sharer"] and st["sharer"]["auto_cap"] == 540 and st["sharer"]["h"] == 540, 40, "a resolução descer até 540p")
        ana.toasted("transmitindo em")
        log(f"transmitindo: {st['sharer']['w']}x{st['sharer']['h']} a {st['sharer']['fps']} q/s")
        bia.wait(lambda st: any(v["stream"] == aid and v["h"] == 540 for v in st["views"]), 10, "a Bia ver em 540p")
        # em 540p o encode cabe no tempo de um quadro: para de descer
        # (o fps aqui não serve de medida: a tela de teste só muda a 15 q/s)
        time.sleep(8)
        st = ana.state()["sharer"]
        expect(st["auto_cap"] == 540 and st["h"] == 540, f"não ficou em 540p: {st}")
        # desliga a qualidade automática: volta pra resolução da tela
        ana.click("##gear")
        ana.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        ana.click("##cfg-desempenho")
        ana.click("##autoq")
        ana.wait(lambda st: not st["cfg"]["auto_quality"], 3, "desligar a qualidade automática")
        settings_click(ana, "Fechar")
        ana.wait(lambda st: st["sharer"]["auto_cap"] == 0 and st["sharer"]["h"] > 540, 15, "voltar pra resolução original")


@test
def qualidade_gargalo_fixo():
    """PC em que o tempo por quadro não depende da resolução (placa integrada dividida com o jogo: os logs da anajumita e do renan): a qualidade automática desce um degrau, vê que não aliviou, volta pra resolução de antes, avisa e não desce de novo (antes ia até 360p e ficava)."""
    with Session("autoqfixo") as s:
        p = port()
        # 80 ms em qualquer resolução: baixar não adianta
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_ENCODE_LENTO": "80fixo"}, config={"view_size": 0})
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        h0 = ana.wait(lambda st: st["sharer"] and st["sharer"]["h"] > 0, 10, "a transmissão começar")["sharer"]["h"]
        st = ana.wait(lambda st: st["sharer"]["auto_cap"] != 0, 20, "a qualidade automática descer um degrau")
        log(f"desceu: {h0}p -> {st['sharer']['auto_cap']}p")
        st = ana.wait(lambda st: st["sharer"]["auto_cap"] == 0 and st["sharer"]["auto_reverted"] and st["sharer"]["h"] == h0, 20, "voltar pra resolução de antes (descer não aliviou)")
        ana.toasted("não aliviou", 5)
        # e não tenta de novo tão cedo (espera 1 min)
        t0 = time.time()
        while time.time() - t0 < 20:
            st = ana.state()["sharer"]
            expect(st["auto_cap"] == 0 and st["h"] == h0, f"desceu de novo logo depois de ver que não adianta: {st}")
            time.sleep(1)
        log(f"ficou em {h0}p (o encode segue lento, mas menos pixels não ajudava)")


@test
def qualidade_fps_antes_da_resolucao():
    """fps automático a 60 que não cabe: cai pra 30 na mesma resolução, avisa, e só depois mexeria na resolução (gancho TELINHA_FPS_AUTO_60 faz o software se comportar como a placa)."""
    with Session("autoqfps") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_ENCODE_LENTO": "15fixo", "TELINHA_FPS_AUTO_60": "1"}, config={"view_size": 0})
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        st = ana.wait(lambda st: st["sharer"] and st["sharer"]["target_fps"] == 60 and st["sharer"]["h"] > 0, 10, "começar a 60 q/s")
        h0 = st["sharer"]["h"]
        st = ana.wait(lambda st: st["sharer"]["auto_fps30"] and st["sharer"]["target_fps"] == 30, 20, "cair pra 30 q/s")
        expect(st["sharer"]["auto_cap"] == 0 and st["sharer"]["h"] == h0, f"mexeu na resolução antes do fps: {st['sharer']}")
        ana.toasted("transmitindo a 30", 5)
        # a 30 q/s o encode cabe: fica assim, na resolução toda
        time.sleep(8)
        st = ana.state()["sharer"]
        expect(st["auto_cap"] == 0 and st["h"] == h0 and st["target_fps"] == 30, f"não ficou em {h0}p a 30: {st}")
        log(f"{h0}p a 30 q/s")


def achar_rolando(a, label=None, contains=None, tries=10):
    """Item de uma página que rola (configurações): rola a página no meio da janela até ele aparecer, descendo e depois subindo."""
    win, _ = a.items()
    cx, cy = win[0] + a.size[0] / 2, win[1] + a.size[1] / 2
    for k in range(tries * 2):
        it = a.find(label, contains, timeout=0.3, need=False)
        if it is not None:
            return it
        a.scroll(cx, cy, -3 if k < tries else 3)
        time.sleep(0.25)
    return a.find(label, contains, timeout=1.0)


def menu_sala(a, item=None):
    """Abre o menu da sala (clique no nome dela, em cima) e clica num item (ou só abre)."""
    a.click("##roommenu")
    time.sleep(0.3)
    if item is not None:
        a.click(item)
        time.sleep(0.2)


def tem_no_menu_sala(a, item):
    """O menu da sala tem esse item? (abre, olha e fecha)"""
    menu_sala(a)
    achou = a.find(item, need=False, timeout=0.5) is not None
    a.key("Escape")
    time.sleep(0.2)
    return achou


@test
def parar_pelo_dock():
    """Ao vivo, o dock mostra "Ao vivo · tempo" e um botão vermelho de parar do lado: um clique para a transmissão (antes o único botão abria as configurações)."""
    with Session("pararDock") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"])
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        aid = bia.member_id("Ana")
        bia.wait(lambda st: any(v["stream"] == aid and v["shown"] for v in st["views"]), 20, "a Bia ver a Ana")
        ana.find("##stopshare", timeout=5)
        ana.click("##stopshare")
        ana.wait(lambda st: not st["sharer"], 5, "a transmissão parar pelo botão do dock")
        bia.wait(lambda st: not any(v["stream"] == aid for v in st["views"]), 10, "a Bia ver que parou")
        expect(ana.find("##stopshare", timeout=1.0, need=False) is None, "o botão de parar continuou depois de parar")


@test
def temas_da_pasta():
    """Tema em .kdl na pasta temas/: aparece na galeria depois de Recarregar, dá pra escolher, e salvar o arquivo muda a cor na hora (sem reiniciar); arquivo quebrado mostra a linha do erro."""
    with Session("temasPasta") as s:
        a = s.app("a", 91, ["--nome", "Ana"])
        a.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        tdir = os.path.join(a.cfg, "telinha", "temas")
        os.makedirs(tdir, exist_ok=True)
        tema = os.path.join(tdir, "qa-tema.kdl")
        def escreve(accent):
            with open(tema, "w") as f:
                f.write('theme "qa-tema" name="Tema do QA"\ncolors {\n    bg "#101010"\n    accent "%s"\n    text "#EEEEEE"\n}\nfonts ui="Atkinson Hyperlegible"\n' % accent)
        escreve("#FF0000")
        a.click("##homegear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-aparencia")
        achar_rolando(a, contains="###themereload")
        a.click(contains="###themereload")
        achar_rolando(a, "##tema-qa-tema")
        a.click("##tema-qa-tema")
        st = a.wait(lambda st: st["cfg"]["theme"] == "qa-tema" and st["theme_accent"] == "ff0000", 5, "o tema da pasta valer")
        log(f"tema da pasta em uso: {st['theme_name']} ({st['theme_font']})")
        expect(st["theme_font"] == "atkinson", f"a fonte do tema não valeu: {st['theme_font']}")
        # salvou no editor: muda sozinho
        time.sleep(1.2)
        escreve("#00FF00")
        a.wait(lambda st: st["theme_accent"] == "00ff00", 8, "a cor nova valer sem reiniciar")
        # arquivo quebrado: o erro aparece com a linha
        with open(os.path.join(tdir, "quebrado.kdl"), "w") as f:
            f.write('theme "quebrado"\ncolors {\n    bg "#000"\n')
        achar_rolando(a, contains="###themereload")
        a.click(contains="###themereload")
        a.wait(lambda st: any("quebrado.kdl" in e for e in st["theme_errors"]), 5, "o erro do arquivo quebrado aparecer")


@test
def fonte_acessivel():
    """Aparência → Fonte do texto (Atkinson Hyperlegible) e Tamanho da letra: valem na hora e ficam guardados; Reduzir movimento liga."""
    with Session("fonteAcess") as s:
        a = s.app("a", 91, ["--nome", "Ana"], config={"theme": "pwnd"})
        a.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        a.click("##homegear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-aparencia")
        achar_rolando(a, contains="Inter###seg")
        a.click(contains="Inter###seg")
        a.wait(lambda st: st["cfg"]["font_ui"] == "inter" and st["theme_font"] == "inter", 3, "a fonte do texto virar Inter")
        a.click(contains="Atkinson###seg")
        a.wait(lambda st: st["cfg"]["font_ui"] == "atkinson" and st["theme_font"] == "atkinson", 3, "a fonte do texto virar Atkinson")
        achar_rolando(a, contains="Grande###seg")
        a.click(contains="Grande###seg")
        a.wait(lambda st: st["cfg"]["font_scale"] == 112, 3, "a letra ficar grande")
        achar_rolando(a, contains="###reducemotion")
        a.click(contains="###reducemotion")
        a.wait(lambda st: st["cfg"]["reduce_motion"], 3, "reduzir movimento ligar")


@test
def versao_minima():
    """Servidor com --versao-minima acima da versão do app: a entrada é recusada com o código de desatualizado e o motivo diz a versão pedida e onde baixar."""
    with Session("versaoMin") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--versao-minima", "99.0.0", "--chave", os.path.join(s.base, "srv.key")], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}"])
        # recusado: volta pra tela inicial com o motivo, e o app já procura a atualização
        st = a.wait(lambda st: st["screen"] == "home" and "99.0.0" in st["home_error"], 10, "a entrada ser recusada (app desatualizado)")
        expect("desatualizado" in st["home_error"] and "página do telinha" in st["home_error"], f"o motivo não diz onde baixar: {st['home_error']}")
        expect(st["update_hint"], "o app não foi procurar a atualização depois da recusa")
        expect(any("Atualizar" in t for t in st["toasts"]), f"sem o aviso do botão Atualizar: {st['toasts']}")
        log(f"recusado: {st['home_error']}")


@test
def congestionado_sem_girar():
    """Rede congestionada com alguém pedindo IDR: o encoder espera o próximo quadro em vez de girar sem parar (antes: centenas de milhares de quadros 'pulados' e um núcleo a 100%)."""
    with Session("congest") as s:
        p = port()
        ana = s.app("ana", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], extra_env={"TELINHA_TESTE_CONGESTIONADO": "1"}, config={"debug_log": 1})
        bia = s.app("bia", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        bia.member_id("Ana")
        time.sleep(12)
        logf = os.path.join(ana.cfg, "telinha", "telinha-debug.log")
        # a linha de CPU lista só as threads que gastam: fora dela = quase nada
        lines = [l for l in open(logf, encoding="utf-8", errors="replace").read().splitlines() if "] cpu app=" in l]
        enc = [int(m.group(1)) if (m := re.search(r"\bencoder=(\d+)%", l)) else 0 for l in lines]
        log(f"CPU da thread do encoder (a cada 2 s): {enc}")
        expect(len(enc) >= 3, f"poucas linhas de CPU no log: {enc}")
        expect(max(enc[1:]) < 40, f"o encoder girou sem parar: {enc}")


def app_version():
    src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "src", "proto.zig")).read()
    return re.search(r'app_version = "([^"]+)"', src).group(1)


class FakeReleases:
    """Um "GitHub" de mentira: /<nome>/latest (o JSON da API) e os arquivos da release."""

    def __init__(self, port):
        self.routes = {}
        routes = self.routes

        class H(BaseHTTPRequestHandler):
            def do_GET(self):
                body = routes.get(self.path)
                if body is None:
                    self.send_response(404)
                    self.end_headers()
                    return
                self.send_response(200)
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

            def log_message(self, *a):
                pass

        self.srv = ThreadingHTTPServer(("127.0.0.1", port), H)
        threading.Thread(target=self.srv.serve_forever, daemon=True).start()
        self.base = f"http://127.0.0.1:{port}"

    def release(self, name, tag, files, sig, signed_tag=None):
        """Publica uma release em /name/: os arquivos, o SHA256SUMS (com a versão, como o CI) e a assinatura dada."""
        sums = (f"# telinha {signed_tag or tag}\n" + "".join(f"{hashlib.sha256(v).hexdigest()}  {k}\n" for k, v in files.items())).encode()
        allf = dict(files, **{"SHA256SUMS": sums, "SHA256SUMS.sig": sig(sums)})
        for k, v in allf.items():
            self.routes[f"/{name}/{k}"] = v
        rel = {"tag_name": tag, "html_url": f"https://github.com/x/telinha/releases/tag/{tag}", "draft": False,
               "body": "## Download\n| a | b |\n\n### Highlights\n\n- from the body",
               "assets": [{"name": k, "size": len(v), "browser_download_url": f"{self.base}/{name}/{k}"} for k, v in allf.items()]}
        self.routes[f"/{name}/latest"] = json.dumps(rel).encode()
        return f"{self.base}/{name}/latest"

    def close(self):
        self.srv.shutdown()


@test
def servidor_atualiza_sozinho():
    """Servidor com --atualizar-sozinho: acha a release nova (assinada), baixa e confere, espera a sala esvaziar (com gente dentro não reinicia) e reabre no mesmo processo na versão nova, que aceita conexão de novo."""
    with Session("srvatualiza") as s:
        key = os.path.join(s.base, "teste.pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", key], check=True, capture_output=True)
        pub = subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"], check=True, capture_output=True).stdout[-32:].hex()

        def sign(data):
            f = os.path.join(s.base, "assinar")
            open(f, "wb").write(data)
            return subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", f], check=True, capture_output=True).stdout

        srv_bin = os.path.join(ROOT, "zig-out", "bin", "telinha-server-x86_64")
        new_bin = open(srv_bin, "rb").read() + b"\0servidor-novo-do-teste\0"
        fake = FakeReleases(port())
        url = fake.release("srv", "v9.9.9", {"telinha-server-linux-x86_64": new_bin}, sign)
        exe = os.path.join(s.base, "bin", "telinha-server")
        os.makedirs(os.path.dirname(exe))
        shutil.copy2(srv_bin, exe)
        p = port()
        # (a chave de teste só vale com TELINHA_QA)
        env = dict(os.environ, TELINHA_ATUALIZACAO_URL=url, TELINHA_CHAVE_ATUALIZACAO=pub, TELINHA_ATUALIZAR_TESTE="1", TELINHA_QA=s.base)
        logf = os.path.join(s.base, "servidor.log")
        proc = subprocess.Popen([exe, "--porta", str(p), "--nome", "Atualiza", "--atualizar-sozinho"], env=env,
                                stdout=open(logf, "wb"), stderr=subprocess.STDOUT)
        try:
            def log_has(t):
                return t in open(logf, encoding="utf-8", errors="replace").read()
            # alguém na sala: instala, mas não reinicia
            a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}"])
            a.wait(lambda st: st["status"] == "connected", 15, "entrar na sala")
            deadline = time.time() + 30
            while time.time() < deadline and not log_has("instalada"):
                time.sleep(0.3)
            expect(log_has("instalada"), "não instalou: " + open(logf, errors="replace").read()[-600:])
            # o binário "novo" do teste ainda diz 3.7.0: a release passa a ser velha, senão
            # a versão nova acharia a 9.9.9 de novo e instalaria outra vez
            fake.release("srv", "v0.0.1", {"telinha-server-linux-x86_64": new_bin}, sign)
            expect(hashlib.sha256(open(exe, "rb").read()).digest() == hashlib.sha256(new_bin).digest(), "o executável não foi trocado")
            time.sleep(5)
            expect(not log_has("reiniciando"), "reiniciou com gente na sala")
            # a sala esvazia: reabre na versão nova (mesmo PID)
            a.stop()
            deadline = time.time() + 20
            while time.time() < deadline and not log_has("abri na versão nova"):
                time.sleep(0.3)
            expect(log_has("abri na versão nova"), "não reabriu: " + open(logf, errors="replace").read()[-600:])
            expect(proc.poll() is None, "o servidor morreu ao reabrir")
            exe_now = os.readlink(f"/proc/{proc.pid}/exe")
            expect(exe_now == exe, f"o processo não é o executável novo: {exe_now}")
            b = s.app("b", 92, ["--nome", "Bia", "--entrar", f"127.0.0.1:{p}"])
            b.wait(lambda st: st["status"] == "connected", 20, "entrar na versão nova")
            time.sleep(11)  # passou do teste de 10 s: o .old sai
            expect(not os.path.exists(exe + ".old") and not os.path.exists(exe + ".testando"), "sobrou o .old/.testando depois de 10 s de pé")
            log("reabriu na versão nova no mesmo processo e aceitou conexão")
        finally:
            if proc.poll() is None:
                proc.terminate()
                proc.wait(5)
            fake.close()


@test
def atualizacao():
    """Atualizador: versão nova no "GitHub" (de mentira): aviso com o que muda (o CHANGELOG da release, conferido), baixa, confere a assinatura e o sha256, troca o próprio executável e abre de novo; release com a assinatura errada ou com os arquivos assinados de uma versão velha não instala (só o botão da página); versão que não abre volta sozinha pra de antes; depois de atualizar, as novidades aparecem uma vez."""
    with Session("atualiza") as s:
        key = os.path.join(s.base, "teste.pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", key], check=True, capture_output=True)
        pub = subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"], check=True, capture_output=True).stdout[-32:].hex()

        def sign(data):
            f = os.path.join(s.base, "assinar")
            open(f, "wb").write(data)
            return subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", f], check=True, capture_output=True).stdout

        cur = app_version()
        cl = f"# Changelog\n\n## Ainda não lançada\n\n- nada\n\n## 9.9.9\n\n### Destaques\n\n- **Atualizador de teste**: coisa\n  nova\n\n## 9.9.8\n\n- a do meio\n\n## {cur}\n\n- a atual\n".encode()
        new_bin = open(APP, "rb").read() + b"\0versao-nova-do-teste\0"
        files = {"telinha-linux-x86_64": new_bin, "CHANGELOG.pt.md": cl, "CHANGELOG.md": cl}
        fake = FakeReleases(port())
        ok_url = fake.release("ok", "v9.9.9", files, sign)
        bad_url = fake.release("ruim", "v9.9.9", files, lambda d: bytes([sign(d)[0] ^ 1]) + sign(d)[1:])
        # os arquivos assinados de uma release velha anunciados como nova: não instala
        old_url = fake.release("velha", "v9.9.9", files, sign, signed_tag="v1.0.0")
        # versão nova que nem abre (glibc/processador): volta sozinho pra de agora
        dead_url = fake.release("morta", "v9.9.9", dict(files, **{"telinha-linux-x86_64": b"#!/bin/sh\nexit 1\n"}), sign)
        new_pid = None
        try:
            # o app roda de uma cópia (é ela que vai ser trocada)
            exe = os.path.join(s.base, "bin", "telinha")
            os.makedirs(os.path.dirname(exe))
            shutil.copy2(APP, exe)
            env = {"TELINHA_ATUALIZACAO_URL": ok_url, "TELINHA_CHAVE_ATUALIZACAO": pub, "QA_EXE": exe}
            # com o log de depuração: o primeiro std.debug.print do processo novo travava (3.6.0 e 3.6.1)
            a = s.app("a", 91, ["--nome", "Ana"], extra_env=env, wrap=["sh", "-c", 'shift; exec "$QA_EXE" "$@"', "x"], config={"debug_log": 1})
            st = a.wait(lambda st: st["update"] == "newer" and st["update_modal"], 20, "o aviso de versão nova")
            expect(st["update_can"], f"não dá pra instalar: {st['update_why']}")
            notes = st["update_notes"]
            log(f"o que muda: {notes[:120]!r}")
            expect("Atualizador de teste" in notes and "a do meio" in notes and "a atual" not in notes and "nada" not in notes, f"o que muda errado: {notes!r}")
            time.sleep(0.5)
            a.screenshot(os.path.join(s.base, "aviso.png"))
            a.click("###updgo")
            a.wait(lambda st: st["update"] == "installed", 30, "baixar, conferir e instalar")
            a.screenshot(os.path.join(s.base, "instalado.png"))
            expect(hashlib.sha256(open(exe, "rb").read()).digest() == hashlib.sha256(new_bin).digest(), "o executável não foi trocado pelo novo")
            expect(not os.path.exists(exe + ".novo"), "sobrou o .novo")
            old_pid = st["pid"]
            a.click("###updrestart")
            a.proc.wait(10)
            a.proc = None  # agora quem escreve o estado é o processo novo
            st = a.wait(lambda st: st["pid"] != old_pid and st["screen"] == "home", 20, "abrir de novo (o executável novo)")
            new_pid = st["pid"]
            expect(os.readlink(f"/proc/{new_pid}/exe") == exe, f"o processo novo não é o executável trocado: {os.readlink(f'/proc/{new_pid}/exe')}")
            log(f"reabriu: pid {old_pid} -> {new_pid}")
            time.sleep(1.5)
            expect(os.path.exists(f"/proc/{new_pid}"), "o processo novo morreu logo depois de abrir")
            crash = os.path.join(a.cfg, "telinha", "telinha-travou.txt")
            expect(not os.path.exists(crash), "travou ao reabrir: " + (open(crash).read()[:300] if os.path.exists(crash) else ""))

            # assinatura errada: avisa, mas não instala
            exe2 = os.path.join(s.base, "bin2", "telinha")
            os.makedirs(os.path.dirname(exe2))
            shutil.copy2(APP, exe2)
            before = hashlib.sha256(open(exe2, "rb").read()).digest()
            b = s.app("b", 92, ["--nome", "Bia"], extra_env=dict(env, TELINHA_ATUALIZACAO_URL=bad_url, QA_EXE=exe2), wrap=["sh", "-c", 'shift; exec "$QA_EXE" "$@"', "x"])
            st = b.wait(lambda st: st["update"] == "newer" and st["update_modal"], 20, "o aviso (assinatura errada)")
            expect(not st["update_can"] and "assinatura" in st["update_why"], f"assinatura errada passou: {st['update_why']}")
            expect("from the body" in st["update_notes"], f"sem o CHANGELOG conferido, as notas da release deviam aparecer: {st['update_notes']!r}")
            b.find("###updpage")
            b.screenshot(os.path.join(s.base, "assinatura_errada.png"))
            expect(b.find("###updgo", timeout=0.5, need=False) is None, "botão de atualizar com a assinatura errada")
            expect(hashlib.sha256(open(exe2, "rb").read()).digest() == before, "trocou o executável com a assinatura errada")
            b.stop()
            # release velha (assinada de verdade) anunciada como nova: não instala
            v = s.app("v", 94, ["--nome", "Vi"], extra_env=dict(env, TELINHA_ATUALIZACAO_URL=old_url, QA_EXE=exe2), wrap=["sh", "-c", 'shift; exec "$QA_EXE" "$@"', "x"])
            st = v.wait(lambda st: st["update"] == "newer" and st["update_modal"], 20, "o aviso (release velha)")
            expect(not st["update_can"] and "versão assinada" in st["update_why"], f"release velha passou: {st['update_why']}")
            expect(hashlib.sha256(open(exe2, "rb").read()).digest() == before, "trocou o executável por uma release velha")
            v.stop()
            # a versão nova morre ao abrir: o app que reiniciou percebe, põe o executável de volta e continua aberto
            r = s.app("r", 95, ["--nome", "Rui"], extra_env=dict(env, TELINHA_ATUALIZACAO_URL=dead_url, QA_EXE=exe2), wrap=["sh", "-c", 'shift; exec "$QA_EXE" "$@"', "x"])
            r.wait(lambda st: st["update"] == "newer" and st["update_modal"] and st["update_can"], 20, "o aviso (versão que não abre)")
            r.click("###updgo")
            r.wait(lambda st: st["update"] == "installed", 30, "instalar a versão que não abre")
            r.click("###updrestart")
            st = r.wait(lambda st: st["update"] == "install_failed", 10, "perceber que a versão nova não abriu")
            expect("não abriu" in st["update_err"], f"motivo: {st['update_err']!r}")
            expect(hashlib.sha256(open(exe2, "rb").read()).digest() == before, "o executável não voltou pro de antes")
            expect(r.proc.poll() is None, "o app fechou mesmo com a versão nova sem abrir")

            # depois de atualizar (abriu numa versão mais nova que a da última vez): as novidades
            c = s.app("c", 93, ["--nome", "Caio"], config={"client_key": "abc123", "last_version": "3.0.0"})
            c.wait(lambda st: st["whatsnew"], 10, "as novidades depois de atualizar")
            time.sleep(0.5)
            c.screenshot(os.path.join(s.base, "novidades.png"))
            c.click("###newhist")
            c.wait(lambda st: not st["whatsnew"] and st["settings_modal"], 3, "o histórico de versões (configurações, Sobre)")
            time.sleep(0.6)
            c.screenshot(os.path.join(s.base, "historico.png"))
            ini = open(os.path.join(c.cfg, "telinha", "config.ini")).read()
            expect(f"last_version={cur}" in ini, "não anotou a versão")
        finally:
            if new_pid:
                try:
                    os.kill(new_pid, signal.SIGTERM)
                except OSError:
                    pass
            fake.close()


@test
def atualizacao_windows():
    """Atualizador no .exe (wine): baixa pelo WinHTTP, confere, renomeia o .exe em uso pra .old, põe o novo no lugar e abre de novo; o novo espera o antigo fechar e apaga o .old."""
    with Session("atualiza-win") as s:
        key = os.path.join(s.base, "teste.pem")
        subprocess.run(["openssl", "genpkey", "-algorithm", "ed25519", "-out", key], check=True, capture_output=True)
        pub = subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-outform", "DER"], check=True, capture_output=True).stdout[-32:].hex()

        def sign(data):
            f = os.path.join(s.base, "assinar")
            open(f, "wb").write(data)
            return subprocess.run(["openssl", "pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", f], check=True, capture_output=True).stdout

        cur = app_version()
        cl = f"# Changelog\n\n## 9.9.9\n\n- **No Windows**: troca o .exe\n\n## {cur}\n\n- a atual\n".encode()
        new_bin = open(EXE, "rb").read() + b"\0versao-nova-do-teste\0"
        fake = FakeReleases(port())
        url = fake.release("win", "v9.9.9", {"telinha-windows-x86_64.exe": new_bin, "CHANGELOG.pt.md": cl, "CHANGELOG.md": cl}, sign)
        try:
            exe = os.path.join(s.base, "bin", "telinha.exe")
            os.makedirs(os.path.dirname(exe))
            shutil.copy2(EXE, exe)
            a = App(s, "w", 96, ["--nome", "Win"], (1280, 760), {"TELINHA_ATUALIZACAO_URL": url, "TELINHA_CHAVE_ATUALIZACAO": pub, "QA_EXE": exe}, False)
            a.wine = True
            # o .exe roda da cópia (é ela que vai ser trocada), nunca o do zig-out
            a.wrap = ["sh", "-c", 'shift 2; exec wine "$QA_EXE" "$@"', "x"]
            os.makedirs(os.path.join(a.dir, "appdata"), exist_ok=True)
            s.apps.append(a)
            a.start()
            st = a.wait(lambda st: st["update"] == "newer" and st["update_modal"], 60, "o aviso de versão nova no .exe")
            expect(st["update_can"], f"não dá pra instalar no .exe: {st['update_why']}")
            expect("No Windows" in st["update_notes"], f"o que muda: {st['update_notes']!r}")
            time.sleep(0.5)
            a.click("###updgo")
            st = a.wait(lambda st: st["update"] in ("installed", "install_failed"), 60, "baixar e trocar no .exe")
            expect(st["update"] == "installed", f"falhou: {st['update_err']}")
            expect(hashlib.sha256(open(exe, "rb").read()).digest() == hashlib.sha256(new_bin).digest(), "o .exe não foi trocado")
            expect(os.path.exists(exe + ".old"), "o .exe antigo devia ter virado .old")
            old_pid = st["pid"]
            a.click("###updrestart")
            a.proc.wait(30)
            a.proc = None
            a.wait(lambda st: st["pid"] != old_pid and st["screen"] == "home", 60, "o .exe novo abrir")
            # o novo esperou o antigo fechar e, depois de 10 s de pé, apagou o .old (a volta)
            for _ in range(125):
                if not os.path.exists(exe + ".old"):
                    break
                time.sleep(0.2)
            expect(not os.path.exists(exe + ".old"), "sobrou o .old")
        finally:
            fake.close()


@test
def testar_pc():
    """Testar meu PC (Configurações → Desempenho): roda, mostra o resultado e 'Usar a sugestão' muda a configuração da transmissão."""
    with Session("pctest") as s:
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(port())], config={"resolution": "0", "fps": "60", "name": "Ana"})
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-desempenho")
        settings_click(a, "##pctest")  # mais pra baixo na página (rola até ele)
        a.wait(lambda st: st["pctest"] == "done", 60, "o teste do PC terminar")
        settings_click(a, "##pcuse")
        st = a.wait(lambda st: st["cfg"]["resolution_idx"] != 0, 3, "usar a sugestão")
        log(f"sugestão aplicada: resolução {st['cfg']['resolution_idx']}, {st['cfg']['fps']} q/s, placa={st['cfg']['hardware']}")
        a.toasted("próxima transmissão")


def crash_run(s, name, num, how, wine=False):
    """Abre o app com TELINHA_TESTE_TRAVAR e espera ele cair (sem passar pela janela)."""
    import subprocess
    from telinha_qa import App, APP, EXE
    a = App(s, name, num, [], (1280, 760), {"TELINHA_TESTE_TRAVAR": how}, False)
    if wine:
        a.wine = True
    a.d = s.display(a.num, "1280x760")
    cmd = (["wine", EXE] if wine else [APP]) + ["--janela", "0,0,1280,760", "--nome", "Ana"]
    p = s.spawn(name + "-trava", cmd, a.env())
    t0 = time.time()
    while p.poll() is None and time.time() - t0 < (60 if wine else 15):
        time.sleep(0.2)
    expect(p.poll() is not None, "o app não caiu")
    log(f"caiu com código {p.returncode}")
    return a


@test
def decoder_lento():
    """Quem assiste com o decoder lento (PC fraco): a fila atrasada larga primeiro os quadros puláveis (ou pula até um IDR que já chegou) em vez de jogar tudo fora e pedir IDR pra transmissão inteira."""
    with Session("decoder-lento", audio=True) as s:
        s.fake_camera()
        p = port()
        # H.264 com duas camadas (a de cima pulável), como o openh264 e o NVENC em modo jogo
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)], extra_env={"TELINHA_SEM_HEVC": "1", "TELINHA_SEM_AV1": "1"})
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        did = dono.state()["my_id"]
        dono.click("##camera")
        dono.wait(lambda st: st["camera"] and st["camera"]["state"] == "live", 15, "a câmera ficar ao vivo")
        cam = did | 0x80000000
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env={"TELINHA_TESTE_DECODE_LENTO": "45"})
        conv.wait(lambda st: any(v["stream"] == cam and v["shown"] for v in st["views"]), 15, "ver a câmera")
        time.sleep(12)
        v = next(v for v in conv.state()["views"] if v["stream"] == cam)
        log(f"decoder lento: {v['fps']} q/s, aliviou {v['relieved']}x, jogou tudo fora {v['flushes']}x")
        log(f"câmera de quem transmite: {dono.state()['camera']}")
        expect(v["fps"] >= 8, f"quase nada aparecendo: {v['fps']} q/s")
        expect(v["flushes"] <= 2, f"jogou a fila fora {v['flushes']} vezes (devia aliviar antes)")


@test
def decoder_lento_tela():
    """Tela com movimento a 60 q/s pela placa (fps automático, sem quadros puláveis) e quem assiste com o decoder lento: o servidor avisa quem transmite e o fps automático desce pra 30, em vez de o espectador ficar recomeçando de IDR."""
    with Session("decoder-lento-tela") as s:
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        did = dono.state()["my_id"]
        # algo mexendo na tela de quem transmite (as engrenagens do glxgears)
        s.spawn("gears", ["glxgears", "-geometry", "640x360+0+0"], dict(os.environ, DISPLAY=f":{dono.num}", vblank_mode="0"))  # sem cobrir os botões do modal (embaixo)
        time.sleep(1.0)
        dono.click(contains="Compartilhar tela##share")
        dono.wait(lambda st: st["share_modal"], 3, "abrir o compartilhar tela")
        dono.click(contains="###golive", window="Compartilhar")
        st = dono.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 15, "ficar ao vivo")
        if "NVENC" not in st["sharer"]["encoder"]:
            log(f"sem encoder da placa aqui ({st['sharer']['encoder']}): o fps automático já é 30, nada a testar")
            return
        dono.wait(lambda st: st["sharer"]["target_fps"] == 60, 10, "o fps automático em 60 (encoder da placa)")
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env={"TELINHA_TESTE_DECODE_LENTO": "24"})
        conv.wait(lambda st: any(v["stream"] == did and v["shown"] for v in st["views"]), 15, "ver a tela")
        st = dono.wait(lambda st: st["sharer"]["target_fps"] == 30, 25, "o fps automático descer pra 30 (alguém não decodifica a tempo)")
        log(f"quem transmite: {st['sharer']}")
        time.sleep(6)
        v = next(v for v in conv.state()["views"] if v["stream"] == did)
        log(f"quem assiste: {v['fps']} q/s, aliviou {v['relieved']}x, jogou tudo fora {v['flushes']}x")
        expect(v["fps"] >= 15, f"quem assiste quase não vê nada: {v['fps']} q/s")


@test
def espectador_que_nao_acompanha():
    """Um espectador com o PC travando (congela e solta, como alguém com o jogo aberto): depois de 3 recomeços o servidor deixa ele à parte (IDR no máximo a cada 10 s) e para de pedir taxa menor pra quem transmite; os outros dois continuam com a qualidade de antes."""
    with Session("nao-acompanha") as s:
        p = port()
        s.spawn("srv", [SERVER, "--porta", str(p), "--senha", "pw"], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        # algo mudando na tela da Ana o tempo todo
        s.display(91, "1600x900")
        s.spawn("xterm", ["xterm", "-geometry", "120x40+0+0", "-e", "sh", "-c", "while :; do head -c 600 /dev/urandom | base64; sleep 0.05; done"], dict(os.environ, DISPLAY=":91"))
        time.sleep(1.0)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--transmitir", "--software", "--janela", "1240,620,360,280"], size=(1600, 900))
        st = a.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 20, "a Ana transmitir")
        aid = st["my_id"]
        good = [s.app(n.lower(), d, ["--nome", n, "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"]) for n, d in (("Bia", 92), ("Caio", 93))]
        for v in good:
            v.wait(lambda st: any(x["stream"] == aid and x["shown"] for x in st["views"]), 20, f"{v.name} ver a tela")
        time.sleep(10)
        base = a.state()["sharer"]["kbps"]
        log(f"taxa da Ana com todo mundo em dia: {base} kbit/s")
        k = s.app("k", 94, ["--nome", "Kaio", "--entrar", f"127.0.0.1:{p}", "--senha", "pw", "--assistir"])
        k.wait(lambda st: any(x["stream"] == aid and x["shown"] for x in st["views"]), 20, "o Kaio ver a tela")
        srv_log = os.path.join(s.base, "srv.log")
        start = len(open(srv_log, errors="replace").read())
        # o PC do Kaio travando: congela 1,5 s, solta 1 s, por 45 s (só o processo dele)
        pid = k.proc.pid
        try:
            end = time.time() + 45
            while time.time() < end:
                os.kill(pid, signal.SIGSTOP)
                time.sleep(1.5)
                os.kill(pid, signal.SIGCONT)
                time.sleep(1.0)
        finally:
            os.kill(pid, signal.SIGCONT)
        text = open(srv_log, errors="replace").read()[start:]
        lines = text.splitlines()
        resyncs = [l for l in lines if "Kaio" in l and "recomeçando de um IDR" in l]
        apart = [i for i, l in enumerate(lines) if "Kaio não acompanha" in l]
        log(f"recomeços do Kaio: {len(resyncs)}; ficou à parte: {len(apart)}x")
        expect(apart, "o servidor não deixou o Kaio à parte:\n" + "\n".join(lines[-25:]))
        after = lines[apart[0] + 1:]
        slow_after = [l for l in after if "pedindo taxa menor" in l]
        log(f"pedidos de taxa menor depois de ficar à parte: {len(slow_after)}")
        for l in slow_after[:5]:
            log("  " + l)
        expect(len(slow_after) <= 1, f"continuou pedindo taxa menor por causa do Kaio ({len(slow_after)}x)")
        # IDR pedido por causa dele: no máximo um a cada ~10 s depois de ficar à parte
        resync_after = [l for l in after if "Kaio" in l and "recomeçando de um IDR" in l]
        expect(len(resync_after) <= 6, f"o Kaio continuou pedindo IDR toda hora ({len(resync_after)}x)")
        now = a.state()["sharer"]["kbps"]
        log(f"taxa da Ana no fim: {now} kbit/s (antes do Kaio: {base})")
        expect(now >= base * 0.7, f"a taxa ficou presa lá embaixo: {now} de {base} kbit/s")
        for v in good:
            x = next(x for x in v.state()["views"] if x["stream"] == aid)
            log(f"{v.name}: {x['fps']} q/s, atraso {x['latency']} ms")
            expect(x["fps"] >= 10, f"{v.name} quase não vê nada: {x['fps']} q/s")


@test
def caminho_do_video():
    """Configurações → Depuração mostra por onde o vídeo passa (encoder da placa ou não, decoder de cada transmissão e, se não é na placa, por quê) e copia o texto."""
    with Session("caminho", audio=True) as s:
        s.fake_camera()
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        dono.click("##camera")
        dono.wait(lambda st: st["camera"] and st["camera"]["state"] == "live", 15, "a câmera ficar ao vivo")
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}", "--assistir"])
        conv.wait(lambda st: any(v["shown"] for v in st["views"]), 15, "ver a câmera")
        for who in (dono, conv):
            who.click("##gear")
            who.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
            who.click("##cfg-depuracao")
            settings_click(who, "###vpathcopy")
        st = dono.wait(lambda st: "Câmera: captura" in st["clipboard"], 5, "o texto de quem transmite")
        log("quem transmite:\n" + st["clipboard"])
        expect("Encoder da placa:" in st["clipboard"] and "Desenho:" in st["clipboard"], "faltou o encoder ou o desenho")
        st = conv.wait(lambda st: "Assistindo" in st["clipboard"], 5, "o texto de quem assiste")
        # o shader de conversão de cor compilou (senão a CPU converte, em silêncio)
        expect(st["gpu_yuv"], "a conversão de cor na placa não ligou (shader?)")
        log("quem assiste:\n" + st["clipboard"])


@test
def novato_assiste():
    """Quem entrou e está com o palco vazio: quando alguém começa a transmitir, o aviso "começou a transmitir · clique pra assistir" assiste com um clique (o palco mostra um cartão grande "Assistir fulano", no print); a opção "assistir sozinho" (desligada por padrão) abre sozinha uma vez."""
    with Session("novato", audio=True) as s:
        s.fake_camera()
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p)])
        dono.wait(lambda st: st["status"] == "connected", 10, "o dono entrar")
        did = dono.state()["my_id"]
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", f"127.0.0.1:{p}"])
        conv.wait(lambda st: st["status"] == "connected", 10, "o convidado entrar")
        time.sleep(1.0)
        dono.click("##camera")
        dono.wait(lambda st: st["camera"] and st["camera"]["state"] == "live", 15, "a câmera ficar ao vivo")
        # câmera não é "começou a transmitir": o aviso é da tela. Então: a tela
        dono.click(contains="Compartilhar tela##share")
        dono.wait(lambda st: st["share_modal"], 3, "abrir o compartilhar tela")
        dono.click(contains="###golive", window="Compartilhar")
        dono.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 15, "a tela ao vivo")
        conv.wait(lambda st: any("clique pra assistir" in t for t in st["toasts"]), 10, "o aviso clicável")
        time.sleep(0.4)
        conv.screenshot(os.path.join(s.base, "palco-vazio-um-ao-vivo.png"))
        conv.click(contains="clique pra assistir")
        conv.wait(lambda st: any(v["stream"] == did for v in st["views"]), 5, "assistir pelo aviso")
        conv.stop()
        # outro convidado com a opção ligada: abre sozinho (uma pessoa só ao vivo: a tela)
        dono.click("##camera")
        dono.wait(lambda st: not st["camera"] or st["camera"]["state"] != "live", 10, "a câmera desligar")
        auto = s.app("auto", 93, ["--nome", "Auto", "--entrar", f"127.0.0.1:{p}"], config={"auto_watch": "1", "name": "Auto"})
        auto.wait(lambda st: any(v["stream"] == did for v in st["views"]), 15, "assistir sozinho (opção ligada)")


@test
def convite_na_janela_aberta():
    """Link telinha:// clicado com o telinha já aberto (mesma configuração): o processo novo entrega o convite pra janela aberta e fecha na hora; a janela aberta entra na sala (antes abria uma segunda janela)."""
    with Session("convite-aberto") as s:
        p = port()
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p), "--senha", "pw1"])
        dono.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        conv = s.app("conv", 92, ["--nome", "Conv"])
        conv.wait(lambda st: st["screen"] == "home", 10, "a tela inicial")
        t0 = time.time()
        segundo = s.spawn("conv-link", [APP, f"telinha://127.0.0.1:{p}#pw1"], conv.env())
        try:
            segundo.wait(5)
        except subprocess.TimeoutExpired:
            raise QAError("o segundo processo não fechou (abriu outra janela?)")
        expect(segundo.returncode == 0, f"o segundo processo saiu com {segundo.returncode}")
        log(f"o segundo processo entregou o convite e fechou em {time.time() - t0:.2f} s")
        conv.wait(lambda st: st["status"] == "connected", 10, "a janela aberta entrar pelo convite")


@test
def convite_https():
    """Com o site do projeto conhecido, "Convidar" copia o link https da página de convite (clicável no Discord); quem tem o app entra colando esse link (ou o telinha:// de dentro dele)."""
    with Session("convite-https") as s:
        p = port()
        site = "https://exemplo.github.io/telinha/"
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p), "--senha", "pw1"], extra_env={"TELINHA_SITE": site})
        dono.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        dono.click("##invite")
        st = dono.wait(lambda st: st["clipboard"].startswith(site + "j/#i="), 3, "o link https na área de transferência")
        link = st["clipboard"]
        log(f"convite: {link[:90]}...")
        from urllib.parse import unquote
        inv = unquote(link.split("#i=", 1)[1])
        expect(inv.startswith("telinha://") and inv.endswith("#pw1"), f"o link não leva o convite: {inv}")
        conv = s.app("conv", 92, ["--nome", "Conv", "--entrar", link])
        conv.wait(lambda st: st["status"] == "connected", 10, "entrar pelo link https")


@test
def chamar_galera_de_fora():
    """"Chamar a galera de fora" (um botão só): o roteador não abre a porta (nem UPnP nem NAT-PMP respondem) e o link público liga sozinho."""
    with Session("chamar") as s:
        p, ctl, dead, dead2 = port(), port(), port(), port()
        s.spawn("mockbore", [sys.executable, os.path.join(os.path.dirname(__file__), "mockbore.py"), str(ctl)], dict(os.environ))
        time.sleep(0.5)
        dono = s.app("dono", 91, ["--nome", "Dono", "--criar", str(p), "--senha", "segredo1"], config={"tunnel_host": f"127.0.0.1:{ctl}"},
                     extra_env={"TELINHA_UPNP_SSDP": f"127.0.0.1:{dead}", "TELINHA_NATPMP": f"127.0.0.1:{dead2}"})
        dono.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        dono.click("###callout")
        dono.wait(lambda st: st["upnp"] is not None, 3, "tentar a porta no roteador primeiro")
        st = dono.wait(lambda st: st["tunnel"] and st["tunnel"]["state"] == "ready", 40, "o link público ligar sozinho")
        log(f"link público: {st['tunnel']['addr']}")
        expect(st["upnp"] is None, "a tentativa da porta devia ter sido largada")
        expect(any("liguei o link público" in t for t in st["toasts"]), f"sem aviso: {st['toasts']}")


@test
def relatorio_de_travamento():
    """O app cai (falha de memória e panic): na próxima abertura pergunta se manda o relatório; mandando, o gofile (de mentira) recebe o motivo e a pilha."""
    with Session("travou") as s:
        gf = port()
        s.spawn("gofile", [sys.executable, os.path.join(os.path.dirname(__file__), "mockupload.py"), str(gf), "gofile", os.path.join(s.base, "gofile")], dict(os.environ))
        a = crash_run(s, "a", 91, "1")
        rep = open(os.path.join(a.cfg, "telinha", "telinha-travou.txt"), errors="replace").read()
        log("relatório:\n" + rep[:1500])
        expect("SIGSEGV" in rep and "pilha:" in rep and "telinha 3." in rep, "relatório incompleto")
        expect("OpenGL: " in rep and "sessão: " in rep, "relatório sem a placa e a sessão")
        # binário PIE: a pilha vem em deslocamentos, que o simbolos.py traduz com o .debug deste build
        expect(re.search(r"^  telinha\+0x[0-9a-f]+$", rep, re.M), "pilha sem os deslocamentos no telinha")
        sym = subprocess.run([sys.executable, os.path.join(os.path.dirname(__file__), "..", "simbolos.py"), os.path.join(a.cfg, "telinha", "telinha-travou.txt")],
                             capture_output=True, text=True).stdout
        log("símbolos:\n" + sym[:1200])
        expect("crash_now" in sym or "testCrash" in sym, "o simbolos.py não achou a função que travou")
        b = s.app("a", 91, ["--nome", "Ana"], extra_env={"TELINHA_GOFILE_URL": f"http://127.0.0.1:{gf}/uploadfile"})
        b.wait(lambda st: st["crash_prompt"] and st["crash_pending"], 10, "o aviso de que travou")
        b.click("##travoumandar")
        b.toasted("Relatório mandado", 30)
        b.wait(lambda st: not st["crash_pending"] and not st["crash_prompt"], 5, "o relatório sair da fila")
        body = open(os.path.join(s.base, "gofile", "post1.bin"), "rb").read()
        expect(b"SIGSEGV" in body and b"telinha-travou.txt" in body, f"o gofile não recebeu o relatório: {body[:300]!r}")
        b.stop()
        # panic do Zig: a mensagem vai junto; "Agora não" não pergunta de novo
        crash_run(s, "a", 91, "panic")
        rep = open(os.path.join(a.cfg, "telinha", "telinha-travou.txt"), errors="replace").read()
        expect("teste de travamento" in rep and "SIGABRT" in rep, f"panic sem a mensagem: {rep[:600]}")
        c2 = s.app("a", 91, ["--nome", "Ana"])
        c2.wait(lambda st: st["crash_prompt"], 10, "o aviso de novo")
        c2.click("##travounao")
        c2.wait(lambda st: not st["crash_prompt"] and not st["crash_pending"], 5, "dispensar")
        expect(os.path.exists(os.path.join(a.cfg, "telinha", "telinha-travou-antigo.txt")), "o relatório dispensado sumiu (devia ficar o antigo)")


@test
def tema_arquivo_css():
    """Tema personalizado lendo um arquivo CSS: aplica na hora e acompanha quando o arquivo é salvo de novo (sem reabrir nada)."""
    with Session("cssfile") as s:
        css = os.path.join(s.base, "meu-tema.css")
        def write(bg):
            with open(css, "w") as f:
                f.write(f":root {{ --bg-dark: {bg}; --bg-card: #0a050f; --neon-purple: #9333ea; --neon-fuchsia: #d946ef; --text-main: #e5e7eb; --terminal-green: #22c55e; }}\n")
        write("#050505")
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(port())], config={"theme": "personalizado", "name": "Ana"})
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        a.click("##gear")
        a.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        a.click("##cfg-aparencia")
        lido = lambda st: st["cfg"]["css_status"] == "ok" and st["cfg"]["custom_theme"].startswith("050505,0a050f,9333ea")
        # digitar um caminho comprido com a máquina ocupada às vezes perde tecla:
        # se não leu, digita de novo uma vez (e mostra o que o app viu)
        for tentativa in range(2):
            # um clique atrasado da tentativa anterior pode ter chegado agora: aí o
            # botão já virou "Parar" e clicar de novo desligaria o arquivo
            if a.state()["cfg"]["css_status"] != "off":
                break
            settings_find(a, "##csspath")
            a.fill("##csspath", css)
            # o caminho é comprido: espera o app terminar de ler o que foi digitado
            try:
                a.wait(lambda st: st["cfg"]["custom_css"] == css, 8, "o caminho inteiro no campo")
            except QAError:
                if tentativa == 1:
                    raise
                continue
            settings_click(a, "##cssfile")
            try:
                a.wait(lambda st: st["cfg"]["css_status"] != "off", 4, "ler o arquivo")
                break
            except QAError:
                cf = a.state()["cfg"]
                log(f"tentativa {tentativa + 1}: custom_css={cf['custom_css']!r} css_status={cf['css_status']} custom_theme={cf['custom_theme'][:24]}")
                if tentativa == 1:
                    raise
        a.wait(lido, 4, "ler o arquivo")
        write("#101820")
        a.wait(lambda st: st["cfg"]["custom_theme"].startswith("101820,"), 6, "acompanhar o arquivo salvo de novo")
        ini_path = os.path.join(a.cfg, "telinha", "config.ini")
        t0 = time.time()
        while f"custom_css={css}" not in open(ini_path).read() and time.time() - t0 < 3:
            time.sleep(0.1)
        expect(f"custom_css={css}" in open(ini_path).read(), f"o caminho não foi salvo (estado: {a.state()['cfg']['custom_css']!r})")
        os.remove(css)
        a.wait(lambda st: st["cfg"]["css_status"] == "missing", 6, "avisar que o arquivo sumiu")


@test
def windows_exe():
    """O telinha.exe (wine isolado): entra, assiste, lista janelas, compartilha só uma janela e a câmera avisa que não tem."""
    import subprocess
    from telinha_qa import WINEPREFIX
    with Session("wine") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p), "--transmitir", "--software"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        tela = 96 + int(os.environ.get("QA_TELAS", "0"))
        s.display(tela)
        # outra janela no "Windows" pra compartilhar (o bloco de notas do wine)
        s.spawn("notepad", ["wine", "notepad"], {k: v for k, v in os.environ.items() if k != "WAYLAND_DISPLAY"} | {"DISPLAY": f":{tela}", "WINEPREFIX": WINEPREFIX, "WINEDEBUG": "-all"})
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}", "--assistir", "--software"])
        # o bloco de notas vai pro lado (senão fica por cima do telinha e pega os cliques)
        expect(w.move_x_window("Untitled - Notepad", 1290, 0, 300, 300), "o bloco de notas não abriu")
        lid = w.member_id("Linux")
        w.wait(lambda st: any(v["stream"] == lid and v["shown"] for v in st["views"]), 40, "o .exe ver a tela do Linux")
        # compartilhar: a lista tem monitor e janelas (o bloco de notas, não o próprio telinha)
        w.click(contains="Compartilhar tela##share")
        st = w.wait(lambda st: st["share_modal"] and any(x["name"].startswith("Janela:") for x in st["sources"]), 20, "a lista de janelas")
        names = [x["name"] for x in st["sources"]]
        log(f"fontes no .exe: {names}")
        expect(not any("telinha" in n.lower() for n in names if n.startswith("Janela:")), "a lista mostrou a janela do próprio telinha")
        # no Windows as fontes são cartões com miniatura (ao vivo)
        time.sleep(2.0)
        w.screenshot(os.path.join(s.base, "miniaturas.png"))
        w.click(contains="Janela:", window="srcgrid")
        w.wait(lambda st: st["sources"][st["source_idx"]]["name"].startswith("Janela:"), 5, "escolher a janela")
        w.click(contains="###golive", window="Compartilhar")
        st = w.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live", 30, "o .exe transmitir a janela")
        st = w.wait(lambda st: st["sharer"]["backend"] != "", 10, "o método de captura")
        log(f"transmitindo a janela: {st['sharer']}")
        wid = a.member_id("Windows")
        a.click_rect(a.live_row(wid))
        sv = a.wait(lambda st: any(v["stream"] == wid and v["shown"] for v in st["views"]), 30, "o Linux ver a janela")
        v = next(v for v in sv["views"] if v["stream"] == wid)
        log(f"o Linux vê a janela em {v['w']}x{v['h']}")
        expect(v["w"] < 1280 or v["h"] < 760, "isso parece a tela inteira, não a janela")
        # câmera: no wine não tem nenhuma; avisa e não trava
        w.click("##camera")
        w.wait(lambda st: st["camera"] is None and any("câmera" in t.lower() for t in st["toasts"]), 20, "avisar que não tem câmera")


@test
def windows_janela_minimizada():
    """Janela minimizada aparece na lista de compartilhar (marcada) e dá pra transmitir (ela volta sem roubar o foco)."""
    from telinha_qa import WINEPREFIX
    with Session("winmin") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        tela = 96 + int(os.environ.get("QA_TELAS", "0"))
        s.display(tela)
        env = {k: v for k, v in os.environ.items() if k != "WAYLAND_DISPLAY"} | {"DISPLAY": f":{tela}", "WINEPREFIX": WINEPREFIX, "WINEDEBUG": "-all"}
        s.spawn("notepad", ["wine", "cmd", "/c", "start", "/min", "notepad"], env)
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}", "--software"])
        w.wait(lambda st: st["status"] == "connected", 30, "o .exe entrar")
        time.sleep(2)
        w.click(contains="Compartilhar tela##share")
        st = w.wait(lambda st: st["share_modal"] and any(x["name"].endswith("minimizada") for x in st["sources"]), 30, "a janela minimizada na lista")
        names = [x["name"] for x in st["sources"]]
        log(f"fontes: {names}")
        w.click(contains="minimizada", window="srcgrid")
        w.wait(lambda st: st["sources"][st["source_idx"]]["name"].endswith("minimizada"), 5, "escolher a janela minimizada")
        w.click(contains="###golive", window="Compartilhar")
        try:
            st = w.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["frames"] >= 1 and st["sharer"]["w"] > 200, 30, "transmitir a janela que estava minimizada (no tamanho dela, não no do ícone)")
        except QAError:
            log(f"sharer: {w.state()['sharer']}")
            raise
        log(f"transmitindo: {st['sharer']['backend']} {st['sharer']['w']}x{st['sharer']['h']}")


@test
def windows_log_depuracao():
    """O .exe (wine) com o log de depuração ligado: dados do Windows no cabeçalho, amostras, e o envio pelo WinHTTP (gofile de mentira)."""
    with Session("windebug") as s:
        gf = port()
        s.spawn("gofile", [sys.executable, os.path.join(os.path.dirname(__file__), "mockupload.py"), str(gf), "gofile", os.path.join(s.base, "gofile")], dict(os.environ))
        p = port()
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p), "--transmitir", "--software"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}", "--assistir", "--software"],
                       extra_env={"TELINHA_GOFILE_URL": f"http://127.0.0.1:{gf}/uploadfile"}, config={"debug_log": "1", "debug_send": "0", "name": "Windows"})
        lid = w.member_id("Linux")
        w.wait(lambda st: any(v["stream"] == lid and v["shown"] for v in st["views"]), 40, "o .exe ver a tela do Linux")
        st = w.wait(lambda st: st["debug_on"], 5, "o log ligado (da configuração)")
        logf = os.path.join(w.dir, "appdata", "telinha-debug.log")
        t0 = time.time()
        txt = ""
        while time.time() - t0 < 15:
            txt = open(logf, errors="replace").read() if os.path.exists(logf) else ""
            if "cpu app=" in txt and "assistindo" in txt:
                break
            time.sleep(0.3)
        log("log do .exe:\n" + "\n".join(l for l in txt.splitlines() if not l.startswith("[telinha]"))[:2500])
        for part in ["windows", "processador:", "OpenGL:", "cpu app=", "assistindo"]:
            expect(part in txt, f"faltou {part!r} no log do .exe")
        w.click("##gear")
        w.wait(lambda st: st["settings_modal"], 3, "abrir as configurações")
        w.click("##cfg-depuracao")
        settings_click(w, "##dbgsend")
        st = w.wait(lambda st: st["debug_send"] in ("done", "failed"), 40, "o envio pelo WinHTTP")
        expect(st["debug_send"] == "done" and st["debug_result"] == "https://gofile.io/d/teste1", f"envio: {st['debug_send']} {st['debug_result']}")
        ok, body = multipart_has_log(os.path.join(s.base, "gofile", "post1.bin"))
        expect(ok, f"o gofile não recebeu o log do .exe: {body[:300]!r}")


@test
def windows_relatorio_de_travamento():
    """O .exe (wine) cai: o filtro de exceção do Windows escreve o motivo e a pilha (módulo+deslocamento)."""
    with Session("wintravou") as s:
        a = crash_run(s, "w", 96, "1", wine=True)
        path = os.path.join(a.dir, "appdata", "telinha-travou.txt")
        expect(os.path.exists(path), "o .exe não escreveu o relatório")
        rep = open(path, errors="replace").read()
        log("relatório do .exe:\n" + rep[:1500])
        expect("acesso inválido à memória" in rep and "telinha.exe+0x" in rep and "pilha:" in rep, "relatório do .exe incompleto")


@test
def windows_chat_imagem():
    """O .exe (wine) cola uma imagem no chat (área de transferência do Windows) e o Linux vê."""
    with Session("winchat") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p)])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}"], extra_env={"TELINHA_DEBUG": "1"})
        w.wait(lambda st: st["status"] == "connected", 60, "o .exe entrar")
        png = os.path.join(s.base, "teste.png")
        write_png(png, 320, 180)
        s.spawn("xclip", ["xclip", "-quiet", "-selection", "clipboard", "-t", "image/png", "-i", png], dict(os.environ, DISPLAY=f":{w.num}"))
        time.sleep(1)
        w.click("##chatin")
        w.key("v", ctrl=True)
        w.wait(lambda st: st["img_confirm"], 30, "a prévia da imagem no .exe")
        w.key("Return")
        st = a.wait(lambda st: any(l["img"] and l["img_ready"] for l in st["chat"]), 30, "o Linux ver a imagem colada no .exe")
        img = next(l for l in st["chat"] if l["img"])
        log(f"imagem do .exe: {img['img_w']}x{img['img_h']}, {img['img_bytes']} bytes")
        expect((img["img_w"], img["img_h"]) == (320, 180), f"tamanho errado: {img['img_w']}x{img['img_h']}")
        w.wait(lambda st: any(l["img"] and l["img_ready"] for l in st["chat"]), 10, "o .exe mostrar a própria imagem")


@test
def windows_canais_e_estatisticas():
    """O .exe (wine) hospeda a sala: o Linux troca de canal nela, e o dono (o .exe) vê as estatísticas com CPU e memória do processo (GetProcessTimes/K32GetProcessMemoryInfo)."""
    with Session("winstats") as s:
        p = port()
        w = s.wine_app("w", 96, ["--nome", "Windows", "--criar", str(p)])
        w.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 60, "o .exe abrir a sala")
        a = s.app("a", 91, ["--nome", "Linux", "--entrar", f"127.0.0.1:{p}"])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "o Linux entrar")
        a.click("##chatin")
        time.sleep(0.2)
        a.type("/join jogos\n")
        w.wait(lambda st: any(ch["name"] == "jogos" and ch["people"] == 1 for ch in st["channels"]), 10, "o .exe ver o canal novo")
        menu_sala(w, "###srvstats")
        st = w.wait(lambda st: st["stats_gen"] >= 2 and st["stats"]["rss_kb"] > 0, 15, "as estatísticas no .exe")
        log(f"estatísticas no .exe: {st['stats']}")
        expect(st["stats"]["conns"] == 2 and st["stats"]["channels"] == 2, f"números errados: {st['stats']}")
        st = w.wait(lambda st: st["stats"]["cpu"] > 0, 10, "a CPU do processo (GetProcessTimes)")


@test
def windows_encoder():
    """O .exe (wine) transmitindo com 'usar a placa de vídeo': sem NVIDIA, tenta o Media Foundation e, se não der, openh264 — sempre transmite."""
    with Session("wineenc") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p), "--assistir"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala abrir")
        mf_sw = os.environ.get("QA_MF_SOFTWARE")
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}", "--transmitir"],
                       extra_env={"TELINHA_DEBUG": "1"} | ({"TELINHA_MF_SOFTWARE": "1"} if mf_sw else {}))
        st = w.wait(lambda st: st["sharer"] and st["sharer"]["state"] == "live" and st["sharer"]["encoder"], 60, "o .exe transmitir")
        log(f"encoder no .exe: {st['sharer']['encoder']} (captura {st['sharer']['backend']})")
        wid = a.member_id("Windows")
        sv = a.wait(lambda st: any(v["stream"] == wid and v["shown"] for v in st["views"]), 30, "o Linux ver a tela do .exe")
        log(f"o Linux vê {next(v for v in sv['views'] if v['stream'] == wid)}")


def imagem_do_quadro(app, owner, path):
    """Foto da transmissão de `owner` na tela do app: (fração verde pura, cores diferentes), ou None sem PIL.
    NV12 zerado vira verde puro: é o sinal de um decoder que "entregou" uma imagem vazia."""
    try:
        from PIL import Image
    except ImportError:
        return None
    r = app.tile(owner)
    win, _ = app.items()
    app.screenshot(path)
    im = Image.open(path).convert("RGB")
    # o meio do quadro (sem os botões e etiquetas por cima)
    w, h = r[2] - r[0], r[3] - r[1]
    box = (int(win[0] + r[0] + w * 0.15), int(win[1] + r[1] + h * 0.15), int(win[0] + r[2] - w * 0.15), int(win[1] + r[3] - h * 0.15))
    raw = im.crop(box).tobytes()
    px = [tuple(raw[i:i + 3]) for i in range(0, len(raw) - 2, 3)]
    verde = sum(1 for (cr, cg, cb) in px if cg > 100 and cr < 40 and cb < 40) / max(len(px), 1)
    return verde, len(set(px))


@test
def windows_decoder():
    """O .exe (wine) assistindo com 'usar a placa de vídeo': sem NVIDIA, Media Foundation (QA_MF_SOFTWARE=1) ou openh264; a imagem certa, inclusive quando a resolução muda."""
    with Session("winedec") as s:
        p = port()
        # resolução conferida: sem o ajuste ao tamanho em que o Windows vê
        a = s.app("a", 91, ["--nome", "Linux", "--criar", str(p), "--transmitir", "--software"], config={"view_size": 0})
        a.wait(lambda st: st["status"] == "connected" and st["sharer"] and st["sharer"]["state"] == "live", 15, "a sala abrir transmitindo")
        # no wine o decoder aceita o Direct3D, mas a imagem sairia zerada (o
        # wined3d não lê textura NV12): o app recusa e fica no openh264.
        # QA_MF_SOFTWARE=1 faz o Media Foundation decodificar em software
        mf_sw = os.environ.get("QA_MF_SOFTWARE")
        esperado = "Media Foundation" if mf_sw else "openh264"
        env = {"TELINHA_DEBUG": "1", "TELINHA_SEM_NVDEC": "1"} | ({"TELINHA_MF_SOFTWARE": "1"} if mf_sw else {})
        if os.environ.get("QA_WINEDEBUG"):
            env["WINEDEBUG"] = os.environ["QA_WINEDEBUG"]  # canais de log do wine (diagnóstico)
        w = s.wine_app("w", 96, ["--nome", "Windows", "--entrar", f"127.0.0.1:{p}", "--assistir"], extra_env=env)
        lid = w.member_id("Linux")

        def vista(st):
            return next((v for v in st["views"] if v["stream"] == lid), None)

        def vendo(st, h=None):
            v = vista(st)
            return v and v["shown"] and v["fps"] > 0 and v["decoder"] and (h is None or v["h"] == h)

        v = vista(w.wait(vendo, 60, "o .exe ver a tela do Linux"))
        log(f"o .exe vê {v['w']}x{v['h']} a {v['fps']} fps com {v['decoder']}")
        expect(v["decoder"] == esperado, f"o decoder devia ser {esperado}, foi {v['decoder']}")
        if mf_sw:
            expect("[telinha] decoder: Media Foundation" in w.log_tail(400), "o log do .exe não diz que usou o Media Foundation")

        def confere(nome):
            img = imagem_do_quadro(w, lid, os.path.join(s.base, nome))
            if img is not None:
                log(f"imagem ({nome}): {img[0] * 100:.0f}% verde puro, {img[1]} cores")
                expect(img[0] < 0.5 and img[1] > 8, "a imagem decodificada está vazia (verde) ou lisa demais")

        confere("mf_antes.png")
        h0 = v["h"]
        # quem transmite muda a resolução: SPS novo no meio, o decoder renegocia
        a.click("##share")
        a.wait(lambda st: st["share_modal"], 3, "abrir as configurações da transmissão")
        if a.find("480p", timeout=1.0, need=False) is None:
            a.click("##shareadvbtn")
            time.sleep(0.3)  # o modal cresce e se recentraliza
        a.click("480p")
        a.wait(lambda st: st["cfg"]["resolution"] == 3, 3, "escolher 480p")
        a.click("Aplicar")
        a.toasted("Configurações aplicadas")
        v = vista(w.wait(lambda st: vendo(st, 480), 30, "o .exe ver a tela em 480p"))
        log(f"depois de mudar: {v['w']}x{v['h']} (antes {h0}) a {v['fps']} fps com {v['decoder']}")
        expect(h0 != 480, "a resolução não mudou")
        time.sleep(2)
        v = vista(w.wait(vendo, 10, "o .exe continuar vendo"))
        expect(v["decoder"] == esperado, f"o decoder virou {v['decoder']} depois de mudar a resolução")
        confere("mf_depois.png")


@test
def layout_da_sala():
    """Sala estilo Meet: o painel do lado (Chat e Pessoas) abre e fecha pelos botões da barra de baixo, pelas abas dele e por Ctrl+J / Ctrl+B; a borda muda a largura (duplo clique volta); nas configurações ele vai pra esquerda; fica salvo."""
    with Session("layout") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)], size=(1440, 860))
        st = a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        expect(st["chat_visible"] and not st["side_visible"], f"o chat devia começar aberto: {st['chat_visible']} {st['side_visible']}")
        # os botões da barra de baixo: Pessoas troca a página, de novo fecha
        a.click("##peoplebtn")
        a.wait(lambda st: st["side_visible"] and st["cfg"]["panel_page"] == 1, 3, "o Pessoas abrir a lista")
        a.click("##peoplebtn")
        a.wait(lambda st: not st["side_visible"] and not st["cfg"]["show_chat"], 3, "o Pessoas de novo fechar o painel")
        time.sleep(0.6)  # o painel sai deslizando (e a barra, no meio do palco, anda junto)
        a.click("##chatbtn")
        a.wait(lambda st: st["chat_visible"], 3, "o Chat abrir o painel no chat")
        time.sleep(0.6)  # o painel entra deslizando
        # as abas do painel
        a.click("Pessoas###ptab1")
        a.wait(lambda st: st["side_visible"], 3, "a aba Pessoas")
        a.click("Chat###ptab0")
        a.wait(lambda st: st["chat_visible"], 3, "a aba Chat")
        # atalhos
        a.move(500, 400)
        a.key("j", ctrl=True)
        a.wait(lambda st: not st["chat_visible"] and not st["cfg"]["show_chat"], 3, "o Ctrl+J fechar o chat")
        a.key("b", ctrl=True)
        a.wait(lambda st: st["side_visible"], 3, "o Ctrl+B abrir Pessoas")
        a.key("j", ctrl=True)
        a.wait(lambda st: st["chat_visible"], 3, "o Ctrl+J trocar pro chat")
        time.sleep(0.6)  # o painel termina de entrar
        # a borda do painel: arrastar pra esquerda alarga; duplo clique volta ao normal
        it = a.find("##panelsplit")
        x, y = a._abs(it)
        drag_abs(a, x, y, x - 90, y, steps=9)
        a.wait(lambda st: st["cfg"]["panel_w"] > 400, 3, "a largura do painel mudar")
        it = a.find("##panelsplit")
        x2, y2 = a._abs(it)
        expect(x2 < x - 50, f"a borda do painel não andou ({x} → {x2})")
        a.click_at(x2, y2, double=True)
        a.wait(lambda st: st["cfg"]["panel_w"] == 350, 3, "o duplo clique voltar a largura ao normal")
        # nas configurações (Aparência), o painel vai pra esquerda
        a.click("##gear")
        a.click("##cfg-aparencia")
        achar_rolando(a, contains="###cfg_swap")
        a.click(contains="###cfg_swap")
        a.wait(lambda st: st["cfg"]["swap_sides"], 3, "o painel na esquerda")
        a.key("Escape")
        a.wait(lambda st: not st["settings_modal"], 3, "fechar as configurações")
        time.sleep(0.6)
        expect(a.find("##hidechat")["x0"] < 720, "com o painel na esquerda, o fechar devia estar na metade esquerda")
        a.screenshot(os.path.join(s.base, "painel_esquerda.png"))
        # fica salvo: fecha o painel, abre o app de novo, continua fechado
        a.key("j", ctrl=True)
        a.wait(lambda st: not st["cfg"]["show_chat"], 3, "fechar o painel")
        a.stop()
        b = s.app("a", 91, ["--nome", "Ana", "--criar", str(port())], size=(1440, 860))
        b.wait(lambda st: st["status"] == "connected" and not st["chat_visible"] and st["cfg"]["swap_sides"], 10, "o painel continuar fechado (e na esquerda) depois de abrir de novo")


@test
def tour_e_ajuda():
    """Primeira vez numa sala: o tour aparece sozinho (passo a passo, Próximo e Pular) e não volta mais; a ajuda (botão ? e F1) explica e refaz o tour."""
    with Session("tour") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p)], size=(1440, 860), extra_env={"TELINHA_QA_TOUR": "1"})
        a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        a.wait(lambda st: st["tour_on"] and st["tour_step"] == 0, 5, "o tour começar sozinho")
        a.screenshot(os.path.join(s.base, "tour_1.png"))
        a.click("Próximo###tournext")
        a.wait(lambda st: st["tour_step"] == 1, 3, "o segundo passo")
        a.click("Próximo###tournext")
        a.wait(lambda st: st["tour_step"] == 2, 3, "o terceiro passo")
        # enquanto o tour está na tela, o resto não responde (o clique não abre as configurações)
        a.click_at(*a._abs(a.find("##gear")))
        time.sleep(0.4)
        expect(not a.state()["settings_modal"], "o clique passou pelo tour")
        a.click("Pular###tourskip")
        a.wait(lambda st: not st["tour_on"] and st["cfg"]["tour_done"], 3, "pular o tour (e lembrar)")
        # a ajuda: botão ? e F1
        a.click("##help")
        a.wait(lambda st: st["help_open"], 3, "a ajuda abrir")
        a.find(contains="Fazer o tour de novo")
        a.click("Entendi###helpok")
        a.wait(lambda st: not st["help_open"], 3, "a ajuda fechar")
        a.move(700, 400)
        a.key("F1")
        a.wait(lambda st: st["help_open"], 3, "o F1 abrir a ajuda")
        a.click(contains="###tourreplay")
        a.wait(lambda st: st["tour_on"] and st["tour_step"] == 0 and not st["help_open"], 3, "refazer o tour pela ajuda")
        for i in range(1, 5):
            a.click("Próximo###tournext" if i < 5 else "Entendi!###tournext")
            time.sleep(0.25)
        a.click("Entendi!###tournext")
        a.wait(lambda st: not st["tour_on"], 3, "o tour acabar no último passo")
        # abre de novo: o tour não volta
        a.stop()
        b = s.app("a", 91, ["--nome", "Ana", "--criar", str(port())], size=(1440, 860), extra_env={"TELINHA_QA_TOUR": "1"})
        b.wait(lambda st: st["status"] == "connected", 10, "a sala de novo")
        time.sleep(1.5)
        expect(not b.state()["tour_on"], "o tour voltou depois de visto")


@test
def salas_recentes():
    """A tela inicial lista as salas em que a pessoa entrou: um clique entra de novo (com a senha e o canal); o x tira da lista."""
    with Session("recentes") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--senha", "pw"])
        a.wait(lambda st: st["status"] == "connected", 10, "a sala")
        b = s.app("b", 92, [], config={"name": "Bia"})
        b.wait(lambda st: st["screen"] == "home" and st["n_recent"] == 0, 10, "a tela inicial sem recentes")
        b.fill("##addr", f"telinha://127.0.0.1:{p}#pw")
        b.click("Entrar##go")
        b.wait(lambda st: st["status"] == "connected", 10, "a Bia entrar pelo convite")
        b.click("##leave")
        b.wait(lambda st: st["screen"] == "home" and st["n_recent"] == 1, 10, "a sala nas recentes")
        b.screenshot(os.path.join(s.base, "recentes.png"))
        # apaga o que estava no campo: entra só pela lista (com a senha guardada)
        b.fill("##addr", "")
        b.fill("##pass", "")
        # clica no "Entrar" desenhado na direita da linha (o clique tem que cair
        # na linha que aparece, não só no item)
        time.sleep(0.5)
        row = b.find("###recent")
        go = b.find("Entrar##go")
        expect(abs(row["x0"] - go["x0"]) < 60, f"a linha clicável da sala recente não está embaixo do cartão (x {row['x0']} e o Entrar em {go['x0']})")
        win, _ = b.items()
        b.click_at(win[0] + row["x1"] - 70, win[1] + (row["y0"] + row["y1"]) / 2)
        b.wait(lambda st: st["screen"] == "room" and st["status"] == "connected", 10, "entrar de novo pela lista")
        b.click("##leave")
        b.wait(lambda st: st["screen"] == "home", 10, "voltar pra tela inicial")
        time.sleep(1.0)  # o cartão entra deslizando
        b.click("##recentx")
        b.wait(lambda st: st["n_recent"] == 0, 3, "o x tirar a sala da lista")


@test
def assistir_pela_lista():
    """Quem está ao vivo aparece na lista da esquerda com Assistir; a barra do palco para de assistir e assiste todas; grade e destaque com duas telas."""
    with Session("pelalista") as s:
        p = port()
        a = s.app("a", 91, ["--nome", "Ana", "--criar", str(p), "--transmitir", "--software"], size=(1440, 860))
        b = s.app("b", 92, ["--nome", "Bruno", "--entrar", f"127.0.0.1:{p}", "--transmitir", "--software"], size=(1440, 860))
        c = s.app("c", 93, ["--nome", "Carol", "--entrar", f"127.0.0.1:{p}"], size=(1440, 860))
        c.wait(lambda st: sum(1 for m in st["members"] if m["streaming"]) == 2, 20, "os dois ao vivo")
        expect(not c.state()["views"], "assistiu sozinho")
        # o cartão da lista de Pessoas: um clique assiste
        c.show_people()
        c.click("live")
        c.wait(lambda st: len(st["views"]) == 1 and st["views"][0]["shown"], 20, "assistir pela lista")
        # a barra do palco: assistir a outra, parar de assistir
        c.click(contains="###watchall")
        c.wait(lambda st: len(st["views"]) == 2, 20, "assistir as duas pela barra do palco")
        c.click("Destaque")
        c.wait(lambda st: st["focused"] is not None, 3, "o destaque")
        c.click("Grade")
        c.wait(lambda st: st["focused"] is None, 3, "a grade")
        c.screenshot(os.path.join(s.base, "duas_telas.png"))
        c.click(contains="###unwatchall")
        c.wait(lambda st: not st["views"], 5, "parar de assistir tudo")


@test
def canal_com_servidor_antigo():
    """App novo com servidor de antes da 3.11 (QA_SERVER_ANTIGO): a aba leva o chat e a call juntos mesmo assim (a call já, o chat logo depois)."""
    old = os.environ.get("QA_SERVER_ANTIGO")
    if not old:
        log("sem QA_SERVER_ANTIGO (o telinha-server de uma versão antes da 3.11): pulei")
        return
    with Session("srvantigo") as s:
        p = port()
        s.spawn("srv", [old, "--porta", str(p), "--canais", "geral,jogos"], {k: os.environ[k] for k in ("HOME", "PATH")})
        time.sleep(0.6)
        a = s.app("a", 91, ["--nome", "Ana", "--entrar", f"127.0.0.1:{p}"])
        a.wait(lambda st: st["status"] == "connected" and st["channels_supported"], 10, "a Ana entrar")
        time.sleep(1.0)
        a.click("#jogos")
        a.wait(lambda st: st["call"] == "jogos" and st["channel"] == "jogos", 5, "a call e o chat irem pro jogos")
        expect(not any("rápido demais" in t for t in a.state()["toasts"]), f"o servidor reclamou da troca: {a.state()['toasts']}")


# ---------------------------------------------------------------------------


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("-")]
    if "-l" in sys.argv:
        for t in TESTS:
            print(f"{t.__name__}: {t.__doc__}")
        return 0
    chosen = [t for t in TESTS if not args or any(a in t.__name__ for a in args)]
    failed = []
    for t in chosen:
        log(f"=== {t.__name__}: {t.__doc__}")
        t0 = time.time()
        try:
            t()
            log(f"ok ({time.time() - t0:.1f} s)")
        except Exception as e:  # noqa: BLE001
            failed.append(t.__name__)
            log(f"FALHOU: {e}")
            traceback.print_exc()
    log(f"{len(chosen) - len(failed)}/{len(chosen)} passaram" + (f"; falharam: {', '.join(failed)}" if failed else ""))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
