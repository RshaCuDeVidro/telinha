//! Versão nova do telinha: avisar e atualizar.
//!
//! - na sala: cada pessoa conta a versão do app dela (hello/members); se alguém
//!   estiver numa mais nova, a interface avisa. Não usa internet nenhuma.
//! - no GitHub: se o build souber o repositório (-Drepo=dono/nome, o CI passa)
//!   e a opção estiver ligada, pergunta qual é a última release ao abrir (e a
//!   cada 6 h com o app aberto). TELINHA_ATUALIZACAO_URL troca o endereço (testes).
//!
//! Atualizar sozinho: a release traz o SHA256SUMS assinado (SHA256SUMS.sig,
//! Ed25519, a chave privada só existe no segredo do CI). O app confere a
//! assinatura com a chave pública daqui de baixo, baixa o executável da
//! plataforma, confere o sha256 e só então troca o próprio executável
//! (selfupdate.c). Sem a assinatura certa, não instala nada: só mostra o botão
//! pra abrir a página. O "o que muda" vem do CHANGELOG anexado à release (no
//! idioma da interface), conferido pelo mesmo SHA256SUMS.
const std = @import("std");
const builtin = @import("builtin");
const sync = @import("sync.zig");
const changelog = @import("changelog.zig");
const gpa = std.heap.c_allocator;
const Ed25519 = std.crypto.sign.Ed25519;
const Sha256 = std.crypto.hash.sha2.Sha256;

extern "c" fn getenv(name: [*:0]const u8) ?[*:0]const u8;

/// Chave pública que assina as releases (a privada fica no segredo
/// TELINHA_ASSINATURA do GitHub Actions).
const release_key = hexKey("2f65fdee4b5b476f69b2a749fcafd357a1904db49b1a0117de54dca4dbdac633");

/// O executável desta plataforma nos arquivos da release ("" = não tem).
pub const asset_name: []const u8 = if (builtin.cpu.arch != .x86_64)
    ""
else if (builtin.os.tag == .windows)
    "telinha-windows-x86_64.exe"
else
    "telinha-linux-x86_64";

/// Servidor dedicado: baixa o telinha-server em vez do app.
pub var for_server = false;

fn assetName() []const u8 {
    if (!for_server) return asset_name;
    if (builtin.os.tag != .linux) return "";
    return switch (builtin.cpu.arch) {
        .x86_64 => "telinha-server-linux-x86_64",
        .aarch64 => "telinha-server-linux-aarch64",
        else => "",
    };
}

pub const State = enum(u8) {
    idle,
    checking,
    newer, // tem versão nova (notes() e canInstall() valem)
    current,
    failed,
    downloading,
    installed, // trocou o executável: vale quando abrir de novo
    install_failed, // installError() diz por quê
};

var state: std.atomic.Value(State) = .init(.idle);
/// Chamado (da thread da rede) quando o estado da atualização muda: acorda a interface.
pub var on_change: ?*const fn () void = null;

fn setState(s: State) void {
    state.store(s, .release);
    if (on_change) |f| f();
}
var mutex: sync.Mutex = .{};
var latest_buf: [32]u8 = undefined;
var latest_len: usize = 0;
var page_buf: [256]u8 = undefined; // página da release (html_url)
var page_len: usize = 0;
var last_check_ms: u64 = 0;
// preenchidos antes de o estado virar .newer e só trocados numa checagem nova
// (que só começa de .idle/.current/.failed): a interface lê sem trava
var notes_text: []u8 = &.{};
var install_ok = false;
var why_buf: [160]u8 = undefined;
var why_len: usize = 0;
var bin_url: [600]u8 = undefined;
var bin_url_len: usize = 0;
var bin_size: u64 = 0;
var bin_sha: [32]u8 = undefined;
var self_buf: [1024]u8 = undefined;
var self_len: usize = 0;
var err_buf: [200]u8 = undefined;
var err_len: usize = 0;
var repo_buf: [128]u8 = undefined; // "dono/projeto": os arquivos só vêm de github.com/<repo>/releases/download/
var repo_len: usize = 0;

/// Teto do executável baixado (o maior hoje tem ~10 MB).
pub const max_bin_bytes: u64 = 256 * 1024 * 1024;

pub fn getState() State {
    return state.load(.acquire);
}

/// Versão da última release (vale quando getState() == .newer).
pub fn latest(buf: []u8) []const u8 {
    mutex.lock();
    defer mutex.unlock();
    const n = @min(buf.len, latest_len);
    @memcpy(buf[0..n], latest_buf[0..n]);
    return buf[0..n];
}

