//! Idioma da interface. O texto do código é em português; a tabela no fim
//! dá o inglês de cada frase. `tr("...")`, `bufPrint`/`bufPrintZ` procuram a
//! frase na tabela em tempo de compilação: frase sem tradução não compila
//! (o erro diz qual é). "##id" e "###id" do ImGui ficam de fora da busca e
//! voltam iguais nos dois idiomas (o ID não muda com o idioma).
const std = @import("std");
const builtin = @import("builtin");
const is_windows = builtin.os.tag == .windows;

pub const Lang = enum(u8) { pt, en };

var current = std.atomic.Value(Lang).init(.pt);

pub fn get() Lang {
    return current.load(.monotonic);
}

pub fn set(l: Lang) void {
    current.store(l, .monotonic);
}

pub fn english() bool {
    return get() == .en;
}

/// Idioma ao abrir: TELINHA_IDIOMA (pt/en, testes) manda mais que a configuração.
pub fn init(cfg: []const u8) void {
    var buf: [16]u8 = undefined;
    const env = getEnv("TELINHA_IDIOMA", &buf);
    set(if (parse(env)) |l| l else resolve(cfg));
}

/// "pt", "en" ou "auto" (= o do sistema).
pub fn resolve(cfg: []const u8) Lang {
    return parse(cfg) orelse systemLang();
}

fn parse(s: []const u8) ?Lang {
    if (std.ascii.eqlIgnoreCase(s, "pt")) return .pt;
    if (std.ascii.eqlIgnoreCase(s, "en")) return .en;
    return null;
}

/// Português se o sistema estiver em português; senão inglês.
pub fn systemLang() Lang {
    if (is_windows) {
        // LANG_PORTUGUESE = 0x16 (idioma primário: os 10 bits de baixo)
        return if (GetUserDefaultUILanguage() & 0x3ff == 0x16) .pt else .en;
    }
    var buf: [64]u8 = undefined;
    inline for ([_][:0]const u8{ "LC_ALL", "LC_MESSAGES", "LANG" }) |name| {
        const v = getEnv(name, &buf);
        if (v.len > 0) return localeLang(v);
    }
    return .en;
}

/// "pt_BR.UTF-8" → pt; "C", "en_US"... → en.
pub fn localeLang(locale: []const u8) Lang {
    return if (std.ascii.startsWithIgnoreCase(locale, "pt")) .pt else .en;
}

extern "kernel32" fn GetUserDefaultUILanguage() callconv(.winapi) u16;
extern "kernel32" fn GetEnvironmentVariableW(name: [*:0]const u16, buf: [*]u16, size: u32) callconv(.winapi) u32;
extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

/// Variável de ambiente (só ASCII; "" se não tiver).
fn getEnv(comptime name: [:0]const u8, buf: []u8) []const u8 {
    if (is_windows) {
        var w: [64]u16 = undefined;
        const n = GetEnvironmentVariableW(std.unicode.utf8ToUtf16LeStringLiteral(name), &w, w.len);
        if (n == 0 or n >= w.len or n > buf.len) return "";
        for (w[0..n], buf[0..n]) |ch, *o| o.* = if (ch < 128) @intCast(ch) else '?';
        return buf[0..n];
    }
    const v = std.mem.span(getenv(name) orelse return "");
    const n = @min(v.len, buf.len);
    @memcpy(buf[0..n], v[0..n]);
    return buf[0..n];
}

// ---------------------------------------------------------------------------
// Tradução

/// Texto da tela: o português, ou o inglês da tabela.
pub fn tr(comptime pt: [:0]const u8) [:0]const u8 {
    const en = comptime translate(pt);
    return if (english()) en else pt;
}

/// std.fmt.bufPrint com o formato traduzido.
pub fn bufPrint(buf: []u8, comptime pt: []const u8, args: anytype) std.fmt.BufPrintError![]u8 {
    const en = comptime translate(pt);
    return if (english()) std.fmt.bufPrint(buf, en, args) else std.fmt.bufPrint(buf, pt, args);
}

pub fn bufPrintZ(buf: []u8, comptime pt: []const u8, args: anytype) std.fmt.BufPrintError![:0]u8 {
    const en = comptime translate(pt);
    return if (english()) std.fmt.bufPrintZ(buf, en, args) else std.fmt.bufPrintZ(buf, pt, args);
}

/// Tem palavra pra traduzir? (duas letras seguidas fora dos {} do formato)
fn hasWords(comptime s: []const u8) bool {
    var depth: usize = 0;
    var run: usize = 0;
    for (s) |ch| {
        if (ch == '{') depth += 1 else if (ch == '}' and depth > 0) depth -= 1;
        if (depth == 0 and std.ascii.isAlphabetic(ch)) {
            run += 1;
            if (run >= 2) return true;
        } else run = 0;
    }
    return false;
}

fn translate(comptime pt: []const u8) [:0]const u8 {
    comptime {
        @setEvalBranchQuota(200_000);
        const cut = std.mem.indexOf(u8, pt, "##") orelse pt.len;
        const text = pt[0..cut];
        const id = pt[cut..];
        // procura sempre (ex.: "30 q/s" → "30 fps" não tem duas letras
        // seguidas, mas tem tradução); só exige entrada quando tem palavra
        for (table) |p| {
            if (std.mem.eql(u8, p[0], text)) return std.fmt.comptimePrint("{s}{s}", .{ p[1], id });
        }
        if (!hasWords(text)) return std.fmt.comptimePrint("{s}", .{pt});
        @compileError("i18n: falta a tradução em src/i18n.zig: .{ \"" ++ text ++ "\", \"...\" },");
    }
}

/// Frase da tabela (tempo de execução; textos que chegam prontos, do C).
pub fn lookup(text: []const u8) ?[]const u8 {
    for (table) |p| if (std.mem.eql(u8, p[0], text)) return p[1];
    return null;
}

/// Texto pronto (mensagens de erro do código C, nomes das fontes de captura):
/// a frase inteira ou o começo dela (até ":", " (" etc.) se estiver na tabela.
pub fn dynamic(text: []const u8, buf: []u8) []const u8 {
    if (!english()) return text;
    if (lookup(text)) |en| return en;
    var best: ?[2][]const u8 = null;
    for (table) |p| {
        const k = p[0];
        if (k.len < 4 or k.len >= text.len or !std.mem.startsWith(u8, text, k)) continue;
        if (std.mem.indexOfScalar(u8, ":( ;,.", text[k.len]) == null) continue;
        if (best == null or k.len > best.?[0].len) best = p;
    }
    const p = best orelse return text;
    return std.fmt.bufPrint(buf, "{s}{s}", .{ p[1], text[p[0].len..] }) catch text;
}

// ---------------------------------------------------------------------------
// Textos que o servidor manda prontos (em português): traduz aqui, na tela de
// quem recebe, sem mudar o protocolo.

/// "<nome> <frase>" (nome na frente).
const Suffix = struct { []const u8, []const u8 };
const server_suffixes = [_]Suffix{
    .{ " entrou na sala", "{s} joined the room" },
    .{ " saiu da sala", "{s} left the room" },
    .{ " ligou a câmera", "{s} turned on their camera" },
    .{ " começou a transmitir", "{s} started streaming" },
    .{ " destrancou a sala", "{s} unlocked the room" },
    .{ " trancou a sala", "{s} locked the room" },
    .{ " limpou o chat da sala", "{s} cleared the room's chat" },
    .{ " baniu você da sala.", "{s} banned you from the room." },
    .{ " expulsou você da sala.", "{s} kicked you out of the room." },
    .{ " silenciou seu microfone.", "{s} muted your microphone." },
    .{ " liberou seu microfone.", "{s} unmuted your microphone." },
    .{ " parou sua câmera.", "{s} stopped your camera." },
    .{ " parou sua transmissão.", "{s} stopped your stream." },
    .{ " te deu admin na sala.", "{s} made you a room admin." },
    .{ " tirou seu admin.", "{s} removed your admin rights." },
    .{ " tirou seu pincel.", "{s} took away your pen." },
    .{ " devolveu seu pincel.", "{s} gave your pen back." },
    .{ " fixou o canal", "{s} pinned the channel" },
    .{ " soltou o canal", "{s} unpinned the channel" },
    .{ " trancou o canal", "{s} locked the channel" },
    .{ " destrancou o canal", "{s} unlocked the channel" },
    .{ " trocou a senha do canal", "{s} changed the channel password" },
    .{ " tirou a senha do canal", "{s} removed the channel password" },
    .{ " mudou o tópico", "{s} changed the topic" },
    .{ " tirou o tópico", "{s} removed the topic" },
    .{ " deixou invisível o canal", "{s} made the channel invisible" },
    .{ " voltou a mostrar o canal", "{s} made the channel visible again" },
    .{ " foi pra outro canal", "{s} went to another channel" },
};
/// "<quem> <verbo> <quem>".
const server_infixes = [_]Suffix{
    .{ " baniu ", "{s} banned {s}" },
    .{ " expulsou ", "{s} kicked {s} out" },
    .{ " mandou um log: ", "{s} sent a log: {s}" },
    .{ " foi pro #", "{s} went to #{s}" },
    .{ " te levou pro #", "{s} moved you to #{s}" },
    .{ " te tirou do #", "{s} removed you from #{s}" },
    .{ " apagou o #", "{s} deleted #{s}" },
    .{ " tirou do canal: ", "{s} removed from the channel: {s}" },
    .{ " entrou no #", "{s} joined #{s}" },
    .{ " deu OP pra ", "{s} made {s} an OP" },
    .{ " tirou o OP de ", "{s} removed {s}'s OP" },
};
const server_whole = [_]Suffix{
    .{ "O servidor não conseguiu guardar o arquivo.", "The server couldn't store the file." },
    .{ "Esse arquivo não está mais na sala (expira em 2 h).", "That file isn't in the room anymore (it expires after 2 h)." },
    .{ "Essa pessoa não está mais na sala.", "That person isn't in the room anymore." },
    .{ "Essa pessoa usa uma versão do telinha que não recebe mensagem privada.", "That person uses a telinha version that can't receive private messages." },
    .{ "O dono fechou a sala.", "The owner closed the room." },
    .{ "O link público da sala foi desligado.", "The room's public link was turned off." },
    .{ "Você foi removido da sala.", "You were removed from the room." },
    .{ "Você foi banido dessa sala.", "You are banned from this room." },
    .{ "Você continua silenciado pelo admin.", "The admin still has you muted." },
    .{ "Entrando e saindo rápido demais: espera uns segundos e tenta de novo.", "Joining and leaving too fast: wait a few seconds and try again." },
    .{ "A sala está trancada: ninguém novo entra agora.", "The room is locked: no one new can join right now." },
    .{ "A sala está cheia.", "The room is full." },
    .{ "Nome de canal inválido: use letras, números, - ou _ (até 24).", "Invalid channel name: use letters, numbers, - or _ (up to 24)." },
    .{ "Calma: trocando de canal rápido demais.", "Easy: switching channels too fast." },
    .{ "Esse servidor não deixa criar canal novo.", "This server doesn't allow new channels." },
    .{ "O servidor já tem canais demais.", "The server already has too many channels." },
    .{ "Esse canal tem senha.", "This channel has a password." },
    .{ "Você foi tirado desse canal.", "You were removed from this channel." },
    .{ "Senha do canal errada.", "Wrong channel password." },
    .{ "Esse canal está trancado: só admin e os OPs entram.", "This channel is locked: only admins and OPs get in." },
    .{ "Esse canal já tem OPs demais.", "This channel already has too many OPs." },
};

/// Mensagem do servidor (chat do sistema, motivo de recusa, aviso do admin).
pub fn server(text: []const u8, buf: []u8) []const u8 {
    if (!english()) return text;
    for (server_whole) |p| if (std.mem.eql(u8, text, p[0])) return p[1];
    inline for (server_suffixes) |p| {
        if (text.len > p[0].len and std.mem.endsWith(u8, text, p[0]))
            return std.fmt.bufPrint(buf, p[1], .{text[0 .. text.len - p[0].len]}) catch text;
    }
    inline for (server_infixes) |p| {
        if (std.mem.indexOf(u8, text, p[0])) |i| if (i > 0 and i + p[0].len < text.len)
            return std.fmt.bufPrint(buf, p[1], .{ text[0..i], text[i + p[0].len ..] }) catch text;
    }
    return text;
}

// ---------------------------------------------------------------------------
// Tabela: português → inglês. Uma frase por linha; a mesma frase usada em
// vários lugares aparece uma vez só.