/// Página da release nova no GitHub ("" se não veio).
pub fn page(buf: []u8) []const u8 {
    mutex.lock();
    defer mutex.unlock();
    const n = @min(buf.len, page_len);
    @memcpy(buf[0..n], page_buf[0..n]);
    return buf[0..n];
}

fn hasRelease() bool {
    return switch (getState()) {
        .newer, .downloading, .installed, .install_failed => true,
        else => false,
    };
}

/// O que muda da versão atual até a nova (seções do CHANGELOG, markdown).
pub fn notes() []const u8 {
    return if (hasRelease()) notes_text else "";
}

/// Dá pra instalar sozinho? (senão whyNot() diz por quê e fica o botão da página)
pub fn canInstall() bool {
    return hasRelease() and install_ok;
}

pub fn whyNot() []const u8 {
    return if (hasRelease()) why_buf[0..why_len] else "";
}

pub fn installError() []const u8 {
    return if (getState() == .install_failed) err_buf[0..err_len] else "";
}

/// Quanto já baixou (0 a 1).
pub fn progress() f32 {
    if (getState() != .downloading or bin_size == 0) return 0;
    var pb: [1100]u8 = undefined;
    const p = std.fmt.bufPrintZ(&pb, "{s}.novo", .{self_buf[0..self_len]}) catch return 0;
    const got = upd_file_size(p.ptr);
    if (got <= 0) return 0;
    return @min(1.0, @as(f32, @floatFromInt(got)) / @as(f32, @floatFromInt(bin_size)));
}

/// "3.1.0" > "3.0.2"? Aceita "v" na frente e ignora sufixos ("-rc1").
pub fn isNewer(candidate: []const u8, current: []const u8) bool {
    const a = parse(candidate) orelse return false;
    const b = parse(current) orelse return false;
    for (0..3) |i| {
        if (a[i] != b[i]) return a[i] > b[i];
    }
    return false;
}

fn parse(v: []const u8) ?[3]u32 {
    var s = std.mem.trim(u8, v, " \t\r\n");
    if (s.len > 0 and (s[0] == 'v' or s[0] == 'V')) s = s[1..];
    var out: [3]u32 = .{ 0, 0, 0 };
    var it = std.mem.splitScalar(u8, s, '.');
    var i: usize = 0;
    while (it.next()) |part| : (i += 1) {
        if (i == 3) break;
        var end: usize = 0;
        while (end < part.len and std.ascii.isDigit(part[end])) end += 1;
        if (end == 0) return if (i == 0) null else out;
        out[i] = std.fmt.parseInt(u32, part[0..end], 10) catch return null;
        if (end < part.len) break; // "0-rc1": o resto é sufixo
    }
    return if (i == 0) null else out;
}

/// Pergunta ao GitHub (numa thread) se tem versão mais nova que `current`.
/// `english`: o "o que muda" vem no CHANGELOG em inglês.
pub fn checkAsync(repo: []const u8, current: []const u8, english: bool) void {
    const override = getenv("TELINHA_ATUALIZACAO_URL");
    if (override == null and repo.len == 0) return;
    // modo de testes: só fala com a internet se o teste pedir (endereço próprio)
    if (override == null and getenv("TELINHA_QA") != null) return;
    // de novo depois de uma checagem que terminou
    const s = getState();
    if (s == .current or s == .failed) state.store(.idle, .release);
    if (state.cmpxchgStrong(.idle, .checking, .acq_rel, .acquire) != null) return;
    last_check_ms = sync.nowMs();
    if (repo.len <= repo_buf.len) {
        @memcpy(repo_buf[0..repo.len], repo);
        repo_len = repo.len;
    }
    var url_buf: [256]u8 = undefined;
    const url = if (override) |o| std.mem.span(o) else std.fmt.bufPrint(&url_buf, "https://api.github.com/repos/{s}/releases/latest", .{repo}) catch {
        setState(.failed);
        return;
    };
    const job = gpa.create(Job) catch {
        setState(.failed);
        return;
    };
    job.* = .{ .english = english };
    const n = @min(url.len, job.url.len);
    @memcpy(job.url[0..n], url[0..n]);
    job.url_len = n;
    const m = @min(current.len, job.current.len);
    @memcpy(job.current[0..m], current[0..m]);
    job.current_len = m;
    sync.spawn(run, .{job}) catch {
        gpa.destroy(job);
        setState(.failed);
    };
}

/// Com o app aberto: checa de novo a cada 15 min (ou 2 min se a última falhou).
pub fn recheckIfStale(repo: []const u8, current: []const u8, english: bool) void {
    const s = getState();
    if (s != .current and s != .failed) return;
    const wait_ms: u64 = if (s == .failed) 2 * 60 * 1000 else 15 * 60 * 1000;
    if (sync.nowMs() - last_check_ms < wait_ms) return;
    checkAsync(repo, current, english);
}

const Job = struct {
    url: [256]u8 = undefined,
    url_len: usize = 0,
    current: [32]u8 = undefined,
    current_len: usize = 0,
    english: bool,
};

fn debugOn() bool {
    return getenv("TELINHA_DEBUG") != null;
}

fn run(job: *Job) void {
    defer gpa.destroy(job);
    const body = fetch(job.url[0..job.url_len], true, 512 * 1024) catch |e| {
        if (debugOn()) std.debug.print("[telinha] checagem de versão falhou: {s}\n", .{@errorName(e)});
        setState(.failed);
        return;
    };
    defer gpa.free(body);
    const rel = parseRelease(body) catch |e| {
        if (debugOn()) std.debug.print("[telinha] resposta estranha da checagem de versão: {s}\n", .{@errorName(e)});
        setState(.failed);
        return;
    };
    defer rel.deinit();
    const tag = rel.value.tag_name;
    mutex.lock();
    const n = @min(tag.len, latest_buf.len);
    @memcpy(latest_buf[0..n], tag[0..n]);
    latest_len = n;
    // só abre página do próprio GitHub (o endereço veio da rede)
    const url = rel.value.html_url;
    if (std.mem.startsWith(u8, url, "https://github.com/") and url.len <= page_buf.len and std.mem.indexOfAny(u8, url, " \"'`$\\") == null) {
        @memcpy(page_buf[0..url.len], url);
        page_len = url.len;
    }
    mutex.unlock();
    const current = job.current[0..job.current_len];
    if (!isNewer(tag, current)) {
        setState(.current);
        return;
    }
    prepare(rel.value, current, job.english);
    if (debugOn()) std.debug.print("[telinha] versão nova {s}: instala sozinho = {}, {s}\n", .{ tag, install_ok, why_buf[0..why_len] });
    setState(.newer);
}

fn setWhy(comptime f: []const u8, args: anytype) void {
    const s = std.fmt.bufPrint(&why_buf, f, args) catch why_buf[0..0];
    why_len = s.len;
}

/// Confere a assinatura, monta o "o que muda" e vê se dá pra trocar o executável.
fn prepare(rel: Release, current: []const u8, english: bool) void {
    if (notes_text.len > 0) gpa.free(notes_text);
    notes_text = &.{};
    install_ok = false;
    why_len = 0;
    // as notas da release (inglês, com a tabela de downloads) até o CHANGELOG chegar
    notes_text = gpa.dupe(u8, releaseNotes(rel.body)) catch &.{};

    const sums_url = assetUrl(rel, "SHA256SUMS") orelse return setWhy("a release não tem o SHA256SUMS", .{});
    const sig_url = assetUrl(rel, "SHA256SUMS.sig") orelse return setWhy("a release não tem a assinatura", .{});
    const sums = fetch(sums_url, false, 64 * 1024) catch return setWhy("não consegui baixar o SHA256SUMS", .{});
    defer gpa.free(sums);
    const sig = fetch(sig_url, false, 1024) catch return setWhy("não consegui baixar a assinatura", .{});
    defer gpa.free(sig);
    if (!verifySums(sums, sig, key())) return setWhy("a assinatura da release não confere", .{});
    // a versão vai dentro do que foi assinado: sem isso, uma resposta forjada da
    // API ("v9.9.9") com os arquivos assinados de uma release velha fazia o app
    // "atualizar" pra uma versão antiga (com os furos dela)
    const signed = signedVersion(sums) orelse return setWhy("a assinatura não diz a versão", .{});
    if (!std.mem.eql(u8, signed, rel.tag_name)) return setWhy("a versão assinada ({s}) não é a anunciada", .{signed[0..@min(signed.len, 24)]});
    if (!isNewer(signed, current)) return setWhy("a versão assinada não é mais nova", .{});

    // o que muda (no idioma da interface), conferido pelo SHA256SUMS
    const cl_name = if (english) "CHANGELOG.md" else "CHANGELOG.pt.md";
    if (assetUrl(rel, cl_name)) |cu| if (fetch(cu, false, 2 * 1024 * 1024)) |text| {
        defer gpa.free(text);
        if (sumOf(sums, cl_name)) |want| {
            var got: [32]u8 = undefined;
            Sha256.hash(text, &got, .{});
            const part = changelog.between(text, current, rel.tag_name);
            if (std.mem.eql(u8, &got, &want) and part.len > 0) {
                if (gpa.dupe(u8, part)) |d| {
                    gpa.free(notes_text);
                    notes_text = d;
                } else |_| {}
            }
        }
    } else |_| {};

    const an = assetName();
    if (an.len == 0) return setWhy("não tem versão pronta pra este processador", .{});
    const bu = assetUrl(rel, an) orelse return setWhy("a release não tem o {s}", .{an});
    bin_sha = sumOf(sums, an) orelse return setWhy("SHA256SUMS sem o {s}", .{an});
    bin_size = assetSize(rel, an);
    if (bin_size > max_bin_bytes) return setWhy("o arquivo da release é grande demais", .{});
    if (bu.len > bin_url.len) return setWhy("endereço longo demais", .{});
    @memcpy(bin_url[0..bu.len], bu);
    bin_url_len = bu.len;
    if (upd_self_path(&self_buf, self_buf.len) != 0) return setWhy("não achei o próprio executável", .{});
    self_len = std.mem.indexOfScalar(u8, &self_buf, 0) orelse return;
    const self = self_buf[0..self_len];
    const sep = std.mem.lastIndexOfAny(u8, self, "/\\") orelse return setWhy("caminho estranho", .{});
    var db: [1024]u8 = undefined;
    const dir = std.fmt.bufPrintZ(&db, "{s}", .{self[0..@max(1, sep)]}) catch return;
    if (upd_can_write(dir.ptr) == 0) return setWhy("a pasta do telinha não deixa gravar: {s}", .{self[0..sep]});
    install_ok = true;
}