const table = [_][2][]const u8{
    // identidade do servidor
    .{ "A assinatura do servidor não confere: alguém pode estar no meio do caminho. Não entrei.", "The server's signature doesn't check out: someone may be in the middle. I didn't join." },
    .{ "A identidade do servidor mudou desde a última vez ({s} → {s}). Se o dono reinstalou o servidor, confie na nova; senão, alguém pode estar no meio do caminho.", "The server's identity changed since last time ({s} → {s}). If the owner reinstalled the server, trust the new one; otherwise someone may be in the middle." },
    .{ "A identidade do servidor não bate com a do convite ({s}, o convite diz {s}): alguém pode estar no meio do caminho. Peça um convite novo.", "The server's identity doesn't match the invite ({s}, the invite says {s}): someone may be in the middle. Ask for a new invite." },
    .{ "O servidor não provou quem é (versão antiga do telinha, ou alguém no meio do caminho). Não mandei nada.", "The server didn't prove who it is (an older telinha, or someone in the middle). I sent nothing." },
    .{ "O servidor não provou quem é (alguém no meio do caminho?). Não mandei nada.", "The server didn't prove who it is (someone in the middle?). I sent nothing." },
    .{ "Quem está banido (pra desbanir)", "Who is banned (to unban)" },
    .{ "Quem está banido", "Who is banned" },
    .{ "Pelo app não volta até alguém desbanir; pelo IP, só por 24 h.", "Their app stays out until someone unbans it; their IP, only for 24 h." },
    .{ "Ninguém.", "Nobody." },
    .{ "Desbanir", "Unban" },
    .{ "Desbanir todo mundo", "Unban everyone" },
    .{ "Auto", "Auto" },
    .{ "Sem som: quem transmite não ligou o som da tela", "No sound: the streamer didn't turn on screen sound" },
    .{ "O som ainda não chegou (quem transmite ligou o som, mas nada veio)", "The sound hasn't arrived yet (the streamer turned it on, but nothing came)" },
    .{ "{s}  Chamar a galera de fora", "{s}  Call people from outside" },
    .{ "Tenta abrir a porta no roteador (menos atraso); se o roteador ou a operadora não deixar, liga o link público sozinho.", "Tries to open the port on your router (less latency); if the router or ISP won't allow it, turns on the public link by itself." },
    .{ "{s}  Escolher o caminho", "{s}  Choose the path" },
    .{ "A porta no roteador não deu: liguei o link público.", "The router port didn't work: I turned on the public link." },
    .{ "Convite copiado! O link abre o telinha (ou mostra como instalar).", "Invite copied! The link opens telinha (or shows how to install it)." },
    .{ "Convite recebido. Pra entrar nessa sala, saia desta: ele fica no campo de entrar.", "Invite received. To join that room, leave this one: it stays in the join field." },
    .{ "Abrir links telinha:// no telinha", "Open telinha:// links in telinha" },
    .{ "{s}  Assistir {s}", "{s}  Watch {s}" },
    .{ "{s} começou a transmitir · clique pra assistir", "{s} started streaming · click to watch" },
    .{ "Assistir sozinho quando só uma pessoa estiver ao vivo", "Watch on my own when only one person is live" },
    .{ "COMO O VÍDEO ESTÁ PASSANDO", "HOW THE VIDEO IS FLOWING" },
    .{ "Copiado.", "Copied." },
    .{ "{s}  Copiar", "{s}  Copy" },
    .{ "60 com a placa de vídeo, 30 sem (o PC fraco agradece).", "60 with the graphics card, 30 without (easier on a weak PC)." },
    .{ "({d} mais antigos não aparecem)", "({d} older ones not shown)" },
    .{ "{d} dias", "{d} days" },
    .{ "{d} min", "{d} min" },
    .{ "{s}  Confiar na identidade nova ({s})", "{s}  Trust the new identity ({s})" },
    .{ "Conexão criptografada (X25519 + ChaCha20-Poly1305)\nIdentidade do servidor conferida: {s}", "Encrypted connection (X25519 + ChaCha20-Poly1305)\nServer identity verified: {s}" },
    .{ "Conexão criptografada (X25519 + ChaCha20-Poly1305)\nO servidor não tem identidade fixa (versão antiga): não dá pra conferir quem é", "Encrypted connection (X25519 + ChaCha20-Poly1305)\nThe server has no fixed identity (older version): it can't be verified" },
    // call e canais (admin)
    .{ "Enter salva, Esc desiste", "Enter saves, Esc cancels" },
    .{ "senha (Enter entra, Esc desiste)", "password (Enter joins, Esc cancels)" },
    .{ "Senha nova do #{s} (vazio = sem senha)", "New password for #{s} (empty = none)" },
    .{ "{s}  Senha do #{s}", "{s}  Password for #{s}" },
    .{ "Tópico do #{s} (vazio = sem tópico)", "Topic for #{s} (empty = none)" },
    .{ "Entrar na call desse canal (a voz e as transmissões)", "Join this channel's call (voice and streams)" },
    .{ "Ler o chat do #{s}\n{s}", "Read #{s}\n{s}" },
    .{ "Ler o chat do #{s}", "Read #{s}" },
    .{ "Sair da call", "Leave the call" },
    .{ "{s}  Destrancar", "{s}  Unlock" },
    .{ "{s}  Fixar (fica pra sempre, mesmo vazio)", "{s}  Pin (stays forever, even empty)" },
    .{ "{s}  Levar pro canal", "{s}  Move to channel" },
    .{ "{s}  NA CALL #{s} · {d}", "{s}  IN CALL #{s} · {d}" },
    .{ "{s}  Senha do canal…", "{s}  Channel password…" },
    .{ "{s}  Soltar (some dias depois de esvaziar)", "{s}  Unpin (goes away days after it empties)" },
    .{ "{s}  Tópico…", "{s}  Topic…" },
    .{ "{s}  Trancar (só admin e os OPs entram)", "{s}  Lock (only admins and OPs get in)" },
    .{ "Entrar na call do #{s}", "Join the #{s} call" },
    .{ "Fora da call", "Not in a call" },
    .{ "Na call #{s}", "In call #{s}" },
    .{ "Sair da call do #{s}", "Leave the #{s} call" },
    .{ "Você está fora da call", "You're not in a call" },
    .{ "Entre na call de um canal pra ouvir, falar e ver as transmissões. O chat continua aqui do lado.", "Join a channel's call to hear, talk and watch streams. The chat stays right here." },
    .{ "{s}   Entrar na call do #{s}", "{s}   Join the #{s} call" },
    .{ "{s}  NA CALL, LENDO OUTRO CANAL · {d}", "{s}  IN THE CALL, READING ANOTHER CHANNEL · {d}" },
    .{ "Mandar uma imagem (escolher o arquivo; também dá pra arrastar pra janela ou colar com Ctrl+V)", "Send an image (pick the file; you can also drag it onto the window or paste with Ctrl+V)" },
    .{ "Escolha uma imagem pro chat", "Pick an image for the chat" },
    .{ "{s}  Copiar texto", "{s}  Copy text" },
    .{ "{s}  Responder", "{s}  Reply" },
    // pincel
    .{ "A minha cor (a do meu avatar)", "My color (my avatar's)" },
    .{ "Apagar os meus traços (ou botão direito)", "Erase my strokes (or right-click)" },
    .{ "Esconder os desenhos dos outros (só pra você)", "Hide other people's drawings (just for you)" },
    .{ "Marca-texto", "Highlighter" },
    .{ "Mostrar os desenhos dos outros", "Show other people's drawings" },
    .{ "O admin tirou o seu pincel", "The admin took away your pen" },
    .{ "O admin tirou o seu pincel.", "The admin took away your pen." },
    .{ "{s}  Devolver o pincel", "{s}  Give the pen back" },
    .{ "{s}  Tirar o pincel (apaga os desenhos)", "{s}  Take away the pen (erases their drawings)" },
    .{ "Traço fino", "Thin stroke" },
    .{ "Traço grosso", "Thick stroke" },
    .{ "Traço normal", "Normal stroke" },
    .{ "Mostrar os desenhos dos outros por cima das transmissões", "Show other people's drawings over the streams" },
    // canais
    .{ "Copiar o código", "Copy the code" },
    .{ "CANAIS · {d}", "CHANNELS · {d}" },
    .{ "Canais: {s}", "Channels: {s}" },
    .{ "CANAL", "CHANNEL" },
    .{ "Criar ou entrar num canal (no chat: /join nome)", "Create or join a channel (in the chat: /join name)" },
    .{ "EM #{s} · {d}", "IN #{s} · {d}" },
    .{ "Entrar nesse canal", "Join this channel" },
    .{ "Esse servidor não tem canais (é de uma versão mais velha do telinha).", "This server has no channels (it's an older telinha)." },
    .{ "Estatísticas do servidor (você entrou com o token de admin)", "Server statistics (you joined with the admin token)" },
    .{ "Mensagem em #{s}", "Message #{s}" },
    .{ "nome do canal (Enter entra)", "channel name (Enter joins)" },
    .{ "Num servidor com canais (como no IRC), entra direto nesse; vazio = o padrão. Dá pra trocar depois no painel ou com /join no chat.", "On a server with channels (like IRC), joins this one directly; empty = the default. You can switch later in the panel or with /join in the chat." },
    .{ "opcional", "optional" },
    .{ "Use /join nome-do-canal (cria o canal se ele não existir).", "Use /join channel-name (creates the channel if it doesn't exist)." },
    .{ "Você está no #{s}", "You're in #{s}" },
    // estatísticas do servidor
    .{ "Servidor", "Server" },
    .{ "Pedindo as estatísticas pro servidor…", "Asking the server for statistics…" },
    .{ "no ar há {d} d {d} h", "up for {d} d {d} h" },
    .{ "no ar há {d} h {d} min", "up for {d} h {d} min" },
    .{ "no ar há {d} min", "up for {d} min" },
    .{ "{s} · atualiza a cada 2 s", "{s} · updates every 2 s" },
    .{ "CPU", "CPU" },
    .{ "{d:.2} de {d} núcleos", "{d:.2} of {d} cores" },
    .{ "esta máquina", "this machine" },
    .{ "rede local", "local network" },
    .{ "internet", "internet" },
    .{ "IPv6", "IPv6" },
    .{ "link público", "public link" },
    .{ "MEMÓRIA", "MEMORY" },
    .{ "usada pelo processo", "used by the process" },
    .{ "SAINDO", "OUT" },
    .{ "pra quem assiste e ouve", "to viewers and listeners" },
    .{ "CHEGANDO", "IN" },
    .{ "de quem transmite e fala", "from streamers and speakers" },
    .{ "{s}  {d} de {d} pessoas", "{s}  {d} of {d} people" },
    .{ "{s}  {d} por UDP", "{s}  {d} over UDP" },
    .{ "#  {d} canais", "#  {d} channels" },
    .{ "{s}  trancada", "{s}  locked" },
    .{ "{s}  dentro do seu telinha", "{s}  inside your telinha" },
    .{ "GARGALOS", "BOTTLENECKS" },
    .{ "CPU do servidor no limite ({d:.0}% de {d} núcleos): ele não dá conta de repassar pra todo mundo.", "Server CPU maxed out ({d:.0}% of {d} cores): it can't keep up relaying to everyone." },
    .{ "CPU do servidor alta ({d:.0}%). Se subir mais, começa a atrasar todo mundo.", "Server CPU is high ({d:.0}%). Any higher and everyone starts lagging." },
    .{ "A maioria de quem assiste está atrasando: o gargalo deve ser o upload do servidor (saindo {d:.1} Mbit/s) ou de quem transmite.", "Most viewers are lagging: the bottleneck is likely the server's upload ({d:.1} Mbit/s out) or the streamer's." },
    .{ "Atrasando: {s}. Provavelmente a internet dessa pessoa (o resto está em dia).", "Lagging: {s}. Probably that person's internet (everyone else is keeping up)." },
    .{ "{d} recebendo só metade dos quadros (a rede ou o PC delas não deu conta).", "{d} getting only half the frames (their network or PC couldn't keep up)." },
    .{ "Fila grande pra {s} ({d} KB esperando pra sair): a conexão dela está lenta.", "Big queue for {s} ({d} KB waiting to go out): their connection is slow." },
    .{ "{d} recomeço(s) de quadro-chave nos últimos {d} s (alguém atrasou e voltou do zero).", "{d} keyframe restart(s) in the last {d} s (someone fell behind and started over)." },
    .{ "Pediu {d} vez(es) pra quem transmite baixar a taxa.", "Asked streamers to lower their bitrate {d} time(s)." },
    .{ "Memória alta ({d} MB).", "High memory use ({d} MB)." },
    .{ "Sala quase cheia ({d} de {d}).", "Room almost full ({d} of {d})." },
    .{ "{d} pessoa(s) só pelo TCP (o UDP não passou na rede delas): perda de pacote vira atraso.", "{d} person(s) on TCP only (UDP didn't get through their network): packet loss turns into delay." },
    .{ "Tudo tranquilo: nenhum gargalo agora.", "All good: no bottlenecks right now." },
    .{ "A sala roda dentro do seu telinha: a CPU e a memória são do app inteiro (inclui transmitir e assistir).", "The room runs inside your telinha: CPU and memory are the whole app's (including streaming and watching)." },
    .{ "QUEM ESTÁ CONECTADO · {d}", "CONNECTED · {d}" },
    .{ "NOME", "NAME" },
    .{ "CAMINHO", "PATH" },
    .{ "PRA ELA", "TO THEM" },
    .{ "DELA", "FROM THEM" },
    .{ "FILA", "QUEUE" },
    .{ "UDP · {d} ms", "UDP · {d} ms" },
    .{ "UDP · {s}", "UDP · {s}" },
    .{ "TCP · {s}", "TCP · {s}" },
    .{ "{d:.2} Mbit/s", "{d:.2} Mbit/s" },
    .{ "{d} KB", "{d} KB" },
    .{ "atrasando", "lagging" },
    .{ "metade", "half" },
    .{ "ao vivo", "live" },
    // chamando a galera de fora (sala vazia do anfitrião)
    .{ "Conexão direta, sem túnel. Manda o convite pra galera:", "Direct connection, no tunnel. Send the invite to your friends:" },
    .{ "Conexão direta (UPnP ou NAT-PMP): menos atraso. Nem todo roteador ou operadora deixa.", "Direct connection (UPnP or NAT-PMP): less delay. Not every router or ISP allows it." },
    .{ "Funciona em qualquer rede, pelo {s}. Um tiquinho mais de atraso.", "Works on any network, through {s}. A tiny bit more delay." },
    .{ "Link público", "Public link" },
    .{ "Link público no ar", "Public link is up" },
    .{ "Manda o convite pra galera:", "Send the invite to your friends:" },
    .{ "Na mesma rede (ou VPN) o convite já funciona. Pra quem está longe, escolhe um caminho; o convite leva todos que estiverem abertos, e tudo vai cifrado.", "On the same network (or VPN) the invite already works. For people far away, pick a way in; the invite carries every one that's open, and everything is encrypted." },
    .{ "Não deu pra abrir a porta", "Couldn't open the port" },
    .{ "Não deu pra abrir o link público", "Couldn't open the public link" },
    .{ "Porta aberta no roteador", "Port open on the router" },
    .{ "Porta no roteador", "Router port" },
    // tela inicial
    .{ "compartilha a tela com a galera", "share your screen with friends" },
    .{ "Entrar numa sala", "Join a room" },
    .{ "Criar sala", "Create room" },
    .{ "SEU NOME", "YOUR NAME" },
    .{ "como a galera vai te ver", "how others will see you" },
    .{ "ENDEREÇO DA SALA", "ROOM ADDRESS" },
    .{ "ex.: 0.tcp.sa.ngrok.io:12345 ou o convite telinha://...", "e.g. 0.tcp.sa.ngrok.io:12345 or the telinha://... invite" },
    .{ "Convite colado da área de transferência. É só clicar em Entrar.", "Invite pasted from the clipboard. Just click Join." },
    .{ "Isso é o convite: ele vai no endereço da sala. Escolha um nome.", "That's the invite: it goes in the room address. Pick a name." },
    .{ "SENHA", "PASSWORD" },
    .{ "senha da sala", "room password" },
    .{ "Opções avançadas  {s}", "Advanced options  {s}" },
    .{ "TOKEN DE ADMIN (só em servidor dedicado)", "ADMIN TOKEN (dedicated server only)" },
    .{ "deixe vazio se não souber o que é", "leave empty if you don't know what this is" },
    .{ "Entrar", "Join" },
    .{ "NOME DA SALA", "ROOM NAME" },
    .{ "ex.: Sala do Gabriel", "e.g. Gabriel's room" },
    .{ "PORTA", "PORT" },
    .{ "vazio = sem senha", "empty = no password" },
    .{ "Pra galera de fora entrar, abre um túnel TCP pra essa porta (ngrok tcp, bore, playit...) e manda o endereço que ele mostrar.", "For people outside your network to join, open a TCP tunnel to this port (ngrok tcp, bore, playit...) and send them the address it shows." },
    .{ "{s}  telinha {s} saiu (você tem o {s})", "{s}  telinha {s} is out (you have {s})" },
    .{ "Baixar", "Download" },
    .{ "anônimo", "anonymous" },
    .{ "Põe o endereço com a porta. Ex.: 0.tcp.sa.ngrok.io:12345 (ou cola o convite).", "Enter the address with the port. E.g. 0.tcp.sa.ngrok.io:12345 (or paste the invite)." },
    .{ "Endereço inválido. Ex.: 0.tcp.sa.ngrok.io:12345 (IPv6 entre colchetes: [2804::1]:7777)", "Invalid address. E.g. 0.tcp.sa.ngrok.io:12345 (IPv6 in brackets: [2804::1]:7777)" },
    .{ "Endereço inválido.", "Invalid address." },
    .{ "Porta inválida.", "Invalid port." },
    .{ "Não consegui abrir essa porta. Já tem outra coisa usando? Tenta outra.", "Couldn't open that port. Is something else using it? Try another one." },
    .{ "Sala do {s}", "{s}'s room" },
    .{ "Não consegui reconectar na sala.", "Couldn't reconnect to the room." },

    // conectando / caiu
    .{ "Reconectando em {s}... (tentativa {d} de {d})", "Reconnecting to {s}... (attempt {d} of {d})" },
    .{ "Conectando em {s}...", "Connecting to {s}..." },
    .{ "{d} caminhos", "{d} routes" },
    .{ "Cancelar", "Cancel" },
    .{ "Tentando de novo em {d:.0} s... (tentativa {d} de {d})", "Trying again in {d:.0} s... (attempt {d} of {d})" },
    .{ "Tentar agora", "Try now" },
    .{ "Sair", "Leave" },
    .{ "Voltar ao início", "Back to start" },
    .{ "Reconectar", "Reconnect" },
    .{ "Reconectado!", "Reconnected!" },

    // erros da conexão (client.zig)
    .{ "anterior", "older" },
    .{ "Não achei esse endereço.", "Couldn't find that address." },
    .{ "Conexão recusada. A sala está aberta? O túnel está ligado?", "Connection refused. Is the room open? Is the tunnel on?" },
    .{ "Não consegui conectar (a sala não respondeu por nenhum caminho).", "Couldn't connect (the room didn't answer on any route)." },
    .{ "A sala está numa versão mais nova do telinha (protocolo {d}; o seu {s} usa o {d}). Atualize o seu telinha.", "The room is on a newer version of telinha (protocol {d}; your {s} uses {d}). Update your telinha." },
    .{ "A sala está numa versão mais velha do telinha ({s}). Quem criou a sala precisa atualizar pro {s} ou mais novo.", "The room is on an older version of telinha ({s}). Whoever created the room needs to update to {s} or newer." },
    .{ "Isso não é uma sala do telinha.", "This is not a telinha room." },
    .{ "Falha no handshake.", "Handshake failed." },
    .{ "Falha ao criar thread.", "Couldn't create a thread." },
    .{ "Senha errada.", "Wrong password." },
    .{ "A conexão com a sala caiu.", "The connection to the room dropped." },

    // fechar a sala
    .{ "Fechar a sala", "Close the room" },
    .{ "Fechar a sala?", "Close the room?" },
    .{ "A sala é sua: fechando, a pessoa que está aqui sai da sala (e fica sabendo que você fechou).", "It's your room: if you close it, the person here leaves the room (and is told you closed it)." },
    .{ "A sala é sua: fechando, as {d} pessoas que estão aqui saem da sala (e fica sabendo que você fechou).", "It's your room: if you close it, the {d} people here leave the room (and are told you closed it)." },
    .{ "Sair da sala", "Leave the room" },

    // barra lateral
    .{ "{s} anfitrião · porta {d}", "{s} host · port {d}" },
    .{ "{s} via link público · {s}", "{s} via public link · {s}" },
    .{ "Sala trancada: ninguém novo entra. Clique pra destrancar.", "Room locked: no one new can join. Click to unlock." },
    .{ "Trancar a sala (ninguém novo entra)", "Lock the room (no one new can join)" },
    .{ "Limpar o chat da sala", "Clear the room's chat" },
    .{ "Ninguém na sua call está transmitindo", "Nobody in your call is streaming" },
    .{ "{s}   Tem gente ao vivo no #{s}: ir e assistir", "{s}   Someone is live in #{s}: go and watch" },
    .{ "Clima da sala: o fundo muda de tom com a energia da sala (quieta, conversa, festa)", "Room mood: the background shifts tone with the room's energy (quiet, talking, party)" },
    .{ "Só um pedaço da tela (você arrasta um retângulo assim que começar)", "Just part of the screen (you drag a rectangle as soon as it starts)" },
    .{ "{s}  Você criou esse canal: é OP nele.", "{s}  You created this channel: you're an OP here." },
    .{ "{s}  Você é OP desse canal.", "{s}  You're an OP of this channel." },
    .{ "Você é admin da sala: entra com senha ou trancado e vê os invisíveis. Os outros, não.", "You're a room admin: you get in with a password or locked, and see invisible channels. Others don't." },
    .{ "{s}  OP DO #{s}", "{s}  OP OF #{s}" },
    .{ "{s}  Dar OP no #{s}", "{s}  Make OP in #{s}" },
    .{ "{s}  Tirar o OP do #{s}", "{s}  Remove OP in #{s}" },
    .{ "Criou o #{s}: é OP nele", "Created #{s}: an OP here" },
    .{ "OP do #{s}: manda no canal", "OP of #{s}: runs the channel" },
    .{ "Arraste pra mudar a altura do chat (duplo clique: automático)", "Drag to change the chat's height (double-click: automatic)" },
    .{ "Arraste pra mudar a largura do painel (duplo clique: normal)", "Drag to change the panel's width (double-click: default)" },
    .{ "Vazio, ele some sozinho em 3 dias.", "Once empty, it goes away on its own in 3 days." },
    .{ "{s}  Apagar o canal…", "{s}  Delete the channel…" },
    .{ "{s}  Apagar #{s} de vez (o chat some)", "{s}  Delete #{s} for good (the chat goes too)" },
    .{ "{s}  Mostrar na lista", "{s}  Show in the list" },
    .{ "{s}  Invisível (só entra quem sabe o nome)", "{s}  Invisible (only people who know the name get in)" },
    .{ "{s}  Tirar do #{s} (não volta)", "{s}  Remove from #{s} (can't come back)" },
    .{ "seu PC (decodificar está pesado)", "your PC (decoding is too heavy)" },
    .{ "sua internet (pacotes se perdendo)", "your internet (packets getting lost)" },
    .{ "esperando um quadro completo", "waiting for a full frame" },
    .{ "o PC ou a internet de {s}", "{s}'s PC or internet" },
    .{ "sua internet (subindo devagar)", "your internet (slow upload)" },
    .{ "seu PC (o encoder não dá conta)", "your PC (the encoder can't keep up)" },
    .{ "alguém assistindo com PC ou internet lenta", "someone watching with a slow PC or internet" },
    .{ "A transmissão está fluindo bem", "The stream is flowing fine" },
    .{ "Engasgando: {s}", "Stuttering: {s}" },
    .{ "Modo econômico (PC fraco): interface a 30 q/s, sem animações nem efeitos", "Economy mode (weak PC): interface at 30 fps, no animations or effects" },
    .{ "Menos trabalho pra placa e pro processador enquanto você joga. O vídeo das transmissões continua no fps delas.", "Less work for the GPU and CPU while you play. Streams still play at their own fps." },
    .{ "Mandar imagem", "Send image" },
    .{ "Mandar no #{s}?", "Send to #{s}?" },
    .{ "Mandar no chat?", "Send to the chat?" },
    .{ "Cancelar (Esc)", "Cancel (Esc)" },
    .{ "{s}  Enviar (Enter)", "{s}  Send (Enter)" },
    .{ "Nada pra colar: copie uma imagem (print) e aperte Ctrl+V.", "Nothing to paste: copy an image (screenshot) and press Ctrl+V." },
    .{ "Clique de novo pra apagar o chat de todos os canais (e os arquivos) pra todo mundo", "Click again to erase the chat of every channel (and the files) for everyone" },
    .{ "Sala trancada: ninguém novo entra", "Room locked: no one new can join" },
    .{ "Copiar convite da sala", "Copy room invite" },
    .{ "{d} ms", "{d} ms" },
    .{ "Conexão criptografada (X25519 + ChaCha20-Poly1305)", "Encrypted connection (X25519 + ChaCha20-Poly1305)" },
    .{ "AO VIVO — {d}", "LIVE — {d}" },
    .{ "MEMBROS — {d}", "MEMBERS — {d}" },
    .{ "AO VIVO", "LIVE" },
    .{ "{s}  Ao vivo (configurar)", "{s}  Live (settings)" },
    .{ "Ao vivo (configurar)", "Live (settings)" },
    .{ "{s}  Ao vivo · {s}", "{s}  Live · {s}" },
    .{ "{s}  Ao vivo", "{s}  Live" },
    .{ "Pessoas", "People" },
    .{ "Fechar o painel (Ctrl+J)", "Close the panel (Ctrl+J)" },
    .{ "Quem está ao vivo aparece no meio da tela e em Pessoas (na barra de baixo). Clique em Assistir. Dá pra assistir várias telas ao mesmo tempo, e clicar de novo para.", "Whoever's live shows up in the middle of the screen and under People (on the bottom bar). Click Watch. You can watch several screens at once, and clicking again stops." },
    .{ "O botão Chat, na barra de baixo, abre o chat do canal do lado. O microfone começa desligado: clique em Microfone (ou Ctrl+M) pra falar.", "The Chat button, on the bottom bar, opens the channel's chat on the side. The microphone starts off: click Microphone (or Ctrl+M) to talk." },
    .{ "abre e fecha o chat", "opens and closes the chat" },
    .{ "abre e fecha Pessoas (quem está ao vivo)", "opens and closes People (who's live)" },
    .{ "Em Pessoas fica quem está na sala e quem está compartilhando a tela, com o botão Assistir. Quando alguém transmite, aparece também no meio da tela.", "People shows who's in the room and who's sharing their screen, with a Watch button. When someone streams, they also show up in the middle of the screen." },
    .{ "Aqui abre e fecha o chat do canal (Ctrl+J). O microfone começa desligado: o botão Microfone fica aqui na barra.", "This opens and closes the channel's chat (Ctrl+J). The microphone starts off: the Microphone button is right here on the bar." },
    .{ "Fechar o chat (Ctrl+J)", "Close the chat (Ctrl+J)" },
    .{ "Abrir o chat (Ctrl+J)", "Open the chat (Ctrl+J)" },
    .{ "Fechar a lista de pessoas (Ctrl+B)", "Close the people list (Ctrl+B)" },
    .{ "Quem está na sala e quem está ao vivo, pra assistir (Ctrl+B)", "Who's in the room and who's live, to watch (Ctrl+B)" },
    .{ "Painel (chat e pessoas) do lado esquerdo do palco", "Panel (chat and people) on the stage's left" },
    .{ "Barra de controles recolhida (flutua por cima do vídeo)", "Control bar collapsed (floats over the video)" },
    .{ "Na esquerda", "On the left" },
    .{ "Na direita", "On the right" },
    .{ "Assistindo você: {s}\nClique pra parar de compartilhar", "Watching you: {s}\nClick to stop sharing" },
    .{ "Você está ao vivo (ninguém assistindo ainda): clique pra parar de compartilhar", "You're live (nobody watching yet): click to stop sharing" },
    .{ "{s}   Começar a transmitir", "{s}   Start streaming" },
    .{ "{s}  Fazer o tour da sala de novo", "{s}  Take the room tour again" },
    .{ "LAYOUT DA SALA", "ROOM LAYOUT" },
    .{ "SALAS RECENTES", "RECENT ROOMS" },
    .{ "Tirar da lista", "Remove from the list" },
    .{ "Entrar de novo em {s}", "Join {s} again" },
    .{ "Como usar o telinha (F1)", "How to use telinha (F1)" },
    .{ "Copiar o convite da sala: manda pra galera e ela entra", "Copy the room's invite: send it to your friends and they get in" },
    .{ "Menu da sala: convite, conexão e (se você for admin) trancar e limpar", "Room menu: invite, connection and (if you're an admin) lock and clear" },
    .{ "Você está aqui", "You're here" },
    .{ "Você está lendo o chat daqui, fora da call: clique pra voltar pra call", "You're reading this chat outside the call: click to get back in the call" },
    .{ "Ir pra lá: tem gente ao vivo (o chat, a voz e as telas de lá)", "Go there: someone's live (its chat, voice and screens)" },
    .{ "Ir pra lá: o chat, a voz e as telas de lá", "Go there: its chat, voice and screens" },
    .{ "Clique direito: mais opções", "Right-click: more options" },
    .{ "Mais canais", "More channels" },
    .{ "  (ao vivo)", "  (live)" },
    .{ "Criar um canal ou entrar num (no chat: /join nome)", "Create or join a channel (in the chat: /join name)" },
    .{ "Você é quem hospeda essa sala", "You're hosting this room" },
    .{ "{s}  Copiar o convite", "{s}  Copy the invite" },
    .{ "{s}  Copiar o link pra assistir no navegador", "{s}  Copy the link to watch in a browser" },
    .{ "{s}  Destrancar a sala", "{s}  Unlock the room" },
    .{ "{s}  Trancar a sala (ninguém novo entra)", "{s}  Lock the room (nobody new gets in)" },
    .{ "{s}  Clique de novo: apaga o chat de todos os canais", "{s}  Click again: erases every channel's chat" },
    .{ "{s}  Limpar o chat da sala…", "{s}  Clear the room's chat…" },
    .{ "{s}  Banidos ({d})…", "{s}  Banned ({d})…" },
    .{ "{s}  Estatísticas do servidor", "{s}  Server statistics" },
    .{ "{s}  Fechar a sala", "{s}  Close the room" },
    .{ "{s}  Sair da sala", "{s}  Leave the room" },
    .{ "BARRA DE CONTROLES", "CONTROL BAR" },
    .{ "Embaixo", "At the bottom" },
    .{ "{s}  O #{s} tem senha", "{s}  #{s} has a password" },
    .{ "Senha nova do #{s}", "New password for #{s}" },
    .{ "Tópico do #{s}", "Topic of #{s}" },
    .{ "Vazio = sem senha", "Empty = no password" },
    .{ "Vazio = sem tópico", "Empty = no topic" },
    .{ "Criar um canal ou entrar num", "Create or join a channel" },
    .{ "Se ele não existir, é criado (e você manda nele).", "If it doesn't exist, it's created (and you run it)." },
    .{ "AO VIVO AGORA · {d}", "LIVE NOW · {d}" },
    .{ "Ninguém ao vivo agora. Quando alguém compartilhar a tela, ela aparece aqui: é só clicar pra assistir.", "Nobody's live right now. When someone shares their screen, it shows up here: just click to watch." },
    .{ "{s}  Assistir todas ({d})", "{s}  Watch all ({d})" },
    .{ "AO VIVO EM OUTROS CANAIS", "LIVE IN OTHER CHANNELS" },
    .{ "Ir pro #{s} e assistir", "Go to #{s} and watch" },
    .{ "ir e assistir {s}", "go and watch {s}" },
    .{ "NO #{s} · {d}", "IN #{s} · {d}" },
    .{ "{s}  Parar", "{s}  Stop" },
    .{ "{s}  Assistindo", "{s}  Watching" },
    .{ "Clique pra parar de assistir", "Click to stop watching" },
    .{ "Clique pra assistir {s}", "Click to watch {s}" },
    .{ "Como usar o telinha", "How to use telinha" },
    .{ "Cinco coisas e você já sabe tudo.", "Five things and you know it all." },
    .{ "Fechar (Esc)", "Close (Esc)" },
    .{ "Compartilhar a sua tela", "Share your screen" },
    .{ "Clique em Compartilhar tela, na barra de baixo. Escolha a tela ou a janela e comece. Pra parar, o botão vermelho do lado.", "Click Share screen on the bottom bar. Pick the screen or the window and start. To stop, the red button next to it." },
    .{ "Conversar", "Talk" },
    .{ "Canais", "Channels" },
    .{ "As abas em cima são os canais. Cada um tem o seu chat, a sua voz e as suas telas: clique numa aba pra ir pra lá.", "The tabs at the top are the channels. Each one has its own chat, voice and screens: click a tab to go there." },
    .{ "Chamar a galera", "Bring your friends" },
    .{ "Clique em Convidar (em cima, na direita) e mande o convite. Quem receber cola na tela inicial do telinha e entra.", "Click Invite (top right) and send the invite. Whoever gets it pastes it on telinha's start screen and joins." },
    .{ "ATALHOS", "SHORTCUTS" },
    .{ "liga e desliga o microfone", "turns the microphone on and off" },
    .{ "para de ouvir a call (e volta)", "stops hearing the call (and back)" },
    .{ "tela cheia", "full screen" },
    .{ "esta ajuda", "this help" },
    .{ "sai da tela cheia e do cinema", "leaves full screen and theater" },
    .{ "{s}  Fazer o tour de novo", "{s}  Take the tour again" },
    .{ "{s}  Guia completo", "{s}  Full guide" },
    .{ "Entendi", "Got it" },
    .{ "Quem está ao vivo", "Who's live" },
    .{ "Clique aqui pra mostrar a sua tela ou uma janela. Você escolhe o que antes de começar.", "Click here to show your screen or a window. You pick what before it starts." },
    .{ "O chat", "The chat" },
    .{ "Os canais", "The channels" },
    .{ "Cada aba é um canal, com o seu chat, a sua voz e as suas telas. Clique numa aba pra ir pra lá; o + cria um canal.", "Each tab is a channel, with its own chat, voice and screens. Click a tab to go there; the + creates a channel." },
    .{ "Copie o convite e mande pra quem vai assistir. Pronto: é só isso. A ajuda (o ? aqui do lado) explica tudo de novo.", "Copy the invite and send it to whoever's going to watch. That's it. The help (the ? right here) explains it all again." },
    .{ "Pular", "Skip" },
    .{ "Entendi!", "Got it!" },
    .{ "Próximo", "Next" },
    .{ "Desligar o microfone (Ctrl+M)", "Turn the microphone off (Ctrl+M)" },
    .{ "Ligar o microfone (Ctrl+M)", "Turn the microphone on (Ctrl+M)" },
    .{ "Microfone", "Microphone" },
    .{ "Mudo", "Muted" },
    .{ "Entrar na call do #{s} (a voz e as transmissões)", "Join #{s}'s call (voice and streams)" },
    .{ "Surdo", "Deafened" },
    .{ "Ouvir", "Hear" },
    .{ "Voltar a ouvir a call (Ctrl+D)", "Hear the call again (Ctrl+D)" },
    .{ "Parar de ouvir a call (surdo; o som das transmissões continua) (Ctrl+D)", "Stop hearing the call (deafen; the streams' sound keeps playing) (Ctrl+D)" },
    .{ "Você está ao vivo: essa é a sua tela", "You're live: this is your screen" },
    .{ "{s}  Assistindo {s}", "{s}  Watching {s}" },
    .{ "{s}  Assistindo {d} telas", "{s}  Watching {d} screens" },
    .{ "{s}  Cinema", "{s}  Theater" },
    .{ "Só o vídeo, sem barras nem painéis (Esc volta)", "Just the video, no bars or panels (Esc goes back)" },
    .{ "{s}  Parar de assistir", "{s}  Stop watching" },
    .{ "Para de assistir todas as telas", "Stops watching every screen" },
    .{ "{s}  Assistir {s} ({d})", "{s}  Watch {s} ({d})" },
    .{ "a outra", "the other one" },
    .{ "todas", "all" },
    .{ "Ninguém ao vivo aqui (mas tem em outro canal)", "Nobody's live here (but someone is in another channel)" },
    .{ "Ninguém ao vivo ainda", "Nobody's live yet" },
    .{ "Quando alguém compartilhar a tela, ela aparece aqui com o botão Assistir. Enquanto isso:", "When someone shares their screen, it shows up here with a Watch button. Meanwhile:" },
    .{ "Compartilhar a minha tela", "Share my screen" },
    .{ "Mostre um jogo, um vídeo ou uma janela. Você escolhe o que antes de começar.", "Show a game, a video or a window. You pick what before it starts." },
    .{ "Copie o convite e mande pra quem vai assistir. Quem tem o convite entra direto.", "Copy the invite and send it to whoever's going to watch. Whoever has the invite gets right in." },
    .{ "Copiar o convite", "Copy the invite" },
    .{ "Alguém convida a galera", "Someone invites the gang" },
    .{ "Alguém clica em Compartilhar tela", "Someone clicks Share screen" },
    .{ "Os outros clicam em Assistir", "Everyone else clicks Watch" },
    .{ "{s}  Ir pra lá (o chat, a voz e as telas)", "{s}  Go there (chat, voice and screens)" },
    .{ "{s}  Só ler o chat (fica na call de agora)", "{s}  Just read the chat (stay in the current call)" },
    .{ "{s}  Sair da call (fica só no chat)", "{s}  Leave the call (stay in the chat)" },
    .{ "OP DO CANAL", "CHANNEL OP" },
    .{ "Grade", "Grid" },
    .{ "Ao vivo: clique pra trocar a tela, o som ou a qualidade", "Live: click to change the screen, the sound or the quality" },
    .{ "Parar de compartilhar a tela", "Stop sharing your screen" },
    .{ "A janela que você transmite fechou: a transmissão continua com a última imagem e volta sozinha quando ela (ou o jogo) abrir de novo.", "The window you're sharing closed: the stream keeps the last image and comes back by itself when it (or the game) opens again." },
    .{ "A janela voltou: transmitindo de novo.", "The window is back: streaming again." },
    .{ "Jogo da Riot: a transmissão segue sozinha do cliente pra partida e volta no fim, sem parar. Com dois monitores, deixe o jogo em \"Sem bordas\" (Borderless): em \"Tela cheia\" ele some quando você clica no outro monitor.", "Riot game: the stream follows from the client to the match and back at the end, without stopping. With two monitors, set the game to Borderless: in Fullscreen it disappears when you click the other monitor." },
    .{ "A sala está no telinha {s} e você no {s}: o botão Atualizar aparece lá em cima.", "The room is on telinha {s} and you're on {s}: the Update button shows up at the top." },
    .{ "Atualizar · {s}", "Update · {s}" },
    .{ "Baixando {d}%", "Downloading {d}%" },
    .{ "Baixar o {s}", "Download {s}" },
    .{ "Não consegui instalar a versão nova: o botão lá em cima tenta de novo.", "Couldn't install the new version: the button at the top tries again." },
    .{ "Reiniciar e atualizar", "Restart to update" },
    .{ "Seu telinha está desatualizado: o botão Atualizar aparece lá em cima.", "Your telinha is out of date: the Update button shows up at the top." },
    .{ "Tentar de novo", "Try again" },
    .{ "Versão nova baixada: clique em Reiniciar, lá em cima (você volta pra esta sala).", "New version downloaded: click Restart at the top (you come back to this room)." },
    .{ "abrir a página de download", "open the download page" },
    .{ "baixar e instalar (confere a assinatura)", "download and install (the signature is checked)" },
    .{ "reiniciar já na versão nova (você volta pra mesma sala)", "restart on the new version (you come back to the same room)" },
    .{ "telinha {s} saiu (você tem o {s}).\nClique pra {s}. Botão direito: o que muda.", "telinha {s} is out (you have {s}).\nClick to {s}. Right click: what changes." },
    .{ "telinha {s} saiu: é só clicar em Atualizar, lá em cima.", "telinha {s} is out: just click Update at the top." },
    .{ "ver o progresso", "see the progress" },
    .{ "{s}  Compartilhar tela", "{s}  Share screen" },
    .{ "Desligar a câmera", "Turn off camera" },
    .{ "Ligar a câmera", "Turn on camera" },
    .{ "câmera · {d}x{d} · {s} {d}", "camera · {d}x{d} · {s} {d}" },
    .{ "{d}x{d} · {d} fps · {s} · {s} {d}", "{d}x{d} · {d} fps · {s} · {s} {d}" },
    .{ "{d}x{d} · {d} fps · {s} {d}", "{d}x{d} · {d} fps · {s} {d}" },
    .{ "É você!", "It's you!" },
    .{ "Parar de assistir", "Stop watching" },
    .{ "Assistir", "Watch" },
    .{ "\nAssistindo: ", "\nWatching: " },
    .{ "Nessa mesma máquina", "On this same computer" },
    .{ "Rede local (ou VPN tipo Tailscale)", "Local network (or a VPN like Tailscale)" },
    .{ "Direto pela internet (IPv4)", "Direct over the internet (IPv4)" },
    .{ "Direto pela internet (IPv6)", "Direct over the internet (IPv6)" },
    .{ "Pelo link público (túnel)", "Through the public link (tunnel)" },
    .{ "Clique direito: volume da voz e ações de admin", "Right-click: voice volume and admin actions" },
    .{ "Clique direito: volume da voz e ações de OP", "Right-click: voice volume and OP actions" },
    .{ "Clique direito: volume da voz", "Right-click: voice volume" },
    .{ "Clique: assistir", "Click: watch" },
    .{ "Não consegui abrir a saída de som ({s}). Tento de novo sozinho.", "Couldn't open the sound output ({s}). I'll keep trying." },
    .{ "Clique: parar de assistir", "Click: stop watching" },
    .{ "Conectado: ", "Connected: " },
    .{ "(você)", "(you)" },
    .{ "Volume da voz", "Voice volume" },
    .{ "Voltar a ouvir", "Unmute" },
    .{ "Silenciar pra mim", "Mute for me" },
    .{ "ADMIN", "ADMIN" },
    .{ "{s}  Liberar o microfone", "{s}  Allow microphone" },
    .{ "{s}  Silenciar o microfone (pra todos)", "{s}  Mute microphone (for everyone)" },
    .{ "{s}  Parar a transmissão", "{s}  Stop the stream" },
    .{ "{s}  Desligar a câmera", "{s}  Turn off the camera" },
    .{ "{s}  Tirar o admin", "{s}  Remove admin" },
    .{ "{s}  Dar admin", "{s}  Make admin" },
    .{ "{s}  Expulsar da sala", "{s}  Kick from the room" },
    .{ "{s}  Banir (não volta mais)", "{s}  Ban (can't come back)" },

    // painel do usuário
    .{ "Online", "Online" },
    .{ "Iniciando...", "Starting..." },
    .{ "Ao vivo", "Live" },
    .{ "O admin silenciou seu microfone", "The admin muted your microphone" },
    .{ "Desligar o microfone", "Turn off microphone" },
    .{ "Ligar o microfone", "Turn on microphone" },
    .{ "Voltar a ouvir a call", "Undeafen" },
    .{ "Parar de ouvir a call (surdo; o som das transmissões continua)", "Stop hearing the call (deafen; stream audio keeps playing)" },
    .{ "Configurações", "Settings" },

    // convite, link público e porta no roteador
    .{ "Pedindo pro roteador abrir a porta…", "Asking the router to open the port…" },
    .{ "Procurando o roteador na rede (UPnP). Leva uns segundos.", "Looking for the router on the network (UPnP). Takes a few seconds." },
    .{ "Porta aberta no roteador: conexão direta, sem túnel.", "Port open on the router: direct connection, no tunnel." },
    .{ "{s}  Copiar convite", "{s}  Copy invite" },
    .{ "{s}  Fechar porta", "{s}  Close port" },
    .{ "{s}  Não deu pra abrir a porta", "{s}  Couldn't open the port" },
    .{ "{s}  Criar link público", "{s}  Create public link" },
    .{ "Fechar", "Close" },
    .{ "{s}  Chamando a galera de fora", "{s}  Inviting people from outside" },
    .{ "Link público: pelo {s}, funciona em qualquer rede.", "Public link: through {s}, works on any network." },
    .{ "Porta no roteador (UPnP): direto, menos atraso. Tudo cifrado.", "Router port (UPnP): direct, less delay. Everything is encrypted." },
    .{ "{s}  Abrir porta no roteador", "{s}  Open port on router" },
    .{ "Abrindo o link público no {s}…", "Opening the public link on {s}…" },
    .{ "Leva só alguns segundos.", "It only takes a few seconds." },
    .{ "Link público no ar. Manda o convite pra galera:", "Public link is up. Send the invite to your friends:" },
    .{ "{s}  Desligar", "{s}  Turn off" },
    .{ "{s}  Não deu pra abrir o link público", "{s}  Couldn't open the public link" },
    .{ "{s}  Tentar de novo", "{s}  Try again" },
    .{ "{s}  Prefere seu próprio túnel? (ngrok, bore, ssh)", "{s}  Prefer your own tunnel? (ngrok, bore, ssh)" },
    .{ "{s}  Mais jeitos de conectar (sem conta, VPN, porta na mão)", "{s}  More ways to connect (no account, VPN, manual port)" },
    .{ "Copiar", "Copy" },
    .{ "Cola aqui o endereço que o túnel mostrou e copia o convite:", "Paste the address the tunnel showed here and copy the invite:" },
    .{ "ex.: 0.tcp.sa.ngrok.io:12345", "e.g. 0.tcp.sa.ngrok.io:12345" },
    .{ "Sala aberta pra fora precisa de senha: ela ganhou a senha {s} (já vai no convite).", "A room open to the outside needs a password: it got the password {s} (already in the invite)." },
    .{ "Espera entrar na sala pra abrir ela pra fora.", "Wait until you're in the room to open it to the outside." },
    .{ "Não consegui abrir o link público.", "Couldn't open the public link." },
    .{ "Não consegui pedir a porta pro roteador.", "Couldn't ask the router for the port." },
    .{ "Não achei nenhum endereço dessa sala. Cria o link público no card \"Chamando a galera de fora\".", "Couldn't find any address for this room. Create the public link in the \"Inviting people from outside\" card." },
    .{ "Convite copiado, mas só funciona na mesma rede. Pra galera de fora: link público ou porta no roteador.", "Invite copied, but it only works on the same network. For people outside: public link or router port." },
    .{ "Convite copiado ({d} caminhos: cada um entra pelo mais rápido que funcionar).", "Invite copied ({d} routes: each person joins through the fastest one that works)." },
    .{ "Convite copiado! Quem receber cola no campo de endereço.", "Invite copied! Whoever gets it pastes it in the address field." },
    .{ "não achei o servidor do túnel (sem internet?)", "couldn't find the tunnel server (no internet?)" },
    .{ "o servidor do túnel não respondeu", "the tunnel server didn't answer" },
    .{ "esse servidor de túnel exige senha", "this tunnel server requires a password" },
    .{ "a conexão com o servidor do túnel caiu", "the connection to the tunnel server dropped" },
    .{ "Nenhum roteador respondeu ao UPnP nem ao NAT-PMP/PCP (pode estar desligado nas configurações do roteador).", "No router answered UPnP or NAT-PMP/PCP (it may be turned off in the router settings)." },
    .{ "O roteador respondeu, mas não deixa abrir portas por UPnP nem por NAT-PMP/PCP.", "The router answered, but doesn't allow opening ports through UPnP or NAT-PMP/PCP." },
    .{ "O roteador recusou abrir a porta (NAT-PMP/PCP).", "The router refused to open the port (NAT-PMP/PCP)." },
    .{ "Sua operadora usa CGNAT (o roteador não tem IP próprio na internet): porta aberta lá não chega aqui. Use o link público.", "Your ISP uses CGNAT (the router has no public IP of its own): a port opened there doesn't reach you. Use the public link." },
    .{ "O roteador recusou abrir a porta.", "The router refused to open the port." },
    .{ "O roteador não respondeu direito.", "The router didn't answer properly." },

    // transmissões
    .{ "Membros e controles", "Members and controls" },
    .{ "Transmissões", "Streams" },
    .{ "{d} na tela", "{d} on screen" },
    .{ "Mostrar chat", "Show chat" },
    .{ " (câmera)", " (camera)" },
    .{ " (rede lenta)", " (slow network)" },
    .{ " (espectador lento)", " (slow viewer)" },
    .{ "Você", "You" },
    .{ "Você (câmera)", "You (camera)" },
    .{ "você", "you" },
    .{ "{d}x{d} · {d:.0} fps · {d:.0} KB/s · {s}", "{d}x{d} · {d:.0} fps · {d:.0} KB/s · {s}" },
    .{ "{d}x{d} · {d:.0} fps · {d} kbit/s{s} · {s} {d:.1} ms · {s}", "{d}x{d} · {d:.0} fps · {d} kbit/s{s} · {s} {d:.1} ms · {s}" },
    .{ "câmera · {d}x{d} · {d:.0} fps · {d} kbit/s · {s} · {s}", "camera · {d}x{d} · {d:.0} fps · {d} kbit/s · {s} · {s}" },
    .{ "tela parada", "screen not changing" },
    .{ "atraso {d:.0} ms · {s} ({s}) {d:.1} ms", "delay {d:.0} ms · {s} ({s}) {d:.1} ms" },
    .{ "Carregando...", "Loading..." },
    .{ "REC (esperando quadro completo)", "REC (waiting for a full frame)" },
    .{ "REC {d:0>2}:{d:0>2}", "REC {d:0>2}:{d:0>2}" },
    .{ "Voltar pra grade", "Back to grid" },
    .{ "Destacar na sala", "Spotlight in the room" },
    .{ "Tela cheia (F11 ou duplo clique)", "Full screen (F11 or double-click)" },
    .{ "Sair da tela cheia (Esc)", "Exit full screen (Esc)" },
    .{ "Desligar o ponteiro", "Turn off the pointer" },
    .{ "Ponteiro: quem assiste vê onde você aponta (clique chama atenção)", "Pointer: viewers see where you point (click to get attention)" },
    .{ "Fechar a janela flutuante", "Close the floating window" },
    .{ "Abrir numa janela flutuante (por cima das outras)", "Open in a floating window (on top of the others)" },
    .{ "Voltar pra janela do telinha (duplo clique também)", "Back to the telinha window (double-click works too)" },
    .{ "Parar de gravar (salva o arquivo)", "Stop recording (saves the file)" },
    .{ "Gravar (MP4, com o som da transmissão, a partir de agora)", "Record (MP4, with the stream's sound, from now on)" },
    .{ "Parar de seguir o cursor", "Stop following the cursor" },
    .{ "Zoom seguindo o cursor de quem transmite (rodinha: aproximar)", "Zoom following the streamer's cursor (mouse wheel: zoom in)" },
    .{ "Seguir o cursor (quem transmite está sem cursor)", "Follow the cursor (the streamer has no cursor)" },
    .{ "Voltar pro tamanho normal (sem zoom)", "Back to normal size (no zoom)" },
    .{ "Ativar som", "Unmute" },
    .{ "Silenciar", "Mute" },
    .{ "Tem gente ao vivo!", "Someone is live!" },
    .{ "Ninguém está transmitindo", "Nobody is streaming" },
    .{ "Escolhe quem assistir. Dá pra assistir várias telas ao mesmo tempo.", "Choose who to watch. You can watch several screens at the same time." },
    .{ "Clica em Compartilhar tela pra começar, ou espera alguém da sala.", "Click Share screen to start, or wait for someone in the room." },
    .{ "A sala está pronta. Funciona assim:", "The room is ready. Here's how it works:" },
    .{ "Quando alguém compartilhar a tela, ela aparece aqui com o botão Assistir. Enquanto isso, o chat fica do lado.", "When someone shares their screen, it shows up here with a Watch button. Meanwhile, the chat is on the side." },
    .{ "Chama a galera", "Call your friends" },
    .{ "Copia o convite e manda pra quem vai assistir: é só colar no telinha.", "Copy the invite and send it to whoever is watching: they just paste it into telinha." },
    .{ "Compartilha a tela", "Share your screen" },
    .{ "Escolhe a janela ou o monitor. O som vai junto, se você quiser.", "Pick a window or a monitor. The sound goes along, if you want." },
    .{ "Eles clicam em Assistir", "They click Watch" },
    .{ "Ninguém vê sem querer: cada um escolhe quem assistir, e dá pra ver várias telas.", "Nobody watches by accident: each one picks who to watch, and several screens at once work too." },
    .{ "Convidar", "Invite" },
    .{ "BOTS EM OUTROS CANAIS · {d}", "BOTS IN OTHER CHANNELS · {d}" },
    .{ "Copiar convite da sala: manda pra galera e ela entra", "Copy the room invite: send it to your friends and they join" },
    .{ "{s}  Assistir", "{s}  Watch" },
    .{ "{s}   Compartilhar tela", "{s}   Share screen" },
    .{ "Sem memória.", "Out of memory." },
    .{ "Não consegui iniciar o codificador de vídeo.", "Couldn't start the video encoder." },
    .{ "Falha ao codificar o vídeo.", "Video encoding failed." },
    .{ "A câmera não mandou nenhuma imagem (outro programa está usando ela?).", "The camera didn't send any image (is another program using it?)." },
    .{ "A imagem da tela não chegou (o compositor aceitou compartilhar, mas não mandou nenhum quadro). Tenta de novo; se continuar, reinicia o xdg-desktop-portal.", "The screen image didn't arrive (the compositor agreed to share but sent no frames). Try again; if it keeps happening, restart xdg-desktop-portal." },
    .{ "Configurações aplicadas.", "Settings applied." },
    .{ "Não consegui iniciar a transmissão.", "Couldn't start the stream." },
    .{ "Não consegui ligar a câmera.", "Couldn't turn on the camera." },
    .{ "A câmera parou: {s}", "The camera stopped: {s}" },
    .{ "Transmitindo sem áudio: {s}", "Streaming without audio: {s}" },
    .{ "A transmissão parou: {s}", "The stream stopped: {s}" },
    .{ "A transmissão caiu; retomando…", "The stream dropped; resuming…" },
    .{ "A transmissão caiu várias vezes seguidas; parei de tentar.", "The stream dropped several times in a row; stopped retrying." },

    // clipes, gravação e janela flutuante
    .{ "clipe", "clip" },
    .{ "_clipe", "_clip" },
    .{ "gravacao", "recording" },
    .{ "_gravacao", "_recording" },
    .{ "Calma: ainda salvando os clipes anteriores.", "Hold on: still saving the previous clips." },
    .{ "Ainda não tem nada pra clipar (espera uns segundos).", "Nothing to clip yet (wait a few seconds)." },
    .{ "Não achei a pasta de vídeos pra salvar o clipe.", "Couldn't find the videos folder to save the clip." },
    .{ "Salvando o clipe...", "Saving the clip..." },
    .{ "Clipe salvo ({d:.0} s): {s}", "Clip saved ({d:.0} s): {s}" },
    .{ "original", "original" },
    .{ "q/s automático", "auto fps" },
    .{ "qualidade", "quality" },
    .{ " · cursor", " · cursor" },
    .{ " · placa de vídeo", " · GPU" },
    .{ "Esconder as opções avançadas", "Hide the advanced options" },
    .{ "Resolução, quadros por segundo, qualidade, cursor e placa de vídeo", "Resolution, frames per second, quality, cursor and GPU" },
    .{ "AVANÇADO", "ADVANCED" },
    .{ "{s}  {s} · {s} · {s} {s}{s}{s}", "{s}  {s} · {s} · {s} {s}{s}{s}" },
    .{ "{s}  Chamar", "{s}  Call in" },
    .{ "Chamar o bot pra sua call (ele entra e toca pra vocês)", "Call the bot into your call (it joins and plays for you)" },
    .{ "Chamando {s} pra sua call...", "Calling {s} into your call..." },
    .{ "Som e imagem", "Sound and picture" },
    .{ "{s}{d:.0} ms", "{s}{d:.0} ms" },
    .{ "medindo", "measuring" },
    .{ "O som {s} {d:.0} ms {s} da imagem (sem contar a saída de som do sistema, ~10-30 ms). {d} pacotes perdidos remendados pelo Opus desde que começou a assistir.", "Sound {s} {d:.0} ms {s} the picture (not counting the system's sound output, ~10-30 ms). {d} lost packets patched by Opus since you started watching." },
    .{ "chega", "arrives" },
    .{ "depois", "after" },
    .{ "antes", "before" },
    .{ "Som e imagem descolados: é medição por enquanto (a correção vem depois). Copie este diagnóstico e mande junto com o log, com o tipo de vídeo (jogo, filme, voz).", "Sound and picture out of sync: this is measurement for now (the fix comes later). Copy this diagnosis and send it with the log, plus the kind of video (game, movie, voice)." },
    .{ "A transmissão está fluindo bem · clique pro diagnóstico", "The stream is flowing well · click for the diagnosis" },
    .{ "Engasgando: {s} · clique pro diagnóstico", "Stuttering: {s} · click for the diagnosis" },
    .{ "A fila de envio está crescendo: o controle de taxa está baixando a qualidade pra caber na sua subida.", "The send queue is growing: rate control is lowering the quality to fit your upload." },
    .{ "A imagem chega em dia, mas com picos entre os quadros. Copie este diagnóstico e mande junto com o log (Configurações → Depuração).", "The picture arrives on time, but with spikes between frames. Copy this diagnosis and send it with the log (Settings → Debug)." },
    .{ "alguém atrasado", "someone behind" },
    .{ "Alguém com PC ou internet lenta pediu menos: dá pra ver quem no diagnóstico da pessoa ou nas estatísticas do servidor.", "Someone with a slow PC or connection asked for less: you can see who in their diagnosis or in the server stats." },
    .{ "Assistindo {s}", "Watching {s}" },
    .{ "atualiza a cada 2 s", "updates every 2 s" },
    .{ "Cabendo: o controle de taxa está em dia.", "Fitting: rate control is keeping up." },
    .{ "Captura", "Capture" },
    .{ "chegando", "arriving" },
    .{ "{d:.0} de {d} kbit/s", "{d:.0} of {d} kbit/s" },
    .{ "{d:.0} ms entre quadros", "{d:.0} ms between frames" },
    .{ "{d:.0} q/s · {d:.0} kbit/s", "{d:.0} fps · {d:.0} kbit/s" },
    .{ "{d:.1} ms de {d:.1} ms", "{d:.1} ms of {d:.1} ms" },
    .{ "{d:.1} ms por quadro", "{d:.1} ms per frame" },
    .{ "Daqui está tudo em dia: o atraso vem de antes, do PC ou do upload de {s}. Peça pra {s} clicar na bolinha da própria tela e ver o diagnóstico de lá.", "Everything is fine on your side: the delay comes from before, the PC or upload of {s}. Ask {s} to click the dot on their own screen and check the diagnosis there." },
    .{ "Diagnóstico copiado.", "Diagnosis copied." },
    .{ "Do seu lado está tudo bem: quem está atrasado é alguém assistindo. Peça pra essa pessoa abrir o diagnóstico da sua tela no app dela.", "Your side is fine: someone watching is behind. Ask them to open the diagnosis of your screen in their app." },
    .{ "{d} pacotes perdidos ou pedidos de novo nos últimos 2 s.", "{d} packets lost or asked again in the last 2 s." },
    .{ "{d} pacotes perdidos remendados pelo Opus desde que começou a assistir.", "{d} lost packets patched by Opus since you started watching." },
    .{ "{d}x{d} {s}. Da captura de {s} até a sua tela: {d:.0} ms (mediana/p95/máx {f}).", "{d}x{d} {s}. From {s}'s capture to your screen: {d:.0} ms (median/p95/max {f})." },
    .{ "Encoder", "Encoder" },
    .{ "Engasgando", "Stuttering" },
    .{ "Engasgando um pouco", "Stuttering a bit" },
    .{ "Esperando um quadro completo: normal logo ao entrar ou depois de uma perda grande. Passa sozinho.", "Waiting for a full frame: normal right after joining or after a big loss. It clears up by itself." },
    .{ "Fluindo bem", "Flowing well" },
    .{ "Imagem chegando", "Picture arriving" },
    .{ "Mediana/p95/máx {f}. Pico bem acima da mediana é o engasgo que você vê.", "Median/p95/max {f}. A spike well above the median is the stutter you see." },
    .{ "Nada a fazer: tudo fluindo.", "Nothing to do: all flowing." },
    .{ "Na sua tela", "On your screen" },
    .{ "Nenhum pacote perdido nos últimos 2 s.{s}", "No packets lost in the last 2 s.{s}" },
    .{ "Nenhum quadro novo nos últimos segundos: a tela de {s} pode só estar parada (tela parada não manda quadro).", "No new frame in the last few seconds: {s}'s screen may just be still (a still screen sends no frames)." },
    .{ "Ninguém pediu pra baixar.", "Nobody asked to lower it." },
    .{ "O CAMINHO DO VÍDEO", "THE VIDEO'S PATH" },
    .{ "O encoder está no limite. Com o openh264 (sem placa), 30 q/s ou 720p aliviam; Configurações → Depuração diz por que não está na placa.", "The encoder is at its limit. With openh264 (no GPU), 30 fps or 720p help; Settings → Debug says why it isn't on the GPU." },
    .{ "O QUE FAZER", "WHAT TO DO" },
    .{ " Pelo TCP, perda vira atraso em vez de buraco.", " Over TCP, loss becomes delay instead of gaps." },
    .{ "ping {d} ms · {s}", "ping {d} ms · {s}" },
    .{ "Quem assiste", "Viewers" },
    .{ "{s} a {d:.0} q/s (cada quadro tem {d:.1} ms). Mediana/p95/máx {f}.", "{s} at {d:.0} fps (each frame has {d:.1} ms). Median/p95/max {f}." },
    .{ "{s}  Copiar diagnóstico", "{s}  Copy diagnosis" },
    .{ "{s}, {d}x{d}. Entre capturas, mediana/p95/máx {f}. Tela parada não gera quadro: o número cair com a tela parada é normal.", "{s}, {d}x{d}. Between captures, median/p95/max {f}. A still screen makes no frames: the number dropping on a still screen is normal." },
    .{ "Seu PC decodificando", "Your PC decoding" },
    .{ "Seu PC está no limite pra decodificar. Tente: sair da tela cheia (vídeo menor), assistir uma tela só, ou pedir pra {s} usar 30 q/s ou 720p. Se o decoder não é da placa, Configurações → Depuração diz por quê.", "Your PC is at its limit decoding. Try: leaving full screen (smaller video), watching one screen only, or asking {s} to use 30 fps or 720p. If the decoder isn't on the GPU, Settings → Debug says why." },
    .{ "Som", "Sound" },
    .{ "{s}{s}{s}. Mediana/p95/máx {f}; dá conta de ~{d:.0} q/s. Fila do decoder: aliviou {d}x, jogou fora {d}x.", "{s}{s}{s}. Median/p95/max {f}; keeps up with ~{d:.0} fps. Decoder queue: relieved {d}x, flushed {d}x." },
    .{ "Sua internet", "Your connection" },
    .{ "Sua internet está perdendo pacotes. Wi-Fi longe do roteador costuma ser isso; cabo resolve. Se continuar, o telinha passa pro TCP sozinho.", "Your connection is losing packets. Wi-Fi far from the router is usually why; a cable fixes it. If it keeps up, telinha switches to TCP by itself." },
    .{ "Sua internet (subida)", "Your connection (upload)" },
    .{ "Sua subida não está dando conta. Tente: 30 q/s, 720p, ou fechar o que está usando a internet (download, outro vídeo, nuvem).", "Your upload can't keep up. Try: 30 fps, 720p, or closing what's using the internet (downloads, another video, cloud sync)." },
    .{ "Sua transmissão ({s})", "Your stream ({s})" },
    .{ "tela", "screen" },
    .{ "todos em dia", "everyone on time" },
    .{ "outra tela", "other screen" },
    .{ "outras telas", "other screens" },
    .{ "Mostrar as outras telas embaixo", "Show the other screens below" },
    .{ "Esconder as outras telas", "Hide the other screens" },
    .{ "Clipe salvo ({d:.0} s, em {d} partes: o tamanho mudou no meio): {s}", "Clip saved ({d:.0} s, in {d} parts: the size changed midway): {s}" },
    .{ "telinha {s} saiu: o aviso abre quando você sair da sala (ou em Configurações).", "telinha {s} is out: the notice opens when you leave the room (or in Settings)." },
    .{ "A versão nova do telinha foi baixada: abre quando o telinha reiniciar.", "The new telinha version was downloaded: it opens when telinha restarts." },
    .{ "Não consegui instalar a versão nova do telinha: o aviso abre quando você sair da sala.", "Couldn't install the new telinha version: the notice opens when you leave the room." },
    .{ "Não consegui salvar o clipe em {s}", "Couldn't save the clip to {s}" },
    .{ "Não achei a pasta de vídeos pra gravar.", "Couldn't find the videos folder to record." },
    .{ "Não consegui criar o arquivo da gravação em {s}", "Couldn't create the recording file at {s}" },
    .{ "Gravando: {s}", "Recording: {s}" },
    .{ "Gravação cancelada (não chegou nenhum quadro completo).", "Recording canceled (no full frame arrived)." },
    .{ "Gravação salva ({d}:{d:0>2}): {s}", "Recording saved ({d}:{d:0>2}): {s}" },
    .{ "No máximo 4 janelas flutuantes.", "At most 4 floating windows." },
    .{ "Não consegui abrir a janela flutuante.", "Couldn't open the floating window." },
    .{ "Pasta dos clipes: {s}", "Clips folder: {s}" },

    // chat
    .{ "Chat", "Chat" },
    .{ "Esconder chat", "Hide chat" },
    .{ "MENSAGENS DE ANTES DE VOCÊ ENTRAR", "MESSAGES FROM BEFORE YOU JOINED" },
    .{ "Mensagem, @nome, ou cole/arraste uma imagem", "Message, @name, or paste/drop an image" },
    .{ "Tab", "Tab" },
    .{ "Imagem: arraste o arquivo pra janela ou copie e aperte Ctrl+V aqui", "Image: drop the file on the window, or copy it and press Ctrl+V here" },
    .{ "Enviar", "Send" },
    .{ "Curti", "Like" },
    .{ "Amei", "Love" },
    .{ "Haha", "Haha" },
    .{ "Fogo", "Fire" },
    .{ "Uau", "Wow" },
    .{ "Triste", "Sad" },
    .{ "{d} x {d} · clique ou Esc pra fechar", "{d} x {d} · click or Esc to close" },
    .{ "{s}  imagem com defeito", "{s}  broken image" },
    .{ "{s}  imagem antiga (não está mais guardada na sala)", "{s}  old image (no longer kept in the room)" },
    .{ "{s}  preparando a imagem...", "{s}  preparing the image..." },
    .{ "Entre numa sala pra mandar imagem no chat.", "Join a room to send an image in the chat." },
    .{ "Só dá pra mandar imagem (PNG, JPEG, GIF ou BMP).", "Only images can be sent (PNG, JPEG, GIF or BMP)." },
    .{ "Não mandei a imagem: {s}.", "Didn't send the image: {s}." },
    .{ "Pra mandar imagem: arraste o arquivo pra janela do telinha, ou copie a imagem e aperte Ctrl+V no chat.", "To send an image: drop the file on the telinha window, or copy the image and press Ctrl+V in the chat." },
    .{ "não consegui ler o arquivo", "couldn't read the file" },
    .{ "isso não é uma imagem (PNG, JPEG, GIF ou BMP)", "that's not an image (PNG, JPEG, GIF or BMP)" },
    .{ "não consegui preparar a imagem", "couldn't prepare the image" },
    .{ "imagem detalhada demais pro chat", "image too detailed for the chat" },

    // notificações do sistema
    .{ "{s} começou a transmitir", "{s} started streaming" },
    .{ "{s} entrou na sala", "{s} joined the room" },
    .{ "{s} mencionou você", "{s} mentioned you" },
    .{ "mandou uma imagem", "sent an image" },
    .{ "{d} mensagens novas no chat", "{d} new chat messages" },
    .{ "{s} está no telinha {s} e você no {s}: tem versão nova.{s}", "{s} is on telinha {s} and you're on {s}: there's a new version.{s}" },
    .{ " Baixe em Configurações.", " Download it in Settings." },

    // voz
    .{ "Não consegui abrir o microfone: {s}", "Couldn't open the microphone: {s}" },
    .{ "O admin da sala silenciou seu microfone.", "The room admin muted your microphone." },
    .{ "Microfone ligado (Ctrl+M liga/desliga, Ctrl+D fica surdo).", "Microphone on (Ctrl+M toggles it, Ctrl+D deafens)." },
    .{ "Microfone ligado (Ctrl+M liga/desliga). Cancelamento de eco desligado: sem fone de ouvido, a sala pode ouvir eco da sua caixa de som.", "Microphone on (Ctrl+M toggles it). Echo cancellation is off: without headphones, the room may hear an echo from your speakers." },

    // compartilhar tela
    // tela inicial
    .{ "Oi, {s}!", "Hi, {s}!" },
    .{ "Bem-vindo ao telinha", "Welcome to telinha" },
    .{ "Cola o convite que te mandaram e entra.", "Paste the invite you got and jump in." },
    .{ "Abre uma sala aqui e chama a galera.", "Open a room here and call your friends." },
    .{ "olha esse refactor", "check this refactor" },
    .{ "boa, manda ver!", "nice, ship it!" },
    .{ "da um zoom na linha 84?", "zoom in on line 84?" },
    .{ "Direto pela placa de vídeo", "Straight through the GPU" },
    .{ "Conexão criptografada", "Encrypted connection" },
    .{ "Sem conta: é só o convite", "No account: just the invite" },
    .{ "Pra galera de fora entrar: na sala tem o botão de criar um link público (funciona em qualquer rede) ou de abrir a porta no roteador.", "For friends outside your network: the room has buttons to create a public link (works on any network) or open the port on your router." },
    .{ "telinha {s}  ·  {s} X25519 + ChaCha20", "telinha {s}  ·  {s} X25519 + ChaCha20" },
    .{ "Animações na tela inicial (param sozinhas com o telinha fora de foco)", "Home screen animations (they pause when telinha isn't focused)" },
    .{ "A Atkinson Hyperlegible foi feita pra baixa visão: as letras parecidas (I, l, 1, O, 0) não se confundem.", "Atkinson Hyperlegible was made for low vision: look-alike letters (I, l, 1, O, 0) don't get mixed up." },
    .{ "A do tema", "Theme's" },
    .{ "Atkinson", "Atkinson" },
    .{ "Inter", "Inter" },
    .{ "Fira Code", "Fira Code" },
    .{ "FONTE DO TEXTO", "TEXT FONT" },
    .{ "TAMANHO DA LETRA", "TEXT SIZE" },
    .{ "Menor", "Smaller" },
    .{ "Normal", "Normal" },
    .{ "Grande", "Large" },
    .{ "Maior", "Larger" },
    .{ "Enorme", "Huge" },
    .{ "Não consegui escrever {s}", "Couldn't write {s}" },
    .{ "Pasta dos temas: {s}", "Themes folder: {s}" },
    .{ "Reduzir movimento: nada desliza nem aparece aos poucos (acessibilidade)", "Reduce motion: nothing slides or fades in (accessibility)" },
    .{ "SEU", "YOURS" },
    .{ "Tema copiado pra {s}.kdl: abra no editor, mude e salve (atualiza sozinho).", "Theme copied to {s}.kdl: open it in an editor, change it and save (updates live)." },
    .{ "Temas recarregados: {d} na lista.", "Themes reloaded: {d} in the list." },
    .{ "as suas cores", "your colors" },
    .{ "{s}  Criar o meu a partir deste", "{s}  Make my own from this one" },
    .{ "{s}  Pasta dos temas", "{s}  Themes folder" },
    .{ "{s}  Recarregar", "{s}  Reload" },
    .{ "{s} {s}.kdl, linha {d}: {s}", "{s} {s}.kdl, line {d}: {s}" },
    .{ "{s} {s}.kdl: {s}", "{s} {s}.kdl: {s}" },
    .{ "{s}.kdl: {s} (linha {d})", "{s}.kdl: {s} (line {d})" },
    .{ "Compartilhar tela", "Share screen" },
    .{ "Todo mundo na sala vai poder assistir.", "Everyone in the room will be able to watch." },
    .{ "O QUE MOSTRAR", "WHAT TO SHOW" },
    .{ "Tela", "Screen" },
    .{ "SOM", "SOUND" },
    .{ "Sem som", "No sound" },
    .{ "Só o som da janela ({s})", "Only the window's sound ({s})" },
    .{ "Todo o som do computador (menos o telinha)", "All computer sound (except telinha)" },
    .{ "Só o som do {s}", "Only the sound of {s}" },
    .{ "Programa tocando som aparece na lista (abra de novo esta janela se não aparecer).", "Programs playing sound show up in the list (reopen this window if one doesn't)." },
    .{ "TIPO DE CONTEÚDO", "CONTENT TYPE" },
    .{ "Tela e texto", "Screen and text" },
    .{ "Jogo e vídeo", "Game and video" },
    .{ "RESOLUÇÃO", "RESOLUTION" },
    .{ "Original", "Original" },
    .{ "QUADROS POR SEGUNDO", "FRAMES PER SECOND" },
    .{ "QUALIDADE", "QUALITY" },
    .{ "economia", "economy" },
    .{ "equilibrada", "balanced" },
    .{ "alta", "high" },
    .{ "máxima", "maximum" },
    .{ "%d — {s} · até {d},{d} Mbit/s", "%d — {s} · up to {d}.{d} Mbit/s" },
    .{ "A taxa cai sozinha se a internet de alguém não aguentar, e volta a subir quando melhora.", "The bitrate drops on its own if someone's internet can't keep up, and goes back up when it improves." },
    .{ "Mostrar o cursor do mouse", "Show the mouse cursor" },
    .{ "Usar a placa de vídeo, se tiver", "Use the GPU, if available" },
    .{ "NVIDIA; no Windows também AMD e Intel. Sem placa que sirva, vai pela CPU.", "NVIDIA; on Windows also AMD and Intel. Without a suitable GPU, it uses the CPU." },
    .{ "No Wayland o sistema abre um seletor pra escolher a tela ou janela. Na próxima vez ele lembra a escolha.", "On Wayland the system opens a picker to choose the screen or window. Next time it remembers the choice." },
    .{ "Parar", "Stop" },
    .{ "Aplicar", "Apply" },

    // som: excluir programas
    .{ "Excluir programas do som (ex.: o Discord)", "Exclude programs from the audio (e.g. Discord)" },
    .{ "Fora do som: {s}", "Left out of the audio: {s}" },
    .{ "O Windows não deixou excluir programas do som: vai todo o som do computador (menos o telinha).", "Windows didn't let telinha exclude programs from the audio: all computer audio is going out (except telinha)." },
    .{ "O Windows não deixou separar o som do telinha: enquanto você transmite com som, o que você ouve da sala fica mudo (senão quem assiste ouviria eco).", "Windows didn't let telinha keep its own sound out: while you stream with audio, what you hear from the room is muted (otherwise viewers would hear an echo)." },
    .{ "Quem fica de fora do som da transmissão", "Who stays out of the stream's audio" },
    .{ "Ex.: o Discord, pra quem assiste não ouvir a própria voz de volta.", "E.g. Discord, so viewers don't hear their own voice back." },
    .{ "{s} (não está tocando agora)", "{s} (not playing right now)" },
    .{ "Nenhum programa tocando som agora. Dá o play no que quer excluir e abre de novo.", "No program is playing audio right now. Play something in the one you want to exclude and open this again." },

    // configurações: páginas
    .{ "Geral", "General" },
    .{ "Aparência", "Appearance" },
    .{ "Voz", "Voice" },
    .{ "Câmera", "Camera" },
    .{ "Depuração", "Debugging" },
    .{ "Sobre", "About" },
    .{ "IDIOMA", "LANGUAGE" },
    .{ "telinha {s}", "telinha {s}" },
    .{ "protocolo v{d} · vídeo H.264 (NVENC/NVDEC, Media Foundation ou openh264) · voz Opus + RNNoise + SpeexDSP · criptografia X25519 + ChaCha20-Poly1305", "protocol v{d} · H.264 video (NVENC/NVDEC, Media Foundation or openh264) · Opus voice + RNNoise + SpeexDSP · X25519 + ChaCha20-Poly1305 encryption" },

    // qualidade automática e teste do PC
    .{ "O PC não estava dando conta de {d}p no fps escolhido: transmitindo em {d}p (volta sozinho quando folgar).", "Your PC couldn't keep up with {d}p at the chosen fps: streaming at {d}p (goes back up on its own when there's headroom)." },
    .{ "Folgou: a transmissão voltou pra resolução escolhida.", "Headroom is back: the stream returned to the chosen resolution." },
    .{ "Folgou: a transmissão subiu pra {d}p.", "Headroom is back: the stream went up to {d}p." },
    // resposta e mensagem privada
    .{ "Esse servidor não tem mensagem privada (é de uma versão mais velha do telinha).", "This server has no private messages (it's an older telinha version)." },
    .{ "Privado pra {s}", "Private to {s}" },
    .{ "Mensagem privada pra {s}", "Private message to {s}" },
    .{ "Respondendo {s}", "Replying to {s}" },
    .{ "{s}  Mensagem privada", "{s}  Private message" },
    .{ "{s}  Chamar pra minha call", "{s}  Bring to my call" },
    .{ "{s}  Abrir os controles", "{s}  Open the controls" },
    .{ "Clique: abrir os controles", "Click: open the controls" },
    .{ "Levar pro canal", "Move to channel" },
    .{ "Esta sala coleta logs: o dono pode pegar o seu log de diagnóstico (sistema, placa, rede, o que o app fez; nenhuma senha). Pra não mandar: Configurações → Depuração.", "This room collects logs: the owner can grab your diagnostic log (system, GPU, network, what the app did; no passwords). To opt out: Settings → Debug." },
    .{ "Esta sala coleta logs, mas você desligou: se o dono pedir, o seu não vai.", "This room collects logs, but you opted out: if the owner asks, yours won't go." },
    .{ "Esta sala exige o log: o dono pode pegar o seu log de diagnóstico (sistema, placa, rede, o que o app fez; nenhuma senha) a qualquer hora, mesmo com o envio desligado. Se não quiser, saia da sala.", "This room requires logs: the owner can grab your diagnostic log (system, GPU, network, what the app did; no passwords) at any time, even with sending turned off. If you don't want that, leave the room." },
    .{ "Esta sala exige o log: ele fica gravando enquanto você está nela, e o dono pode pegar mesmo com isso desmarcado.", "This room requires logs: it keeps recording while you're in it, and the owner can grab it even with this unchecked." },
    .{ "O log de {s} está vazio.", "{s}'s log is empty." },
    .{ "Baixar a resolução não aliviou o PC (o gargalo é outro): voltou pra {d}p.", "Lowering the resolution didn't help the PC (the bottleneck is elsewhere): back to {d}p." },
    .{ "Baixar a resolução não aliviou o PC (o gargalo é outro): voltou pra resolução escolhida.", "Lowering the resolution didn't help the PC (the bottleneck is elsewhere): back to the chosen resolution." },
    .{ "O PC não estava dando conta de 60 q/s: transmitindo a 30, na mesma resolução (volta sozinho quando folgar).", "The PC couldn't keep up with 60 fps: streaming at 30, same resolution (goes back on its own when there's room)." },
    .{ "Folgou: a transmissão voltou pra 60 q/s.", "Room to spare: the stream is back to 60 fps." },
    .{ "{s} já está mandando um log: espere ele chegar.", "{s} is already sending a log: wait for it to arrive." },
    .{ "{s} não sabe mandar o log: esse app é anterior à 3.10. Peça pra atualizar.", "{s} can't send logs: that app is older than 3.10. Ask them to update." },
    .{ "O log de {s} não veio: o servidor só aceita um por minuto de cada um.", "{s}'s log didn't come: the server only takes one per minute from each person." },
    .{ "O telinha travou da última vez: o relatório foi pro dono da sala (ela coleta logs).", "telinha crashed last time: the report went to the room owner (this room collects logs)." },
    .{ "{s} pediu o seu log; não foi (você desligou nas configurações).", "{s} asked for your log; it didn't go (you opted out in settings)." },
    .{ "{s} pediu o seu log, mas ele está vazio.", "{s} asked for your log, but it's empty." },
    .{ "{s} pediu o seu log; já tem um envio em andamento.", "{s} asked for your log; a send is already in progress." },
    .{ "{s} pediu o seu log de diagnóstico: mandando pela sala.", "{s} asked for your diagnostic log: sending it through the room." },
    .{ "{s} não manda o log (desligou nas configurações).", "{s} doesn't send logs (opted out in settings)." },
    .{ "Mandar meu log quando a sala pedir (salas que coletam logs)", "Send my log when the room asks (rooms that collect logs)" },
    .{ "Esta sala coleta logs: enquanto você está nela o log fica gravando, e o dono pode pegar.", "This room collects logs: while you're in it the log keeps recording, and the owner can grab it." },
    .{ "Esta sala coleta logs, mas o seu não vai.", "This room collects logs, but yours won't go." },
    .{ "Servidor dedicado com --coletar-logs: o app avisa ao entrar, grava o log enquanto você está lá e o dono pode pegar sem precisar te pedir.", "Dedicated server with --coletar-logs: the app tells you when you join, records the log while you're there and the owner can grab it without asking you." },
    .{ "{s}  Pegar o log", "{s}  Grab the log" },
    .{ "Pedi o log de {s}: chega em logs-recebidos (se não vier, aparece aqui o porquê).", "Asked {s} for the log: it arrives in logs-recebidos (if it doesn't, the reason shows up here)." },
    .{ "Arraste pra levar a barra pra baixo, pra esquerda ou pra direita (clique: troca de lado)", "Drag to move the bar to the bottom, left or right (click: switch sides)" },
    .{ "Abrir a barra", "Expand the bar" },
    .{ "Recolher a barra (o vídeo ganha o espaço dela)", "Collapse the bar (the video gets its space)" },
    .{ "{s}  Voltar a ouvir", "{s}  Unmute" },
    .{ "{s}  Silenciar pra mim", "{s}  Mute for me" },
    .{ "{s}  privado pra {s}", "{s}  private to {s}" },
    .{ "{s}  privado pra você", "{s}  private to you" },
    .{ "Use /msg nome mensagem (o nome de alguém da sala).", "Use /msg name message (the name of someone in the room)." },
    // assistir pelo navegador
    .{ "Copiar o link pra assistir no navegador (sem instalar nada)", "Copy the link to watch in a browser (nothing to install)" },
    .{ "Link copiado: quem abrir assiste pelo navegador, sem instalar nada.", "Link copied: whoever opens it watches in the browser, nothing to install." },
    .{ "Assistindo pelo navegador", "Watching in a browser" },
    // arquivos na sala
    .{ "Abrir", "Open" },
    .{ "Arquivo grande demais (até 256 MB).", "File too big (up to 256 MB)." },
    .{ "cancelado", "canceled" },
    .{ "De novo", "Retry" },
    .{ "Entre numa sala pra mandar imagem ou arquivo no chat.", "Join a room to send an image or file in the chat." },
    .{ "Escolha uma imagem ou arquivo pro chat", "Pick an image or file for the chat" },
    .{ "Esse servidor não recebe arquivos (é de uma versão mais velha do telinha); dá pra mandar imagem.", "This server doesn't take files (it's an older telinha version); images still work." },
    .{ "Mandar imagem ou arquivo (escolher; também dá pra arrastar pra janela ou colar imagem com Ctrl+V)", "Send an image or file (pick one; you can also drag it onto the window or paste an image with Ctrl+V)" },
    .{ "Não consegui abrir o arquivo.", "Couldn't open the file." },
    .{ "Não consegui criar o arquivo na pasta de downloads.", "Couldn't create the file in the downloads folder." },
    .{ "Não mandei {s}: {s}", "Didn't send {s}: {s}" },
    .{ "O arquivo está vazio.", "The file is empty." },
    .{ "Pasta", "Folder" },
    .{ "Pra mandar: arraste o arquivo pra janela do telinha, ou copie a imagem e aperte Ctrl+V no chat.", "To send: drag the file onto the telinha window, or copy the image and press Ctrl+V in the chat." },
    .{ "Use /arquivo caminho-do-arquivo (ou arraste o arquivo pra janela).", "Use /arquivo path-to-file (or drag the file onto the window)." },
    // arquivos: os motivos (do servidor e do filexfer.zig)
    .{ "Já tem 3 arquivos seus subindo: espera um terminar.", "You already have 3 files uploading: wait for one to finish." },
    .{ "O servidor está cheio de arquivos agora; tenta daqui a pouco.", "The server is full of files right now; try again in a bit." },
    .{ "Esse servidor não guarda arquivos.", "This server doesn't keep files." },
    .{ "Não deu pra receber o arquivo.", "Couldn't receive the file." },
    .{ "Essa pessoa não está mais na sala.", "That person isn't in the room anymore." },
    .{ "Essa pessoa usa uma versão do telinha que não recebe mensagem privada.", "That person uses a telinha version that can't receive private messages." },
    .{ "não consegui abrir o arquivo", "couldn't open the file" },
    .{ "o servidor não respondeu", "the server didn't answer" },
    .{ "saiu da sala", "left the room" },
    .{ "o arquivo mudou enquanto subia", "the file changed while uploading" },
    .{ "o servidor parou de confirmar", "the server stopped confirming" },
    .{ "não consegui gravar no disco (cheio?)", "couldn't write to disk (full?)" },
    .{ "o arquivo parou de chegar (ele expira 2 h depois de mandado)", "the file stopped arriving (it expires 2 h after being sent)" },
    .{ "não consegui dar o nome final ao arquivo", "couldn't give the file its final name" },
    // atualização
    .{ "Atualizar", "Update" },
    .{ "Procurando...", "Checking..." },
    .{ "Procurar agora", "Check now" },
    .{ "Reiniciar", "Restart" },
    .{ "Tentar", "Retry" },
    .{ "{s}  Baixando {s}... {d}%", "{s}  Downloading {s}... {d}%" },
    .{ "{s}  Falha ao atualizar", "{s}  Update failed" },
    .{ "{s}  telinha {s} pronto!", "{s}  telinha {s} ready!" },
    .{ "{s}  telinha {s} saiu", "{s}  telinha {s} is out" },
    .{ "Abrir a página", "Open the page" },
    .{ "As novidades estão na página da versão.", "What's new is on the release page." },
    .{ "Atualizar daqui não dá ({s}): é só baixar pela página.", "Can't update from here ({s}): just download it from the page." },
    .{ "Baixando... {d}%", "Downloading... {d}%" },
    .{ "Continuar usando", "Keep using it" },
    .{ "Depois", "Later" },
    .{ "Histórico de versões", "Version history" },
    .{ "HISTÓRICO DE VERSÕES", "VERSION HISTORY" },
    .{ "Instalar as próximas versões sozinho", "Install the next versions on its own" },
    .{ "Instalar as versões novas sozinho (confere a assinatura antes)", "Install new versions on its own (checks the signature first)" },
    .{ "Não consegui abrir a versão nova: feche e abra o telinha.", "Couldn't open the new version: close and reopen telinha." },
    .{ "Não deu pra atualizar: {s}", "Couldn't update: {s}" },
    .{ "Novidades", "What's new" },
    .{ "Novidades do telinha {s}", "What's new in telinha {s}" },
    .{ "Pronto. A versão nova abre quando o telinha reiniciar.", "Done. The new version opens when telinha restarts." },
    .{ "Pular esta versão", "Skip this version" },
    .{ "{s}  Atualizar agora", "{s}  Update now" },
    .{ "{s}  Reiniciar agora", "{s}  Restart now" },
    .{ "telinha {s} instalado", "telinha {s} installed" },
    .{ "telinha {s} saiu", "telinha {s} is out" },
    .{ "Valeu", "Thanks" },
    .{ "Ver", "See" },
    .{ "Ver a nova", "See the new one" },
    .{ "Versão nova", "New version" },
    .{ "Você está na {s}. O que muda:", "You're on {s}. What changes:" },
    // atualização: os motivos (vêm do update.zig)
    .{ "a release não tem o", "the release doesn't have" },
    .{ "a release não tem a assinatura", "the release has no signature" },
    .{ "não consegui baixar o SHA256SUMS", "couldn't download SHA256SUMS" },
    .{ "não consegui baixar a assinatura", "couldn't download the signature" },
    .{ "a assinatura da release não confere", "the release signature doesn't match" },
    .{ "não tem versão pronta pra este processador", "there's no build for this processor" },
    .{ "SHA256SUMS sem o", "SHA256SUMS doesn't list" },
    .{ "endereço longo demais", "address too long" },
    .{ "endereço estranho", "odd address" },
    .{ "não achei o próprio executável", "couldn't find my own executable" },
    .{ "a pasta do telinha não deixa gravar", "telinha's folder isn't writable" },
    .{ "não consegui começar", "couldn't start" },
    .{ "precisa do curl instalado pra baixar", "curl is needed to download" },
    .{ "não consegui baixar (sem internet?)", "couldn't download (no internet?)" },
    .{ "não consegui ler o que baixei", "couldn't read the download" },
    .{ "o arquivo baixado não confere com a assinatura: não instalei", "the download doesn't match the signature: not installed" },
    .{ "não consegui trocar o executável", "couldn't replace the executable" },

    .{ "Desempenho", "Performance" },
    .{ "Qualidade automática: baixa a resolução sozinho se o PC não der conta do fps", "Automatic quality: lowers the resolution by itself if the PC can't keep up with the fps" },
    .{ "Quando a transmissão não consegue manter o fps escolhido, desce um degrau (1080p → 900p → 720p...) e volta sozinha quando sobrar folga.", "When the stream can't keep the chosen fps, it steps down (1080p → 900p → 720p...) and goes back up on its own when there's headroom." },
    .{ "TESTAR MEU PC", "TEST MY PC" },
    .{ "Uns segundos medindo quanto esse computador aguenta pra transmitir e pra assistir, e a configuração sugerida.", "A few seconds measuring how much this computer handles for streaming and watching, plus the suggested settings." },
    .{ "{s}  Testar meu PC", "{s}  Test my PC" },
    .{ "Pare de transmitir pra testar (o teste usa o processador todo por uns segundos).", "Stop streaming to run the test (it uses the whole processor for a few seconds)." },
    .{ "Testando... {d}%", "Testing... {d}%" },
    .{ "O teste não conseguiu rodar.", "The test couldn't run." },
    .{ "Transmitir na CPU (openh264): 1080p {d:.1} ms por quadro · 720p {d:.1} ms", "Streaming on the CPU (openh264): 1080p {d:.1} ms per frame · 720p {d:.1} ms" },
    .{ "Transmitir na placa ({s}): 1080p {d:.1} ms por quadro", "Streaming on the GPU ({s}): 1080p {d:.1} ms per frame" },
    .{ "Transmitir na placa: esse PC não tem encoder de vídeo que o telinha use.", "Streaming on the GPU: this PC has no video encoder telinha can use." },
    .{ "Assistir 1080p: CPU {d:.1} ms por quadro · placa ({s}) {d:.1} ms", "Watching 1080p: CPU {d:.1} ms per frame · GPU ({s}) {d:.1} ms" },
    .{ "Assistir 1080p: CPU {d:.1} ms por quadro", "Watching 1080p: CPU {d:.1} ms per frame" },
    .{ "Sugestão: transmitir em {d}p a {d} q/s ({s})", "Suggestion: stream at {d}p, {d} fps ({s})" },
    .{ "na placa de vídeo", "on the GPU" },
    .{ "na CPU", "on the CPU" },
    .{ "Pra assistir, esse PC decodifica uns {d} q/s em 1080p.", "For watching, this PC decodes about {d} fps at 1080p." },
    .{ "Usar a sugestão", "Use the suggestion" },
    .{ "Pronto: a próxima transmissão sai em {d}p a {d} q/s.", "Done: the next stream goes out at {d}p, {d} fps." },

    // relatório de travamento
    .{ "O telinha travou", "telinha crashed" },
    .{ "O telinha fechou do nada da última vez", "telinha closed unexpectedly last time" },
    .{ "Dá pra mandar o relatório (o que deu errado e, se estava ligado, o fim do log de depuração) pra ajudar a consertar. Ele não tem senha nenhuma.", "You can send the report (what went wrong and, if it was on, the end of the debug log) to help fix it. It contains no passwords." },
    .{ "Agora não", "Not now" },
    .{ "{s}  Mandar", "{s}  Send" },
    .{ "Já tem um envio em andamento; tenta de novo daqui a pouco.", "Something is already being sent; try again in a moment." },
    .{ "Não consegui mandar o relatório: {s}", "Couldn't send the report: {s}" },
    .{ "Relatório mandado pro webhook. Valeu!", "Report sent to the webhook. Thanks!" },
    .{ "Relatório mandado: {s} (link copiado, manda pra quem vai consertar)", "Report sent: {s} (link copied, send it to whoever will fix it)" },
    .{ "RELATÓRIO DE TRAVAMENTO", "CRASH REPORT" },
    .{ "Tem um relatório do último travamento, ainda não mandado.", "There's a report from the last crash that hasn't been sent." },
    .{ "{s}  Mandar o relatório", "{s}  Send the report" },
    .{ "Nenhum travamento registrado.", "No crash recorded." },
    .{ "não consegui ler o relatório", "couldn't read the report" },

    .{ "TAMANHO DA INTERFACE", "INTERFACE SIZE" },
    .{ "Efeito CRT (linhas de tela antiga; o vídeo fica de fora)", "CRT effect (old-screen scanlines; video is left out)" },

    .{ "Personalizado", "Custom" },
    .{ "Fundo", "Background" },
    .{ "Painéis", "Panels" },
    .{ "Texto", "Text" },
    .{ "Destaque", "Accent" },
    .{ "Destaque (mouse em cima)", "Accent (hover)" },
    .{ "Verde", "Green" },
    .{ "Vermelho", "Red" },
    .{ "Cantos retos", "Square corners" },
    .{ "Fonte monoespaçada (Fira Code)", "Monospace font (Fira Code)" },
    .{ "{s}  Colar CSS", "{s}  Paste CSS" },
    .{ "{s}  Copiar como CSS", "{s}  Copy as CSS" },
    .{ "Tema montado a partir do CSS.", "Theme built from the CSS." },
    .{ "Não achei as cores no CSS copiado (precisa das variáveis do :root, tipo --bg: #050505).", "Couldn't find the colors in the copied CSS (it needs the :root variables, like --bg: #050505)." },
    .{ "Tema copiado como CSS.", "Theme copied as CSS." },

    // apertar pra falar
    .{ "MODO", "MODE" },
    .{ "Detecção de voz", "Voice activity" },
    .{ "Apertar pra falar", "Push to talk" },
    .{ "Aperte a tecla (ou um botão lateral do mouse)...", "Press the key (or a mouse side button)..." },
    .{ "Tecla:", "Key:" },
    .{ "Botão lateral do mouse no Linux só vale com o telinha em foco (o X não informa ele pra outros programas).", "A mouse side button on Linux only works with telinha focused (X doesn't report it to other programs)." },
    .{ "Espaço", "Space" },
    .{ "Ctrl esq.", "Left Ctrl" },
    .{ "Ctrl dir.", "Right Ctrl" },
    .{ "Shift esq.", "Left Shift" },
    .{ "Shift dir.", "Right Shift" },
    .{ "tecla {d}", "key {d}" },
    .{ "No Wayland a tecla só vale com o telinha em foco (o sistema não deixa ler o teclado de outro programa).", "On Wayland the key only works with telinha focused (the system doesn't let apps read the keyboard of other programs)." },
    .{ "Vale com qualquer programa em foco (no jogo também). Clique no botão pra trocar a tecla.", "Works with any program focused (in-game too). Click the button to change the key." },

    // desenho e recorte
    .{ "Parar de desenhar (botão direito apaga os seus traços)", "Stop drawing (right click erases your strokes)" },
    .{ "Desenhar por cima: quem assiste e quem transmite veem; some sozinho em alguns segundos", "Draw on top: viewers and the streamer see it; fades away after a few seconds" },
    .{ "Cancelar o recorte", "Cancel cropping" },
    .{ "Transmitir só um pedaço da tela", "Stream only part of the screen" },
    .{ "Arraste pra escolher o pedaço · botão direito: tela inteira · Esc: cancelar", "Drag to pick the area · right click: whole screen · Esc: cancel" },

    .{ "ARQUIVO CSS (atualiza sozinho quando você salva o arquivo)", "CSS FILE (updates by itself when you save the file)" },
    .{ "/caminho/do/tema.css", "/path/to/theme.css" },
    .{ "Usar", "Use" },
    .{ "Cole o caminho de um .css com variáveis no :root (--bg, --accent...).", "Paste the path of a .css with :root variables (--bg, --accent...)." },
    .{ "Usando o arquivo: salvou, mudou aqui.", "Using the file: save it and it changes here." },
    .{ "Não achei o arquivo.", "Couldn't find the file." },
    .{ "O arquivo não tem as cores (variáveis do :root, tipo --bg: #050505).", "The file has no colors (:root variables, like --bg: #050505)." },

    .{ "LIMITE DE QUADROS DA INTERFACE", "INTERFACE FRAME LIMIT" },
    .{ "30 q/s", "30 fps" },
    .{ "60 q/s", "60 fps" },
    .{ "O do monitor", "Monitor's" },
    .{ "A interface só redesenha quando algo muda; isso limita quando muda muito (mouse mexendo, vídeo). Menos quadros = menos placa de vídeo.", "The interface only redraws when something changes; this caps it when a lot changes (mouse moving, video). Fewer frames = less GPU." },

    .{ "ENCODER DA PLACA DE VÍDEO (vale na próxima transmissão)", "GPU ENCODER (applies to the next stream)" },
    .{ "Leve", "Light" },
    .{ "Equilibrado", "Balanced" },
    .{ "Qualidade", "Quality" },
    .{ "Leve: menos trabalho na placa (bom pra jogar e transmitir junto), um pouco menos nítido. Qualidade: mais nítido, mais placa.", "Light: less GPU work (good for gaming while streaming), a bit less sharp. Quality: sharper, more GPU." },
    .{ "AV1 (experimental, NVIDIA RTX 40 em diante)", "AV1 (experimental, NVIDIA RTX 40 and newer)" },
    .{ "Mais nítido com a mesma banda. Só entra quando todo mundo que assiste decodifica AV1 (senão fica no HEVC/H.264); vale na próxima transmissão.", "Sharper at the same bandwidth. Only kicks in when everyone watching can decode AV1 (otherwise it stays on HEVC/H.264); applies to the next stream." },

    .{ "Ainda não chegou imagem dessa transmissão.", "No image from this stream yet." },
    .{ "print", "screenshot" },
    .{ "_print", "_screenshot" },
    .{ "Não achei a pasta de vídeos pra salvar o print.", "Couldn't find the videos folder to save the screenshot." },
    .{ "Print salvo: {s}", "Screenshot saved: {s}" },
    .{ "Não consegui salvar o print em {s}", "Couldn't save the screenshot to {s}" },
    .{ "Não consegui ler o quadro da placa pro print.", "Couldn't read the frame from the GPU for the screenshot." },
    .{ "Print (PNG, na resolução da transmissão)", "Screenshot (PNG, at the stream's resolution)" },

    .{ "nenhum", "none" },
    .{ "minha_tela", "my_screen" },
    .{ "Nada pra clipar: assista alguém (ou transmita) com os clipes ligados.", "Nothing to clip: watch someone (or stream) with clips on." },
    .{ "ATALHO PRA SALVAR CLIPE (vale com o jogo em foco)", "SAVE CLIP SHORTCUT (works with the game focused)" },
    .{ "Sem atalho", "No shortcut" },
    .{ "Atalhos", "Shortcuts" },
    .{ "Gravação salva ({d}:{d:0>2}) em {d} partes (a resolução mudou no meio): {s}", "Recording saved ({d}:{d:0>2}) in {d} parts (the resolution changed midway): {s}" },
    .{ "Cursor fora do vídeo: mexer o mouse com a tela parada não gera quadro nenhum", "Cursor outside the video: moving the mouse over a still screen sends no frames" },
    .{ "Quem assiste desenha a seta. Só vale se todo mundo que assiste estiver nesta versão; o cursor não aparece nos clipes e gravações de quem assiste (gravando a própria tela, ele volta pro vídeo).", "Viewers draw the arrow themselves. Only applies when everyone watching runs this version; the cursor doesn't show in viewers' clips and recordings (while you record your own screen it goes back into the video)." },
    .{ "Mandar no tamanho em que aparece pra quem assiste", "Send at the size viewers actually see" },
    .{ "Se todo mundo está te vendo num quadradinho da grade, não precisa mandar 1080p: menos placa, menos rede pra todos. Volta na hora quando alguém amplia. Os seus clipes da própria tela saem no tamanho mandado.", "If everyone sees you in a small grid tile there's no need to send 1080p: less GPU and less network for everyone. It goes back up as soon as someone enlarges you. Clips of your own screen are saved at the size being sent." },
    .{ "sem imagem nova há {d} s", "no new image for {d} s" },
    .{ "Atalhos ligados", "Shortcuts enabled" },
    .{ "Atalhos ligados.", "Shortcuts enabled." },
    .{ "Atalhos desligados (só o de ligar de novo continua valendo).", "Shortcuts disabled (only the one that turns them back on still works)." },
    .{ "No Wayland os atalhos só valem com o telinha em foco (o sistema não deixa ler o teclado de outro programa).", "On Wayland shortcuts only work while telinha is focused (the system won't let us read the keyboard from another program)." },
    .{ "Valem com o jogo em foco. Clique na tecla e aperte a nova (pode ser combinação, tipo Ctrl+Shift+K, ou o botão do meio/laterais do mouse); Esc cancela.", "They work while the game is focused. Click the key and press the new one (a combo like Ctrl+Shift+K works, or the middle/side mouse buttons); Esc cancels." },
    .{ "Salvar clipe", "Save clip" },
    .{ "Microfone liga/desliga", "Microphone on/off" },
    .{ "Surdo liga/desliga (não ouve ninguém)", "Deafen on/off (hear no one)" },
    .{ "Transmitir a tela / parar", "Share the screen / stop" },
    .{ "Print da transmissão", "Screenshot of the stream" },
    .{ "Ligar/desligar todos os atalhos (vale sempre)", "Enable/disable all shortcuts (always works)" },
    .{ "Aperte a tecla ou combinação...", "Press the key or combo..." },
    .{ "Outra duração (segundos):", "Other length (seconds):" },
    .{ "O atalho pra salvar clipe fica na página Atalhos.", "The save-clip shortcut is on the Shortcuts page." },
    .{ "Nada pra printar: assista alguém.", "Nothing to screenshot: watch someone." },

    // temas
    .{ "TEMA", "THEME" },
    .{ "Escuro", "Dark" },
    .{ "Claro", "Light" },
    .{ "pwnd", "pwnd" },
    .{ "pwnd claro", "pwnd light" },
    .{ "Nord", "Nord" },
    .{ "Drácula", "Dracula" },

    // depuração (log pra mandar)
    .{ "{s}  Depuração", "{s}  Debugging" },
    .{ "Gravar log de depuração (desempenho, rede, vídeo, erros: tudo)", "Record a debug log (performance, network, video, errors: everything)" },
    .{ "Não consegui criar o arquivo do log.", "Couldn't create the log file." },
    .{ "Liga, usa normalmente até o problema acontecer (fps caindo, travadas...) e manda o log. Ele tem nomes, endereços e as configurações, mas nenhuma senha.", "Turn it on, use the app normally until the problem happens (fps dropping, stutters...) and send the log. It contains names, addresses and your settings, but no passwords." },
    .{ "{s} (vazio)", "{s} (empty)" },
    .{ "{s} ({d:.1} MB)", "{s} ({d:.1} MB)" },
    .{ "{s}  Abrir pasta", "{s}  Open folder" },
    .{ "Apagar log", "Delete log" },
    .{ "MANDAR O LOG", "SEND THE LOG" },
    .{ "gofile.io (gera um link)", "gofile.io (makes a link)" },
    .{ "Webhook (Discord etc.)", "Webhook (Discord etc.)" },
    .{ "https://discord.com/api/webhooks/...", "https://discord.com/api/webhooks/..." },
    .{ "{s}  Enviar log", "{s}  Send log" },
    .{ "Link do webhook inválido (tem que começar com https://).", "Invalid webhook link (it must start with https://)." },
    .{ "Enviando o log...", "Sending the log..." },
    .{ "Não consegui enviar: {s}", "Couldn't send: {s}" },
    .{ "Log enviado pro webhook.", "Log sent to the webhook." },
    .{ "Pronto! Manda esse link pra quem vai olhar o log:", "Done! Send this link to whoever is going to look at the log:" },
    .{ "{s}  Copiar link", "{s}  Copy link" },
    .{ "Link copiado.", "Link copied." },
    .{ "{s}  Abrir", "{s}  Open" },
    .{ "sem conexão com o servidor", "no connection to the server" },
    .{ "sem conexão (ou o curl não está instalado)", "no connection (or curl isn't installed)" },
    .{ "o servidor respondeu", "the server answered" },
    .{ "não consegui criar a thread de envio", "couldn't start the upload thread" },
    .{ "sem pasta de configuração", "no settings folder" },
    .{ "caminho estranho", "odd path" },
    .{ "caminho longo demais", "path too long" },
    .{ "não consegui ler o log (está vazio?)", "couldn't read the log (is it empty?)" },
    .{ "o gofile não devolveu o link", "gofile didn't return the link" },

    // configurações
    .{ "Idioma / Language", "Language / Idioma" },
    .{ "Automático", "Automatic" },
    .{ "SEU NOME (vale na próxima vez que entrar numa sala)", "YOUR NAME (applies the next time you join a room)" },
    .{ "Mostrar estatísticas sempre (não só com o mouse em cima)", "Always show statistics (not only on mouse hover)" },
    .{ "Notificações com o telinha em segundo plano (chat, ao vivo, quem entrou)", "Notifications with telinha in the background (chat, live, who joined)" },
    .{ "Avisar quando sair versão nova (pergunta ao GitHub ao abrir)", "Tell me when a new version is out (asks GitHub on startup)" },
    .{ "Baixar a nova", "Download it" },
    .{ "Clipes: guardar o finalzinho do que você assiste (pra salvar um clipe na hora)", "Clips: keep the latest part of what you watch (to save a clip right away)" },
    .{ "DURAÇÃO DO CLIPE", "CLIP LENGTH" },
    .{ "1 min", "1 min" },
    .{ "2 min", "2 min" },
    .{ "3 min", "3 min" },
    .{ "Usa até ~{d} MB de memória por transmissão assistida (depende da qualidade).", "Uses up to ~{d} MB of memory per watched stream (depends on quality)." },
    .{ "Salvar clipe dos últimos {d} s", "Save a clip of the last {d} s" },
    .{ "Abrir a pasta", "Open folder" },
    .{ "{s}  Voz", "{s}  Voice" },
    .{ "MICROFONE", "MICROPHONE" },
    .{ "Padrão do sistema", "System default" },
    .{ "SENSIBILIDADE (quanto maior, mais fácil o microfone abrir)", "SENSITIVITY (the higher, the easier the microphone opens)" },
    .{ "Liga o microfone pra ver o medidor.", "Turn on the microphone to see the meter." },
    .{ "Supressão de ruído (tira ventilador, teclado, chiado)", "Noise suppression (removes fans, keyboard, hiss)" },
    .{ "Cancelamento de eco (pra quem usa caixa de som em vez de fone)", "Echo cancellation (for speakers instead of headphones)" },
    .{ "Entrar na sala com o microfone ligado", "Join rooms with the microphone on" },
    .{ "VOLUME DO MICROFONE", "MICROPHONE VOLUME" },
    .{ "Mostrar chat e quem está na sala", "Show chat and who's in the room" },
    .{ "{s} via link público", "{s} via public link" },
    .{ "NA SALA · {d}", "IN THE ROOM · {d}" },
    .{ "CHAT", "CHAT" },
    .{ "Esconder o painel", "Hide the panel" },
    .{ "Silenciado pelo admin", "Muted by the admin" },
    .{ "+{d} ao vivo", "+{d} live" },
    .{ "Mensagem ou @nome", "Message or @name" },
    .{ "Pro dono da sala", "To the room owner" },
    .{ "Entre numa sala pra mandar o log pro dono dela (quem tem a coroa).", "Join a room to send the log to its owner (whoever has the crown)." },
    .{ "Você é o dono desta sala: quem mandar o log por aqui, ele chega no seu PC (pasta logs-recebidos).", "You own this room: logs sent this way arrive on your PC (logs-recebidos folder)." },
    .{ "O log vai pela própria sala, direto pra quem tem a coroa. Servidor dedicado com --logs também guarda uma cópia.", "The log goes through the room itself, straight to whoever has the crown. A dedicated server with --logs also keeps a copy." },
    .{ "O servidor da sala guardou o log (ninguém com a coroa estava na sala agora).", "The room server kept the log (nobody with the crown was in the room)." },
    .{ "Log entregue pro dono da sala.", "Log delivered to the room owner." },
    .{ "Relatório entregue pro dono da sala. Valeu!", "Report delivered to the room owner. Thanks!" },
    .{ "entre numa sala pra mandar pro dono dela", "join a room to send it to its owner" },
    .{ "ninguém com a coroa está na sala agora (e o servidor não guarda logs)", "nobody with the crown is in the room right now (and the server doesn't keep logs)" },
    .{ "o servidor recusou (um log por minuto, até 8 MB)", "the server refused it (one log per minute, up to 8 MB)" },
    .{ "o servidor da sala não respondeu (versão antiga?)", "the room server didn't answer (old version?)" },
    .{ "Ganho automático: sua voz baixa sobe pra todo mundo ouvir", "Automatic gain: a quiet voice is raised so everyone hears it" },
    .{ "Sons de aviso (alguém entrou/saiu, ao vivo, microfone)", "Notification sounds (someone joined/left, live, microphone)" },
    .{ "{s}  Câmera", "{s}  Camera" },
    .{ "Nenhuma câmera encontrada", "No camera found" },
    .{ "A primeira que achar", "The first one found" },
    .{ "telinha {s} · protocolo v{d} · vídeo H.264 (NVENC/NVDEC, Media Foundation ou openh264) · voz Opus + RNNoise + SpeexDSP · criptografia X25519 + ChaCha20-Poly1305", "telinha {s} · protocol v{d} · H.264 video (NVENC/NVDEC, Media Foundation or openh264) · Opus voice + RNNoise + SpeexDSP · X25519 + ChaCha20-Poly1305 encryption" },
    .{ "Atalhos: Ctrl+M microfone · Ctrl+D surdo · F11 tela cheia · duplo clique = modo cinema · Esc sai", "Shortcuts: Ctrl+M microphone · Ctrl+D deafen · F11 full screen · double-click = theater mode · Esc exits" },

    // textos que chegam prontos do código C (ver dynamic): fontes de captura e erros
    .{ "Escolher tela ou janela (seletor do sistema)", "Choose screen or window (system picker)" },
    .{ "Tela inteira (X11)", "Entire screen (X11)" },
    .{ "Janela:", "Window:" },
    .{ "sistema de áudio indisponível", "audio system unavailable" },
    .{ "não consegui abrir o dispositivo de áudio", "couldn't open the audio device" },
    .{ "não consegui iniciar o áudio", "couldn't start audio" },
    .{ "pra capturar o áudio precisa do PulseAudio ou pipewire-pulse", "capturing audio needs PulseAudio or pipewire-pulse" },
    .{ "PipeWire indisponível", "PipeWire unavailable" },
    .{ "não consegui criar a captura no PipeWire", "couldn't create the PipeWire capture" },
    .{ "a câmera parou (desconectada ou em uso por outro programa)", "the camera stopped (disconnected or in use by another program)" },
    .{ "Nenhuma câmera encontrada.", "No camera found." },
    .{ "Não consegui abrir a câmera (outro programa está usando?).", "Couldn't open the camera (is another program using it?)." },
    .{ "Não consegui ler a câmera.", "Couldn't read the camera." },
    .{ "A câmera não aceitou nenhum formato que o telinha entende.", "The camera didn't accept any format telinha understands." },
    .{ "A câmera informou um tamanho inválido.", "The camera reported an invalid size." },
    .{ "Sem memória pra câmera.", "Out of memory for the camera." },
    .{ "Esse Windows não tem Media Foundation (Windows N sem o Media Feature Pack?).", "This Windows has no Media Foundation (Windows N without the Media Feature Pack?)." },
    .{ "Não consegui iniciar o PipeWire pra câmera.", "Couldn't start PipeWire for the camera." },
    .{ "Não consegui conectar no PipeWire (ele está rodando?).", "Couldn't connect to PipeWire (is it running?)." },
    .{ "Não consegui abrir a câmera.", "Couldn't open the camera." },
    .{ "câmera", "camera" },
    .{ "a transmissão foi encerrada", "the stream was ended" },
    .{ "não consegui falar com o xdg-desktop-portal", "couldn't talk to xdg-desktop-portal" },
    .{ "o portal recusou a captura", "the portal refused the capture" },
    .{ "captura cancelada", "capture canceled" },
    .{ "captura cancelada ou negada", "capture canceled or denied" },
    .{ "o portal não devolveu nenhuma tela", "the portal returned no screen" },
    .{ "não consegui abrir o PipeWire", "couldn't open PipeWire" },
    .{ "falha ao iniciar o PipeWire", "failed to start PipeWire" },
    .{ "não consegui conectar no PipeWire", "couldn't connect to PipeWire" },
    .{ "não consegui receber a tela do PipeWire", "couldn't receive the screen from PipeWire" },
    .{ "não consegui abrir o display X11", "couldn't open the X11 display" },
    .{ "o servidor X não tem a extensão MIT-SHM", "the X server has no MIT-SHM extension" },
    .{ "formato de tela X11 não suportado (precisa ser 32 bits)", "unsupported X11 screen format (must be 32-bit)" },
    .{ "XShmGetImage falhou (a resolução mudou?)", "XShmGetImage failed (did the resolution change?)" },
    .{ "perdi o acesso à tela (DXGI)", "lost access to the screen (DXGI)" },
    .{ "a janela foi fechada", "the window was closed" },
    .{ "não consegui preparar a captura da janela", "couldn't prepare the window capture" },
    .{ "a janela não existe mais (abre a lista de novo)", "the window no longer exists (open the list again)" },
    .{ "a janela é pequena demais (minimizada?)", "the window is too small (minimized?)" },
    .{ "não consegui capturar a janela", "couldn't capture the window" },
    .{ "nenhum monitor encontrado", "no monitor found" },
    .{ "sem memória", "out of memory" },
    .{ "não consegui capturar a tela (nem DXGI nem GDI)", "couldn't capture the screen (neither DXGI nor GDI)" },
};