/// Baixa, confere e troca o executável (numa thread). O app que está aberto
/// continua o antigo até reiniciar.
pub fn installAsync() void {
    if (!canInstall()) return;
    const s = getState();
    if (s != .newer and s != .install_failed) return;
    state.store(.downloading, .release);
    sync.spawn(install, .{}) catch {
        failInstall("não consegui começar", .{});
    };
}

fn failInstall(comptime f: []const u8, args: anytype) void {
    const s = std.fmt.bufPrint(&err_buf, f, args) catch err_buf[0..0];
    err_len = s.len;
    if (debugOn()) std.debug.print("[telinha] atualização falhou: {s}\n", .{s});
    setState(.install_failed);
}

fn install() void {
    sync.nameThread("atualizacao");
    var sb: [1100]u8 = undefined;
    var nb: [1110]u8 = undefined;
    var ub: [610]u8 = undefined;
    const self = std.fmt.bufPrintZ(&sb, "{s}", .{self_buf[0..self_len]}) catch return failInstall("caminho longo demais", .{});
    const novo = std.fmt.bufPrintZ(&nb, "{s}.novo", .{self_buf[0..self_len]}) catch return failInstall("caminho longo demais", .{});
    const url = std.fmt.bufPrintZ(&ub, "{s}", .{bin_url[0..bin_url_len]}) catch return failInstall("endereço longo demais", .{});
    if (!urlOk(url)) return failInstall("endereço estranho", .{});
    upd_cleanup(self.ptr, 0);
    const r = upd_download(url.ptr, novo.ptr);
    if (r == -2) return failInstall("precisa do curl instalado pra baixar", .{});
    if (r != 0) {
        upd_cleanup(self.ptr, 0); // pedaço baixado (ou grande demais)
        return failInstall("não consegui baixar (sem internet?)", .{});
    }
    // confere antes de trocar: tamanho e sha256 do que diz o SHA256SUMS assinado
    var got: [32]u8 = undefined;
    const size = hashFile(novo, &got) catch {
        upd_cleanup(self.ptr, 0);
        return failInstall("não consegui ler o que baixei", .{});
    };
    if ((bin_size != 0 and size != bin_size) or !std.mem.eql(u8, &got, &bin_sha)) {
        upd_cleanup(self.ptr, 0);
        return failInstall("o arquivo baixado não confere com a assinatura: não instalei", .{});
    }
    if (upd_swap(self.ptr, novo.ptr) != 0) {
        upd_cleanup(self.ptr, 0);
        return failInstall("não consegui trocar o executável", .{});
    }
    if (debugOn()) std.debug.print("[telinha] atualização instalada: {s}\n", .{self});
    setState(.installed);
}

fn hashFile(path: [:0]const u8, out: *[32]u8) !u64 {
    const f = upd_fopen(path.ptr) orelse return error.Open;
    defer _ = fclose(f);
    var h = Sha256.init(.{});
    var buf: [64 * 1024]u8 = undefined;
    var total: u64 = 0;
    while (true) {
        const n = fread(&buf, 1, buf.len, f);
        if (n == 0) break;
        h.update(buf[0..n]);
        total += n;
    }
    h.final(out);
    return total;
}