test "i18n: tabela sem frase repetida e com os mesmos {} nos dois idiomas" {
    for (table, 0..) |p, i| {
        for (table[i + 1 ..]) |q| {
            if (std.mem.eql(u8, p[0], q[0])) {
                std.debug.print("frase repetida na tabela: {s}\n", .{p[0]});
                return error.Repetida;
            }
        }
        if (std.mem.count(u8, p[0], "{") != std.mem.count(u8, p[1], "{")) {
            std.debug.print("formato diferente: {s} / {s}\n", .{ p[0], p[1] });
            return error.Formato;
        }
        try std.testing.expect(p[1].len > 0);
    }
}

test "i18n: troca de idioma, ##id e formatos" {
    const was = get();
    defer set(was);
    set(.pt);
    try std.testing.expectEqualStrings("Criar sala##go", tr("Criar sala##go"));
    set(.en);
    try std.testing.expectEqualStrings("Create room##go", tr("Criar sala##go"));
    try std.testing.expectEqualStrings("{s}##camera", tr("{s}##camera"));
    var buf: [128]u8 = undefined;
    try std.testing.expectEqualStrings("Close the room###fecharsala", tr("Fechar a sala###fecharsala"));
    try std.testing.expectEqualStrings("3 new chat messages", try bufPrint(&buf, "{d} mensagens novas no chat", .{3}));
}