/// Abre o executável de novo (o que acabou de ser instalado). Quem chama
/// fecha o app logo depois; o novo espera este sair.
pub fn restart() bool {
    if (getState() != .installed) return false;
    var sb: [1100]u8 = undefined;
    const self = std.fmt.bufPrintZ(&sb, "{s}", .{self_buf[0..self_len]}) catch return false;
    const r = upd_relaunch(self.ptr);
    if (r == -2) {
        // a versão nova nem abriu nesta máquina: o executável volta a ser este
        if (upd_rollback(self.ptr) == 0)
            failInstall("a versão nova não abriu neste computador: continuei na de agora", .{})
        else
            failInstall("a versão nova não abriu neste computador", .{});
        return false;
    }
    return r == 0;
}

/// Servidor: reabre na versão instalada, no mesmo processo. Só volta se falhar.
pub fn serverRestart() void {
    if (getState() != .installed) return;
    var sb: [1100]u8 = undefined;
    const self = std.fmt.bufPrintZ(&sb, "{s}", .{self_buf[0..self_len]}) catch return;
    _ = upd_reexec(self.ptr, 1);
    failInstall("não consegui reabrir na versão nova", .{});
}

/// Servidor, ao abrir: como o startup() do app, mas sem processo novo (o
/// systemd mataria um filho solto). Versão nova que caiu antes de passar 10 s
/// de pé: volta pra anterior e reabre nela.
pub fn serverStartup() ?[]const u8 {
    var sb: [1024]u8 = undefined;
    if (upd_self_path(&sb, sb.len) != 0) return null;
    const self: [*:0]const u8 = @ptrCast(&sb);
    const after = if (getenv("TELINHA_ATUALIZOU")) |v| v[0] == '1' else false;
    if (after) {
        upd_cleanup(self, 1);
        upd_mark(self, 1);
        on_probation.store(true, .release);
        sync.spawn(confirmLater, .{}) catch {};
        return "abri na versão nova (o executável anterior fica guardado até passar 10 s de pé)";
    } else if (upd_marked(self) != 0) {
        upd_mark(self, 0);
        if (upd_rollback(self) == 0) _ = upd_reexec(self, 0);
        upd_cleanup(self, 0);
        return "a versão nova caiu logo depois de atualizar e não consegui voltar pra anterior";
    }
    upd_cleanup(self, 0);
    return null;
}

/// Ao fechar normalmente: a versão nova abriu e fechou direito (passou no teste).
pub fn confirmHealthy() void {
    if (!on_probation.swap(false, .acq_rel)) return;
    var sb: [1024]u8 = undefined;
    if (upd_self_path(&sb, sb.len) != 0) return;
    upd_mark(@ptrCast(&sb), 0);
    // instalou outra versão nesse meio tempo: o .old agora é a volta dela
    upd_cleanup(@ptrCast(&sb), @intFromBool(getState() == .installed));
}

var on_probation: std.atomic.Value(bool) = .init(false);

fn confirmLater() void {
    sync.nameThread("atualizacao");
    sync.sleepMs(10_000);
    confirmHealthy();
}

/// Ao abrir: espera a versão anterior fechar (reinício depois de atualizar) e
/// apaga as sobras (o .old do Windows, um .novo que ficou pela metade).
/// Depois de atualizar, o executável anterior fica como .old até a versão
/// nova rodar 10 s (ou fechar direito); se ela morrer antes, na próxima vez
/// que abrir o .old volta pro lugar e abre no lugar dela.
pub fn startup() void {
    const after_update = upd_wait_previous() != 0;
    var sb: [1024]u8 = undefined;
    if (upd_self_path(&sb, sb.len) != 0) return;
    const self: [*:0]const u8 = @ptrCast(&sb);
    if (after_update) {
        upd_cleanup(self, 1);
        upd_mark(self, 1);
        on_probation.store(true, .release);
        sync.spawn(confirmLater, .{}) catch {};
    } else if (upd_marked(self) != 0) {
        upd_mark(self, 0);
        if (upd_rollback(self) == 0) {
            if (debugOn()) std.debug.print("[telinha] a versão nova caiu logo depois de atualizar: voltei pra anterior\n", .{});
            if (upd_relaunch(self) == 0) std.process.exit(0);
        }
        upd_cleanup(self, 0);
    } else upd_cleanup(self, 0);
}

fn key() [32]u8 {
    // testes: outra chave (só no modo de testes; fora dele, só a de verdade)
    if (getenv("TELINHA_QA") != null) if (getenv("TELINHA_CHAVE_ATUALIZACAO")) |hex| {
        var k: [32]u8 = undefined;
        if (std.fmt.hexToBytes(&k, std.mem.span(hex))) |_| return k else |_| {}
    };
    return release_key;
}

fn hexKey(comptime hex: []const u8) [32]u8 {
    var k: [32]u8 = undefined;
    _ = std.fmt.hexToBytes(&k, hex) catch unreachable;
    return k;
}

/// O SHA256SUMS veio assinado pela chave das releases?
pub fn verifySums(sums: []const u8, sig: []const u8, pk_bytes: [32]u8) bool {
    if (sig.len != Ed25519.Signature.encoded_length) return false;
    const pk = Ed25519.PublicKey.fromBytes(pk_bytes) catch return false;
    const s = Ed25519.Signature.fromBytes(sig[0..64].*);
    s.verify(sums, pk) catch return false;
    return true;
}

/// O sha256 de um arquivo no SHA256SUMS ("hex  nome" por linha).
pub fn sumOf(sums: []const u8, name: []const u8) ?[32]u8 {
    var it = std.mem.splitScalar(u8, sums, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len < 66) continue;
        var rest = std.mem.trimStart(u8, line[64..], " ");
        if (rest.len > 0 and rest[0] == '*') rest = rest[1..]; // modo binário do sha256sum
        if (!std.mem.eql(u8, rest, name)) continue;
        var out: [32]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, line[0..64]) catch return null;
        return out;
    }
    return null;
}

/// As notas da release sem a tabela de downloads (o que sobra quando o
/// CHANGELOG não veio): do primeiro "### " pra frente.
fn releaseNotes(body: []const u8) []const u8 {
    const at = std.mem.indexOf(u8, body, "\n### ") orelse return "";
    return std.mem.trim(u8, body[at + 1 ..], " \r\n");
}

const Asset = struct { name: []const u8 = "", browser_download_url: []const u8 = "", size: u64 = 0 };
const Release = struct {
    tag_name: []const u8,
    html_url: []const u8 = "",
    body: []const u8 = "",
    assets: []const Asset = &.{},
};

fn assetUrl(rel: Release, name: []const u8) ?[]const u8 {
    for (rel.assets) |a| if (std.mem.eql(u8, a.name, name)) return if (urlOkSlice(a.browser_download_url) and assetHostOk(a.browser_download_url, repo_buf[0..repo_len], rel.tag_name)) a.browser_download_url else null;
    return null;
}

/// Os arquivos só vêm da release certa no GitHub (o endereço veio da rede):
/// https://github.com/<repo>/releases/download/<tag>/ (o de testes passa).
pub fn assetHostOk(url: []const u8, repo: []const u8, tag: []const u8) bool {
    if (getenv("TELINHA_ATUALIZACAO_URL") != null and std.mem.startsWith(u8, url, "http://127.0.0.1:")) return true;
    if (repo.len == 0 or tag.len == 0) return false;
    var pb: [400]u8 = undefined;
    const prefix = std.fmt.bufPrint(&pb, "https://github.com/{s}/releases/download/{s}/", .{ repo, tag }) catch return false;
    return std.mem.startsWith(u8, url, prefix) and std.mem.indexOfScalar(u8, url[prefix.len..], '/') == null;
}

/// A versão que o CI escreve na primeira linha do SHA256SUMS assinado
/// ("# telinha v3.8.0").
pub fn signedVersion(sums: []const u8) ?[]const u8 {
    var it = std.mem.splitScalar(u8, sums, '\n');
    while (it.next()) |raw| {
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (std.mem.startsWith(u8, line, "# telinha ")) {
            const v = std.mem.trim(u8, line["# telinha ".len..], " \t");
            return if (v.len > 0 and v.len <= 32) v else null;
        }
    }
    return null;
}

fn assetSize(rel: Release, name: []const u8) u64 {
    for (rel.assets) |a| if (std.mem.eql(u8, a.name, name)) return a.size;
    return 0;
}

/// Endereço que pode virar argumento de comando: https (ou o de testes) e
/// só caracteres de URL comuns.
fn urlOkSlice(url: []const u8) bool {
    const https = std.mem.startsWith(u8, url, "https://");
    const test_url = getenv("TELINHA_ATUALIZACAO_URL") != null and std.mem.startsWith(u8, url, "http://127.0.0.1:");
    if (!https and !test_url) return false;
    for (url) |ch| {
        if (!(std.ascii.isAlphanumeric(ch) or std.mem.indexOfScalar(u8, ":/._-?=&%~+", ch) != null)) return false;
    }
    return true;
}