test "i18n: mensagens do servidor viram inglês na tela" {
    const was = get();
    defer set(was);
    var buf: [128]u8 = undefined;
    set(.pt);
    try std.testing.expectEqualStrings("Ana entrou na sala", server("Ana entrou na sala", &buf));
    set(.en);
    try std.testing.expectEqualStrings("Ana joined the room", server("Ana entrou na sala", &buf));
    try std.testing.expectEqualStrings("Ana (2) left the room", server("Ana (2) saiu da sala", &buf));
    try std.testing.expectEqualStrings("Bia banned Caio", server("Bia baniu Caio", &buf));
    try std.testing.expectEqualStrings("Bia kicked you out of the room.", server("Bia expulsou você da sala.", &buf));
    try std.testing.expectEqualStrings("Bia unlocked the room", server("Bia destrancou a sala", &buf));
    try std.testing.expectEqualStrings("The room is full.", server("A sala está cheia.", &buf));
    try std.testing.expectEqualStrings("Bia muted your microphone.", server("Bia silenciou seu microfone.", &buf));
    try std.testing.expectEqualStrings("oi gente", server("oi gente", &buf));
}

test "i18n: idioma do sistema e da configuração" {
    try std.testing.expectEqual(Lang.pt, localeLang("pt_BR.UTF-8"));
    try std.testing.expectEqual(Lang.pt, localeLang("pt"));
    try std.testing.expectEqual(Lang.en, localeLang("C.UTF-8"));
    try std.testing.expectEqual(Lang.en, localeLang("en_US.UTF-8"));
    try std.testing.expectEqual(Lang.pt, resolve("pt"));
    try std.testing.expectEqual(Lang.en, resolve("en"));
}

test "i18n: textos prontos do C (frase inteira ou começo)" {
    const was = get();
    defer set(was);
    var buf: [128]u8 = undefined;
    set(.en);
    try std.testing.expectEqualStrings("Window: Firefox (firefox.exe)", dynamic("Janela: Firefox (firefox.exe)", &buf));
    try std.testing.expectEqualStrings("Monitor 1 — 1920x1080", dynamic("Monitor 1 — 1920x1080", &buf));
    set(.pt);
    try std.testing.expectEqualStrings("Janela: Firefox (firefox.exe)", dynamic("Janela: Firefox (firefox.exe)", &buf));
}