fn urlOk(url: [:0]const u8) bool {
    return urlOkSlice(url);
}

/// GET. Sem cliente HTTP/TLS próprio (leve): no Windows o WinHTTP do
/// sistema, no Linux o curl (quase todo sistema tem). `api`: cabeçalho da API
/// do GitHub (os arquivos da release vão sem).
fn fetch(url: []const u8, api: bool, cap: usize) ![]u8 {
    if (!urlOkSlice(url)) return error.BadUrl;
    const body = try gpa.alloc(u8, cap);
    errdefer gpa.free(body);
    var n: usize = 0;
    if (sync.is_windows) {
        var z: [700]u8 = undefined;
        const uz = std.fmt.bufPrintZ(&z, "{s}", .{url}) catch return error.BadUrl;
        const r = http_get_h(uz.ptr, if (api) "Accept: application/vnd.github+json\r\n" else "", body.ptr, @intCast(body.len));
        if (r < 0) return error.HttpFailed;
        n = @intCast(r);
    } else {
        var cmd: [900]u8 = undefined;
        const hdr = if (api) " -H 'Accept: application/vnd.github+json'" else "";
        const cz = std.fmt.bufPrintZ(&cmd, "curl -fsSL --max-time 30 -A telinha{s} '{s}' 2>/dev/null", .{ hdr, url }) catch return error.BadUrl;
        const f = popen(cz.ptr, "r") orelse return error.NoCurl;
        while (n < body.len) {
            const got = fread(body.ptr + n, 1, body.len - n, f);
            if (got == 0) break;
            n += got;
        }
        if (pclose(f) != 0) return error.HttpFailed;
    }
    return gpa.realloc(body, n) catch body[0..n];
}

extern "c" fn http_get_h(url: [*:0]const u8, headers: [*:0]const u8, out: [*]u8, cap: c_int) c_int;
const FILE = opaque {};
extern "c" fn popen(cmd: [*:0]const u8, mode: [*:0]const u8) ?*FILE;
extern "c" fn pclose(f: *FILE) c_int;
extern "c" fn fread(ptr: [*]u8, size: usize, n: usize, f: *FILE) usize;
extern "c" fn fclose(f: *FILE) c_int;
extern "c" fn upd_self_path(out: [*]u8, cap: c_int) c_int;
extern "c" fn upd_can_write(dir: [*:0]const u8) c_int;
extern "c" fn upd_download(url: [*:0]const u8, path: [*:0]const u8) c_int;
extern "c" fn upd_swap(self: [*:0]const u8, newfile: [*:0]const u8) c_int;
extern "c" fn upd_reexec(self: [*:0]const u8, after_update: c_int) c_int;
extern "c" fn upd_cleanup(self: [*:0]const u8, keep_old: c_int) void;
extern "c" fn upd_relaunch(self: [*:0]const u8) c_int;
extern "c" fn upd_rollback(self: [*:0]const u8) c_int;
extern "c" fn upd_mark(self: [*:0]const u8, on: c_int) void;
extern "c" fn upd_marked(self: [*:0]const u8) c_int;
extern "c" fn upd_wait_previous() c_int;
extern "c" fn upd_file_size(path: [*:0]const u8) c_longlong;
extern "c" fn upd_fopen(path: [*:0]const u8) ?*FILE;

fn parseRelease(json: []const u8) !std.json.Parsed(Release) {
    const parsed = try std.json.parseFromSlice(Release, gpa, json, .{ .ignore_unknown_fields = true, .allocate = .alloc_always });
    errdefer parsed.deinit();
    if (parsed.value.tag_name.len == 0 or parsed.value.tag_name.len > 31) return error.BadTag;
    return parsed;
}

test "comparação de versões" {
    try std.testing.expect(isNewer("v3.1.0", "3.0.0"));
    try std.testing.expect(isNewer("3.0.1", "3.0.0"));
    try std.testing.expect(isNewer("4", "3.9.9"));
    try std.testing.expect(!isNewer("v3.0.0", "3.0.0"));
    try std.testing.expect(!isNewer("2.9.0", "3.0.0"));
    try std.testing.expect(!isNewer("3.0.0-rc1", "3.0.0"));
    try std.testing.expect(isNewer("3.1.0-rc1", "3.0.0"));
    try std.testing.expect(!isNewer("lixo", "3.0.0"));
}

test "release do JSON do GitHub (tag, página, arquivos)" {
    @memcpy(repo_buf[0..3], "a/b"); // os arquivos só valem da release desse repositório
    repo_len = 3;
    defer repo_len = 0;
    const r = try parseRelease(
        \\{"url":"x","tag_name":"v3.2.0","html_url":"https://github.com/a/b/releases/tag/v3.2.0","draft":false,
        \\ "body":"## Download\n| a | b |\n\n### Highlights\n\n- coisa","assets":[{"name":"SHA256SUMS","size":10,
        \\ "browser_download_url":"https://github.com/a/b/releases/download/v3.2.0/SHA256SUMS","id":1}]}
    );
    defer r.deinit();
    try std.testing.expectEqualStrings("v3.2.0", r.value.tag_name);
    try std.testing.expectEqualStrings("https://github.com/a/b/releases/tag/v3.2.0", r.value.html_url);
    try std.testing.expectEqualStrings("https://github.com/a/b/releases/download/v3.2.0/SHA256SUMS", assetUrl(r.value, "SHA256SUMS").?);
    try std.testing.expect(assetUrl(r.value, "outro") == null);
    try std.testing.expectEqual(@as(u64, 10), assetSize(r.value, "SHA256SUMS"));
    try std.testing.expectEqualStrings("### Highlights\n\n- coisa", releaseNotes(r.value.body));
    try std.testing.expectError(error.BadTag, parseRelease("{\"tag_name\":\"\"}"));
}

test "atualização: versão assinada e arquivos só da release certa no GitHub" {
    try std.testing.expectEqualStrings("v3.8.0", signedVersion("# telinha v3.8.0\r\naaaa  telinha-linux-x86_64\n").?);
    try std.testing.expect(signedVersion("aaaa  telinha-linux-x86_64\n") == null);
    try std.testing.expect(signedVersion("# telinha \n") == null);
    const r = "dono/telinha";
    try std.testing.expect(assetHostOk("https://github.com/dono/telinha/releases/download/v3.8.0/SHA256SUMS", r, "v3.8.0"));
    // outra release, outro repositório, outro host, subpasta
    try std.testing.expect(!assetHostOk("https://github.com/dono/telinha/releases/download/v3.6.0/SHA256SUMS", r, "v3.8.0"));
    try std.testing.expect(!assetHostOk("https://github.com/outro/telinha/releases/download/v3.8.0/SHA256SUMS", r, "v3.8.0"));
    try std.testing.expect(!assetHostOk("https://example.com/dono/telinha/releases/download/v3.8.0/x", r, "v3.8.0"));
    try std.testing.expect(!assetHostOk("https://github.com/dono/telinha/releases/download/v3.8.0/a/b", r, "v3.8.0"));
    try std.testing.expect(!assetHostOk("https://github.com/dono/telinha/releases/download/v3.8.0/x", "", "v3.8.0"));
}

test "SHA256SUMS assinado (o mesmo formato do openssl pkeyutl -sign -rawin do CI)" {
    // chave de teste (não é a das releases)
    const pk = hexKey("74eb208b9b6df7aa78304e0ba57236c6f0bdb9a8c5647d529f1710437c7a9e41");
    var sig: [64]u8 = undefined;
    _ = try std.fmt.hexToBytes(&sig, "ad8a6e41de69132771d2d844fda5ee9d3e75fbf30f9e6064bb6aee606ee0b67a6864c2511d9fa174892a9264b9c03ecd8587ec829f6cdfd703886e053a319a02");
    const sums = "aaaa  telinha-linux-x86_64\nbbbb  SHA256SUMS\n";
    try std.testing.expect(verifySums(sums, &sig, pk));
    // qualquer mudança no texto, assinatura ou chave: não vale
    try std.testing.expect(!verifySums("aaab  telinha-linux-x86_64\nbbbb  SHA256SUMS\n", &sig, pk));
    try std.testing.expect(!verifySums(sums, sig[0..63], pk));
    try std.testing.expect(!verifySums(sums, &sig, release_key));
    var bad = sig;
    bad[5] ^= 1;
    try std.testing.expect(!verifySums(sums, &bad, pk));
}

test "sha256 de um arquivo no SHA256SUMS" {
    const h = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    const sums = "0000000000000000000000000000000000000000000000000000000000000000  telinha-windows-x86_64.exe\n" ++ h ++ " *telinha-linux-x86_64\r\n";
    const got = sumOf(sums, "telinha-linux-x86_64").?;
    var want: [32]u8 = undefined;
    _ = try std.fmt.hexToBytes(&want, h);
    try std.testing.expectEqualSlices(u8, &want, &got);
    try std.testing.expect(sumOf(sums, "telinha-linux") == null);
    try std.testing.expect(sumOf(sums, "nada") == null);
}
