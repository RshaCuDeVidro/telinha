//! Interface (Dear ImGui), visual inspirado no Discord.
const std = @import("std");
const c = @import("c.zig").c;
const gl = @import("gl.zig");
const arrow = @import("arrow.zig");
const sync = @import("sync.zig");
const config = @import("config.zig");
const client_mod = @import("client.zig");
const embed_mod = @import("embed.zig");
const Client = client_mod.Client;
const View = client_mod.View;
const Member = client_mod.Member;
const Server = @import("server.zig").Server;
const tunnel_mod = @import("tunnel.zig");
const Tunnel = tunnel_mod.Tunnel;
const upnp = @import("upnp.zig");
const sharer_mod = @import("sharer.zig");
const proto = @import("proto.zig");
const audio = @import("audio.zig");
const voice = @import("voice.zig");
const qa = @import("qa.zig");
const clip = @import("clip.zig");
const mp4 = @import("mp4.zig");
const pip = @import("pip.zig");
const connect_mod = @import("connect.zig");
const net = @import("net.zig");
const update = @import("update.zig");
const changelog = @import("changelog.zig");
const changelog_pt = @embedFile("changelog_pt");
const changelog_en = @embedFile("changelog_en");
const chatimg = @import("chatimg.zig");
const chatsend = @import("chatsend.zig");
const filexfer = @import("filexfer.zig");
const files_mod = @import("files.zig");
const markdown = @import("markdown.zig");
const fold = @import("fold.zig");
const known = @import("known.zig");
const recent = @import("recent.zig");
const crypto = @import("crypto.zig");
const debuglog = @import("debuglog.zig");
const theme = @import("theme.zig");
const fx = @import("fx.zig");
const fonts_mod = @import("fonts.zig");
const codec = @import("codec.zig");
const pctest = @import("pctest.zig");
const crash = @import("crash.zig");
const single = @import("single.zig");
/// Windows: registro do protocolo telinha:// (urlproto_win.c); no Linux o install.sh cuida.
const urlproto = if (sync.is_windows) struct {
    extern fn urlproto_register() c_int;
    extern fn urlproto_unregister() void;
} else struct {
    fn urlproto_register() c_int {
        return 0;
    }
    fn urlproto_unregister() void {}
};
const trace = @import("trace.zig");
const ptt = @import("ptt.zig");
const cssfile = @import("cssfile.zig");
const hotkey = @import("hotkey.zig");
const i18n = @import("i18n.zig");
const tr = i18n.tr;
const build_options = @import("build_options");
pub const version_string = proto.app_version;
const Sharer = sharer_mod.Sharer;

// ---------------------------------------------------------------------------
// Cores e fontes

const rgba = theme.rgba;
const rgb = theme.rgb;
/// A coroa de quem é OP de um canal (a amarela é do dono da sala).
const op_blue = rgb(0x3D9BFF);
const withAlpha = theme.withAlpha;

/// Cores do tema em uso (troca na hora: ver `setTheme` e theme.zig).
pub var col: theme.Palette = theme.fallback;
/// O tema em uso (índice em theme.list) e as fontes dele.
pub var cur_theme: usize = 0;
pub var cur_ui_font: theme.Font = .inter;

const avatar_colors = [_]u32{ rgb(0x5865F2), rgb(0x3BA55C), rgb(0xFAA61A), rgb(0xED4245), rgb(0xEB459E), rgb(0x9B59B6), rgb(0x1ABC9C), rgb(0xE67E22) };

pub var font_regular: *c.ImFont = undefined;
pub var fonts_sans: fonts_mod.Set = undefined;
// a Fira Code e a Atkinson só entram no atlas quando alguém pede (o tema, a
// fonte escolhida, um bloco de código no chat): cada família são três fontes
// com os ícones, e carregar as três de cara gastava memória à toa
var fonts_mono_opt: ?fonts_mod.Set = null;
var fonts_atk_opt: ?fonts_mod.Set = null;
var fonts_pending: u8 = 0; // 1 = Fira Code, 2 = Atkinson
pub var font_base: f32 = 15; // tamanho base das fontes no atlas (main.zig)
pub var emoji_merged = false; // a fonte de emoji já entrou (as famílias novas também ganham)

/// Carrega as famílias pedidas desde o último quadro. Chamado fora do quadro
/// (main.zig, antes do NewFrame); true = carregou (o tema aplica de novo).
pub fn loadPendingFonts(atlas: *c.ImFontAtlas) bool {
    if (fonts_pending == 0) return false;
    if (fonts_pending & 1 != 0 and fonts_mono_opt == null) {
        fonts_mono_opt = fonts_mod.loadMono(atlas, font_base);
        if (emoji_merged) _ = fonts_mod.addEmoji(atlas, fonts_mono_opt.?, font_base);
    }
    if (fonts_pending & 2 != 0 and fonts_atk_opt == null) {
        fonts_atk_opt = fonts_mod.loadAtkinson(atlas, font_base);
        if (emoji_merged) _ = fonts_mod.addEmoji(atlas, fonts_atk_opt.?, font_base);
    }
    fonts_pending = 0;
    return true;
}

/// Mescla a fonte de emoji nas famílias que já estão no atlas.
pub fn mergeEmoji(atlas: *c.ImFontAtlas) bool {
    emoji_merged = true;
    var ok = fonts_mod.addEmoji(atlas, fonts_sans, font_base);
    if (fonts_mono_opt) |f| ok = fonts_mod.addEmoji(atlas, f, font_base) and ok;
    if (fonts_atk_opt) |f| ok = fonts_mod.addEmoji(atlas, f, font_base) and ok;
    return ok;
}

/// A Fira Code (códigos no chat, números alinhados); até carregar, a Inter.
fn monoFont() *c.ImFont {
    return fontSet(cur_mono_font).regular;
}
var cur_mono_font: theme.Font = .fira; // a fonte de código do tema
/// Fonte dos títulos (a "heading" do tema: no pwnd, a Fira Code com o texto na
/// Atkinson). A dos números/código é a monoFont().
pub var font_heading: *c.ImFont = undefined;

fn fontSet(f: theme.Font) fonts_mod.Set {
    switch (f) {
        .inter => return fonts_sans,
        .atkinson => if (fonts_atk_opt) |x| return x else {
            fonts_pending |= 2;
            wakeUi();
            return fonts_sans;
        },
        .fira => if (fonts_mono_opt) |x| return x else {
            fonts_pending |= 1;
            wakeUi();
            return fonts_sans;
        },
    }
}

/// Tamanho relativo de cada família (a Fira Code desenha maior que a Inter).
fn fontK(f: theme.Font) f32 {
    return switch (f) {
        .inter => 1.0,
        .atkinson => 1.0,
        .fira => 0.9,
    };
}

/// A pasta dos temas do usuário (<configuração>/temas). Vazio se não deu.
pub fn themesDir(buf: []u8) []const u8 {
    var cb: [600]u8 = undefined;
    const base = config.dirPath(&cb) orelse return "";
    return std.fmt.bufPrint(buf, "{s}{s}temas", .{ base, if (sync.is_windows) "\\" else "/" }) catch "";
}

/// (Re)carrega os temas: os embutidos e os .kdl da pasta temas/.
pub fn loadThemes() void {
    var db: [700]u8 = undefined;
    theme.loadAll(std.heap.c_allocator, themesDir(&db));
}
/// Apareceu um emoji (chat, nome, texto digitado): o main.zig carrega a fonte
/// de emoji do sistema antes do próximo quadro (ver fonts.addEmoji).
pub var emoji_wanted = false;

/// Tem emoji no texto? (os blocos onde quase todos moram: U+1Fxxx e os
/// símbolos de U+2600–27BF e U+2B00–2BFF)
fn hasEmoji(text: []const u8) bool {
    var i: usize = 0;
    while (i + 1 < text.len) : (i += 1) {
        const b0 = text[i];
        const b1 = text[i + 1];
        if (b0 == 0xF0 and b1 == 0x9F) return true;
        // ☀..➿, ⭐; e os de mídia/setas que o emoji colorido também tem: ⏩⏸ (U+23xx), ▶◀ (U+25xx), ⬆⬛ (U+2Bxx)
        if (b0 == 0xE2 and ((b1 >= 0x98 and b1 <= 0x9E) or (b1 >= 0x8C and b1 <= 0x8F) or b1 == 0x96 or b1 == 0x97 or b1 == 0xAC or b1 == 0xAD)) return true;
    }
    return false;
}

fn noteEmoji(text: []const u8) void {
    if (!emoji_wanted and hasEmoji(text)) emoji_wanted = true;
}
/// A Fira Code é mais larga que a Inter: um pouco menor pra caber igual.
var font_k: f32 = 1.0;
/// Escala da tela (DPI) e o zoom escolhido nas configurações (scale = os dois).
pub var dpi_scale: f32 = 1.0;
var zoom: f32 = 1.0;
const logo_rgba = @embedFile("assets/icon128.rgba");
var logo_tex: u32 = 0;
/// Conversão YUV→RGB na GPU (null = CPU converte).
pub var yuv_renderer: ?gl.YuvRenderer = null;
pub var font_semibold: *c.ImFont = undefined;
pub var font_bold: *c.ImFont = undefined;
pub var scale: f32 = 1.0;

/// Ícone do Font Awesome como string UTF-8 (3 bytes, U+F000..U+FFFF).
fn iconArr(comptime cp: u21) [3:0]u8 {
    return .{
        0xE0 | @as(u8, @intCast(cp >> 12)),
        0x80 | @as(u8, @intCast((cp >> 6) & 0x3F)),
        0x80 | @as(u8, @intCast(cp & 0x3F)),
    };
}
/// Resultado do envio do log pela sala quando só o servidor guardou (debuglog.sendRoom).
const room_log_saved = "saved";
/// Motivo das mudanças do microfone no log (clique nos botões da barra).
const via_clique = "clique";

const ic = struct {
    // botões de cartão (embed_mod.Icon)
    const play = &iconArr(0xF04B);
    const pause = &iconArr(0xF04C);
    const forward_step = &iconArr(0xF051);
    const backward_step = &iconArr(0xF048);
    const shuffle = &iconArr(0xF074);
    const repeat = &iconArr(0xF363);
    const volume_low = &iconArr(0xF027);
    const list = &iconArr(0xF03A);
    const heart = &iconArr(0xF004);
    const music = &iconArr(0xF001);
    const radio = &iconArr(0xF8D7);
    const search = &iconArr(0xF002);
    const check = &iconArr(0xF00C);
    const trash = &iconArr(0xF1F8);
    const star = &iconArr(0xF005);
    const dice = &iconArr(0xF522);
    const reply = &iconArr(0xF3E5);
    const paperclip = &iconArr(0xF0C6);
    const file = &iconArr(0xF15B);
    const download = &iconArr(0xF019);
    const desktop = &iconArr(0xF390);
    const eraser = &iconArr(0xF12D);
    const bug = &iconArr(0xF188);
    const gauge = &iconArr(0xF625);
    const palette = &iconArr(0xF53F);
    const info = &iconArr(0xF05A);
    const pen = &iconArr(0xF303);
    const crop = &iconArr(0xF565);
    const camera_photo = &iconArr(0xF030);
    const tv = &iconArr(0xF26C);
    const gear = &iconArr(0xF013);
    const leave = &iconArr(0xF2F5);
    const eye = &iconArr(0xF06E);
    const eye_slash = &iconArr(0xF070);
    const expand = &iconArr(0xF065);
    const spotlight = &iconArr(0xF424); // up-right-and-down-left-from-center
    const unspotlight = &iconArr(0xF422); // down-left-and-up-right-to-center
    const compress = &iconArr(0xF066);
    const xmark = &iconArr(0xF00D);
    const send = &iconArr(0xF1D8);
    const users = &iconArr(0xF0C0);
    const signal = &iconArr(0xF012);
    const comments = &iconArr(0xF086);
    const stop = &iconArr(0xF04D);
    const copy = &iconArr(0xF0C5);
    const crown = &iconArr(0xF521);
    const plus = &iconArr(0xF067);
    const link = &iconArr(0xF0C1);
    const arrow_right = &iconArr(0xF061);
    const circle = &iconArr(0xF111);
    const tower = &iconArr(0xF519);
    const lock = &iconArr(0xF023);
    const user_plus = &iconArr(0xF234);
    const ban = &iconArr(0xF05E);
    const chev_down = &iconArr(0xF078);
    const chev_up = &iconArr(0xF077);
    const volume = &iconArr(0xF028);
    const volume_off = &iconArr(0xF6A9);
    const sliders = &iconArr(0xF1DE);
    const warn = &iconArr(0xF071);
    const globe = &iconArr(0xF0AC);
    const mic = &iconArr(0xF130);
    const mic_slash = &iconArr(0xF131);
    const headphones = &iconArr(0xF025);
    const phone = &iconArr(0xF095);
    const phone_slash = &iconArr(0xF3DD);
    const power = &iconArr(0xF011);
    const rotate = &iconArr(0xF2F9);
    const shield = &iconArr(0xF3ED);
    const video = &iconArr(0xF03D);
    const video_slash = &iconArr(0xF4E2);
    const lock_open = &iconArr(0xF3C1);
    const laptop = &iconArr(0xF109);
    const house = &iconArr(0xF015);
    const gavel = &iconArr(0xF0E3);
    const zoom_in = &iconArr(0xF00E);
    const crosshairs = &iconArr(0xF05B);
    const scissors = &iconArr(0xF0C4);
    const keyboard = &iconArr(0xF11C);
    const record = &iconArr(0xF192);
    const window_restore = &iconArr(0xF2D2);
    const bell = &iconArr(0xF0F3);
    const hand_pointer = &iconArr(0xF25A);
    const image = &iconArr(0xF03E);
    const face_smile = &iconArr(0xF118);
    const folder = &iconArr(0xF07B);
    const columns = &iconArr(0xF0DB);
    const question = &iconArr(0xF059);
    const hashtag = &iconArr(0xF292);
};

fn S(x: f32) f32 {
    return x * scale;
}
fn v2(x: f32, y: f32) c.ImVec2_c {
    return .{ .x = x, .y = y };
}
fn add(a: c.ImVec2_c, b: c.ImVec2_c) c.ImVec2_c {
    return .{ .x = a.x + b.x, .y = a.y + b.y };
}
fn pushFont(f: *c.ImFont, size: f32) void {
    c.igPushFont(f, S(size) * font_k);
}

/// Troca as fontes da interface (as do tema).
pub fn useFonts(set: fonts_mod.Set, k: f32) void {
    font_regular = set.regular;
    font_semibold = set.semibold;
    font_bold = set.bold;
    font_k = k;
    c.igGetIO_Nil().*.FontDefault = set.regular;
    c.igGetStyle().*.FontSizeBase = 15 * scale * k;
}

/// Tamanho da interface (0.8 a 1.5), por cima da escala da tela.
pub fn setZoom(z: f32) void {
    zoom = std.math.clamp(z, 0.8, 1.5);
    scale = dpi_scale * zoom;
    applyStyle();
}
fn popFont() void {
    c.igPopFont();
}
fn textSize(s: []const u8) c.ImVec2_c {
    return c.igCalcTextSize(s.ptr, s.ptr + s.len, false, -1);
}
fn drawList() *c.ImDrawList {
    return c.igGetWindowDrawList();
}
fn drawText(d: *c.ImDrawList, pos: c.ImVec2_c, color: u32, s: []const u8) void {
    c.ImDrawList_AddText_Vec2(d, pos, color, s.ptr, s.ptr + s.len);
}
fn drawTextF(d: *c.ImDrawList, f: *c.ImFont, size: f32, pos: c.ImVec2_c, color: u32, s: []const u8) void {
    c.ImDrawList_AddText_FontPtr(d, f, drawSize(size), pos, color, s.ptr, s.ptr + s.len, 0, null);
}

/// Igual, quebrando linha em `wrap` pixels.
fn drawTextWrapF(d: *c.ImDrawList, f: *c.ImFont, size: f32, pos: c.ImVec2_c, color: u32, s: []const u8, wrap: f32) void {
    c.ImDrawList_AddText_FontPtr(d, f, drawSize(size), pos, color, s.ptr, s.ptr + s.len, wrap, null);
}

/// O tamanho em que o texto é desenhado: arredondado, como o PushFont do
/// ImGui faz (o textSizeF mede com ele). Sem arredondar, 13,5 media como 14 e
/// desenhava 13,5: cada palavra do texto com markdown sobrava um pedaço.
fn drawSize(size: f32) f32 {
    return @max(1, @round(S(size) * font_k));
}
fn textSizeF(f: *c.ImFont, size: f32, s: []const u8) c.ImVec2_c {
    pushFont(f, size);
    defer popFont();
    return textSize(s);
}
fn rectFill(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32, color: u32, rounding: f32) void {
    c.ImDrawList_AddRectFilled(d, v2(x0, y0), v2(x1, y1), color, rounding * col.round, 0);
}
fn textColored(color: u32, s: []const u8) void {
    c.igPushStyleColor_U32(c.ImGuiCol_Text, color);
    c.igTextUnformatted(s.ptr, s.ptr + s.len);
    c.igPopStyleColor(1);
}
/// Menus de botão direito (membro, canal, mensagem): o mesmo visual nos três.
/// Fundo flutuante com borda fina da cor de destaque, itens altos com o ícone
/// numa coluna própria e uma barrinha no item embaixo do mouse. Nada anima: o
/// destaque só muda quando o mouse mexe.
const menu_w = 236;
fn menuPush() void {
    c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(6), S(6)));
    c.igPushStyleVar_Float(c.ImGuiStyleVar_PopupRounding, S(8) * col.round);
    c.igPushStyleVar_Float(c.ImGuiStyleVar_PopupBorderSize, S(1));
    c.igPushStyleVar_Vec2(c.ImGuiStyleVar_ItemSpacing, v2(S(6), S(1)));
    c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_float);
    c.igPushStyleColor_U32(c.ImGuiCol_Border, withAlpha(col.blurple, 120));
    c.igPushStyleColor_U32(c.ImGuiCol_HeaderHovered, withAlpha(col.blurple, 44));
    c.igPushStyleColor_U32(c.ImGuiCol_HeaderActive, withAlpha(col.blurple, 80));
    c.igPushStyleColor_U32(c.ImGuiCol_Separator, withAlpha(col.text, 26));
}
fn menuPop() void {
    c.igPopStyleColor(5);
    c.igPopStyleVar(4);
}

/// Cabeçalho do menu: o nome com uma barrinha de destaque e, embaixo, um
/// detalhe (rota, trecho da mensagem, "você é OP").
fn menuHeader(title: []const u8, sub: []const u8, sub_col: u32) void {
    const d = c.igGetWindowDrawList();
    const p = c.igGetCursorScreenPos();
    c.igDummy(v2(S(menu_w), S(2)));
    pushFont(font_semibold, 14);
    const th = textSize(title).y;
    popFont();
    rectFill(d, p.x + S(4), p.y + S(4), p.x + S(7), p.y + S(4) + th, col.blurple, S(2));
    c.igIndent(S(14));
    pushFont(font_semibold, 14);
    textColored(col.header, title);
    popFont();
    if (sub.len > 0) {
        pushFont(font_regular, 12);
        textColored(sub_col, sub);
        popFont();
    }
    c.igUnindent(S(14));
    menuSection("", 0);
}

/// Separador entre grupos do menu, com um rótulo pequeno opcional ("ADMIN").
fn menuSection(label: []const u8, color: u32) void {
    c.igDummy(v2(0, S(3)));
    c.igSeparator();
    c.igDummy(v2(0, S(2)));
    if (label.len == 0) return;
    c.igIndent(S(8));
    pushFont(font_bold, 10.5);
    textColored(color, label);
    popFont();
    c.igUnindent(S(8));
}

/// Um item do menu. O rótulo é o de sempre ("<ícone>  Texto###id", o mesmo que
/// o QA procura): o selectable desenha só o fundo e o texto vai por cima, com o
/// ícone numa coluna na cor de destaque (ou na cor do texto, se ele foi pintado
/// de vermelho por fora).
fn menuItem(label: [:0]const u8, flags: c.ImGuiSelectableFlags) bool {
    const text_col = c.igGetColorU32_Col(c.ImGuiCol_Text, 1);
    const plain = text_col == col.text;
    var text: []const u8 = label[0 .. std.mem.indexOf(u8, label, "##") orelse label.len];
    var icon: []const u8 = "";
    if (text.len > 0 and text[0] >= 0x80) if (std.mem.indexOf(u8, text, "  ")) |i| if (i <= 4) {
        icon = text[0..i];
        text = text[i + 2 ..];
    };
    const h = S(27);
    const icon_w = S(30);
    pushFont(font_regular, 13.5);
    const ts = textSize(text);
    popFont();
    const p = c.igGetCursorScreenPos();
    c.igPushStyleColor_U32(c.ImGuiCol_Text, 0);
    const hit = c.igSelectable_Bool(label.ptr, false, flags | c.ImGuiSelectableFlags_SpanAvailWidth, v2(@max(S(menu_w), icon_w + ts.x + S(14)), h));
    c.igPopStyleColor(1);
    const hov = c.igIsItemHovered(0);
    const d = c.igGetWindowDrawList();
    if (hov) rectFill(d, p.x, p.y + S(6), p.x + S(2.5), p.y + h - S(6), if (plain) col.blurple else text_col, S(1));
    if (icon.len > 0) {
        const is = textSizeF(font_regular, 13, icon);
        drawTextF(d, font_regular, 13, v2(@round(p.x + S(8) + (S(16) - is.x) / 2), @round(p.y + (h - is.y) / 2)), if (plain) (if (hov) col.header else col.blurple) else text_col, icon);
    }
    drawTextF(d, font_regular, 13.5, v2(p.x + icon_w, @round(p.y + (h - ts.y) / 2)), if (plain and hov) col.header else text_col, text);
    return hit;
}

/// Item que abre um submenu ao lado ("Levar pro canal"), no visual do
/// menuItem e com a setinha na direita. Quem abre e fecha é o BeginMenu do
/// ImGui: o rótulo dele vai invisível numa fonte da altura do item e o texto
/// é desenhado por cima. true = aberto: desenhe os itens e chame menuSubEnd.
fn menuSub(icon: []const u8, text: []const u8, id: [:0]const u8) bool {
    const d = c.igGetWindowDrawList();
    const text_col = c.igGetColorU32_Col(c.ImGuiCol_Text, 1);
    const f0 = c.igGetFont();
    const fs0 = c.igGetFontSize();
    c.igPushStyleColor_U32(c.ImGuiCol_Text, 0);
    c.igPushFont(font_regular, S(27));
    const open = c.igBeginMenu(id.ptr, true);
    // o BeginMenu devolve o item do menu de fora (a linha) como o último item
    const mn = c.igGetItemRectMin();
    const mx = v2(mn.x + S(menu_w), c.igGetItemRectMax().y);
    const h = mx.y - mn.y;
    const hov = c.igIsItemHovered(0) or open;
    if (hov) {
        rectFill(d, mn.x, mn.y, mx.x, mx.y, withAlpha(col.blurple, 44), S(4));
        rectFill(d, mn.x, mn.y + S(6), mn.x + S(2.5), mx.y - S(6), col.blurple, S(1));
    }
    const is = textSizeF(font_regular, 13, icon);
    drawTextF(d, font_regular, 13, v2(@round(mn.x + S(8) + (S(16) - is.x) / 2), @round(mn.y + (h - is.y) / 2)), if (hov) col.header else col.blurple, icon);
    const ts = textSizeF(font_regular, 13.5, text);
    drawTextF(d, font_regular, 13.5, v2(mn.x + S(30), @round(mn.y + (h - ts.y) / 2)), if (hov) col.header else text_col, text);
    const chev = &iconArr(0xF054);
    const cs = textSizeF(font_regular, 9.5, chev);
    drawTextF(d, font_regular, 9.5, v2(mx.x - S(12) - cs.x, @round(mn.y + (h - cs.y) / 2)), withAlpha(text_col, 140), chev);
    if (!open) {
        c.igPopFont();
        c.igPopStyleColor(1);
        return false;
    }
    // dentro do submenu: a fonte e a cor de antes
    c.igPushStyleColor_U32(c.ImGuiCol_Text, text_col);
    c.igPushFont(f0, fs0);
    return true;
}
fn menuSubEnd() void {
    c.igPopFont();
    c.igPopStyleColor(1);
    c.igEndMenu();
    c.igPopFont();
    c.igPopStyleColor(1);
}

/// Régua do menu (volume): trilho fino, bolinha, marca no 100% e um ímã
/// perto dele. true = mudou neste quadro.
fn menuSlider(id: [:0]const u8, v: *i32, min: i32, max: i32, w: f32) bool {
    const p = c.igGetCursorScreenPos();
    const h = S(20);
    _ = c.igInvisibleButton(id.ptr, v2(w, h), 0);
    const active = c.igIsItemActive();
    const hov = c.igIsItemHovered(0);
    const x0 = p.x + S(7);
    const x1 = p.x + w - S(7);
    const span: f32 = @floatFromInt(max - min);
    var changed = false;
    if (active) {
        const t = std.math.clamp((c.igGetIO_Nil().*.MousePos.x - x0) / @max(1, x1 - x0), 0, 1);
        var nv = min + @as(i32, @intFromFloat(@round(t * span)));
        if (min < 100 and max > 100 and @abs(nv - 100) <= 4) nv = 100;
        if (nv != v.*) {
            v.* = nv;
            changed = true;
        }
    }
    if (hov or active) c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
    const d = c.igGetWindowDrawList();
    const cy = @round(p.y + h / 2);
    const kx = x0 + (x1 - x0) * @as(f32, @floatFromInt(v.* - min)) / span;
    rectFill(d, x0, cy - S(2), x1, cy + S(2), withAlpha(col.text, 30), S(2));
    if (min < 100 and max > 100) {
        const mx = @round(x0 + (x1 - x0) * @as(f32, @floatFromInt(100 - min)) / span);
        rectFill(d, mx - S(0.5), cy - S(5), mx + S(0.5), cy + S(5), withAlpha(col.text, 70), 0);
    }
    rectFill(d, x0, cy - S(2), kx, cy + S(2), col.blurple, S(2));
    if (hov or active) c.ImDrawList_AddCircleFilled(d, v2(kx, cy), S(10), withAlpha(col.blurple, 45), 0);
    c.ImDrawList_AddCircleFilled(d, v2(kx, cy), S(6.5), if (active) col.blurple_hover else col.blurple, 0);
    c.ImDrawList_AddCircleFilled(d, v2(kx, cy), S(2.5), col.bg_float, 0);
    return changed;
}

/// O começo de um texto numa linha só, pro cabeçalho do menu da mensagem.
fn menuSnippet(text: []const u8, buf: []u8) []const u8 {
    const t = std.mem.trim(u8, text, " \t\r\n");
    const max = buf.len - 3;
    var n = @min(t.len, max);
    while (n > 0 and n < t.len and t[n] & 0xC0 == 0x80) n -= 1;
    @memcpy(buf[0..n], t[0..n]);
    for (buf[0..n]) |*ch| if (ch.* == '\n' or ch.* == '\t' or ch.* == '\r') {
        ch.* = ' ';
    };
    if (n == t.len) return buf[0..n];
    @memcpy(buf[n .. n + 3], "…");
    return buf[0 .. n + 3];
}

fn texRef(tex: u32) c.ImTextureRef_c {
    return .{ ._TexData = null, ._TexID = tex };
}

var fmt_buf: [1024]u8 = undefined;
/// Reações do chat (mesma ordem do protocolo): curti, amei, haha, fogo, uau, triste.
const reaction_icons = [proto.reactions][]const u8{ &iconArr(0xF164), &iconArr(0xF004), &iconArr(0xF59B), &iconArr(0xF06D), &iconArr(0xF5C2), &iconArr(0xF5B4) };
const reaction_colors = [proto.reactions]u32{ rgb(0x5865F2), rgb(0xF23F43), rgb(0xF0B232), rgb(0xF57731), rgb(0xF0B232), rgb(0x00A8FC) };
fn reactionName(e: usize) [:0]const u8 {
    return switch (e) {
        0 => tr("Curti"),
        1 => tr("Amei"),
        2 => tr("Haha"),
        3 => tr("Fogo"),
        4 => tr("Uau"),
        else => tr("Triste"),
    };
}

/// Arquivos soltos em cima da janela (callback do GLFW; tratados no quadro).
/// Envio do log pela sala: a conexão atual (com uma referência própria, pro
/// envio numa thread não pegar um cliente já liberado).
var room_log_mutex: sync.Mutex = .{};
var room_log_client: ?*Client = null;

fn setRoomLogClient(cl: ?*Client) void {
    room_log_mutex.lock();
    defer room_log_mutex.unlock();
    if (room_log_client == cl) return;
    if (room_log_client) |old| old.release();
    room_log_client = if (cl) |x| x.retain() else null;
}

fn roomLogSend(data: []const u8, what: debuglog.What) bool {
    room_log_mutex.lock();
    const cl = if (room_log_client) |x| x.retain() else null;
    room_log_mutex.unlock();
    const c2 = cl orelse return false;
    defer c2.release();
    return c2.sendLogFile(data, if (what == .crash) proto.log_what_crash else proto.log_what_log);
}

var drop_paths: [4][1024]u8 = undefined;
var drop_lens: [4]usize = undefined;
var n_drops: usize = 0;

pub fn onDrop(_: ?*c.GLFWwindow, count: c_int, paths: [*c][*c]const u8) callconv(.c) void {
    var i: usize = 0;
    while (i < @as(usize, @intCast(count)) and n_drops < drop_paths.len) : (i += 1) {
        const p = std.mem.span(paths[i]);
        if (p.len >= drop_paths[0].len) continue;
        @memcpy(drop_paths[n_drops][0..p.len], p);
        drop_lens[n_drops] = p.len;
        n_drops += 1;
    }
}

/// "@Nome" (nome inteiro, sem diferenciar maiúscula) no texto?
/// "12,3 MB", "850 KB", "3 bytes".
fn humanSize(n: u64, buf: []u8) []const u8 {
    if (n < 1024) return std.fmt.bufPrint(buf, "{d} B", .{n}) catch "";
    if (n < 1024 * 1024) return std.fmt.bufPrint(buf, "{d} KB", .{n / 1024}) catch "";
    const tenths = n * 10 / (1024 * 1024);
    return std.fmt.bufPrint(buf, "{d},{d} MB", .{ tenths / 10, tenths % 10 }) catch "";
}

/// O texto cabe em `avail`? Senão "começo…fim" (corta no meio, sem partir um caractere).
fn ellipsizeMiddle(font: *c.ImFont, size: f32, text: []const u8, avail: f32, buf: []u8) []const u8 {
    if (textSizeF(font, size, text).x <= avail or text.len + 3 > buf.len) return text;
    var keep = text.len;
    while (keep > 4) {
        keep -= 1;
        var head = keep / 2;
        var tail_start = text.len - (keep - head);
        while (head > 0 and text[head] & 0xC0 == 0x80) head -= 1;
        while (tail_start < text.len and text[tail_start] & 0xC0 == 0x80) tail_start += 1;
        const out = std.fmt.bufPrint(buf, "{s}…{s}", .{ text[0..head], text[tail_start..] }) catch return text;
        if (textSizeF(font, size, out).x <= avail) return out;
    }
    return text;
}

/// Pro fim de um link (depois do "#"): tudo que não é letra/número/-._~ vira %XX.
fn percentEncode(w: *std.Io.Writer, s: []const u8) !void {
    for (s) |ch| {
        if (std.ascii.isAlphanumeric(ch) or std.mem.indexOfScalar(u8, "-._~", ch) != null) try w.writeByte(ch) else try w.print("%{X:0>2}", .{ch});
    }
}

/// Programa/script (o cartão não oferece "Abrir": só a pasta).
/// O que dá pra "Abrir" direto do chat: lista do que é seguro abrir (imagem,
/// vídeo, som, PDF, texto, compactado, documento sem macro). Era o contrário,
/// uma lista do que não abrir, e .url/.chm/.iso/.docm/.settingcontent-ms
/// abriam com um clique. O resto só tem o botão "Pasta".
fn canOpen(name: []const u8) bool {
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse return false;
    const ext = name[dot + 1 ..];
    for ([_][]const u8{ "png", "jpg", "jpeg", "gif", "webp", "bmp", "avif", "heic", "mp4", "mkv", "webm", "mov", "avi", "mp3", "ogg", "opus", "wav", "flac", "m4a", "aac", "pdf", "txt", "md", "log", "csv", "srt", "zip", "7z", "rar", "tar", "gz", "xz", "docx", "xlsx", "pptx", "odt", "ods", "odp" }) |e| {
        if (std.ascii.eqlIgnoreCase(ext, e)) return true;
    }
    return false;
}

fn copyName(dst: []u8, len: *usize, src: []const u8) void {
    var n = @min(src.len, dst.len);
    while (n > 0 and n < src.len and src[n] & 0xC0 == 0x80) n -= 1; // sem cortar um caractere no meio
    @memcpy(dst[0..n], src[0..n]);
    len.* = n;
}

fn mentions(text: []const u8, name: []const u8) bool {
    if (name.len == 0) return false;
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, text, i, '@')) |at| : (i = at + 1) {
        const rest = text[at + 1 ..];
        if (rest.len < name.len or !std.ascii.eqlIgnoreCase(rest[0..name.len], name)) continue;
        if (rest.len == name.len or !std.ascii.isAlphanumeric(rest[name.len])) return true;
    }
    return false;
}

/// Formata no buffer do quadro, com o formato traduzido (ver i18n.zig).
fn fmtZ(comptime f: []const u8, args: anytype) [:0]const u8 {
    return i18n.bufPrintZ(&fmt_buf, f, args) catch "...";
}

/// Nome da fonte de captura pra mostrar (o C escreve em português).
fn sourceName(src: *const c.cap_source, buf: []u8) [:0]const u8 {
    var tmp: [300]u8 = undefined;
    const name = i18n.dynamic(std.mem.sliceTo(&src.name, 0), &tmp);
    // Windows: "Monitor 1 — 1920x1080 (principal)"
    const main_sfx = " (principal)";
    if (i18n.english() and std.mem.endsWith(u8, name, main_sfx))
        return std.fmt.bufPrintZ(buf, "{s} (primary)", .{name[0 .. name.len - main_sfx.len]}) catch "?";
    const min_sfx = " — minimizada";
    if (i18n.english() and std.mem.endsWith(u8, name, min_sfx))
        return std.fmt.bufPrintZ(buf, "{s} — minimized", .{name[0 .. name.len - min_sfx.len]}) catch "?";
    return std.fmt.bufPrintZ(buf, "{s}", .{name}) catch "?";
}

fn avatarColor(id: u32) u32 {
    return avatar_colors[id % avatar_colors.len];
}

/// Primeira letra (UTF-8) do nome, em maiúscula se for ASCII.
fn initial(name: []const u8, out: *[5]u8) []const u8 {
    if (name.len == 0) return "?";
    const n = std.unicode.utf8ByteSequenceLength(name[0]) catch 1;
    const len = @min(n, name.len);
    @memcpy(out[0..len], name[0..len]);
    if (len == 1) out[0] = std.ascii.toUpper(out[0]);
    return out[0..len];
}

fn drawAvatar(d: *c.ImDrawList, center: c.ImVec2_c, radius: f32, id: u32, name: []const u8, live: bool) void {
    drawAvatarSpeaking(d, center, radius, id, name, live, false);
}

/// Avatar com o anel verde de "falando" (como no Discord).
fn drawAvatarSpeaking(d: *c.ImDrawList, center: c.ImVec2_c, radius: f32, id: u32, name: []const u8, live: bool, speaking: bool) void {
    if (speaking) c.ImDrawList_AddCircle(d, center, radius + S(2.5), col.green, 0, S(2.5), 0);
    c.ImDrawList_AddCircleFilled(d, center, radius - S(0.5), avatarColor(id), 0);
    // a borda por um traço antialiasado (a borda do preenchimento sozinha serrilha)
    c.ImDrawList_AddCircle(d, center, radius - S(0.5), avatarColor(id), 0, S(1.2), 0);
    var buf: [5]u8 = undefined;
    const ini = initial(name, &buf);
    const fs = radius * 0.95 / scale;
    const ts = textSizeF(font_semibold, fs, ini);
    drawTextF(d, font_semibold, fs, v2(center.x - ts.x / 2, center.y - ts.y / 2), col.white, ini);
    if (live) {
        // bolinha vermelha de "ao vivo"
        const p = v2(center.x + radius * 0.72, center.y + radius * 0.72);
        c.ImDrawList_AddCircleFilled(d, p, radius * 0.36, col.bg_side, 0);
        c.ImDrawList_AddCircleFilled(d, p, radius * 0.24, col.red, 0);
    }
}

/// Risco vermelho em diagonal sobre um ícone (fone "surdo").
fn slash(d: *c.ImDrawList, top_left: c.ImVec2_c, size: f32) void {
    const a = v2(top_left.x + size * 0.22, top_left.y + size * 0.22);
    const b = v2(top_left.x + size * 0.78, top_left.y + size * 0.78);
    c.ImDrawList_AddLine(d, a, b, col.bg_user, S(4), 0);
    c.ImDrawList_AddLine(d, a, b, col.red, S(2), 0);
}

// ---------------------------------------------------------------------------
// Tela inicial: ajudantes de desenho e animação

const demo_title = "hotkey.zig — telinha"; // o "editor" da vitrine

fn easeOut(x: f32) f32 {
    const k = 1 - x;
    return 1 - k * k * k;
}

/// A mesma cor com o alfa multiplicado por k (0..1).
fn fa(color: u32, k: f32) u32 {
    const a8: f32 = @floatFromInt((color >> 24) & 0xFF);
    const na: u32 = @intFromFloat(std.math.clamp(a8 * k, 0, 255));
    return (color & 0x00FFFFFF) | (na << 24);
}

/// Mistura duas cores (t = 0: a, t = 1: b).
fn mixCol(a: u32, b: u32, t: f32) u32 {
    var out: u32 = 0;
    inline for (0..4) |i| {
        const sh: u5 = @intCast(i * 8);
        const ca: f32 = @floatFromInt((a >> sh) & 0xFF);
        const cb: f32 = @floatFromInt((b >> sh) & 0xFF);
        const v: u32 = @intFromFloat(std.math.clamp(ca + (cb - ca) * t, 0, 255));
        out |= v << sh;
    }
    return out;
}

/// Número "aleatório" fixo de 0 a 1 pra cada n (o código de mentira da vitrine).
fn hash01(n: u32) f32 {
    var x = n *% 0x9E3779B1;
    x ^= x >> 15;
    x *%= 0x85EBCA77;
    x ^= x >> 13;
    return @as(f32, @floatFromInt(x & 0xFFFF)) / 65535.0;
}

/// A seta do mouse com a ponta em `at`, `k` pixels por unidade (1 ≈ 21 px de
/// altura); `dark` = preta com borda branca. Pintada uma vez por tamanho (ver
/// arrow.zig) e posta em pixel inteiro, como um cursor de verdade.
const ArrowTex = struct { tex: u32 = 0, k: f32 = 0, size: arrow.Size = undefined };
var arrow_texs = [2]ArrowTex{ .{}, .{} };
fn arrowShape(d: *c.ImDrawList, at: c.ImVec2_c, k_in: f32, dark: bool, tint: u32) void {
    const k = @round(k_in * 16) / 16; // vídeo mudando de tamanho não repinta a cada quadro
    const t = &arrow_texs[@intFromBool(dark)];
    if (t.tex == 0 or t.k != k) {
        var buf: [arrow.max_side * arrow.max_side * 4]u8 = undefined;
        t.size = arrow.paint(&buf, k, dark);
        t.k = k;
        gl.upload(&t.tex, buf[0 .. t.size.w * t.size.h * 4], t.size.w, t.size.h, gl.RGBA);
    }
    const tip: f32 = @floatFromInt(t.size.tip);
    const x = @round(at.x) - tip;
    const y = @round(at.y) - tip;
    const w: f32 = @floatFromInt(t.size.w);
    const h: f32 = @floatFromInt(t.size.h);
    c.ImDrawList_AddImage(d, texRef(t.tex), v2(x, y), v2(x + w, y + h), v2(0, 0), v2(1, 1), tint);
}

/// Brilho redondo e suave: um leque de triângulos com a cor no meio sumindo
/// até a borda (degradê de verdade, sem os degraus de círculos empilhados).
fn glow(d: *c.ImDrawList, center: c.ImVec2_c, radius: f32, color: u32, strength: u8) void {
    const seg = 48;
    const uv = c.igGetFontTexUvWhitePixel();
    const inner = withAlpha(color, strength);
    const outer = withAlpha(color, 0);
    c.ImDrawList_PrimReserve(d, seg * 3, seg + 1);
    const base = d._VtxCurrentIdx;
    c.ImDrawList_PrimWriteVtx(d, center, uv, inner);
    for (0..seg) |i| {
        const ang = @as(f32, @floatFromInt(i)) / seg * std.math.tau;
        c.ImDrawList_PrimWriteVtx(d, v2(center.x + @cos(ang) * radius, center.y + @sin(ang) * radius), uv, outer);
    }
    for (0..seg) |i| {
        c.ImDrawList_PrimWriteIdx(d, @intCast(base));
        c.ImDrawList_PrimWriteIdx(d, @intCast(base + 1 + i));
        c.ImDrawList_PrimWriteIdx(d, @intCast(base + 1 + (i + 1) % seg));
    }
}

/// Campo de texto com ícone na esquerda e borda na cor do destaque quando em foco.
fn iconField(d: *c.ImDrawList, id: [:0]const u8, glyph: []const u8, comptime hint: [:0]const u8, buf: []u8, width: f32, password: bool, accent: u32, k: f32) bool {
    c.igSetNextItemWidth(width);
    c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(36), S(11)));
    c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(10) * col.round);
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBgHovered, col.input);
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBgActive, col.input);
    var flags: c.ImGuiInputTextFlags = c.ImGuiInputTextFlags_EnterReturnsTrue;
    if (password) flags |= c.ImGuiInputTextFlags_Password;
    const r = c.igInputTextWithHint(id.ptr, tr(hint).ptr, buf.ptr, buf.len, flags, null, null);
    c.igPopStyleColor(3);
    c.igPopStyleVar(2);
    const mn = c.igGetItemRectMin();
    const mx = c.igGetItemRectMax();
    const active = c.igIsItemActive();
    const hovered = c.igIsItemHovered(0);
    if (active) {
        c.ImDrawList_AddRect(d, v2(mn.x - S(2), mn.y - S(2)), v2(mx.x + S(2), mx.y + S(2)), fa(withAlpha(accent, 60), k), S(12) * col.round, S(3), 0);
        c.ImDrawList_AddRect(d, mn, mx, fa(accent, k), S(10) * col.round, S(1.2), 0);
    } else if (hovered) {
        c.ImDrawList_AddRect(d, mn, mx, fa(withAlpha(col.text, 40), k), S(10) * col.round, S(1), 0);
    }
    const gs = textSizeF(font_regular, 13, glyph);
    drawTextF(d, font_regular, 13, v2(mn.x + S(13), mn.y + (mx.y - mn.y - gs.y) / 2), fa(if (active) accent else col.muted, k), glyph);
    return r;
}

/// Botão grande da tela inicial, com a setinha que anda quando o mouse passa.
fn goButton(d: *c.ImDrawList, label: [:0]const u8, width: f32, color: u32, hover: u32, active: u32, k: f32) bool {
    const h = S(46);
    c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(12) * col.round);
    const r = primaryButton(label, v2(width, h), color, hover, active);
    c.igPopStyleVar(1);
    const mn = c.igGetItemRectMin();
    const hovered = c.igIsItemHovered(0);
    const text = label[0 .. std.mem.indexOf(u8, label, "##") orelse label.len];
    const tw = textSizeF(font_semibold, 15, text).x;
    const shift: f32 = if (hovered) S(5) else 0;
    const as = textSizeF(font_regular, 13, ic.arrow_right);
    drawTextF(d, font_regular, 13, v2(mn.x + (width + tw) / 2 + S(10) + shift, mn.y + (h - as.y) / 2), fa(theme.textOn(color), k), ic.arrow_right);
    return r;
}

/// Cor 0xRRGGBB que só se sabe em tempo de execução (theme.rgb é de compilação).
fn rgbRuntime(hex: u24) u32 {
    const r: u32 = (hex >> 16) & 0xFF;
    const g: u32 = (hex >> 8) & 0xFF;
    const b: u32 = hex & 0xFF;
    return 0xFF000000 | (b << 16) | (g << 8) | r;
}

fn liveBadgeWidth() f32 {
    return textSizeF(font_bold, 10, tr("AO VIVO")).x + S(10);
}

fn liveBadge(d: *c.ImDrawList, pos: c.ImVec2_c) f32 {
    const t = tr("AO VIVO");
    const ts = textSizeF(font_bold, 10, t);
    const pad = S(5);
    rectFill(d, pos.x, pos.y, pos.x + ts.x + pad * 2, pos.y + ts.y + S(2), col.red, S(3));
    drawTextF(d, font_bold, 10, v2(pos.x + pad, pos.y + S(1)), col.white, t);
    return ts.x + pad * 2;
}

/// Etiqueta "BOT" do lado do nome (como no Discord). Devolve a largura.
fn botBadge(d: *c.ImDrawList, pos: c.ImVec2_c) f32 {
    const t = "BOT";
    const ts = textSizeF(font_bold, 9.5, t);
    const pad = S(4);
    rectFill(d, pos.x, pos.y, pos.x + ts.x + pad * 2, pos.y + ts.y + S(2), col.blurple, S(3));
    drawTextF(d, font_bold, 9.5, v2(pos.x + pad, pos.y + S(1)), theme.textOn(col.blurple), t);
    return ts.x + pad * 2;
}

// ---------------------------------------------------------------------------
// Widgets

/// O texto que aparece de um rótulo do ImGui ("Texto##id" / "Texto###id").
fn visibleLabel(label: []const u8) []const u8 {
    return label[0 .. std.mem.indexOf(u8, label, "##") orelse label.len];
}

/// Transparência do desabilitado (igBeginDisabled) aplicada numa cor.
fn styled(color: u32) u32 {
    return fa(color, c.igGetStyle().*.Alpha);
}

/// Botão cheio: degradê da cor (no destaque, até a segunda cor do tema), luz
/// na borda de cima e brilho neon que acende devagar com o mouse em cima.
fn primaryButton(label: [:0]const u8, size: c.ImVec2_c, color: u32, hover: u32, active: u32) bool {
    const pos = c.igGetCursorScreenPos();
    const text = visibleLabel(label);
    const fs: f32 = 15;
    const ts = textSizeF(font_semibold, fs, text);
    const w = if (size.x > 0) size.x else if (size.x < 0) @max(S(20), c.igGetContentRegionAvail().x + size.x) else ts.x + S(28);
    const h = if (size.y > 0) size.y else ts.y + S(14);
    const clicked = c.igInvisibleButton(label.ptr, v2(w, h), 0);
    const hov = c.igIsItemHovered(0);
    const held = c.igIsItemActive() and hov;
    const k = fx.smooth(c.igGetItemID(), if (hov) 1 else 0, 14);
    const d = drawList();
    const r = @min(c.igGetStyle().*.FrameRounding, h / 2);
    const accent = color == col.blurple;
    const fill = if (held) active else mixCol(color, hover, k);
    if (col.glow > 0.01 and (accent or color == col.green or color == col.red))
        fx.glow(d, pos.x, pos.y, pos.x + w, pos.y + h, r, S(9), styled(color), 0.18 + 0.32 * k * col.glow);
    const top = if (accent) mixCol(fill, col.accent2, 0.30) else mixCol(fill, col.white, 0.06);
    fx.gradRect(d, pos.x, pos.y, pos.x + w, pos.y + h, styled(top), styled(fill), r, if (accent) .diagonal else .vertical);
    // luz fina na borda de cima (acabamento de botão de verdade)
    c.ImDrawList_AddRect(d, pos, v2(pos.x + w, pos.y + h), styled(withAlpha(col.white, @intFromFloat(18 + 22 * k))), r, S(1), 0);
    const off: f32 = if (held) S(1) else 0;
    drawTextF(d, font_semibold, fs, v2(pos.x + (w - ts.x) / 2, pos.y + (h - ts.y) / 2 + off), styled(theme.textOn(color)), text);
    return clicked;
}

fn secondaryButton(label: [:0]const u8, size: c.ImVec2_c) bool {
    return primaryButton(label, size, col.button, col.button_hover, col.button_active);
}

/// Botão de ícone redondinho (barra do usuário, topo das transmissões).
/// Título de seção dos painéis, no jeito de terminal: um ">" na cor de
/// destaque antes (na fonte de títulos do tema). Devolve a largura.
fn termHeader(d: *c.ImDrawList, pos: c.ImVec2_c, text: []const u8) f32 {
    // tema sem o jeito de terminal: só o título, pequeno e espaçado
    if (!col.terminal) {
        drawTextF(d, font_bold, 11, v2(pos.x, pos.y), col.faint, text);
        return textSizeF(font_bold, 11, text).x;
    }
    const ps = textSizeF(font_heading, 11, ">");
    drawTextF(d, font_heading, 11, pos, col.blurple, ">");
    drawTextF(d, font_heading, 11, v2(pos.x + ps.x + S(6), pos.y), col.muted, text);
    return ps.x + S(6) + textSizeF(font_heading, 11, text).x;
}

/// Botão com ícone e texto, contornado na cor de destaque: a ação que quem
/// chega precisa achar sem procurar (o "Convidar" da barra de cima).
fn pillButton(id: [:0]const u8, glyph: []const u8, text: []const u8, w: f32, h: f32, tooltip: [:0]const u8) bool {
    const pos = c.igGetCursorScreenPos();
    const clicked = c.igInvisibleButton(id.ptr, v2(w, h), 0);
    const hovered = c.igIsItemHovered(0);
    const d = drawList();
    rectFill(d, pos.x, pos.y, pos.x + w, pos.y + h, withAlpha(col.blurple, if (hovered) 70 else 30), S(8));
    c.ImDrawList_AddRect(d, pos, v2(pos.x + w, pos.y + h), withAlpha(col.blurple, if (hovered) 240 else 150), S(8) * col.round, S(1), 0);
    const gs = textSizeF(font_regular, 14, glyph);
    drawTextF(d, font_regular, 14, v2(pos.x + S(11), pos.y + (h - gs.y) / 2), col.header, glyph);
    const ts = textSizeF(font_semibold, 13, text);
    drawTextF(d, font_semibold, 13, v2(pos.x + S(19) + gs.x, pos.y + (h - ts.y) / 2), col.header, text);
    if (hovered and tooltip.len > 0) tooltipText(tooltip);
    return clicked;
}

pub fn pillWidth(glyph: []const u8, text: []const u8) f32 {
    return textSizeF(font_regular, 14, glyph).x + textSizeF(font_semibold, 13, text).x + S(30);
}

/// Cantos de visor (colchetes) em volta de uma transmissão: a moldura da
/// telinha. Só linhas paradas: nada a mais pra redesenhar.
fn viewfinder(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32, color: u32) void {
    if (!col.terminal) return; // é do jeito de terminal (pwnd e afins)
    const l = @min(S(16), @min(x1 - x0, y1 - y0) / 4);
    const t = S(2);
    const o = S(4); // um pouco pra fora do vídeo
    const ax = x0 - o;
    const ay = y0 - o;
    const bx = x1 + o;
    const by = y1 + o;
    rectFill(d, ax, ay, ax + l, ay + t, color, 0);
    rectFill(d, ax, ay, ax + t, ay + l, color, 0);
    rectFill(d, bx - l, ay, bx, ay + t, color, 0);
    rectFill(d, bx - t, ay, bx, ay + l, color, 0);
    rectFill(d, ax, by - t, ax + l, by, color, 0);
    rectFill(d, ax, by - l, ax + t, by, color, 0);
    rectFill(d, bx - l, by - t, bx, by, color, 0);
    rectFill(d, bx - t, by - l, bx, by, color, 0);
}

/// Botão só de ícone: o fundo acende devagar com o mouse e o ícone ganha a
/// cor de título; o tooltip diz o que faz.
fn iconButton(id: [:0]const u8, glyph: []const u8, size: f32, color: u32, hover_bg: u32, tooltip: [:0]const u8) bool {
    const pos = c.igGetCursorScreenPos();
    const clicked = c.igInvisibleButton(id.ptr, v2(size, size), 0);
    const hovered = c.igIsItemHovered(0);
    const k = fx.smooth(c.igGetItemID(), if (hovered) 1 else 0, 16);
    const d = drawList();
    const r = @min(S(9) * col.round, size / 2);
    if (k > 0.01) {
        rectFill(d, pos.x, pos.y, pos.x + size, pos.y + size, fa(hover_bg, k), r);
        c.ImDrawList_AddRect(d, pos, v2(pos.x + size, pos.y + size), fa(col.border, k), r, S(1), 0);
    }
    const ts = textSizeF(font_regular, 17, glyph);
    const ic_col = if (color == col.muted) mixCol(col.muted, col.header, k) else color;
    drawTextF(d, font_regular, 17, v2(pos.x + (size - ts.x) / 2, pos.y + (size - ts.y) / 2), styled(ic_col), glyph);
    if (hovered and tooltip.len > 0) tooltipText(tooltip);
    return clicked;
}

/// Botão da barra de controles: o ícone e, embaixo, o nome dele (quem chega
/// não precisa adivinhar o que cada ícone faz). `label` vazio: só o ícone.
fn dockButton(id: [:0]const u8, glyph: []const u8, label: []const u8, w: f32, h: f32, color: u32, hover_bg: u32, tooltip: [:0]const u8, slashed: bool, active: bool) bool {
    if (label.len == 0) {
        const p0 = c.igGetCursorScreenPos();
        if (active) rectFill(drawList(), p0.x, p0.y, p0.x + w, p0.y + w, withAlpha(col.blurple, 40), @min(S(9) * col.round, w / 2));
        const hit = iconButton(id, glyph, w, color, hover_bg, tooltip);
        if (slashed) slash(drawList(), p0, w);
        return hit;
    }
    const pos = c.igGetCursorScreenPos();
    const clicked = c.igInvisibleButton(id.ptr, v2(w, h), 0);
    const hovered = c.igIsItemHovered(0);
    const k = fx.smooth(c.igGetItemID(), if (hovered) 1 else 0, 16);
    // aceso (o painel dele aberto): o fundo na cor de destaque, que acende devagar
    const ak = fx.smooth(fx.idMix(c.igGetItemID(), 0xac7), if (active) 1 else 0, 14);
    const d = drawList();
    const r = @min(S(11) * col.round, h / 2);
    if (ak > 0.01) rectFill(d, pos.x, pos.y, pos.x + w, pos.y + h, fa(withAlpha(col.blurple, 44), ak), r);
    if (k > 0.01) {
        rectFill(d, pos.x, pos.y, pos.x + w, pos.y + h, fa(hover_bg, k), r);
        c.ImDrawList_AddRect(d, pos, v2(pos.x + w, pos.y + h), fa(col.border, k), r, S(1), 0);
    }
    const ic_col = if (color == col.text) mixCol(col.text, col.header, k) else color;
    const ts = textSizeF(font_regular, 17, glyph);
    const gy = pos.y + S(9);
    drawTextF(d, font_regular, 17, v2(pos.x + (w - ts.x) / 2, gy), styled(ic_col), glyph);
    if (slashed) slash(d, v2(pos.x + (w - S(28)) / 2, gy - S(5)), S(28));
    const ls = textSizeF(font_semibold, 10.5, label);
    drawTextF(d, font_semibold, 10.5, v2(pos.x + (w - ls.x) / 2, pos.y + h - ls.y - S(7)), if (color == col.red or color == col.green) color else mixCol(col.muted, col.header, k), label);
    if (hovered and tooltip.len > 0) tooltipText(tooltip);
    return clicked;
}

/// O numerozinho no canto de um botão da barra (mensagens novas, gente ao vivo).
fn dockBadge(d: *c.ImDrawList, x: f32, y: f32, text: []const u8, color: u32) void {
    const ts = textSizeF(font_bold, 10, text);
    const bw = @max(S(17), ts.x + S(9));
    rectFill(d, x - S(2), y - S(2), x + bw + S(2), y + S(19), col.bg_user, S(10));
    rectFill(d, x, y, x + bw, y + S(17), color, S(9));
    drawTextF(d, font_bold, 10, v2(x + (bw - ts.x) / 2, y + (S(17) - ts.y) / 2), theme.textOn(color), text);
}

/// Retângulo tracejado (o lugar onde algo vai aparecer).
fn dashedRect(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32, color: u32, r: f32) void {
    _ = r;
    const dash = S(6);
    const gap = S(4);
    const t = S(1);
    var x = x0;
    while (x < x1) : (x += dash + gap) {
        const e = @min(x + dash, x1);
        rectFill(d, x, y0, e, y0 + t, color, 0);
        rectFill(d, x, y1 - t, e, y1, color, 0);
    }
    var y = y0;
    while (y < y1) : (y += dash + gap) {
        const e = @min(y + dash, y1);
        rectFill(d, x0, y, x0 + t, e, color, 0);
        rectFill(d, x1 - t, y, x1, e, color, 0);
    }
}

/// Fundinho de "vidro" dos botões e etiquetas por cima do vídeo: translúcido,
/// com uma luz em cima e a borda clara; ligado (`on`), no degradê do destaque.
fn glassChip(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32, on: bool) void {
    const r = @min(S(8) * @max(col.round, 0.5), (y1 - y0) / 2);
    if (on) {
        if (col.glow > 0.01) fx.glow(d, x0, y0, x1, y1, r, S(6), col.blurple, 0.35 * col.glow);
        fx.gradRect(d, x0, y0, x1, y1, mixCol(col.blurple, col.accent2, 0.35), col.blurple, r, .diagonal);
    } else {
        rectFill(d, x0, y0, x1, y1, rgba(0x08080E, 172), r);
        fx.gradRect(d, x0, y0, x1, y0 + (y1 - y0) * 0.5, withAlpha(col.white, 16), withAlpha(col.white, 0), r, .vertical);
    }
    c.ImDrawList_AddRect(d, v2(x0, y0), v2(x1, y1), withAlpha(col.white, if (on) 60 else 28), r, S(1), 0);
}

/// O desenho parado do fundo do tema (grade, pontos ou linhas), na área dada.
/// Linhas e pontos simples: nada anima, nada a mais pra redesenhar.
fn drawPattern(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32) void {
    if (col.pattern == .none or (col.pattern_color >> 24) == 0) return;
    const step = @max(S(8), S(col.pattern_size));
    const pc = col.pattern_color;
    switch (col.pattern) {
        .grid => {
            var x = x0 - @mod(x0, step);
            while (x < x1) : (x += step) rectFill(d, x, y0, x + S(1), y1, pc, 0);
            var y = y0 - @mod(y0, step);
            while (y < y1) : (y += step) rectFill(d, x0, y, x1, y + S(1), pc, 0);
        },
        .dots => {
            var y = y0 - @mod(y0, step) + step / 2;
            // pontos demais numa tela enorme: o passo cresce
            const cols_n = (x1 - x0) / step;
            const rows_n = (y1 - y0) / step;
            const k: f32 = if (cols_n * rows_n > 9000) 2 else 1;
            while (y < y1) : (y += step * k) {
                var x = x0 - @mod(x0, step) + step / 2;
                while (x < x1) : (x += step * k) rectFill(d, x - S(1), y - S(1), x + S(1), y + S(1), pc, 0);
            }
        },
        .scanlines => {
            var y = y0;
            const s3 = @max(S(3), 2);
            while (y < y1) : (y += s3) rectFill(d, x0, y, x1, y + S(1), pc, 0);
        },
        .none => {},
    }
}

/// "12:34" ou "1:02:03" desde `t0` (hora do ImGui).
fn liveClock(t0: f64, buf: []u8) []const u8 {
    // em minutos: muda uma vez por minuto (com segundos, quem transmite a tela
    // inteira com o telinha à vista mandava um quadro por segundo de tela parada)
    const mins: u64 = @intFromFloat(@max(0, c.igGetTime() - t0) / 60);
    if (mins == 0) return "";
    if (mins >= 60) return std.fmt.bufPrint(buf, "{d} h {d:0>2}", .{ mins / 60, mins % 60 }) catch "";
    return std.fmt.bufPrint(buf, "{d} min", .{mins}) catch "";
}

/// Botão redondo de parar (quadradinho branco num círculo vermelho, com
/// brilho): parar de transmitir sem abrir nada.
fn stopButton(id: [:0]const u8, size: f32, tooltip: [:0]const u8) bool {
    const pos = c.igGetCursorScreenPos();
    const clicked = c.igInvisibleButton(id.ptr, v2(size, size), 0);
    const hov = c.igIsItemHovered(0);
    const k = fx.smooth(c.igGetItemID(), if (hov) 1 else 0, 16);
    const d = drawList();
    const ctr = v2(pos.x + size / 2, pos.y + size / 2);
    const rad = size / 2 - S(2);
    if (col.glow > 0.01) fx.glow(d, ctr.x - rad, ctr.y - rad, ctr.x + rad, ctr.y + rad, rad, S(8), col.red, (0.25 + 0.45 * k) * col.glow);
    c.ImDrawList_AddCircleFilled(d, ctr, rad, mixCol(withAlpha(col.red, 46), col.red, 0.35 + 0.65 * k), 0);
    c.ImDrawList_AddCircle(d, ctr, rad, col.red, 0, S(1.5), 0);
    const q = S(6);
    rectFill(d, ctr.x - q, ctr.y - q, ctr.x + q, ctr.y + q, mixCol(col.red, col.white, 0.3 + 0.7 * k), S(2));
    if (hov and tooltip.len > 0) tooltipText(tooltip);
    return clicked;
}

/// Interruptor (no lugar da caixinha de marcar): a bolinha desliza, o trilho
/// acende na cor do destaque. O rótulo quebra linha na largura que sobra.
/// Mesmo jeito de usar do igCheckbox (e o mesmo id, que os testes procuram).
fn toggle(label: [:0]const u8, v: *bool) bool {
    const pos = c.igGetCursorScreenPos();
    const avail = c.igGetContentRegionAvail().x;
    const tw = S(36);
    const th = S(20);
    const gap = S(10);
    const text = visibleLabel(label);
    const fs: f32 = 14;
    const wrap = @max(S(60), avail - tw - gap);
    pushFont(font_regular, fs);
    const ts = c.igCalcTextSize(text.ptr, text.ptr + text.len, false, wrap);
    popFont();
    const h = @max(th, ts.y) + S(4);
    const clicked = c.igInvisibleButton(label.ptr, v2(@min(avail, tw + gap + ts.x + S(4)), h), 0);
    if (clicked) v.* = !v.*;
    const hov = c.igIsItemHovered(0);
    const k = fx.smooth(c.igGetItemID(), if (v.*) 1 else 0, 18);
    const hk = fx.smooth(fx.idMix(c.igGetItemID(), 7), if (hov) 1 else 0, 16);
    const d = drawList();
    const ty = pos.y + (h - th) / 2;
    const track_off = mixCol(col.input, col.button, 0.6 + 0.4 * hk);
    const track = mixCol(track_off, col.blurple, k);
    if (k > 0.5 and col.glow > 0.01) fx.glow(d, pos.x, ty, pos.x + tw, ty + th, th / 2, S(6), col.blurple, 0.25 * col.glow * k);
    rectFill(d, pos.x, ty, pos.x + tw, ty + th, styled(track), th / 2);
    c.ImDrawList_AddRect(d, v2(pos.x, ty), v2(pos.x + tw, ty + th), styled(mixCol(col.border, withAlpha(col.blurple, 0), k)), th / 2, col.border_w, 0);
    const kr = th / 2 - S(3);
    const kx = pos.x + th / 2 + (tw - th) * k;
    c.ImDrawList_AddCircleFilled(d, v2(kx, ty + th / 2), kr, styled(mixCol(col.muted, theme.textOn(col.blurple), k)), 0);
    drawTextWrapF(d, font_regular, fs, v2(pos.x + tw + gap, pos.y + (h - ts.y) / 2), styled(if (hov) col.header else col.text), text, wrap);
    return clicked;
}

fn tooltipText(s: [:0]const u8) void {
    c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(10), S(6)));
    c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_float);
    c.igPushStyleColor_U32(c.ImGuiCol_Text, col.text);
    if (c.igBeginTooltip()) {
        c.igTextUnformatted(s.ptr, null);
        c.igEndTooltip();
    }
    c.igPopStyleColor(2);
    c.igPopStyleVar(1);
}

fn fieldLabel(comptime s: [:0]const u8) void {
    pushFont(font_bold, 11.5);
    textColored(col.muted, tr(s));
    popFont();
}

fn textField(id: [:0]const u8, comptime hint: [:0]const u8, buf: []u8, width: f32, password: bool) bool {
    c.igSetNextItemWidth(width);
    c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(12), S(10)));
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBgHovered, col.input);
    c.igPushStyleColor_U32(c.ImGuiCol_FrameBgActive, col.input);
    var flags: c.ImGuiInputTextFlags = c.ImGuiInputTextFlags_EnterReturnsTrue;
    if (password) flags |= c.ImGuiInputTextFlags_Password;
    const r = c.igInputTextWithHint(id.ptr, tr(hint).ptr, buf.ptr, buf.len, flags, null, null);
    c.igPopStyleColor(3);
    c.igPopStyleVar(1);
    focusRing();
    return r;
}

/// Contorno do campo que acabou de ser desenhado: acende na cor do destaque
/// com o foco (com um halo), fica sutil com o mouse em cima.
fn focusRing() void {
    const mn = c.igGetItemRectMin();
    const mx = c.igGetItemRectMax();
    const active = c.igIsItemActive();
    const hovered = c.igIsItemHovered(0);
    const k = fx.smooth(c.igGetItemID(), if (active) 1 else if (hovered) 0.4 else 0, 16);
    const d = drawList();
    const r = c.igGetStyle().*.FrameRounding;
    c.ImDrawList_AddRect(d, mn, mx, styled(col.border), r, col.border_w, 0);
    if (k > 0.01) {
        if (active) c.ImDrawList_AddRect(d, v2(mn.x - S(2), mn.y - S(2)), v2(mx.x + S(2), mx.y + S(2)), fa(withAlpha(col.blurple, 70), k), r + S(2), S(3), 0);
        c.ImDrawList_AddRect(d, mn, mx, fa(col.blurple, k), r, S(1.3), 0);
    }
}

/// Botões lado a lado, tipo "segmented control": um trilho com a pílula da
/// escolha deslizando até o botão clicado. Retorna se mudou. O ID de cada
/// botão é a posição dele (não muda com o idioma).
fn segmented(id: [:0]const u8, comptime options: []const [:0]const u8, current: *i32, width: f32) bool {
    c.igPushID_Str(id.ptr);
    defer c.igPopID();
    const n: f32 = @floatFromInt(options.len);
    const h = S(36);
    const pad = S(3);
    const pos = c.igGetCursorScreenPos();
    const d = drawList();
    const r = @min(S(9) * col.round, h / 2);
    rectFill(d, pos.x, pos.y, pos.x + width, pos.y + h, styled(col.input), r);
    c.ImDrawList_AddRect(d, pos, v2(pos.x + width, pos.y + h), styled(col.border), r, col.border_w, 0);
    const w = (width - pad * 2) / n;
    // a pílula anda até a escolha (uma animação só, pelo id do controle)
    const sel_f: f32 = @floatFromInt(std.math.clamp(current.*, 0, @as(i32, @intCast(options.len - 1))));
    const at = fx.smooth(c.igGetID_Str("##pill"), sel_f, 16);
    const px = pos.x + pad + at * w;
    if (col.glow > 0.01) fx.glow(d, px, pos.y + pad, px + w, pos.y + h - pad, r - pad, S(6), col.blurple, 0.22 * col.glow);
    fx.gradRect(d, px, pos.y + pad, px + w, pos.y + h - pad, styled(mixCol(col.blurple, col.accent2, 0.25)), styled(col.blurple), @max(0, r - pad), .diagonal);
    var changed = false;
    inline for (options, 0..) |opt, i| {
        const fi: f32 = @floatFromInt(i);
        c.igSetCursorScreenPos(v2(pos.x + pad + fi * w, pos.y + pad));
        c.igPushID_Int(@intCast(i));
        var lb: [96]u8 = undefined;
        const label = std.fmt.bufPrintZ(&lb, "{s}###seg", .{tr(opt)}) catch "###seg";
        if (c.igInvisibleButton(label.ptr, v2(w, h - pad * 2), 0) and current.* != @as(i32, @intCast(i))) {
            current.* = @intCast(i);
            changed = true;
        }
        const hov = c.igIsItemHovered(0);
        c.igPopID();
        const text = visibleLabel(label);
        const ts = textSizeF(font_semibold, 14, text);
        // a cor do texto acompanha a pílula (perto dela: o texto do destaque)
        const near = std.math.clamp(1 - @abs(at - fi), 0, 1);
        const tc = mixCol(if (hov) col.header else col.muted, theme.textOn(col.blurple), near);
        drawTextF(d, font_semibold, 14, v2(pos.x + pad + fi * w + (w - ts.x) / 2, pos.y + (h - ts.y) / 2), styled(tc), text);
    }
    c.igSetCursorScreenPos(v2(pos.x, pos.y + h));
    c.igDummy(v2(width, 0));
    return changed;
}

// ---------------------------------------------------------------------------
// Estado do app

const SettingsPage = enum { geral, aparencia, voz, atalhos, camera, desempenho, depuracao, sobre };

/// O que um pedido de canal quer: o chat, a call (voz e transmissões) ou os dois.
const ChanAsk = enum { chat, call, both };

const Toast = struct { text: [256]u8, len: usize, until: f64, err: bool, stream: u32 = 0 }; // stream: clicar assiste

/// Reconexão automática depois de uma queda (internet oscilou, túnel caiu...).
const Reconnect = struct {
    attempt: u32 = 0, // 0 = não está reconectando
    waiting: bool = false, // esperando a hora da próxima tentativa
    at: f64 = 0,
    // o que restaurar quando voltar (por nome: depois de o servidor reiniciar os ids mudam)
    share: bool = false,
    camera: bool = false,
    watch: [16][48]u8 = undefined,
    watch_len: [16]usize = undefined,
    watch_kind: [16]u8 = undefined, // tela ou câmera
    n_watch: usize = 0,
};
// 1, 2, 4, 8, 10 s e depois a cada 15 s: ~10 min (roteador reiniciando, troca
// de rede, servidor atualizando levam 1-2 min; 6 tentativas em 35 s desistiam)
const max_reconnect = 40;

const ChatH = struct { h: f32, header: bool, width: f32 };
const gpa_ui = std.heap.c_allocator;

const ImgTex = struct {
    id: u32 = 0, // mensagem (0 = livre)
    tex: u32 = 0, // 0 = ainda decodificando (job) ou falhou
    w: u16 = 0,
    h: u16 = 0,
    failed: bool = false,
    used: u64 = 0, // último quadro em que apareceu
    job: ?*ImgJob = null,
};

/// Decodifica a imagem do chat e faz a miniatura numa thread (o primeiro
/// aparecimento de uma imagem não engasga a interface).
const ImgJob = struct {
    refs: std.atomic.Value(u8) = .init(2), // a thread + o cache
    done: std.atomic.Value(bool) = .init(false),
    data: []u8, // o H.264 da imagem (cópia)
    w: u16,
    h: u16,
    px: []u8 = &.{}, // miniatura RGBA (vazio = falhou)
    tw: u32 = 0,
    th: u32 = 0,

    fn run(j: *ImgJob) void {
        defer {
            j.done.store(true, .release);
            wakeUi();
            j.release();
        }
        const full = chatimg.decode(j.data, j.w, j.h) catch return;
        // no chat vai uma miniatura (até 480 px de largura): a imagem inteira
        // só pra quem abrir em tela cheia (1600 px em RGBA = 10 MB de textura)
        const tw: usize = @min(j.w, 480);
        if (tw == j.w) {
            j.px = full;
            j.tw = j.w;
            j.th = j.h;
            return;
        }
        defer std.heap.c_allocator.free(full);
        const th: usize = @max(1, @as(usize, j.h) * tw / j.w);
        const small = std.heap.c_allocator.alloc(u8, tw * th * 4) catch return;
        chatimg.resample(full, j.w, j.h, small, tw, th);
        j.px = small;
        j.tw = @intCast(tw);
        j.th = @intCast(th);
    }

    fn release(j: *ImgJob) void {
        if (j.refs.fetchSub(1, .acq_rel) != 1) return;
        std.heap.c_allocator.free(j.data);
        if (j.px.len > 0) std.heap.c_allocator.free(j.px);
        std.heap.c_allocator.destroy(j);
    }
};

/// Onde estão as partes da sala que o tour mostra (anotado a cada quadro).
const TourRects = struct {
    side: ?[4]f32 = null,
    share: ?[4]f32 = null,
    chat: ?[4]f32 = null,
    tabs: ?[4]f32 = null,
    invite: ?[4]f32 = null,
};

pub const App = struct {
    window: *c.GLFWwindow,
    cfg: config.Config,

    screen: enum { home, room } = .home,
    home_tab: i32 = 0, // 0 entrar, 1 criar
    home_error: [256]u8 = undefined,
    home_error_len: usize = 0,
    port_buf: [8]u8 = undefined,
    home_card_h: f32 = 460,
    recent: [recent.max]recent.Room = undefined, // salas recentes (lidas ao abrir a tela inicial)
    n_recent: usize = 0,
    recent_loaded: bool = false,
    conn_addrs: [256]u8 = undefined, // os endereços da última conexão (identidade já vista)
    conn_addrs_len: usize = 0,
    trust_fp: [crypto.fp_len]u8 = undefined, // identidade nova que o usuário pode aceitar (botão)
    trust_fp_len: usize = 0,
    home_tab_anim: f32 = 0, // o destaque da aba, deslizando até home_tab
    home_switch_at: f64 = -10, // quando trocou de aba (o conteúdo entra deslizando)
    home_enter_at: f64 = -10, // quando a tela inicial apareceu (entrada animada)
    home_last_frame: u64 = 0,
    home_anim_t: f32 = 0, // relógio da animação da tela inicial (para quando ela para)
    // convite colado sozinho (área de transferência)
    pasted: [2048]u8 = undefined, // o link https de um convite com vários caminhos passa de 512
    pasted_len: usize = 0,
    paste_hint_until: f64 = 0,
    was_focused: bool = false,
    home_seen: bool = false, // já olhou a área de transferência ao abrir a tela inicial

    client: ?*Client = null,
    server: ?*Server = null,
    tunnel: ?*Tunnel = null, // link público da sala que eu hospedo
    upnp: ?*upnp.Mapper = null, // porta aberta no roteador (conexão direta)
    own_tunnel_open: bool = false, // card: "prefere seu próprio túnel?" aberto
    tips_card_h: f32 = 0, // cartões lado a lado do mesmo tamanho (o mais alto do quadro anterior)
    tips_body_h: [2]f32 = .{ 0, 0 },
    empty_h: f32 = 0, // altura do bloco da sala vazia (pra centralizar)
    own_scroll: bool = false,
    // canais
    new_chan_open: bool = false, // campo "criar/entrar num canal" aberto no painel
    focus_new_chan: bool = false,
    new_chan_buf: [32]u8 = [_]u8{0} ** 32,
    chan_gen_seen: u32 = 0, // última troca de call já tratada (client.channel_gen)
    // o último canal/call pedido (se voltar "tem senha", pergunta e pede de novo)
    chan_req: [proto.channel_name_max]u8 = undefined,
    chan_req_len: usize = 0,
    chan_req_how: ChanAsk = .both,
    later_chan: [proto.channel_name_max]u8 = undefined, // servidor antigo: o chat entra depois da call
    later_chan_len: usize = 0,
    later_pw: [64]u8 = undefined,
    later_pw_len: usize = 0,
    later_at: f64 = 0,
    chan_pw_for: [proto.channel_name_max]u8 = undefined, // perguntando a senha desse canal (0 = não)
    chan_pw_len: usize = 0,
    chan_pw_how: ChanAsk = .both,
    chan_pw_buf: [64]u8 = [_]u8{0} ** 64,
    focus_chan_pw: bool = false,
    // admin: menu do canal (clique direito) e o campo de senha/tópico
    chan_menu: [proto.channel_name_max]u8 = undefined,
    chan_menu_len: usize = 0,
    chan_menu_flags: u8 = 0,
    chan_edit: enum { none, password, topic } = .none,
    chan_edit_for: [proto.channel_name_max]u8 = undefined,
    chan_edit_len: usize = 0,
    chan_edit_buf: [proto.chan_topic_max + 1]u8 = [_]u8{0} ** (proto.chan_topic_max + 1),
    focus_chan_edit: bool = false,
    // estatísticas do servidor (dono)
    stats_open: bool = false,
    stats_hist: [60]u16 = [_]u16{0} ** 60, // CPU (milésimos de núcleo) dos últimos 2 min
    stats_out_hist: [60]u32 = [_]u32{0} ** 60,
    stats_hist_n: usize = 0,
    stats_seen: u32 = 0,
    sharer: ?*Sharer = null,
    camera: ?*Sharer = null, // câmera ao vivo (a transmissão de tipo câmera)
    leave_confirm: bool = false, // "fechar a sala?" aberto
    admin_muted: bool = false, // o admin silenciou nosso microfone
    connect_label: [300]u8 = undefined,
    connect_label_len: usize = 0,
    was_connected: bool = false,

    views: std.ArrayList(*View) = .empty,
    focused: ?u32 = null, // stream em destaque (minhas prévias: proto.streamId(0, tipo))
    panel_h: f32 = 0, // altura do painel de bot embaixo da transmissão (medida no quadro anterior)
    theater: bool = false,
    fullscreen: bool = false,
    // tela cheia/cinema com o mouse parado: controles e seta somem
    mouse_moved_at: f64 = 0,
    controls_hidden: bool = false,
    saved_win: [4]c_int = .{ 0, 0, 1280, 760 },

    chat_input: [4000]u8 = [_]u8{0} ** 4000,
    chat_sent: [4000]u8 = undefined, // mensagem guardada no Enter (ver chatCallback)
    chat_sent_len: usize = 0,
    chat_seen: u64 = 0,
    chat_unread: u32 = 0,
    chat_visible: bool = true,
    side_visible: bool = true,
    focus_chat: bool = false,
    // imagens do chat: texturas já decodificadas (as mais usadas ficam)
    img_cache: [16]ImgTex = [_]ImgTex{.{}} ** 16, // miniaturas
    view_tex: u32 = 0, // imagem aberta em tela cheia (resolução inteira)
    view_tex_id: u32 = 0,
    img_view: ?u32 = null, // imagem aberta em tela cheia (id da mensagem)
    img_failed_seen: u32 = 0,
    img_sent_seen: u32 = 0,
    frame_no: u64 = 0,
    // @menção: sugestões pro que está sendo digitado
    mention_sugg: [6][48]u8 = undefined,
    mention_sugg_len: [6]usize = undefined,
    n_mention_sugg: usize = 0,
    mention_apply: [48]u8 = undefined, // nome escolhido (o callback da caixa aplica)
    mention_apply_len: usize = 0,
    react_hover: ?u32 = null, // mensagem com o mouse em cima (mostra as reações)
    trim_at: f64 = 0, // quando devolver a memória livre pro sistema (0 = nada pendente)
    debug_next: f64 = 0, // próxima amostra do log de depuração
    debug_frames_seen: u64 = 0,
    debug_fast_seen: u64 = 0,
    crash_ctx_sig: u64 = 0,
    single_watched: u32 = 0, // transmissão que o "assistir sozinho" (opção) já abriu (não reabre)
    call_out: bool = false, // "Chamar a galera de fora": porta no roteador, e se falhar, o link público
    host_adv: bool = false, // os dois caminhos à mostra (o "avançado" do Chamar a galera de fora)
    debug_status_seen: ?client_mod.Status = null,
    debug_size: usize = 0, // tamanho do arquivo (lido de vez em quando, nas configurações)
    debug_size_at: f64 = -10,
    debug_sent_via: debuglog.Method = .gofile, // por onde foi o último envio
    chat_h: std.AutoHashMapUnmanaged(u32, ChatH) = .empty, // altura medida de cada mensagem do chat
    chat_edits_seen: u32 = 0, // client.chat_edits da última vez (mudou: mede de novo)

    share_modal: bool = false,
    sources: [48]c.cap_source = undefined, // monitores e, no Windows, janelas
    n_sources: usize = 0,
    source_idx: i32 = 0,

    toasts: [4]Toast = undefined,
    n_toasts: usize = 0,
    reconnect: Reconnect = .{},
    // quem voltar a assistir assim que aparecer ao vivo de novo
    rewatch: Reconnect = .{},
    rewatch_until: f64 = 0,
    // senha do canal em que estava, pra reconexão (vai no hello do Client novo)
    carry_pw: [64]u8 = undefined,
    carry_pw_len: usize = 0,
    admin_bound: [65]u8 = [_]u8{0} ** 65, // o token de admin quando foi amarrado ao endereço
    audio_err_seen: u32 = 0, // falhas da saída de som já avisadas (audio.mixer.err_gen)

    settings_modal: bool = false,
    show_advanced: bool = false,
    room_admin_token: [33]u8 = [_]u8{0} ** 33, // gerado ao criar a sala
    menu_target: u32 = 0, // membro do menu de contexto (expulsar)
    open_member_menu: bool = false,
    panel_bot: u32 = 0, // os controles de que bot estão abertos (botpanel)
    dock_dragging: bool = false, // arrastando a barra de controles pra outro lado
    panel_shown: u64 = 0, // quadro em que os controles do bot apareceram (modo de testes)
    open_panel: bool = false,

    audio_err_shown: bool = false,
    img_ready: ?*chatsend.Ready = null, // imagem colada/arrastada esperando o Enviar
    img_ready_tex: u32 = 0,
    img_ready_frames: u8 = 0,
    net_loss_at: u64 = 0, // saúde das transmissões: perda de pacotes daqui
    net_loss_prev: u64 = 0,
    net_loss_level: u8 = 0,
    net_loss_d: u64 = 0, // perdidas + pedidos de reenvio na última medida (2 s)
    diag_stream: ?u32 = null, // diagnóstico aberto (clique na bolinha de saúde)
    share_adv: bool = false, // compartilhar: opções avançadas abertas
    diag_name: [64]u8 = undefined,
    diag_name_len: usize = 0,
    diag_next: f64 = 0,
    chan_menu_admin: bool = false, // o menu do canal aberto por admin da sala (senão: quem criou)
    chan_menu_default: bool = false, // é o canal padrão (não some nem é apagado)
    chan_menu_delete: bool = false, // clicou em "apagar": falta confirmar
    crop_pick: bool = false, // modal: "só um pedaço da tela"
    crop_on_start: bool = false, // abre o recorte na primeira imagem da transmissão
    thumbs: [48]Thumb = [_]Thumb{.{}} ** 48, // miniaturas das fontes (Windows)
    thumbs_live: bool = false,
    thumb_next_at: f64 = 0,
    thumb_rr: usize = 0,
    share_opts_h: f32 = 2000, // altura das opções do modal de compartilhar (medida no quadro anterior)
    mood_level: u8 = 0, // clima da sala: 0 calma, 1 conversa, 2 festa
    mood_from: u32 = 0,
    mood_t0: f64 = -10,
    mood_next: f64 = 0,
    mood_react_gen: u32 = 0,
    mood_chat_count: u64 = 0,
    watch_first_live: bool = false, // "ir pro canal e assistir": assiste a primeira que aparecer
    clear_armed_at: f64 = -10, // "limpar o chat" pede um segundo clique
    self_mute_shown: bool = false,
    // notificações do sistema
    notified_at: f64 = -100,
    notif_chat_seen: u64 = 0,
    notif_chat_ready: bool = false,
    notifications_sent: u32 = 0,
    /// Volume de uma transmissão sendo arrastado (os controles dela continuam
    /// na tela mesmo com o mouse fora do quadro).
    tile_controls: ?u32 = null,
    zooms: [24]Zoom = [_]Zoom{.{}} ** 24,
    clip_jobs: [6]?*ClipJob = [_]?*ClipJob{null} ** 6,
    print_job: ?*PrintJob = null,
    pips: [4]?*pip.Pip = [_]?*pip.Pip{null} ** 4, // janelas flutuantes
    iconified: bool = false, // janela principal minimizada (o main.zig avisa)
    preview_uploads: u64 = 0, // miniaturas da própria tela subidas pra placa (QA)
    settings_page: SettingsPage = .geral,
    fb_viewport: [4]c_int = .{ 0, 0, 0, 0 },
    theme_dirty: bool = false, // tema mudou: aplica no começo do próximo quadro
    theme_check_at: f64 = 0, // tema da pasta temas/: próxima olhada no arquivo
    update_hint: bool = false, // a sala disse que o app está velho
    outdated_told: bool = false, // já avisou (uma vez por sessão)
    share_started_at: f64 = 0, // começou a transmitir (o relógio do "ao vivo")
    theme_hash: u64 = 0, // conteúdo do arquivo da última vez
    theme_id_hash: u64 = 0, // de que tema é o theme_hash
    theme_focused: bool = false, // janela em foco no quadro anterior (voltou do editor: olha o arquivo)
    zoom_dirty: bool = false,
    save_at: f64 = 0, // salvar a configuração quando der essa hora (0 = nada pendente)
    auto_cap_seen: u32 = 0, // último teto da qualidade automática avisado
    auto_fps30_seen: bool = false, // fps automático em 30 já avisado
    source_wait_seen: bool = false, // "a janela fechou, esperando" já avisado
    // transmissão que caiu sozinha (sem a UI pedir): retomadas no último minuto
    share_restarts: u8 = 0,
    share_restart_window: f64 = 0,
    pctest_logged: bool = true, // resultado do teste do PC já foi pro log
    crash_prompt: bool = false, // travou da última vez: pergunta se manda o relatório
    update_modal: bool = false, // versão nova: o que muda + atualizar
    update_later: bool = false, // apareceu na sala: abre o aviso ao sair dela
    update_seen: [32]u8 = undefined, // a versão nova que já apareceu nesta sessão
    update_seen_len: usize = 0,
    update_auto_started: bool = false, // instalou sozinho: avisa quando terminar
    exiting: bool = false, // fechando o app: pula limpeza de GPU/janela antes do hardExit
    whatsnew: bool = false, // acabou de atualizar: as novidades
    whatsnew_after: [24]u8 = undefined, // a versão de antes ("" = só a seção da atual)
    whatsnew_after_len: usize = 0,
    crash_sending: bool = false, // mandando o relatório pelo aviso (avisa quando acabar)
    // sala que coleta logs (srv_logs): já avisou nesta conexão, ligou o log
    // sozinho (desliga ao sair), já tentou mandar o relatório de travamento
    collect_seen: bool = false,
    collect_auto_log: bool = false,
    collect_crash_tried: bool = false,
    ptt_capture: bool = false, // esperando a tecla nova do apertar pra falar
    key_capture: ?config.HotkeyId = null, // esperando a tecla nova desse atalho
    capture_mod_seen: c_int = 0, // modificador apertado sozinho na captura (vira o atalho se soltar sem outra tecla)
    clip_key_last: f64 = -10,
    hk_prev: [config.n_hotkeys]bool = [_]bool{false} ** config.n_hotkeys, // apertado no quadro passado (com o telinha em foco)
    hk_last: [5]f64 = [_]f64{-10} ** 5, // último disparo de cada ação (o mesmo aperto visto de dois jeitos)
    cuda_probed: bool = false, // já tentou ligar o NVDEC direto pra textura
    last_saved: [512]u8 = undefined, // último clipe/gravação salvo (modo de testes)
    last_saved_len: usize = 0,
    /// Transmissão com o ponteiro "olha aqui" ligado (o mouse vira o ponteiro).
    pointer_tile: ?u32 = null,
    // desenhar por cima de uma transmissão
    draw_tile: ?u32 = null,
    strokes_drawn: u32 = 0, // traços desenhados nesse quadro (testes)
    picking_file: bool = false, // a janela de escolher imagem está aberta
    // menu de uma mensagem do chat (clique direito)
    msg_menu_text: [4000]u8 = undefined,
    msg_menu_len: usize = 0,
    msg_menu_name: [48]u8 = undefined,
    msg_menu_name_len: usize = 0,
    msg_menu_id: u32 = 0, // a mensagem do menu (responder)
    msg_menu_from: u32 = 0,
    msg_menu_to: u32 = 0, // era privada (0 = do canal)
    msg_menu_to_name: [48]u8 = undefined,
    msg_menu_to_name_len: usize = 0,
    // pra onde a caixa de mensagem aponta: resposta (citação) e privada
    reply_id: u32 = 0,
    reply_name: [48]u8 = undefined,
    reply_name_len: usize = 0,
    reply_snip: [proto.chat_quote_max]u8 = undefined,
    reply_snip_len: usize = 0,
    dm_to: u32 = 0,
    dm_name: [48]u8 = undefined,
    dm_name_len: usize = 0,
    draw_pts: [proto.draw_max_points][2]u16 = undefined,
    draw_n: usize = 0,
    draw_new: bool = false, // o próximo envio começa um traço
    draw_active: bool = false, // mouse apertado desenhando
    draw_sent_us: u64 = 0,
    draw_prune_at: f64 = 0,
    // transmitir só um pedaço da tela (normalizado: x0, y0, x1, y1)
    crop: [4]f32 = .{ 0, 0, 1, 1 },
    crop_seen_frame: u64 = 0, // último quadro em que a escolha do recorte apareceu
    crop_tile: ?u32 = null, // escolhendo o pedaço nesse quadro
    crop_from: ?[2]f32 = null,
    pointer_sent_us: u64 = 0,
    pointer_shown: bool = false, // mandamos um ponteiro visível (precisa esconder ao sair)
    pointer_stream_sent: u32 = 0,
    my_ping_us: u64 = 0,
    /// Onde cada transmissão foi desenhada nesse quadro (modo de testes).
    tile_rects: [40]struct { stream: u32, x0: f32, y0: f32, x1: f32, y1: f32 } = undefined,
    n_tile_rects: usize = 0,
    /// Onde cada membro aparece na lista (modo de testes).
    member_rects: [64]struct { id: u32, x0: f32, y0: f32, x1: f32, y1: f32 } = undefined,
    n_member_rects: usize = 0,
    live_rects: [64]struct { stream: u32, x0: f32, y0: f32, x1: f32, y1: f32 } = undefined,
    n_live_rects: usize = 0,

    // voz
    mic: ?*voice.Mic = null,
    mic_client: ?*Client = null, // quem recebe os pacotes do microfone (com referência)
    mic_wanted: bool = false, // quer o microfone ligado (lembra durante o "surdo")
    deaf: bool = false,
    echo_hint_shown: bool = false,
    mic_names: [16][128]u8 = undefined, // microfones (tela de configurações)
    n_mic_names: usize = 0,
    cams: [8]c.cam_device = undefined, // câmeras (tela de configurações)
    audio_apps: [24]audio.c.audio_app = undefined, // programas tocando som (janela de compartilhar)
    n_audio_apps: usize = 0,
    newer_seen: [16]u8 = undefined, // versão mais nova vista na sala (já avisada)
    newer_seen_len: usize = 0,
    n_cams: usize = 0,
    volumes: config.VoiceVolumes = .{}, // volume da voz por nome (lembrado)
    // membros do último quadro (sons de entrou/saiu/ao vivo, volumes salvos)
    known: [64]struct { id: u32, streaming: bool } = undefined,
    n_known: usize = 0,
    known_ready: bool = false, // a primeira lista depois de conectar não toca som

    // opções de linha de comando
    tour_rects: TourRects = .{},
    tour_on: bool = false, // o tour da sala na tela
    tour_step: usize = 0,
    tour_fresh: bool = false, // o tour acabou de abrir (a camada vai pra frente)
    tour_offered: bool = false, // já começou sozinho nesta sessão
    tour_wait_at: f64 = 0, // começa um pouco depois de entrar (a tela já montada)
    help_open: bool = false, // "como usar"
    help_was: bool = false, // aberta no quadro passado (abriu agora: anima a entrada)
    panel_k: f32 = 1, // o painel do lado: 0 fechado, 1 aberto (no meio = animando)
    panel_from: f32 = 1,
    panel_t0: f64 = -10,
    panel_open_was: bool = true,
    panel_init: bool = false, // o painel já pegou o estado da configuração nesta sala
    dock_fit_w: f32 = 0, // largura final do palco (o formato da barra de controles)
    stage_x0: f32 = 0, // onde o palco começa (os avisos ficam no canto dele)
    ping_shown: u32 = 0, // o ping que aparece em cima (muda só quando muda de verdade)
    ping_shown_at: f64 = 0,
    share_was: bool = false,
    tabs_x: f32 = 0, // onde começam as abas dos canais (o campo de canal novo abre ali)
    open_bans: bool = false, // o menu da sala pediu a lista de banidos
    scroll_to_tips: bool = false, // "Chamar a galera" (quem hospeda): rola até o cartão de chamar a galera de fora

    auto_share: bool = false,
    auto_watch: bool = false,
    /// --assistir: transmissões que já assistimos sozinhos (fechar uma não faz ela voltar)
    auto_watched: [64]u32 = undefined,
    n_auto_watched: usize = 0,
    auto_public: bool = false,

    pub fn init(window: *c.GLFWwindow) App {
        var a: App = .{ .window = window, .cfg = config.load(), .volumes = config.VoiceVolumes.load() };
        a.admin_bound = a.cfg.admin_token; // (--admin, ou digitar outro, amarra o token ao endereço da vez)
        // sem nome (primeira vez): o do usuário do sistema, em vez de entrar como
        // "anônimo" sem perceber (um link clicado entra direto)
        if (std.mem.trim(u8, config.getStr(&a.cfg.name), " ").len == 0) {
            const env_user = if (sync.is_windows) std.c.getenv("USERNAME") else std.c.getenv("USER");
            if (env_user) |u| {
                const us = std.mem.span(u);
                if (us.len > 0 and us.len <= 32 and !std.mem.eql(u8, us, "root")) {
                    var nb: [33]u8 = undefined;
                    @memcpy(nb[0..us.len], us);
                    nb[0] = std.ascii.toUpper(nb[0]); // "rsha" → "Rsha"
                    config.setStr(&a.cfg.name, nb[0..us.len]);
                }
            }
        }
        i18n.init(config.getStr(&a.cfg.language));
        cssfile.on_change = wakeUi;
        if (config.getStr(&a.cfg.custom_css).len > 0) cssfile.watch(config.getStr(&a.cfg.custom_css));
        _ = a.takeCssFile();
        a.applyTheme();
        a.applyPtt();
        hotkey.on_press = wakeUi;
        chatsend.on_ready = wakeUi;
        a.applyHotkeys();
        clip.keep_secs.store(@intCast(std.math.clamp(a.cfg.clip_secs, 5, 600)), .release);
        frame_cap_fps = uiCap(&a.cfg);
        codec.setHwEffort(@intCast(a.cfg.hw_effort));
        codec.av1_enabled.store(a.cfg.av1, .release);
        single.listen(wakeUi); // convites de links clicados com esta janela aberta
        // Windows: convite telinha:// clicado (Discord, navegador) abre aqui; só
        // escreve no registro quando o caminho do app mudou
        if (sync.is_windows and a.cfg.url_handler and std.c.getenv("TELINHA_QA") == null) {
            const r = urlproto.urlproto_register();
            if (r != 0) debuglog.line("links telinha:// {s}", .{if (r > 0) "registrados pra este app" else "não deu pra registrar"});
        }
        if (a.cfg.ui_zoom != 100) setZoom(@as(f32, @floatFromInt(a.cfg.ui_zoom)) / 100);
        a.crash_prompt = crash.pending();
        _ = std.fmt.bufPrintZ(&a.port_buf, "{d}", .{a.cfg.host_port}) catch {};
        update.on_change = wakeUi;
        if (a.cfg.check_updates) update.checkAsync(build_options.repo, version_string, i18n.english());
        a.noteVersion();
        voice.on_speaking_change = wakeUi;
        if (a.cfg.debug_log) {
            debuglog.start();
            a.logSystem();
        }
        return a;
    }

    /// Aplica as opções de linha de comando (atalhos e testes automáticos).
    pub fn applyArgs(a: *App, args: []const [:0]const u8) void {
        var action: enum { none, create, join } = .none;
        var i: usize = 1;
        while (i < args.len) : (i += 1) {
            const arg: []const u8 = args[i];
            const next: ?[]const u8 = if (i + 1 < args.len) args[i + 1] else null;
            if (std.mem.eql(u8, arg, "--nome") and next != null) {
                config.setStr(&a.cfg.name, next.?);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--senha") and next != null) {
                config.setStr(&a.cfg.join_pass, next.?);
                config.setStr(&a.cfg.host_pass, next.?);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--criar")) {
                action = .create;
                if (next) |n| if (std.fmt.parseInt(u16, n, 10)) |_| {
                    config.setStr(&a.port_buf, n);
                    i += 1;
                } else |_| {};
            } else if (std.mem.eql(u8, arg, "--entrar") and next != null) {
                action = .join;
                config.setStr(&a.cfg.join_addr, next.?);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--fps") and next != null) {
                // 0 = automático (60 com a placa de vídeo, 30 sem)
                a.cfg.fps = std.math.clamp(std.fmt.parseInt(i32, next.?, 10) catch 0, 0, 60);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--qualidade") and next != null) {
                a.cfg.quality = std.math.clamp(std.fmt.parseInt(i32, next.?, 10) catch 60, 20, 100);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--modo") and next != null) {
                a.cfg.mode = if (std.mem.eql(u8, next.?, "jogo") or std.mem.eql(u8, next.?, "video")) 1 else 0;
                i += 1;
            } else if (std.mem.eql(u8, arg, "--admin") and next != null) {
                config.setStr(&a.cfg.admin_token, next.?);
                i += 1;
            } else if (std.mem.eql(u8, arg, "--transmitir")) {
                a.auto_share = true;
            } else if (std.mem.eql(u8, arg, "--publico")) {
                a.auto_public = true;
            } else if (std.mem.eql(u8, arg, "--assistir")) {
                a.auto_watch = true;
            } else if (std.mem.eql(u8, arg, "--software")) {
                a.cfg.hardware = false;
            } else if (std.mem.eql(u8, arg, "--estatisticas")) {
                a.cfg.stats_always = true;
            } else if (std.mem.startsWith(u8, arg, "telinha://")) {
                // convite aberto pelo sistema (link clicado: x-scheme-handler/telinha)
                action = .join;
                config.setStr(&a.cfg.join_addr, arg);
            }
        }
        // reiniciou pra atualizar de dentro da sala: volta pra ela (endereço,
        // senha e canal já estão na configuração)
        if (action == .none) if (std.c.getenv("TELINHA_VOLTAR_SALA")) |v| {
            const what = std.mem.span(v);
            if (std.mem.eql(u8, what, "entrar")) action = .join else if (std.mem.eql(u8, what, "criar")) action = .create;
            if (action != .none) debuglog.line("atualizado: voltando pra sala ({s})", .{what});
            sync.setEnv("TELINHA_VOLTAR_SALA", ""); // quem este abrir não herda
        };
        switch (action) {
            .create => {
                if (a.auto_public) _ = a.ensureRoomPassword();
                a.createRoom();
                if (a.auto_public) a.startTunnel();
            },
            .join => a.joinRoom(),
            .none => {},
        }
    }

    pub fn shutdown(a: *App) void {
        a.exiting = true;
        // fecha a porta no roteador antes de o processo sair (até 1,5 s)
        if (a.upnp) |m| m.stopAndWait(1500);
        a.upnp = null;
        if (a.screen == .room) a.leaveRoom();
        config.save(&a.cfg);
        // clipe sendo escrito: espera terminar (até 2 s) em vez de deixar o arquivo pela metade
        var waited: u32 = 0;
        while (waited < 200) : (waited += 1) {
            const busy = for (a.clip_jobs) |j| {
                if (j) |x| if (!x.done.load(.acquire)) break true;
            } else false;
            if (!busy) break;
            sync.sleepMs(10);
        }
        // e a gravação terminando de ir pro disco (a thread dela fecha o arquivo)
        mp4.waitWrites(2000);
    }

    /// "Fulano começou a transmitir · clique pra assistir" (8 s; clicar assiste).
    fn toastWatch(a: *App, stream: u32, name: []const u8) void {
        var t: Toast = .{ .text = undefined, .len = 0, .until = c.igGetTime() + 8.0, .err = false, .stream = stream };
        const s = i18n.bufPrint(&t.text, "{s} começou a transmitir · clique pra assistir", .{name}) catch return;
        t.len = s.len;
        if (a.n_toasts == a.toasts.len) {
            std.mem.copyForwards(Toast, a.toasts[0 .. a.toasts.len - 1], a.toasts[1..]);
            a.n_toasts -= 1;
        }
        a.toasts[a.n_toasts] = t;
        a.n_toasts += 1;
    }

    fn toast(a: *App, comptime f: []const u8, args: anytype, err: bool) void {
        var t: Toast = .{ .text = undefined, .len = 0, .until = c.igGetTime() + 5.0, .err = err };
        const s = i18n.bufPrint(&t.text, f, args) catch t.text[0..0];
        t.len = s.len;
        debuglog.line("aviso{s}: {s}", .{ if (err) " (erro)" else "", s });
        // o mesmo aviso de novo (clicou várias vezes): renova o que já está na tela
        for (a.toasts[0..a.n_toasts]) |*o| if (std.mem.eql(u8, o.text[0..o.len], s)) {
            o.until = t.until;
            return;
        };
        if (a.n_toasts == a.toasts.len) {
            std.mem.copyForwards(Toast, a.toasts[0 .. a.toasts.len - 1], a.toasts[1..]);
            a.n_toasts -= 1;
        }
        a.toasts[a.n_toasts] = t;
        a.n_toasts += 1;
    }

    // ------------------------------------------------------- log de depuração

    /// Placa e tela (o que o OpenGL e o GLFW dizem), uma vez ao ligar o log.
    fn logSystem(a: *App) void {
        const gs = struct {
            extern fn glGetString(name: c_uint) callconv(.c) ?[*:0]const u8;
        };
        const v = gs.glGetString(0x1F00);
        const r = gs.glGetString(0x1F01);
        const gv = gs.glGetString(0x1F02);
        debuglog.line("OpenGL: {s} | {s} | {s}", .{ if (v) |x| std.mem.span(x) else "?", if (r) |x| std.mem.span(x) else "?", if (gv) |x| std.mem.span(x) else "?" });
        var count: c_int = 0;
        const mons = c.glfwGetMonitors(&count);
        for (0..@intCast(@max(0, count))) |i| {
            const m = mons[i];
            const mode = c.glfwGetVideoMode(m);
            var sx: f32 = 1;
            var sy: f32 = 1;
            c.glfwGetMonitorContentScale(m, &sx, &sy);
            if (mode != null) debuglog.line("monitor {d}: {d}x{d} a {d} Hz, escala {d:.2}", .{ i, mode.*.width, mode.*.height, mode.*.refreshRate, sx });
        }
        var fw: c_int = 0;
        var fh: c_int = 0;
        c.glfwGetFramebufferSize(a.window, &fw, &fh);
        debuglog.line("janela: {d}x{d} pixels, interface em {d:.2}x", .{ fw, fh, scale });
        var ab: [512]u8 = undefined;
        _ = audio.c.audio_describe(&ab, ab.len);
        debuglog.line("som: {s}", .{std.mem.sliceTo(&ab, 0)});
        const cf = &a.cfg;
        debuglog.line("config: fps={d} qualidade={d} modo={d} resolução={d} cursor={} som={} placa={} clipes={} notificações={} supressão_ruído={} eco={} idioma={s} câmera={s}/{d}", .{
            cf.fps, cf.quality, cf.mode, cf.resolution, cf.cursor, cf.audio, cf.hardware, cf.clips, cf.notifications, cf.noise_suppression, cf.echo_cancellation, config.getStr(&cf.language), config.getStr(&cf.camera_device), cf.camera_res,
        });
    }

    /// A cada 2 s com o log ligado: tudo o que dá pra medir do app agora.
    fn debugTick(a: *App) void {
        const now = c.igGetTime();
        // muda de estado da conexão: na hora (não espera a amostra)
        if (a.client) |cl| {
            cl.mutex.lock();
            const st = cl.status;
            const route = cl.route;
            const err = cl.err[0..cl.err_len];
            var eb: [256]u8 = undefined;
            const n = @min(err.len, eb.len);
            @memcpy(eb[0..n], err[0..n]);
            cl.mutex.unlock();
            if (a.debug_status_seen == null or a.debug_status_seen.? != st) {
                a.debug_status_seen = st;
                debuglog.line("conexão: {s} (rota {s}) {s}", .{ @tagName(st), Server.routeName(route), eb[0..n] });
            }
        } else a.debug_status_seen = null;
        if (now < a.debug_next) {
            redrawIn(a.debug_next - now);
            return;
        }
        const first = a.debug_next == 0;
        a.debug_next = now + 2;
        redrawIn(2);
        const frames = frame_count - a.debug_frames_seen;
        const fast = frame_fast_count - a.debug_fast_seen;
        a.debug_fast_seen = frame_fast_count;
        const build = frame_build_us;
        frame_build_us = 0;
        const work = frame_work_us;
        const work_max = frame_work_max_us;
        const swap = frame_swap_us;
        const swap_max = frame_swap_max_us;
        a.debug_frames_seen = frame_count;
        frame_work_us = 0;
        frame_work_max_us = 0;
        frame_swap_us = 0;
        frame_swap_max_us = 0;
        // CPU e memória numa thread (ela escreve a linha "cpu"): ver debuglog.sampleAsync
        debuglog.sampleAsync(if (first) null else .{
            .fps = @as(f32, @floatFromInt(frames)) / 2,
            .fast_fps = @as(f32, @floatFromInt(fast)) / 2,
            .build_ms_s = @as(f32, @floatFromInt(build)) / 2000,
            .work_ms = if (frames > 0) @as(f32, @floatFromInt(work)) / @as(f32, @floatFromInt(frames)) / 1000 else 0,
            .work_max_ms = @as(f32, @floatFromInt(work_max)) / 1000,
            .swap_ms = if (frames > 0) @as(f32, @floatFromInt(swap)) / @as(f32, @floatFromInt(frames)) / 1000 else 0,
            .swap_max_ms = @as(f32, @floatFromInt(swap_max)) / 1000,
        });
        if (first) return; // a primeira amostra só zera as contas
        const cl = a.client orelse return;
        cl.mutex.lock();
        const ping = cl.ping_ms;
        const n_members = cl.members.items.len;
        cl.mutex.unlock();
        var ub: [160]u8 = undefined;
        const udp_txt: []const u8 = if (cl.udp.load(.acquire)) |l| (std.fmt.bufPrint(&ub, "udp={s} rtt={d}ms enviados={d} reenviados={d} nacks={d} perdidas={d}", .{ if (l.isActive()) "sim" else "não", l.ep.rttMs(), l.ep.stats.sent_pkts, l.ep.stats.resent_pkts, l.ep.stats.nacks_sent, l.ep.stats.lost_msgs }) catch "") else "udp=não oferecido";
        debuglog.line("sala: {d} pessoas, ping {d} ms, fila de envio {d} KB, {s}", .{ n_members, ping, cl.queue.queuedBytes() / 1024, udp_txt });
        for (a.views.items) |v| {
            debuglog.line("assistindo {x}: {d}x{d} {d:.1} q/s {d:.0} kbit/s | {s} via {s}, decodifica em {d:.1} ms | atraso {d:.0} ms | som={}", .{
                v.stream, v.w, v.h, v.shownFps(), v.shownKbps() * 8, v.codec.name(), v.decoder_name, v.decode_ms, v.latency_ms, v.audio_registered,
            });
            // mediana/p95/máximo (o engasgo aparece no "entre quadros na tela")
            v.takeTimes();
            debuglog.line("  tempos {x}: entre quadros na tela {f}, decodificar {f}, captura→tela {f} | fila do decoder: aliviou {d}, jogou fora {d}", .{
                v.stream, v.sum_gap, v.sum_decode, v.sum_lat, v.backlog_relieved.load(.monotonic), v.backlog_flushes.load(.monotonic),
            });
            if (v.audio_registered) {
                const as = v.audio_ring.takeStats();
                var eb: [160]u8 = undefined;
                const aerr = audio.mixer.lastError(&eb);
                debuglog.line("  som {x}: fila {d} ms, som-imagem {d:.0} ms, faltou som {d}x, cortou atraso {d}x, encurtou {d} ms aos poucos, pacotes perdidos remendados {d}, último pacote há {d} ms | saída {s}{s}{s}", .{
                    v.stream,                                                                                                    as.fill_ms, v.avSyncMs() orelse 0, as.underruns, as.cuts, as.drift_ms, v.audio_concealed, if (as.silent_ms == std.math.maxInt(u64)) 0 else as.silent_ms,
                    if (audio.mixer.deaf.load(.monotonic)) "surdo" else if (audio.mixer.paused.load(.monotonic)) "parada (silêncio)" else "ligada", if (aerr.len > 0) ", último erro: " else "", aerr,
                });
            }
        }
        for ([_]?*Sharer{ a.sharer, a.camera }) |maybe| {
            const sh = maybe orelse continue;
            sh.mutex.lock();
            defer sh.mutex.unlock();
            const idr_room = sh.idr_room.swap(0, .monotonic);
            const idr_clip = sh.idr_clip.swap(0, .monotonic);
            debuglog.line("transmitindo ({s}): {s} {d}x{d} {d:.1} q/s {d:.0} kbit/s (alvo {d}) | captura {s}, encoder {s} {d:.1} ms | IDR {d} (sala {d}, clipe {d}) | congestionado={} som={} ninguém_assistindo={}", .{
                if (sh.kind == proto.kind_camera) "câmera" else "tela",
                @tagName(sh.state),
                sh.w,
                sh.h,
                sh.shownFps(),
                sh.shownKbps() * 8,
                sh.bitrate_kbps,
                sh.backendSlice(),
                sh.encoder_name,
                sh.encode_ms,
                idr_room + idr_clip,
                idr_room,
                idr_clip,
                sh.congested,
                sh.audio_on,
                sh.idle.load(.monotonic),
            });
            // mediana/p95/máximo: o engasgo que a média esconde
            sh.takeTimes();
            debuglog.line("  tempos ({s}): entre capturas {f}, codificar {f}", .{ if (sh.kind == proto.kind_camera) "câmera" else "tela", sh.sum_cap, sh.sum_enc });
        }
    }

    // ------------------------------------------------------------------ ações

    fn setHomeError(a: *App, s: []const u8) void {
        a.home_error_len = @min(s.len, a.home_error.len);
        @memcpy(a.home_error[0..a.home_error_len], s[0..a.home_error_len]);
    }

    fn myName(a: *App) []const u8 {
        const n = std.mem.trim(u8, config.getStr(&a.cfg.name), " ");
        return if (n.len == 0 or std.ascii.startsWithIgnoreCase(n, "telinha://")) tr("anônimo") else n;
    }

    fn joinRoom(a: *App) void {
        // convite: telinha://endereço[,endereço...]#senha (ou só o endereço),
        // ou o link https da página de convite
        var wb: [1024]u8 = undefined;
        const raw0 = std.mem.trim(u8, config.getStr(&a.cfg.join_addr), " \t");
        const raw = connect_mod.fromWebLink(raw0, &wb) orelse raw0;
        const inv = connect_mod.splitInvite(raw);
        if (inv.password) |pw| config.setStr(&a.cfg.join_pass, pw);
        if (inv.channel) |ch| config.setStr(&a.cfg.join_channel, ch);
        // a impressão do convite vale pros endereços dele (digitou outro: não vale mais)
        if (inv.fingerprint) |fp| {
            config.setStr(&a.cfg.join_fp, fp);
            config.setStr(&a.cfg.join_fp_for, inv.addrs);
        } else if (std.mem.startsWith(u8, raw, "telinha://")) config.setStr(&a.cfg.join_fp, "");
        // deixa o campo só com os endereços
        var tmp: [256]u8 = undefined;
        config.setStr(&tmp, inv.addrs);
        a.cfg.join_addr = tmp;
        const addrs = config.getStr(&a.cfg.join_addr);
        var targets: [connect_mod.max_targets]connect_mod.Target = undefined;
        if (addrs.len == 0 or std.mem.findScalar(u8, addrs, ':') == null) return a.setHomeError(tr("Põe o endereço com a porta. Ex.: 0.tcp.sa.ngrok.io:12345 (ou cola o convite)."));
        if (connect_mod.parseList(addrs, &targets) == 0) return a.setHomeError(tr("Endereço inválido. Ex.: 0.tcp.sa.ngrok.io:12345 (IPv6 entre colchetes: [2804::1]:7777)"));
        // a identidade que o servidor tem que provar: a do convite, ou a já vista
        // nesse endereço (como no SSH); sem nenhuma, aceita e guarda a primeira
        var kb: [crypto.fp_len]u8 = undefined;
        var expect: []const u8 = "";
        var tofu = false;
        const jfp = config.getStr(&a.cfg.join_fp);
        if (jfp.len > 0 and std.mem.eql(u8, config.getStr(&a.cfg.join_fp_for), addrs)) {
            expect = jfp;
        } else if (known.lookup(addrs)) |k| {
            kb = k;
            expect = &kb;
            tofu = true;
        }
        // o token de admin só vai pro servidor em que foi posto (antes ia no
        // hello de qualquer sala: um convite de outra pessoa levava o token da
        // sua VPS). Token novo (ou de antes dessa regra) vale pro endereço da vez.
        const tok = config.getStr(&a.cfg.admin_token);
        if (tok.len > 0 and (config.getStr(&a.cfg.admin_token_for).len == 0 or !std.mem.eql(u8, tok, config.getStr(&a.admin_bound)))) {
            config.setStr(&a.cfg.admin_token_for, addrs);
            a.admin_bound = a.cfg.admin_token;
        }
        const send_tok = if (tok.len > 0 and std.mem.eql(u8, config.getStr(&a.cfg.admin_token_for), addrs)) tok else "";
        a.connect(addrs, config.getStr(&a.cfg.join_pass), send_tok, std.mem.trim(u8, config.getStr(&a.cfg.join_channel), " #"), expect, tofu);
    }

    fn createRoom(a: *App) void {
        const port = std.fmt.parseInt(u16, std.mem.sliceTo(&a.port_buf, 0), 10) catch 0;
        if (port == 0) return a.setHomeError(tr("Porta inválida."));
        a.cfg.host_port = port;
        var rn = std.mem.trim(u8, config.getStr(&a.cfg.room_name), " ");
        var tmp: [64]u8 = undefined;
        if (rn.len == 0) rn = i18n.bufPrint(&tmp, "Sala do {s}", .{a.myName()}) catch "telinha";
        const pass = config.getStr(&a.cfg.host_pass);
        var rnd: [16]u8 = undefined;
        sync.osRandom(&rnd);
        const token = std.fmt.bufPrintZ(&a.room_admin_token, "{x}", .{&rnd}) catch "";
        a.server = Server.start(.{ .port = port, .password = pass, .room_name = rn, .admin_token = token, .hosted = true, .identity_seed = known.hostSeed() }) catch {
            a.setHomeError(tr("Não consegui abrir essa porta. Já tem outra coisa usando? Tenta outra."));
            return;
        };
        var self_addr: [32]u8 = undefined;
        const own_fp = a.server.?.fingerprint();
        a.connect(std.fmt.bufPrint(&self_addr, "127.0.0.1:{d}", .{port}) catch "127.0.0.1:7777", pass, token, "", if (own_fp) |*f| f else "", false);
    }

    // ------------------------------------------------------------------ voz

    fn chime(a: *App, kind: audio.Chime) void {
        if (a.cfg.sounds and !a.deaf) audio.playChime(kind);
    }

    /// Quem entrou, saiu ou ficou ao vivo desde o último quadro: toca o aviso
    /// e aplica o volume de voz salvo pra quem chegou.
    fn watchMembers(a: *App, cl: *Client) void {
        var cur: [64]Member = undefined;
        cl.mutex.lock();
        const n = @min(cl.members.items.len, cur.len);
        @memcpy(cur[0..n], cl.members.items[0..n]);
        const me = cl.my_id;
        cl.mutex.unlock();
        if (n == 0) return;
        var joined = false;
        var left = false;
        var went_live = false;
        var who: ?*const Member = null; // quem entrou / ficou ao vivo (notificação)
        for (cur[0..n]) |*m| {
            const old = for (a.known[0..a.n_known]) |k| {
                if (k.id == m.id) break k;
            } else null;
            if (old == null) {
                if (m.id != me) {
                    joined = true;
                    if (who == null) who = m;
                }
                if (a.volumes.get(m.nameSlice())) |pct| cl.setVoiceVolume(m.id, @as(f32, @floatFromInt(pct)) / 100);
            } else if (!old.?.streaming and m.streaming and m.id != me) {
                went_live = true;
                who = m;
                // aviso que dá pra clicar: assiste na hora (quem estava no
                // palco vazio ou vendo outra coisa não precisa achar o botão)
                if (a.known_ready and m.in_call and a.findView(m.id) == null) a.toastWatch(m.id, m.nameSlice());
            }
        }
        for (a.known[0..a.n_known]) |k| {
            const still = for (cur[0..n]) |*m| {
                if (m.id == k.id) break true;
            } else false;
            if (!still) left = true;
        }
        if (a.known_ready) {
            if (went_live) a.chime(.live) else if (joined) a.chime(.join) else if (left) a.chime(.leave);
            if (who) |m| {
                var b: [96]u8 = undefined;
                a.notifyAway("telinha", (if (went_live) i18n.bufPrint(&b, "{s} começou a transmitir", .{m.nameSlice()}) else i18n.bufPrint(&b, "{s} entrou na sala", .{m.nameSlice()})) catch "");
            }
        }
        // alguém na sala com o telinha mais novo: avisa uma vez por versão
        var newest: []const u8 = "";
        var newest_who: []const u8 = "";
        for (cur[0..n]) |*m| {
            if (m.id != me and update.isNewer(m.versionSlice(), if (newest.len > 0) newest else version_string)) {
                newest = m.versionSlice();
                newest_who = m.nameSlice();
            }
        }
        if (newest.len > 0 and !std.mem.eql(u8, newest, a.newer_seen[0..a.newer_seen_len])) {
            a.newer_seen_len = @min(newest.len, a.newer_seen.len);
            @memcpy(a.newer_seen[0..a.newer_seen_len], newest[0..a.newer_seen_len]);
            a.toast("{s} está no telinha {s} e você no {s}: tem versão nova.{s}", .{ newest_who, newest, version_string, if (build_options.repo.len > 0) tr(" Baixe em Configurações.") else "" }, false);
        }
        a.known_ready = true;
        a.n_known = n;
        for (cur[0..n], 0..) |*m, i| a.known[i] = .{ .id = m.id, .streaming = m.streaming };
    }

    /// O telinha está em segundo plano (outra janela em foco ou minimizado)?
    fn away(a: *App) bool {
        return c.glfwGetWindowAttrib(a.window, c.GLFW_FOCUSED) == 0 or c.glfwGetWindowAttrib(a.window, c.GLFW_ICONIFIED) != 0;
    }

    /// Notificação do sistema, só com o telinha em segundo plano (no máximo
    /// uma a cada 2 s; o que chegar no meio vira "N mensagens novas").
    fn notifyAway(a: *App, title: []const u8, body: []const u8) void {
        if (!a.cfg.notifications or !a.away()) return;
        const now = c.igGetTime();
        if (now - a.notified_at < 2.0) return;
        a.notified_at = now;
        var t: [96]u8 = undefined;
        var bd: [300]u8 = undefined;
        const tz = std.fmt.bufPrintZ(&t, "{s}", .{title[0..@min(title.len, 90)]}) catch return;
        const bz = std.fmt.bufPrintZ(&bd, "{s}", .{body[0..@min(body.len, 290)]}) catch return;
        a.notifications_sent += 1;
        c.notify_send(tz.ptr, bz.ptr, nativeWindow(a.window));
    }

    /// Mensagens novas de chat (de outras pessoas, não o histórico) enquanto fora.
    fn notifyChat(a: *App, cl: *Client) void {
        cl.mutex.lock();
        const count = cl.chat_new;
        var name: [48]u8 = undefined;
        var name_len: usize = 0;
        var text: [256]u8 = undefined;
        var text_len: usize = 0;
        var fresh: u64 = 0;
        var mentioned = false;
        var my_name: []const u8 = "";
        for (cl.members.items) |*m| {
            if (m.id == cl.my_id) my_name = m.nameSlice();
        }
        if (count > a.notif_chat_seen) {
            // as novas estão no fim da lista
            var i = cl.chat.items.len;
            var left = count - a.notif_chat_seen;
            while (i > 0 and left > 0) {
                i -= 1;
                const l = &cl.chat.items[i];
                if (l.history) continue;
                left -= 1;
                if (l.from == 0 or l.from == cl.my_id) continue;
                fresh += 1;
                const ment = mentions(l.text, my_name) or l.to == cl.my_id or l.reply_from == cl.my_id;
                if (name_len == 0 or (ment and !mentioned)) {
                    name_len = @min(l.name_len, name.len);
                    @memcpy(name[0..name_len], l.name[0..name_len]);
                    const body: []const u8 = if (l.text.len > 0) l.text else if (l.img != null) tr("mandou uma imagem") else "";
                    text_len = @min(body.len, text.len);
                    @memcpy(text[0..text_len], body[0..text_len]);
                }
                if (ment) mentioned = true;
            }
        }
        cl.mutex.unlock();
        // primeira vez nessa sala: o que já tinha não conta
        if (a.notif_chat_seen == 0 and !a.notif_chat_ready) {
            a.notif_chat_ready = true;
            a.notif_chat_seen = count;
            return;
        }
        if (fresh == 0) {
            a.notif_chat_seen = count;
            return;
        }
        if (!a.cfg.notifications or !a.away()) {
            a.notif_chat_seen = count;
            return;
        }
        if (c.igGetTime() - a.notified_at < 2.0) return; // espera: junta as próximas
        a.notif_chat_seen = count;
        if (mentioned) {
            var t: [96]u8 = undefined;
            a.notifyAway(i18n.bufPrint(&t, "{s} mencionou você", .{name[0..name_len]}) catch "telinha", text[0..text_len]);
        } else if (fresh == 1) {
            a.notifyAway(name[0..name_len], text[0..text_len]);
        } else {
            var b: [64]u8 = undefined;
            a.notifyAway("telinha", i18n.bufPrint(&b, "{d} mensagens novas no chat", .{fresh}) catch "");
        }
    }

    fn onMicPacket(ctx: *anyopaque, packet: []const u8) void {
        const cl: *Client = @ptrCast(@alignCast(ctx));
        cl.sendVoice(cl.voice_seq.fetchAdd(1, .monotonic), packet);
    }

    fn startMic(a: *App) void {
        if (a.mic != null) return;
        const cl = a.client orelse return;
        var err: [256]u8 = undefined;
        const opts: voice.Options = .{
            .device = config.getStr(&a.cfg.mic_device),
            .noise_suppression = a.cfg.noise_suppression,
            .echo_cancellation = a.cfg.echo_cancellation,
            .sensitivity = micSensitivity(&a.cfg),
            .auto_gain = a.cfg.mic_agc,
            .gain = @as(f32, @floatFromInt(a.cfg.mic_gain)) / 100,
        };
        a.mic = voice.Mic.open(opts, cl.retain(), onMicPacket, &err) catch {
            cl.release();
            a.mic_wanted = false;
            var eb: [300]u8 = undefined;
            a.toast("Não consegui abrir o microfone: {s}", .{i18n.dynamic(std.mem.sliceTo(&err, 0), &eb)}, true);
            return;
        };
        a.mic_client = cl;
    }

    /// Sensibilidade 0..100 da configuração → probabilidade de voz mínima 0,9..0,1.
    fn micSensitivity(cfg: *const config.Config) f32 {
        return 0.9 - @as(f32, @floatFromInt(cfg.voice_sensitivity)) / 100 * 0.8;
    }

    fn stopMic(a: *App) void {
        const m = a.mic;
        const cl = a.mic_client;
        a.mic = null;
        a.mic_client = null;
        if (m) |mic| {
            // fecha numa thread solta: no Windows (WASAPI) ma_device_uninit pode
            // travar com fones USB/Bluetooth e congelar a interface ou o fechamento
            sync.spawn(closeMicAsync, .{ mic, cl }) catch {
                mic.close();
                if (cl) |c_ref| c_ref.release();
            };
        } else if (cl) |c_ref| {
            c_ref.release();
        }
    }

    fn closeMicAsync(m: *voice.Mic, cl: ?*Client) void {
        sync.nameThread("mic-close");
        m.close();
        if (cl) |c_ref| c_ref.release();
    }

    fn setDeaf(a: *App, deaf: bool) void {
        a.deaf = deaf;
        audio.mixer.deaf.store(deaf, .monotonic);
    }

    /// Liga/desliga o microfone conforme o que a pessoa quer e avisa a sala.
    fn applyVoice(a: *App, why: []const u8) void {
        const before = a.mic != null;
        // silenciado pelo admin: o servidor descartaria a voz; nem abre o microfone
        if (a.mic_wanted and !a.deaf and !a.admin_muted) a.startMic() else a.stopMic();
        // toda mudança do microfone vai pro log, com o porquê ("desmutou sozinho")
        if (before != (a.mic != null)) debuglog.line("microfone {s} ({s})", .{ if (a.mic != null) "ligado" else "desligado", why });
        if (a.client) |cl| {
            var flags: u8 = 0;
            if (a.mic != null) flags |= proto.voice_mic;
            if (a.deaf) flags |= proto.voice_deaf;
            cl.sendVoiceState(flags);
        }
    }

    fn toggleMic(a: *App, why: []const u8) void {
        if (a.admin_muted) {
            a.toast("O admin da sala silenciou seu microfone.", .{}, true);
            return;
        }
        if (a.deaf) {
            // como no Discord: ligar o microfone tira o "surdo"
            a.setDeaf(false);
            a.mic_wanted = true;
        } else a.mic_wanted = !a.mic_wanted;
        a.applyVoice(why);
        a.chime(if (a.mic != null) .mic_on else .mic_off);
        if (a.mic != null and !a.echo_hint_shown) {
            a.echo_hint_shown = true;
            if (a.cfg.echo_cancellation)
                a.toast("Microfone ligado (Ctrl+M liga/desliga, Ctrl+D fica surdo).", .{}, false)
            else
                a.toast("Microfone ligado (Ctrl+M liga/desliga). Cancelamento de eco desligado: sem fone de ouvido, a sala pode ouvir eco da sua caixa de som.", .{}, false);
        }
    }

    fn toggleDeaf(a: *App, why: []const u8) void {
        if (a.deaf) {
            a.setDeaf(false);
            a.chime(.mic_on);
        } else {
            a.chime(.mic_off); // os avisos tocam mesmo surdo
            a.setDeaf(true); // surdo também desliga o microfone (mic_wanted fica guardado)
        }
        a.applyVoice(why);
    }

    /// Sala sem senha ganha uma (link público: qualquer um que achasse a
    /// porta entraria). Retorna true se criou.
    fn ensureRoomPassword(a: *App) bool {
        if (config.getStr(&a.cfg.host_pass).len > 0) return false;
        const alphabet = "abcdefghjkmnpqrstuvwxyz23456789";
        // 16 letras (~79 bits): com 8 (~40 bits) a senha caía por força bruta
        // offline em minutos a partir de uma conexão (ver o handshake)
        var rnd: [16]u8 = undefined;
        sync.osRandom(&rnd);
        var pw: [16]u8 = undefined;
        for (&pw, rnd) |*ch, r| ch.* = alphabet[r % alphabet.len];
        config.setStr(&a.cfg.host_pass, &pw);
        config.save(&a.cfg);
        a.toast("Sala aberta pra fora precisa de senha: ela ganhou a senha {s} (já vai no convite).", .{pw}, false);
        return true;
    }

    /// Sala com endereço público (túnel ou porta aberta) precisa de senha.
    /// Retorna false se ainda não dá (a gente mesmo ainda está entrando).
    fn requirePublicPassword(a: *App, s: *Server) bool {
        if (s.hasPassword()) return true;
        // a senha nova só vale pra quem conectar depois: a gente mesmo
        // precisa já estar dentro, senão nosso próprio handshake falha
        const connected = if (a.client) |cl| blk: {
            cl.mutex.lock();
            defer cl.mutex.unlock();
            break :blk cl.status == .connected;
        } else false;
        if (!connected) {
            a.toast("Espera entrar na sala pra abrir ela pra fora.", .{}, true);
            return false;
        }
        if (a.ensureRoomPassword()) s.setPassword(config.getStr(&a.cfg.host_pass));
        return true;
    }

    /// Liga o link público (túnel pelo protocolo do bore).
    fn startTunnel(a: *App) void {
        const s = a.server orelse return;
        if (a.tunnel != null) return;
        if (!a.requirePublicPassword(s)) return;
        a.tunnel = Tunnel.start(config.getStr(&a.cfg.tunnel_host), s, Server.adoptCallback) catch {
            a.toast("Não consegui abrir o link público.", .{}, true);
            return;
        };
        // o túnel entrega conexões até a thread dele acabar: segura o servidor até lá
        s.retain();
        a.tunnel.?.ctx_release = Server.releaseCallback;
    }

    /// Pede pro roteador abrir a porta da sala (UPnP): conexão direta, sem túnel.
    fn startUpnp(a: *App) void {
        const s = a.server orelse return;
        if (a.upnp != null) return;
        if (!a.requirePublicPassword(s)) return;
        const to, const to_port = upnp.discoveryTarget();
        a.upnp = upnp.Mapper.start(s.port, to, to_port) catch {
            a.toast("Não consegui pedir a porta pro roteador.", .{}, true);
            return;
        };
    }

    fn stopUpnp(a: *App) void {
        if (a.upnp) |m| m.stop(); // a thread fecha a porta no roteador
        a.upnp = null;
    }

    /// Desliga o link público. Quem entrou por ele sai da sala (o túnel é o
    /// caminho dessas pessoas até aqui; sem ele, ficariam "penduradas").
    fn stopTunnel(a: *App) void {
        const t = a.tunnel orelse return;
        if (a.server) |s| s.closeTunnelConns();
        t.stop();
        a.tunnel = null;
    }

    fn connect(a: *App, addrs: []const u8, pass: []const u8, admin_token: []const u8, channel: []const u8, expect_fp: []const u8, tofu: bool) void {
        a.home_error_len = 0;
        a.trust_fp_len = 0;
        a.conn_addrs_len = @min(addrs.len, a.conn_addrs.len);
        @memcpy(a.conn_addrs[0..a.conn_addrs_len], addrs[0..a.conn_addrs_len]);
        config.save(&a.cfg);
        a.chan_gen_seen = 0;
        a.stats_open = false;
        a.stats_hist_n = 0;
        a.stats_seen = 0;
        const chan_pw = a.carry_pw[0..a.carry_pw_len];
        a.carry_pw_len = 0;
        a.client = Client.create(.{ .addrs = addrs, .name = a.myName(), .password = pass, .admin_token = admin_token, .client_key = a.cfg.client_key, .hw_decode = a.cfg.hardware, .channel = channel, .channel_password = chan_pw, .expect_fp = expect_fp, .tofu = tofu, .wake = wakeUi, .wake_video = wakeVideo }) catch {
            a.setHomeError(tr("Endereço inválido."));
            return;
        };
        // até conectar mostra a lista (ou "N caminhos"); depois, o que ganhou
        const n_paths = std.mem.count(u8, addrs, ",") + 1;
        const s = (if (n_paths > 1)
            i18n.bufPrint(&a.connect_label, "{d} caminhos", .{n_paths})
        else
            std.fmt.bufPrint(&a.connect_label, "{s}", .{addrs})) catch "";
        a.connect_label_len = s.len;
        a.was_connected = false;
        a.n_auto_watched = 0; // ids da conexão nova
        a.notif_chat_seen = 0;
        a.notif_chat_ready = false;
        a.screen = .room;
        a.chat_seen = 0;
        a.chat_unread = 0;
        a.focused = null;
    }

    fn leaveRoom(a: *App) void {
        a.trim_at = c.igGetTime() + 2;
        a.stopAutoLog();
        a.tour_on = false;
        a.tour_wait_at = 0;
        a.help_open = false;
        a.panel_init = false;
        fx.reset(fx.idOf("##empty-in"));
        a.later_chan_len = 0;
        a.collect_seen = false;
        a.collect_crash_tried = false;
        // gravação em andamento fecha o arquivo aqui (o fim e a duração): o
        // buffer só some quando a última thread solta a transmissão, e saindo
        // do app isso pode não acontecer antes de o processo acabar
        for (a.views.items) |v| if (v.clip) |cb| if (cb.recState().active) a.stopRecording(cb, "");
        for ([_]?*Sharer{ a.sharer, a.camera }) |m| if (m) |sh| if (sh.clip) |cb| if (cb.recState().active) a.stopRecording(cb, "");
        a.closeModals();
        a.clearChatImages();
        if (a.img_ready) |r| chatsend.drop(r);
        a.img_ready = null;
        a.chat_h.clearRetainingCapacity();
        a.stopSharing();
        a.stopCamera();
        a.stopMic();
        a.mic_wanted = false;
        a.setDeaf(false);
        a.n_known = 0;
        a.known_ready = false;
        if (!a.exiting) a.closePips();
        a.leave_confirm = false;
        a.admin_muted = false;
        // a sala fecha primeiro (todo mundo recebe "o dono fechou a sala",
        // inclusive quem está do outro lado do túnel), depois os caminhos
        if (a.server) |s| s.stop();
        for (a.views.items) |v| {
            if (!a.exiting) freeViewGpu(v);
            if (a.client) |cl| cl.unwatch(v);
        }
        a.views.clearRetainingCapacity();
        if (a.client) |cl| cl.close();
        a.client = null;
        if (a.tunnel) |t| t.stop();
        a.tunnel = null;
        a.stopUpnp();
        a.server = null;
        a.screen = .home;
        a.home_seen = false;
        a.theater = false;
        a.focused = null;
        a.reconnect = .{};
        a.rewatch = .{};
        if (!a.exiting and a.fullscreen) a.toggleFullscreen();
    }

    /// Agenda a próxima tentativa (espera 1, 2, 4, 8, 10, 10 s).
    fn scheduleReconnect(a: *App) void {
        const r = &a.reconnect;
        if (r.attempt == 0) {
            r.share = a.sharer != null;
            r.camera = a.camera != null;
            r.n_watch = 0;
            if (a.client) |cl| {
                cl.mutex.lock();
                defer cl.mutex.unlock();
                for (a.views.items) |v| {
                    if (r.n_watch == r.watch.len) break;
                    for (cl.members.items) |*m| {
                        if (m.id != v.member()) continue;
                        const n = m.name_len;
                        @memcpy(r.watch[r.n_watch][0..n], m.name[0..n]);
                        r.watch_len[r.n_watch] = n;
                        r.watch_kind[r.n_watch] = v.kind();
                        r.n_watch += 1;
                    }
                }
            }
        }
        r.attempt += 1;
        r.waiting = true;
        const exp: u5 = @intCast(@min(r.attempt - 1, 4));
        r.at = c.igGetTime() + if (r.attempt > 5) 15.0 else @min(10.0, @as(f64, @floatFromInt(@as(u32, 1) << exp)));
    }

    fn doReconnect(a: *App) void {
        a.reconnect.waiting = false;
        a.closeModals();
        // derruba o que sobrou da conexão antiga, mas continua na tela da sala
        a.stopMic(); // volta sozinho em finishReconnect (mic_wanted continua)
        a.n_known = 0; // ids podem mudar (servidor reiniciou): sem sons de entrou/saiu
        a.known_ready = false;
        a.stopSharing();
        a.stopCamera();
        a.admin_muted = false; // conexão nova: o servidor não lembra
        for (a.views.items) |v| {
            freeViewGpu(v);
            if (a.client) |cl| cl.unwatch(v);
        }
        a.views.clearRetainingCapacity();
        if (a.client) |cl| {
            // volta pro canal em que estava
            cl.mutex.lock();
            if (cl.chans_supported) config.setStr(&a.cfg.join_channel, cl.chan_name[0..cl.chan_name_len]);
            // o canal tinha senha: leva junto (antes caía no canal padrão)
            a.carry_pw_len = 0;
            if (cl.pw_len > 0 and std.ascii.eqlIgnoreCase(std.mem.trimStart(u8, cl.chan_name[0..cl.chan_name_len], "#"), cl.pw_chan[0..cl.pw_chan_len])) {
                a.carry_pw_len = cl.pw_len;
                @memcpy(a.carry_pw[0..cl.pw_len], cl.pw[0..cl.pw_len]);
            }
            cl.mutex.unlock();
            cl.close();
        }
        a.client = null;
        a.joinRoom();
        if (a.client == null) {
            a.reconnect = .{};
            a.screen = .home;
        }
    }

    fn finishReconnect(a: *App) void {
        const r = a.reconnect;
        a.reconnect = .{};
        if (r.share) a.startSharing();
        if (r.camera) a.toggleCamera();
        a.applyVoice("reconectou");
        a.rewatch = r;
        a.rewatch_until = c.igGetTime() + 180; // quem transmitia pode demorar pra voltar também
        a.toast("Reconectado!", .{}, false);
    }

    /// Depois de reconectar: volta a assistir quem estava assistindo, quando aparecer ao vivo.
    fn applyRewatch(a: *App, cl: *Client) void {
        if (a.rewatch.n_watch == 0) return;
        if (c.igGetTime() > a.rewatch_until) {
            a.rewatch = .{};
            return;
        }
        var want: [16]u32 = undefined;
        var n_want: usize = 0;
        cl.mutex.lock();
        var i: usize = 0;
        while (i < a.rewatch.n_watch) {
            const name = a.rewatch.watch[i][0..a.rewatch.watch_len[i]];
            const kind = a.rewatch.watch_kind[i];
            const found = for (cl.members.items) |*m| {
                if (m.live(kind) and m.id != cl.my_id and std.mem.eql(u8, m.nameSlice(), name)) break m.id;
            } else null;
            if (found) |id| {
                want[n_want] = proto.streamId(id, kind);
                n_want += 1;
                // tira da lista
                a.rewatch.n_watch -= 1;
                a.rewatch.watch[i] = a.rewatch.watch[a.rewatch.n_watch];
                a.rewatch.watch_len[i] = a.rewatch.watch_len[a.rewatch.n_watch];
                a.rewatch.watch_kind[i] = a.rewatch.watch_kind[a.rewatch.n_watch];
            } else i += 1;
        }
        cl.mutex.unlock();
        for (want[0..n_want]) |id| a.watch(id);
    }

    /// Fonte escolhida na janela de compartilhar.
    fn chosenSource(a: *App) ?*const c.cap_source {
        if (a.n_sources == 0) return null;
        return &a.sources[@intCast(std.math.clamp(a.source_idx, 0, @as(i32, @intCast(a.n_sources)) - 1))];
    }

    /// De quem é o som: nada, tudo, o programa da janela compartilhada ou um
    /// programa escolhido. cfg.audio_app: "" = tudo; "*janela" = o da janela.
    fn drawAudioChoice(a: *App, w: f32) void {
        const src = a.chosenSource();
        const win_app: []const u8 = if (src) |x| std.mem.sliceTo(&x.app, 0) else "";
        const has_win = src != null and src.?.pid != 0;
        const cur = config.getStr(&a.cfg.audio_app);
        const window_mode = std.mem.eql(u8, cur, "*janela");
        var preview_buf: [96]u8 = undefined;
        const preview: []const u8 = if (!a.cfg.audio)
            tr("Sem som")
        else if (window_mode and has_win)
            i18n.bufPrint(&preview_buf, "Só o som da janela ({s})", .{win_app}) catch win_app
        else if (cur.len == 0 or window_mode)
            tr("Todo o som do computador (menos o telinha)")
        else
            i18n.bufPrint(&preview_buf, "Só o som do {s}", .{cur}) catch cur;
        fieldLabel("SOM");
        // "todo o som": o botão de excluir programas fica do lado
        const all_mode = a.cfg.audio and cur.len == 0;
        const excl_w = S(56);
        c.igSetNextItemWidth(if (all_mode) w - excl_w - S(6) else w);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(9)));
        if (beginCombo("##audio", fmtZ("{s}", .{preview}).ptr, 0)) {
            if (c.igSelectable_Bool(tr("Todo o som do computador (menos o telinha)###audioall"), a.cfg.audio and cur.len == 0, 0, v2(0, 0))) {
                a.cfg.audio = true;
                config.setStr(&a.cfg.audio_app, "");
            }
            if (has_win and c.igSelectable_Bool(fmtZ("Só o som da janela ({s})###audiowin", .{win_app}).ptr, a.cfg.audio and window_mode, 0, v2(0, 0))) {
                a.cfg.audio = true;
                config.setStr(&a.cfg.audio_app, "*janela");
            }
            for (a.audio_apps[0..a.n_audio_apps], 0..) |*ap, i| {
                const name = std.mem.sliceTo(&ap.name, 0);
                c.igPushID_Int(@intCast(i));
                if (c.igSelectable_Bool(fmtZ("Só o som do {s}###audioapp", .{name}).ptr, a.cfg.audio and std.ascii.eqlIgnoreCase(name, cur), 0, v2(0, 0))) {
                    a.cfg.audio = true;
                    config.setStr(&a.cfg.audio_app, name);
                }
                c.igPopID();
            }
            if (c.igSelectable_Bool(tr("Sem som###audionone"), !a.cfg.audio, 0, v2(0, 0))) a.cfg.audio = false;
            c.igEndCombo();
        }
        const combo_h = c.igGetItemRectSize().y;
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
        if (all_mode) {
            c.igSameLine(0, S(6));
            a.drawAudioExclude(excl_w, combo_h, w);
        }
        if (a.n_audio_apps == 0 and !sync.is_windows) {
            pushFont(font_regular, 12);
            textColored(col.faint, tr("Programa tocando som aparece na lista (abra de novo esta janela se não aparecer)."));
            popFont();
        }
    }

    /// "Todo o som" menos alguns programas (o Discord, pra quem assiste não
    /// ouvir a própria voz de volta, por exemplo).
    /// Lista de banidos (pra admin): nome, há quanto tempo e "Desbanir".
    fn drawBanList(cl: *Client) void {
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(12)));
        defer c.igPopStyleVar(1);
        if (!c.igBeginPopup("##banlist", 0)) return;
        defer c.igEndPopup();
        var bans: [64]client_mod.Ban = undefined;
        cl.mutex.lock();
        const n = cl.bans_n;
        const total = cl.bans_total;
        const age_s: u64 = (sync.nowMs() -| cl.bans_at_ms) / 1000;
        @memcpy(bans[0..n], cl.bans[0..n]);
        cl.mutex.unlock();
        pushFont(font_bold, 13);
        textColored(col.header, tr("Quem está banido"));
        popFont();
        pushFont(font_regular, 12);
        textColored(col.faint, tr("Pelo app não volta até alguém desbanir; pelo IP, só por 24 h."));
        if (total > n) textColored(col.faint, fmtZ("({d} mais antigos não aparecem)", .{total - n}));
        popFont();
        c.igDummy(v2(0, S(4)));
        if (n == 0) {
            textColored(col.muted, tr("Ninguém."));
            return;
        }
        var i: usize = n;
        while (i > 0) { // os mais novos em cima
            i -= 1;
            const b = &bans[i];
            const ago = @as(u64, b.ago_s) + age_s;
            const when = if (ago < 3600) fmtZ("{d} min", .{ago / 60}) else if (ago < 48 * 3600) fmtZ("{d} h", .{ago / 3600}) else fmtZ("{d} dias", .{ago / 86400});
            c.igPushID_Int(@intCast(b.id));
            c.igAlignTextToFramePadding();
            textColored(col.text, fmtZ("{s}", .{if (b.name_len > 0) b.name[0..b.name_len] else "?"}));
            c.igSameLine(S(190), -1);
            textColored(col.faint, when);
            c.igSameLine(S(260), -1);
            if (secondaryButton(fmtZ("{s}###unban", .{tr("Desbanir")}), v2(S(90), 0))) cl.admin(proto.admin_unban, b.id, 0);
            c.igPopID();
        }
        if (n > 1) {
            c.igDummy(v2(0, S(4)));
            if (secondaryButton(fmtZ("{s}###unbanall", .{tr("Desbanir todo mundo")}), v2(S(350), 0))) {
                cl.admin(proto.admin_unban, 0, 0);
                c.igCloseCurrentPopup();
            }
        }
    }

    fn drawAudioExclude(a: *App, bw: f32, bh: f32, w: f32) void {
        const list = config.getStr(&a.cfg.audio_exclude);
        var n: usize = 0;
        var it = std.mem.splitScalar(u8, list, '\n');
        while (it.next()) |x| {
            if (x.len > 0) n += 1;
        }
        const label = if (n == 0) fmtZ("{s}###audioexcl", .{ic.ban}) else fmtZ("{s} {d}###audioexcl", .{ ic.ban, n });
        const clicked = secondaryButton(label, v2(bw, bh));
        if (c.igIsItemHovered(0)) tooltipText(tr("Excluir programas do som (ex.: o Discord)"));
        if (clicked) {
            a.n_audio_apps = audio.listApps(&a.audio_apps); // quem está tocando agora
            _ = c.igOpenPopup_Str("##excluirsom", 0);
        }
        if (n > 0) {
            pushFont(font_regular, 12);
            var nb: [1024]u8 = undefined;
            const nn = std.mem.replace(u8, list, "\n", ", ", &nb);
            const names = nb[0 .. list.len + nn];
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            textColored(col.faint, fmtZ("Fora do som: {s}", .{names}));
            c.igPopTextWrapPos();
            popFont();
        }
        if (a.sharer) |s| if (s.audio_exclude_ignored) {
            pushFont(font_regular, 12);
            textColored(col.yellow, tr("O Windows não deixou excluir programas do som: vai todo o som do computador (menos o telinha)."));
            popFont();
        };
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(12)));
        defer c.igPopStyleVar(1);
        if (!c.igBeginPopup("##excluirsom", 0)) return;
        defer c.igEndPopup();
        pushFont(font_bold, 13);
        textColored(col.header, tr("Quem fica de fora do som da transmissão"));
        popFont();
        pushFont(font_regular, 12);
        textColored(col.faint, tr("Ex.: o Discord, pra quem assiste não ouvir a própria voz de volta."));
        popFont();
        c.igDummy(v2(0, S(4)));
        var any = false;
        // quem está tocando agora
        for (a.audio_apps[0..a.n_audio_apps], 0..) |*ap, i| {
            const name = std.mem.sliceTo(&ap.name, 0);
            any = true;
            var on = audio.inList(config.getStr(&a.cfg.audio_exclude), name);
            c.igPushID_Int(@intCast(i));
            if (toggle(fmtZ("{s}###excl", .{name}), &on)) a.setAudioExcluded(name, on);
            c.igPopID();
        }
        // excluídos que não estão tocando agora (pra poder tirar da lista)
        var it2 = std.mem.splitScalar(u8, config.getStr(&a.cfg.audio_exclude), '\n');
        var k: i32 = 1000;
        while (it2.next()) |name| {
            if (name.len == 0) continue;
            const playing = for (a.audio_apps[0..a.n_audio_apps]) |*ap| {
                if (std.ascii.eqlIgnoreCase(std.mem.sliceTo(&ap.name, 0), name)) break true;
            } else false;
            if (playing) continue;
            any = true;
            var on = true;
            var nb: [64]u8 = undefined;
            const copy = nb[0..@min(name.len, nb.len)];
            @memcpy(copy, name[0..copy.len]);
            c.igPushID_Int(k);
            k += 1;
            if (toggle(fmtZ("{s} (não está tocando agora)###excl", .{copy}), &on) and !on) {
                a.setAudioExcluded(copy, false);
                c.igPopID();
                break; // a lista mudou
            }
            c.igPopID();
        }
        if (!any) textColored(col.muted, tr("Nenhum programa tocando som agora. Dá o play no que quer excluir e abre de novo."));
    }

    /// Põe ou tira um programa da lista de exclusão do som (e aplica se já está ao vivo).
    fn setAudioExcluded(a: *App, name: []const u8, on: bool) void {
        var out: [512]u8 = [_]u8{0} ** 512;
        var len: usize = 0;
        var it = std.mem.splitScalar(u8, config.getStr(&a.cfg.audio_exclude), '\n');
        while (it.next()) |x| {
            if (x.len == 0 or std.ascii.eqlIgnoreCase(x, name)) continue;
            if (len + x.len + 1 >= out.len) break;
            if (len > 0) {
                out[len] = '\n';
                len += 1;
            }
            @memcpy(out[len..][0..x.len], x);
            len += x.len;
        }
        if (on and len + name.len + 1 < out.len) {
            if (len > 0) {
                out[len] = '\n';
                len += 1;
            }
            @memcpy(out[len..][0..name.len], name);
            len += name.len;
        }
        config.setStr(&a.cfg.audio_exclude, out[0..len]);
        config.save(&a.cfg);
        if (a.sharer) |s| s.update(a.shareSettings());
    }

    fn shareSettings(a: *App) sharer_mod.Settings {
        const heights = [_]u32{ 0, 1080, 720, 480 };
        var st: sharer_mod.Settings = .{
            .source = if (a.n_sources > 0) a.sources[@intCast(std.math.clamp(a.source_idx, 0, @as(i32, @intCast(a.n_sources)) - 1))].id else 0,
            .fps = @intCast(std.math.clamp(a.cfg.fps, 0, 60)), // 0 = automático
            .quality = @intCast(std.math.clamp(a.cfg.quality, 20, 100)),
            .max_height = heights[@intCast(a.cfg.resolution)],
            .cursor = a.cfg.cursor,
            .mode = if (a.cfg.mode == 1) .motion else .screen,
            .hardware = a.cfg.hardware,
            .audio = a.cfg.audio,
            .clips = a.cfg.clips,
            .auto_quality = a.cfg.auto_quality,
            .cursor_apart = a.cfg.cursor_apart,
            .view_size = a.cfg.view_size,
        };
        const cur = config.getStr(&a.cfg.audio_app);
        if (std.mem.eql(u8, cur, "*janela")) {
            // o programa dono da janela compartilhada (e os processos filhos dele)
            if (a.chosenSource()) |src| st.audio_pid = src.pid;
        } else config.setStr(&st.audio_app, cur);
        config.setStr(&st.audio_exclude, config.getStr(&a.cfg.audio_exclude));
        st.crop = a.crop;
        return st;
    }

    fn startSharing(a: *App) void {
        const cl = a.client orelse return;
        config.save(&a.cfg);
        if (a.sharer) |s| {
            // já está ao vivo: só aplica as configurações novas
            s.update(a.shareSettings());
            a.toast("Configurações aplicadas.", .{}, false);
            return;
        }
        const st = a.shareSettings();
        debuglog.line("começou a transmitir: fonte {d}, {d} q/s (0 = automático), qualidade {d}, altura máx {d}, modo {s}, placa={}, som={} ({s} pid {d}), cursor={}", .{ st.source, st.fps, st.quality, st.max_height, @tagName(st.mode), st.hardware, st.audio, std.mem.sliceTo(&st.audio_app, 0), st.audio_pid, st.cursor });
        a.sharer = Sharer.start(cl, st) catch {
            a.toast("Não consegui iniciar a transmissão.", .{}, true);
            return;
        };
        a.share_started_at = c.igGetTime();
    }

    /// Sala com --coletar-logs (srv_logs): avisa uma vez ao entrar, grava o log
    /// de depuração enquanto está nela (sem ele não teria o que mandar) e manda
    /// sozinho o relatório do último travamento. Quem desligou "Mandar meu log
    /// quando a sala pedir" só recebe o aviso, menos na sala que exige
    /// (--exigir-logs): lá o aviso diz que vai de qualquer jeito.
    fn collectLogs(a: *App, cl: *Client) void {
        const on = cl.server_features & proto.srv_logs != 0 and a.server == null;
        if (!on) return;
        const required = cl.server_features & proto.srv_logs_required != 0;
        if (!a.collect_seen) {
            a.collect_seen = true;
            if (required)
                a.toast("Esta sala exige o log: o dono pode pegar o seu log de diagnóstico (sistema, placa, rede, o que o app fez; nenhuma senha) a qualquer hora, mesmo com o envio desligado. Se não quiser, saia da sala.", .{}, false)
            else if (a.cfg.share_logs)
                a.toast("Esta sala coleta logs: o dono pode pegar o seu log de diagnóstico (sistema, placa, rede, o que o app fez; nenhuma senha). Pra não mandar: Configurações → Depuração.", .{}, false)
            else
                a.toast("Esta sala coleta logs, mas você desligou: se o dono pedir, o seu não vai.", .{}, false);
            // texto longo, aviso que importa: fica mais tempo na tela
            if (a.n_toasts > 0) a.toasts[a.n_toasts - 1].until = c.igGetTime() + 14;
        }
        if (!a.cfg.share_logs and !required) {
            a.stopAutoLog();
            return;
        }
        if (!debuglog.on() and !a.collect_auto_log) {
            debuglog.start();
            if (debuglog.on()) {
                a.collect_auto_log = true;
                a.logSystem();
            }
        }
        if (crash.pending() and !a.collect_crash_tried and !a.crash_sending and debuglog.sendState() != .sending) {
            a.collect_crash_tried = true;
            a.crash_prompt = false;
            a.debug_sent_via = .room;
            debuglog.sendWhat(.room, .crash, "", config.getStr(&a.cfg.name)) catch return;
            a.crash_sending = true;
            a.toast("O telinha travou da última vez: o relatório foi pro dono da sala (ela coleta logs).", .{}, false);
        }
    }

    /// O log ligado só por causa da sala que coleta: desliga (o do usuário fica).
    fn stopAutoLog(a: *App) void {
        if (!a.collect_auto_log) return;
        a.collect_auto_log = false;
        if (!a.cfg.debug_log) debuglog.stop();
    }

    /// Avisos do admin (silenciou, parou a transmissão, deu/tirou admin).
    fn handleNotices(a: *App, cl: *Client) void {
        while (cl.takeNotice()) |n| {
            switch (n.kind) {
                proto.notice_muted => {
                    a.admin_muted = true;
                    a.applyVoice("admin silenciou");
                },
                proto.notice_unmuted => {
                    a.admin_muted = false;
                    a.applyVoice("admin liberou");
                },
                proto.notice_stream_stopped => if (n.extra == proto.kind_camera) a.stopCamera() else a.stopSharing(),
                proto.notice_log_received => debuglog.line("{s}", .{n.textSlice()}),
                proto.notice_log_request => {
                    // o dono pediu o meu log (sala com --coletar-logs). O que não
                    // for volta pra ele com o motivo (antes ficava esperando calado)
                    const who = n.textSlice();
                    const required = cl.server_features & proto.srv_logs_required != 0;
                    if (!a.cfg.share_logs and !required) {
                        cl.sendLogRequest(n.from, proto.log_req_refuse, proto.log_refused_off);
                        a.toast("{s} pediu o seu log; não foi (você desligou nas configurações).", .{who}, false);
                    } else if (debuglog.fileSize() == 0) {
                        cl.sendLogRequest(n.from, proto.log_req_refuse, proto.log_refused_empty);
                        a.toast("{s} pediu o seu log, mas ele está vazio.", .{who}, false);
                    } else {
                        a.debug_sent_via = .room;
                        debuglog.sendWhat(.room, .log, "", config.getStr(&a.cfg.name)) catch {
                            cl.sendLogRequest(n.from, proto.log_req_refuse, proto.log_refused_busy);
                            a.toast("{s} pediu o seu log; já tem um envio em andamento.", .{who}, false);
                            continue;
                        };
                        a.toast("{s} pediu o seu log de diagnóstico: mandando pela sala.", .{who}, false);
                    }
                    continue;
                },
                proto.notice_outdated => {
                    // o servidor diz que o app está velho: procura a versão nova e
                    // mostra o botão (o texto do servidor fica pro app antigo)
                    a.noteOutdated("");
                    continue;
                },
                proto.notice_log_refused => {
                    const who = n.textSlice();
                    switch (n.extra) {
                        proto.log_refused_empty => a.toast("O log de {s} está vazio.", .{who}, false),
                        proto.log_refused_busy => a.toast("{s} já está mandando um log: espere ele chegar.", .{who}, false),
                        proto.log_refused_old => a.toast("{s} não sabe mandar o log: esse app é anterior à 3.10. Peça pra atualizar.", .{who}, true),
                        proto.log_refused_soon => a.toast("O log de {s} não veio: o servidor só aceita um por minuto de cada um.", .{who}, false),
                        else => a.toast("{s} não manda o log (desligou nas configurações).", .{who}, false),
                    }
                    continue;
                },
                proto.notice_channel => if (n.extra == proto.notice_channel_needs_password and a.chan_req_len > 0) {
                    // o canal pede senha: o painel pergunta (e manda o mesmo pedido de novo)
                    @memcpy(a.chan_pw_for[0..a.chan_req_len], a.chan_req[0..a.chan_req_len]);
                    a.chan_pw_len = a.chan_req_len;
                    a.chan_pw_how = a.chan_req_how;
                    a.focus_chan_pw = true;
                },
                proto.notice_draw_off => {
                    a.draw_tile = null;
                    a.draw_active = false;
                },
                else => {},
            }
            const bad = n.kind == proto.notice_muted or n.kind == proto.notice_stream_stopped or n.kind == proto.notice_admin_off or n.kind == proto.notice_channel or n.kind == proto.notice_draw_off or n.kind == proto.notice_dm or n.kind == proto.notice_file_gone;
            var nb: [200]u8 = undefined;
            a.toast("{s}", .{i18n.server(n.textSlice(), &nb)}, bad);
        }
    }

    /// Liga/desliga a câmera (uma transmissão a mais, do tipo câmera).
    fn toggleCamera(a: *App) void {
        if (a.camera != null) {
            a.stopCamera();
            return;
        }
        const cl = a.client orelse return;
        a.ensureInCall();
        a.camera = Sharer.start(cl, a.cameraSettings()) catch {
            a.toast("Não consegui ligar a câmera.", .{}, true);
            return;
        };
    }

    fn cameraSettings(a: *App) sharer_mod.Settings {
        var st: sharer_mod.Settings = .{
            .kind = proto.kind_camera,
            .fps = 30,
            .quality = 55,
            .max_height = switch (a.cfg.camera_res) {
                0 => 480,
                1 => 720,
                else => 1080,
            },
            .cursor = false,
            .mode = .motion,
            .hardware = a.cfg.hardware,
            .audio = false,
            .clips = a.cfg.clips,
        };
        config.setStr(&st.camera_id, config.getStr(&a.cfg.camera_device));
        return st;
    }

    fn stopCamera(a: *App) void {
        if (a.camera) |cam| {
            if (!a.exiting) gl.delete(&cam.preview_tex);
            cam.stop();
            a.trim_at = c.igGetTime() + 2; // o encoder termina numa thread: devolve a memória depois
        }
        a.camera = null;
        if (a.focused == proto.streamId(0, proto.kind_camera)) a.focused = null;
    }

    /// "Sair" de quem hospeda fecha a sala pra todo mundo: pergunta antes.
    fn askLeave(a: *App) void {
        if (a.server) |s| {
            if (s.memberCount() > 1) {
                a.leave_confirm = true;
                return;
            }
        }
        a.leaveRoom();
    }

    fn stopSharing(a: *App) void {
        if (a.sharer != null) debuglog.line("parou de transmitir", .{});
        audio.mixer.self_mute.store(false, .monotonic);
        a.audio_err_shown = false;
        a.self_mute_shown = false;
        if (a.sharer) |s| {
            if (!a.exiting) gl.delete(&s.preview_tex);
            s.stop();
            a.trim_at = c.igGetTime() + 2;
        }
        a.sharer = null;
        a.auto_cap_seen = 0;
        a.auto_fps30_seen = false;
        a.crop = .{ 0, 0, 1, 1 };
        a.crop_tile = null;
        if (a.focused == 0) a.focused = null;
    }

    fn findView(a: *App, stream: u32) ?*View {
        for (a.views.items) |v| if (v.stream == stream) return v;
        return null;
    }

    fn watch(a: *App, stream: u32) void {
        debuglog.line("assistir {x}", .{stream});
        const cl = a.client orelse return;
        if (a.findView(stream) != null) return;
        const v = cl.watch(stream, if (a.cfg.clips) proto.watch_clips else 0) catch return;
        a.views.append(std.heap.c_allocator, v) catch {};
    }

    fn unwatch(a: *App, stream: u32) void {
        const cl = a.client orelse return;
        debuglog.line("parou de assistir {x}", .{stream});
        a.trim_at = c.igGetTime() + 2; // decoder e buffers da transmissão saem numa thread
        for (a.views.items, 0..) |v, i| {
            if (v.stream != stream) continue;
            if (v.clip) |cb| if (cb.recState().active) a.stopRecording(cb, "");
            freeViewGpu(v);
            cl.unwatch(v);
            _ = a.views.orderedRemove(i);
            break;
        }
        if (a.focused == stream) a.focused = null;
        if (a.tile_controls == stream) a.tile_controls = null;
        if (a.views.items.len == 0 and a.sharer == null) a.theater = false;
    }

    /// O monitor onde está o meio da janela (tela cheia vai pra ele, não pro principal).
    fn windowMonitor(a: *App) ?*c.GLFWmonitor {
        var wx: c_int = 0;
        var wy: c_int = 0;
        var ww: c_int = 0;
        var wh: c_int = 0;
        c.glfwGetWindowPos(a.window, &wx, &wy);
        c.glfwGetWindowSize(a.window, &ww, &wh);
        const cx = wx + @divTrunc(ww, 2);
        const cy = wy + @divTrunc(wh, 2);
        var n: c_int = 0;
        const mons = c.glfwGetMonitors(&n) orelse return c.glfwGetPrimaryMonitor();
        for (mons[0..@intCast(n)]) |m| {
            var mx: c_int = 0;
            var my: c_int = 0;
            c.glfwGetMonitorPos(m, &mx, &my);
            const mode = c.glfwGetVideoMode(m) orelse continue;
            if (cx >= mx and cy >= my and cx < mx + mode.*.width and cy < my + mode.*.height) return m;
        }
        return c.glfwGetPrimaryMonitor();
    }

    fn toggleFullscreen(a: *App) void {
        if (!a.fullscreen) {
            c.glfwGetWindowPos(a.window, &a.saved_win[0], &a.saved_win[1]);
            c.glfwGetWindowSize(a.window, &a.saved_win[2], &a.saved_win[3]);
            const mon = a.windowMonitor() orelse return;
            const mode = c.glfwGetVideoMode(mon) orelse return;
            c.glfwSetWindowMonitor(a.window, mon, 0, 0, mode.*.width, mode.*.height, mode.*.refreshRate);
            a.fullscreen = true;
        } else {
            c.glfwSetWindowMonitor(a.window, null, a.saved_win[0], a.saved_win[1], a.saved_win[2], a.saved_win[3], 0);
            a.fullscreen = false;
        }
    }

    // ------------------------------------------------------------- por frame

    /// Tela cheia ou cinema: com o mouse parado 2,5 s, os controles dos quadros
    /// e a seta somem; qualquer movimento ou clique traz de volta.
    fn updateIdleControls(a: *App, io: *c.ImGuiIO) void {
        const now = c.igGetTime();
        if (io.MouseDelta.x != 0 or io.MouseDelta.y != 0 or c.igIsMouseDown_Nil(0) or c.igIsMouseDown_Nil(1) or io.MouseWheel != 0) a.mouse_moved_at = now;
        const immersive = (a.theater or a.fullscreen) and a.screen == .room;
        const busy = a.share_modal or a.settings_modal or a.crop_tile != null or a.draw_tile != null or a.pointer_tile != null;
        const hide = immersive and !busy and now - a.mouse_moved_at > 2.5;
        // acorda a interface na hora de esconder (ela dorme quando nada muda)
        if (immersive and !hide) redrawIn(2.55 - (now - a.mouse_moved_at));
        if (hide != a.controls_hidden) {
            a.controls_hidden = hide;
            c.glfwSetInputMode(a.window, c.GLFW_CURSOR, if (hide) c.GLFW_CURSOR_HIDDEN else c.GLFW_CURSOR_NORMAL);
        }
    }

    /// Libera as texturas de uma transmissão (thread da UI).
    fn freeViewGpu(v: *View) void {
        if (yuv_renderer) |*r| {
            if (v.yuv.out != 0 and v.tex == v.yuv.out) v.tex = 0;
            v.yuv.deinit(r);
        }
        gl.delete(&v.tex);
    }

    /// Sobe pra GPU o que mudou nas transmissões (antes de desenhar).
    /// Latência de ponta a ponta: captura no transmissor → tela aqui.
    fn noteLatency(a: *App, v: *View, f: *const client_mod.Pic) void {
        const local = sync.nowUs();
        if (v.last_up_us != 0) v.t_gap.add(local - v.last_up_us);
        v.last_up_us = local;
        const cl = a.client orelse return;
        const now = cl.serverNowUs();
        if (now > f.ts and f.ts > 0) {
            v.t_lat.add(now - f.ts);
            const lat = @as(f32, @floatFromInt(now - f.ts)) / 1000.0;
            if (lat < 10_000) v.latency_ms = if (v.latency_ms == 0) lat else v.latency_ms * 0.9 + lat * 0.1;
        }
    }

    /// Tem transmissão aparecendo agora (alguma tela de quem assisto desenhada)?
    pub fn watchingVideo(a: *const App) bool {
        for (a.views.items) |v| if (v.disp_px_w > 0 and v.idleMs() < 2000) return true;
        return false;
    }

    /// Quadro só de vídeo: sobe as texturas novas e diz se o desenho anterior
    /// ainda serve (as mesmas texturas, do mesmo tamanho). false = refazer a interface.
    pub fn videoOnlyFrame(a: *App) bool {
        const Snap = struct { tex: u32, w: u32, h: u32, ow: u32, oh: u32 };
        var before: [16]Snap = undefined;
        const n = a.views.items.len;
        if (n > before.len or n == 0) return false;
        for (a.views.items, 0..) |v, i| before[i] = .{ .tex = v.tex, .w = v.tex_w, .h = v.tex_h, .ow = v.yuv.ow, .oh = v.yuv.oh };
        var prev_before: [2]u32 = .{ 0, 0 };
        for ([_]?*Sharer{ a.sharer, a.camera }, 0..) |maybe, i| if (maybe) |s| {
            prev_before[i] = s.preview_tex;
        };
        a.uploadTexturesMode(true);
        if (a.views.items.len != n) return false;
        for (a.views.items, 0..) |v, i| {
            const b = before[i];
            if (v.tex != b.tex or v.tex_w != b.w or v.tex_h != b.h or v.yuv.ow != b.ow or v.yuv.oh != b.oh) return false;
        }
        for ([_]?*Sharer{ a.sharer, a.camera }, 0..) |maybe, i| if (maybe) |s| {
            if (s.preview_tex != prev_before[i]) return false;
        };
        return true;
    }

    fn uploadTextures(a: *App) void {
        a.uploadTexturesMode(false);
    }

    fn uploadTexturesMode(a: *App, video_only: bool) void {
        var fw: c_int = 0;
        var fh: c_int = 0;
        c.glfwGetFramebufferSize(a.window, &fw, &fh);
        a.fb_viewport = .{ 0, 0, fw, fh };
        // NVIDIA: o quadro do NVDEC vai direto pra textura (cudagl.c). Só liga
        // quando tem o que assistir: reter o contexto CUDA custa memória
        if (!a.cuda_probed and a.views.items.len > 0 and client_mod.gpu_yuv.load(.acquire)) {
            a.cuda_probed = true;
            gl.initCuda();
            client_mod.gpu_interop.store(gl.cudagl != null, .release);
            if (debuglog.on()) debuglog.line("NVDEC direto pra textura: {s}", .{if (gl.cudagl != null) "sim" else "não (sem NVIDIA/CUDA)"});
        }
        for (a.views.items) |v| {
            // minimizado: só o que aparece numa janela flutuante (o resto fica
            // marcado e sobe quando a janela voltar)
            if (a.iconified and a.findPip(v.stream) == null) continue;
            // pega o quadro novo (só a troca é travada; o upload não segura o decode)
            v.mutex.lock();
            const took = v.fresh;
            if (took) std.mem.swap(client_mod.Pic, &v.ready, &v.front);
            v.fresh = false;
            v.mutex.unlock();
            const f = &v.front;
            // em que tamanho (pixels) o vídeo apareceu no quadro passado: 0 = não apareceu
            // só vídeo: o tamanho do último desenho completo (nada foi desenhado agora)
            const want_w = if (video_only) v.last_disp_w else v.disp_px_w;
            const want_h = if (video_only) v.last_disp_h else v.disp_px_h;
            if (!video_only) {
                v.last_disp_w = want_w;
                v.last_disp_h = want_h;
                v.disp_px_w = 0;
                v.disp_px_h = 0;
                a.reportViewSize(v, want_h);
            }
            if (f.w == 0) continue;
            if (took) v.gl_stale = true;
            if (f.layout != .rgba) {
                // planos YUV: a GPU converte, no tamanho em que aparece (um 1080p
                // num quadradinho não converte 1080p); quem não aparece fica pra depois
                const r = &(yuv_renderer orelse continue);
                if (want_w == 0 and v.tex != 0) {
                    if (took) a.noteLatency(v, f);
                    continue;
                }
                const tw = @min(if (want_w == 0) f.w else want_w, f.w);
                const th = @min(if (want_h == 0) f.h else want_h, f.h);
                // cresceu (ou encolheu bastante) com a imagem parada: converte de novo sem subir nada
                const resize = v.yuv.ow == 0 or tw > v.yuv.ow + v.yuv.ow / 16 or tw < v.yuv.ow * 3 / 4;
                if (!v.gl_stale and !resize and v.tex != 0) continue;
                if (v.gl_stale) {
                    if (f.layout == .nv12_dev) {
                        const db = f.dev orelse continue;
                        if (!r.uploadDevice(&v.yuv, db.ptr, db.uv(), db.pitch, f.w, f.h)) {
                            // a cópia placa→textura falhou: daqui pra frente pela CPU
                            client_mod.gpu_interop.store(false, .release);
                            continue;
                        }
                    } else r.upload(&v.yuv, f.data, f.w, f.h, f.layout == .nv12);
                    v.gl_stale = false;
                }
                if (v.tex != 0 and v.tex != v.yuv.out) gl.delete(&v.tex);
                if (r.convert(&v.yuv, tw, th, a.fb_viewport)) {
                    v.tex = v.yuv.out;
                    v.tex_w = f.w;
                    v.tex_h = f.h;
                }
                if (took) a.noteLatency(v, f);
                continue;
            }
            if (!took and v.tex != 0) continue;
            v.gl_stale = false;
            if (f.w != v.tex_w or f.h != v.tex_h or v.tex == 0 or v.tex == v.yuv.out) {
                if (v.tex == v.yuv.out) v.tex = 0;
                gl.upload(&v.tex, f.data, f.w, f.h, gl.RGBA);
                v.tex_w = f.w;
                v.tex_h = f.h;
            } else {
                gl.uploadRect(v.tex, f.data, f.w, 0, 0, f.w, f.h, gl.RGBA);
            }
            a.noteLatency(v, f);
        }
        for ([_]?*Sharer{ a.sharer, a.camera }) |maybe| {
            const s = maybe orelse continue;
            // minimizado: a miniatura fica marcada e sobe quando a janela voltar
            // (subir sem trocar a tela acumula memória no driver: o log do Ryzen
            // foi de 200 MB pra 900 MB em 90 s minimizado)
            if (a.iconified) continue;
            s.mutex.lock();
            defer s.mutex.unlock();
            if (s.preview_new and s.preview.len > 0) {
                a.preview_uploads += 1;
                const fmt = if (s.preview_bgr) gl.BGRA else gl.RGBA;
                // mesmo tamanho: atualiza a textura no lugar (sem realocar na GPU)
                if (s.preview_tex != 0 and s.preview_tex_w == s.preview_w and s.preview_tex_h == s.preview_h) {
                    gl.uploadRect(s.preview_tex, s.preview, s.preview_w, 0, 0, s.preview_w, s.preview_h, fmt);
                } else {
                    gl.upload(&s.preview_tex, s.preview, s.preview_w, s.preview_h, fmt);
                    s.preview_tex_w = s.preview_w;
                    s.preview_tex_h = s.preview_h;
                }
                s.preview_new = false;
            }
        }
    }

    /// Diz pro servidor em que altura essa transmissão aparece (quem transmite
    /// manda no maior tamanho entre quem assiste). Degraus fixos, e só desce
    /// depois de 3 s menor (redimensionar a janela não fica trocando a
    /// resolução de quem transmite); sobe na hora.
    fn reportViewSize(a: *App, v: *View, shown_h: u32) void {
        const cl = a.client orelse return;
        const now = sync.nowMs();
        const tiers = [_]u16{ 360, 480, 540, 720, 900, 1080, 1440, 2160 };
        var q: u16 = proto.view_full;
        for (tiers) |t| if (shown_h <= t) {
            q = t;
            break;
        };
        // gravando: quer tudo (a gravação sai no tamanho que chega)
        if (v.clip) |cb| if (cb.recState().active) {
            q = proto.view_full;
        };
        if (q >= v.view_sent_h) {
            v.view_lower_since_ms = 0;
            v.view_peak_h = 0;
            if (q > v.view_sent_h) {
                v.view_sent_h = q;
                cl.sendViewSize(v.stream, q);
            }
            return;
        }
        // menor: espera ficar assim um tempo, e aí pede o maior visto nesse tempo
        if (v.view_lower_since_ms == 0) v.view_lower_since_ms = now;
        v.view_peak_h = @max(v.view_peak_h, q);
        if (now - v.view_lower_since_ms >= 3000) {
            v.view_sent_h = @intCast(v.view_peak_h);
            cl.sendViewSize(v.stream, v.view_sent_h);
            v.view_lower_since_ms = 0;
            v.view_peak_h = 0;
        } else redrawIn(0.5); // reavalia mesmo com a interface parada
    }

    fn checkState(a: *App) void {
        const cl = a.client orelse return;
        cl.mutex.lock();
        const st = cl.status;
        const deny = cl.deny_code;
        cl.mutex.unlock();
        // recusado por app velho demais (--versao-minima): procura a atualização
        // na hora (o botão Atualizar aparece do lado da engrenagem)
        if (st == .failed and deny == proto.deny_outdated and !a.update_hint) a.noteOutdated("");
        if (st == .connected and !a.was_connected) {
            a.was_connected = true;
            // a sala está numa versão mais nova que a minha: procura a atualização agora
            const sv = cl.server_version[0..cl.server_version_len];
            if (proto.parseVersion(sv)) |srv_v| if (proto.parseVersion(version_string)) |mine| {
                if (proto.versionLess(mine, srv_v)) a.noteOutdated(sv);
            };
            // provou quem é: da próxima vez nesse endereço, tem que ser o mesmo
            if (cl.id_state == .verified and a.server == null) known.remember(a.conn_addrs[0..a.conn_addrs_len], &cl.server_fp);
            // entrou numa sala dos outros: vai pras recentes da tela inicial
            if (a.server == null and a.reconnect.attempt == 0) {
                cl.mutex.lock();
                var rb: [64]u8 = undefined;
                const rn_len = @min(cl.room_name_len, rb.len);
                @memcpy(rb[0..rn_len], cl.room_name[0..rn_len]);
                var chb: [proto.channel_name_max]u8 = undefined;
                const ch_len = @min(cl.chan_name_len, chb.len);
                @memcpy(chb[0..ch_len], cl.chan_name[0..ch_len]);
                cl.mutex.unlock();
                recent.remember(config.getStr(&a.cfg.join_addr), config.getStr(&a.cfg.join_pass), chb[0..ch_len], rb[0..rn_len]);
            }
            if (cl.viaTarget()) |t| {
                const lbl = std.fmt.bufPrint(&a.connect_label, "{s}{s}{s}:{d}", .{
                    if (std.mem.findScalar(u8, t.hostSlice(), ':') != null) "[" else "", t.hostSlice(),
                    if (std.mem.findScalar(u8, t.hostSlice(), ':') != null) "]" else "", t.port,
                }) catch "";
                a.connect_label_len = lbl.len;
            }
            if (a.reconnect.attempt == 0) {
                a.mic_wanted = a.cfg.mic_on_join;
                a.applyVoice("entrou na sala");
            }
            if (a.reconnect.attempt > 0) {
                a.finishReconnect();
            } else if (a.auto_share and a.sharer == null) {
                a.n_sources = @intCast(c.cap_list_sources(&a.sources, a.sources.len));
                a.startSharing();
            }
        }
        if (st == .connected) {
            const g = cl.channel_gen.load(.acquire);
            if (g != a.chan_gen_seen) {
                a.chan_gen_seen = g;
                a.onChannelChanged(cl);
            }
            a.laterChannel(cl);
            a.applyRewatch(cl);
            a.watchMembers(cl);
            a.notifyChat(cl);
        }
        if (a.auto_watch and st == .connected) {
            var want: [32]u32 = undefined;
            var n_want: usize = 0;
            cl.mutex.lock();
            for (cl.members.items) |*m| {
                if (m.id == cl.my_id) continue;
                for ([_]u8{ proto.kind_screen, proto.kind_camera }) |k| {
                    if (m.live(k) and n_want < want.len) {
                        want[n_want] = proto.streamId(m.id, k);
                        n_want += 1;
                    }
                }
            }
            cl.mutex.unlock();
            for (want[0..n_want]) |id| {
                if (std.mem.findScalar(u32, a.auto_watched[0..a.n_auto_watched], id) != null) continue;
                if (a.n_auto_watched < a.auto_watched.len) {
                    a.auto_watched[a.n_auto_watched] = id;
                    a.n_auto_watched += 1;
                }
                if (a.findView(id) == null) a.watch(id);
            }
        }
        if (st == .failed) {
            cl.mutex.lock();
            const final = cl.final;
            cl.mutex.unlock();
            // queda de rede depois de ter entrado (ou durante uma reconexão): tenta de novo sozinho
            const retry = !final and a.server == null and (a.was_connected or a.reconnect.attempt > 0);
            if (retry and a.reconnect.attempt < max_reconnect) {
                if (!a.reconnect.waiting) a.scheduleReconnect();
                if (c.igGetTime() >= a.reconnect.at) a.doReconnect();
                return;
            }
            if (!a.was_connected) {
                // não conectou: volta pra tela inicial com o erro
                a.setHomeError(if (a.reconnect.attempt > 0) tr("Não consegui reconectar na sala.") else cl.errSlice());
                // identidade mudou desde a última vez: dá pra confiar na nova (botão)
                if (cl.id_state == .mismatch and cl.tofu) {
                    a.trust_fp = cl.server_fp;
                    a.trust_fp_len = crypto.fp_len;
                }
                a.leaveRoom();
                return;
            }
        }
        if (st == .connected) {
            a.handleNotices(cl);
            a.collectLogs(cl);
        }
        if (a.camera) |cam| {
            cam.mutex.lock();
            const cst = cam.state;
            cam.mutex.unlock();
            if (cst == .failed) {
                var eb: [300]u8 = undefined;
                a.toast("A câmera parou: {s}", .{i18n.dynamic(cam.errSlice(), &eb)}, true);
                a.stopCamera();
            }
        }
        // transmissão falhou?
        if (a.sharer) |s| {
            s.mutex.lock();
            const sst = s.state;
            const hears_self = s.audio_on and s.audio_hears_self;
            var audio_err: [160]u8 = s.audio_err;
            s.mutex.unlock();
            // captura que escuta o próprio app (Linux sem PipeWire, Windows antigo):
            // silencia o que você assiste, senão quem assiste ouviria eco
            audio.mixer.self_mute.store(hears_self, .monotonic);
            if (hears_self and !a.self_mute_shown) {
                // antes o som da sala simplesmente parava ao começar a transmitir
                a.self_mute_shown = true;
                debuglog.line("a captura do som pega o próprio telinha: o som da sala fica mudo enquanto transmite", .{});
                a.toast("O Windows não deixou separar o som do telinha: enquanto você transmite com som, o que você ouve da sala fica mudo (senão quem assiste ouviria eco).", .{}, true);
            }
            // qualidade automática mudou a resolução: avisa quem transmite
            const cap = s.auto_cap.load(.acquire);
            if (cap != a.auto_cap_seen) {
                const from = s.auto_from.load(.acquire);
                if (s.auto_reverted.load(.acquire)) {
                    // placa dividida com o jogo e afins: menos pixels não aliviou
                    if (cap != 0)
                        a.toast("Baixar a resolução não aliviou o PC (o gargalo é outro): voltou pra {d}p.", .{cap}, false)
                    else
                        a.toast("Baixar a resolução não aliviou o PC (o gargalo é outro): voltou pra resolução escolhida.", .{}, false);
                } else if (cap != 0 and cap > from) {
                    // subindo de volta aos poucos (antes dizia "não estava dando conta")
                    a.toast("Folgou: a transmissão subiu pra {d}p.", .{cap}, false);
                } else if (cap != 0) {
                    a.toast("O PC não estava dando conta de {d}p no fps escolhido: transmitindo em {d}p (volta sozinho quando folgar).", .{ from, cap }, false);
                } else a.toast("Folgou: a transmissão voltou pra resolução escolhida.", .{}, false);
                debuglog.line("qualidade automática: {d}p -> {d}p (0 = a escolhida){s}", .{ from, cap, if (s.auto_reverted.load(.acquire)) ", descer não adiantou" else "" });
                a.auto_cap_seen = cap;
            }
            // a janela transmitida fechou (o LoL fecha a da partida no fim):
            // a transmissão continua e volta sozinha quando ela (ou o cliente) aparecer
            const waiting = s.source_wait.load(.acquire);
            if (waiting != a.source_wait_seen) {
                a.source_wait_seen = waiting;
                if (waiting)
                    a.toast("A janela que você transmite fechou: a transmissão continua com a última imagem e volta sozinha quando ela (ou o jogo) abrir de novo.", .{}, false)
                else
                    a.toast("A janela voltou: transmitindo de novo.", .{}, false);
                if (a.n_toasts > 0) a.toasts[a.n_toasts - 1].until = c.igGetTime() + 9;
            }
            const fps30 = s.auto_fps30.load(.acquire);
            if (fps30 != a.auto_fps30_seen) {
                a.auto_fps30_seen = fps30;
                if (fps30)
                    a.toast("O PC não estava dando conta de 60 q/s: transmitindo a 30, na mesma resolução (volta sozinho quando folgar).", .{}, false)
                else
                    a.toast("Folgou: a transmissão voltou pra 60 q/s.", .{}, false);
                debuglog.line("qualidade automática: fps automático {s}", .{if (fps30) "60 -> 30" else "30 -> 60"});
            }
            if (!a.audio_err_shown and audio_err[0] != 0) {
                a.audio_err_shown = true;
                var eb: [300]u8 = undefined;
                a.toast("Transmitindo sem áudio: {s}", .{i18n.dynamic(std.mem.sliceTo(&audio_err, 0), &eb)}, true);
            }
            if (sst == .failed) {
                var eb: [300]u8 = undefined;
                a.toast("A transmissão parou: {s}", .{i18n.dynamic(s.errSlice(), &eb)}, true);
                a.stopSharing();
            } else if (sst == .stopped) {
                // parou sem a UI pedir (quando a UI para, a.sharer já vira null):
                // retoma sozinho, no máximo 3 vezes por minuto
                debuglog.line("a transmissão parou sozinha (motivo {s}); retomando", .{@tagName(s.stop_reason.load(.acquire))});
                a.stopSharing();
                const now = c.igGetTime();
                if (now - a.share_restart_window > 60) {
                    a.share_restarts = 0;
                    a.share_restart_window = now;
                }
                a.share_restarts += 1;
                if (a.share_restarts <= 3) {
                    a.toast("A transmissão caiu; retomando…", .{}, false);
                    a.startSharing();
                } else a.toast("A transmissão caiu várias vezes seguidas; parei de tentar.", .{}, true);
            }
        }
        // para de assistir quem parou de transmitir
        cl.mutex.lock();
        var i: usize = a.views.items.len;
        var gone: [32]u32 = undefined;
        var n_gone: usize = 0;
        while (i > 0) {
            i -= 1;
            const v = a.views.items[i];
            const live = for (cl.members.items) |*m| {
                if (m.id == v.member()) break m.live(v.kind());
            } else false;
            if (!live and n_gone < gone.len) {
                gone[n_gone] = v.stream;
                n_gone += 1;
            }
        }
        cl.mutex.unlock();
        for (gone[0..n_gone]) |o| a.unwatch(o);
    }

    /// "Chamar a galera de fora": a porta no roteador não deu (roteador sem
    /// UPnP/NAT-PMP, operadora com CGNAT) → o link público sozinho.
    fn callOutStep(a: *App) void {
        if (!a.call_out) return;
        const m = a.upnp orelse {
            a.call_out = false;
            return;
        };
        switch (m.status().state) {
            .working => redrawIn(0.5),
            .ready => a.call_out = false,
            .failed => {
                a.call_out = false;
                debuglog.line("chamar a galera de fora: porta no roteador não deu, ligando o link público", .{});
                a.stopUpnp();
                a.startTunnel();
                a.toast("A porta no roteador não deu: liguei o link público.", .{}, false);
            },
        }
    }

    /// Convite de um link clicado com esta janela aberta: entra (ou, numa
    /// sala, deixa no campo de entrar e avisa) e traz a janela pra frente.
    fn takeLinkInvite(a: *App) void {
        var ib: [1025]u8 = undefined;
        const inv = single.take(&ib) orelse return;
        c.glfwRestoreWindow(a.window);
        c.glfwFocusWindow(a.window);
        c.glfwRequestWindowAttention(a.window);
        debuglog.line("convite recebido de um link clicado", .{});
        config.setStr(&a.cfg.join_addr, inv);
        if (a.client == null and a.server == null) {
            a.joinRoom();
        } else a.toast("Convite recebido. Pra entrar nessa sala, saia desta: ele fica no campo de entrar.", .{}, false);
    }

    /// O que vai no relatório de travamento como "agora:" (só formata quando
    /// muda: transmitindo, por qual encoder, quantas transmissões assistindo).
    fn updateCrashContext(a: *App) void {
        var h = std.hash.Wyhash.init(0);
        const in_room = a.client != null;
        h.update(std.mem.asBytes(&in_room));
        if (a.sharer) |s| {
            h.update(std.mem.asBytes(&s.state));
            h.update(s.encoder_name);
            h.update(std.mem.asBytes(&s.w));
        }
        if (a.camera) |s| h.update(std.mem.asBytes(&s.state));
        const nv = a.views.items.len;
        h.update(std.mem.asBytes(&nv));
        for (a.views.items) |v| h.update(v.decoder_name);
        const sig = h.final();
        if (sig == a.crash_ctx_sig) return;
        a.crash_ctx_sig = sig;
        var b: [256]u8 = undefined;
        var w: std.Io.Writer = .fixed(&b);
        w.print("{s}", .{if (in_room) "na sala" else "na tela inicial"}) catch {};
        if (a.sharer) |s| w.print(", transmitindo {d}x{d} ({s}, {s})", .{ s.w, s.h, @tagName(s.state), s.encoder_name }) catch {};
        if (a.camera) |s| w.print(", câmera ({s})", .{@tagName(s.state)}) catch {};
        if (nv > 0) {
            w.print(", assistindo {d}:", .{nv}) catch {};
            for (a.views.items) |v| w.print(" {s}", .{v.decoder_name}) catch {};
        }
        crash.setContext(w.buffered());
    }

    pub fn frame(a: *App) void {
        a.frame_no += 1;
        fx.beginFrame(c.igGetTime());
        // alguma animação (botão, painel, aviso) ainda andando: o próximo quadro vem logo
        defer if (fx.moving) redrawIn(1.0 / 60.0);
        // log pela sala: vale a conexão de agora (se conectado)
        debuglog.room_send = roomLogSend;
        setRoomLogClient(if (a.client) |cl| (if (cl.isConnected()) cl else null) else null);
        // escolhendo o recorte mas o quadro sumiu (outra transmissão em destaque, foi pra outra tela): cancela
        if (a.crop_tile != null and a.frame_no > a.crop_seen_frame + 2) a.cancelCrop();
        // algo grande parou (transmissão, câmera, sala, transmissão assistida):
        // a memória livre volta pro sistema
        if (a.trim_at > 0 and c.igGetTime() >= a.trim_at) {
            a.trim_at = 0;
            sync.trimMemory();
        } else if (a.trim_at > 0) redrawIn(a.trim_at - c.igGetTime());
        audio.mixer.housekeep(); // saída de som parada depois de 5 s de silêncio (e nova tentativa se não abriu)
        // a saída de som não abriu: no log sempre, e um aviso na primeira vez
        const aerr = audio.mixer.err_gen.load(.acquire);
        if (aerr != a.audio_err_seen) {
            var eb: [256]u8 = undefined;
            const why = audio.mixer.lastError(&eb);
            debuglog.line("saída de som não abriu ({d}ª vez): {s}", .{ aerr, why });
            if (a.audio_err_seen == 0) a.toast("Não consegui abrir a saída de som ({s}). Tento de novo sozinho.", .{why}, true);
            a.audio_err_seen = aerr;
        }
        a.updateCrashContext();
        a.takeLinkInvite();
        a.callOutStep();
        // os tempos por quadro só são medidos com o log ou o diagnóstico aberto
        trace.enabled.store(debuglog.on() or a.diag_stream != null, .monotonic);
        if (debuglog.on()) a.debugTick() else if (a.diag_stream != null) a.diagTick();
        a.pollPttKey();
        a.pollHotkeys();
        // tema/zoom mudados (configurações, arquivo CSS): aplica aqui, antes de
        // qualquer janela empilhar estilo (senão o Pop devolveria o antigo)
        if (a.takeCssFile()) a.theme_dirty = true;
        a.watchThemeFile();
        if (a.theme_dirty) {
            a.theme_dirty = false;
            a.applyTheme();
            a.chat_h.clearRetainingCapacity(); // fonte nova: as alturas das mensagens mudam
        }
        if (a.zoom_dirty) {
            a.zoom_dirty = false;
            setZoom(@as(f32, @floatFromInt(a.cfg.ui_zoom)) / 100);
            a.chat_h.clearRetainingCapacity();
        }
        if (a.save_at != 0 and c.igGetTime() >= a.save_at) {
            a.save_at = 0;
            config.save(&a.cfg);
        }
        if (a.client) |cl| if (c.igGetTime() > a.draw_prune_at) {
            a.draw_prune_at = c.igGetTime() + 2;
            cl.pruneStrokes(sync.nowUs(), stroke_life_us);
        };
        a.checkClipJobs();
        a.checkPrintJob();
        a.checkChatImages();
        a.n_tile_rects = 0;
        a.n_member_rects = 0;
        a.n_live_rects = 0;
        a.strokes_drawn = 0;
        a.checkState();
        a.uploadTextures();

        if (c.igIsKeyPressed_Bool(c.ImGuiKey_F11, false)) a.toggleFullscreen();
        // atalhos de voz (fora de campo de texto): Ctrl+M microfone, Ctrl+D surdo
        const io = c.igGetIO_Nil();
        a.updateIdleControls(io);
        if (a.screen == .room and io.*.KeyCtrl and !io.*.WantTextInput) {
            // se alguém pôs exatamente Ctrl+M (Ctrl+D) como atalho dessa mesma
            // ação, quem cuida é o atalho: os dois juntos ligariam e desligariam
            // no mesmo aperto
            if (c.igIsKeyPressed_Bool(c.ImGuiKey_M, false) and !a.hotkeyIsCtrl(.mic, c.GLFW_KEY_M)) a.toggleMic("Ctrl+M");
            if (c.igIsKeyPressed_Bool(c.ImGuiKey_D, false) and !a.hotkeyIsCtrl(.deaf, c.GLFW_KEY_D)) a.toggleDeaf("Ctrl+D");
        }
        // o painel do lado (chat e pessoas): vale até digitando no chat (Ctrl+J
        // com o cursor na caixa fecha o chat)
        if (a.screen == .room and io.*.KeyCtrl) {
            if (c.igIsKeyPressed_Bool(c.ImGuiKey_J, false)) a.togglePanel(0);
            if (c.igIsKeyPressed_Bool(c.ImGuiKey_B, false)) a.togglePanel(1);
        }
        if (a.screen == .room and c.igIsKeyPressed_Bool(c.ImGuiKey_F1, false)) a.help_open = !a.help_open;
        // Esc com uma janela aberta (configurações, recorte) é dela: não sai da tela cheia
        if (c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false) and !a.share_modal and !a.settings_modal and a.crop_tile == null) {
            if (a.fullscreen) a.toggleFullscreen();
            a.theater = false;
        }

        const vp = c.igGetMainViewport();
        c.igSetNextWindowPos(vp.*.Pos, 0, v2(0, 0));
        c.igSetNextWindowSize(vp.*.Size, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, if (a.screen == .home) col.bg_dark else col.bg_main);
        const flags = c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoBringToFrontOnFocus | c.ImGuiWindowFlags_NoScrollWithMouse;
        _ = c.igBegin("telinha", null, flags);
        c.igPopStyleColor(1);
        c.igPopStyleVar(2);
        switch (a.screen) {
            .home => a.drawHome(vp.*.Size),
            .room => a.drawRoom(vp.*.Size),
        }
        if (a.crash_prompt and !a.settings_modal and !a.share_modal and !a.leave_confirm) a.drawCrashPrompt();
        a.updateTick();
        const busy = a.settings_modal or a.share_modal or a.leave_confirm or a.crash_prompt;
        if (a.update_modal and !busy) a.drawUpdateModal() else if (a.whatsnew and !busy and !a.update_modal) a.drawWhatsNew();
        a.watchCrashSend();
        if (a.screen == .room) a.drawDiag(vp.*.Size) else a.diag_stream = null;
        a.drawToasts(vp.*.Size);
        a.drawCrt(vp.*.Size);
        c.igEnd();
    }

    // ------------------------------------------------------------------ home

    /// Tem um convite telinha:// copiado? Preenche "Entrar numa sala" sozinho
    /// (sem entrar: a pessoa confere e clica). Olha ao abrir a tela inicial e
    /// quando a janela volta a ficar em foco (copiou o convite em outro app).
    fn pasteInvite(a: *App) void {
        const focused = c.glfwGetWindowAttrib(a.window, c.GLFW_FOCUSED) != 0;
        const gained = focused and !a.was_focused;
        a.was_focused = focused;
        if (a.home_seen and !gained) return;
        a.home_seen = true;
        const raw: [*c]const u8 = c.glfwGetClipboardString(a.window);
        if (raw == null) return;
        const board = std.mem.trim(u8, std.mem.span(raw), " \t\r\n");
        // o link https da página de convite também vale
        var db: [1024]u8 = undefined;
        const txt = connect_mod.fromWebLink(board, &db) orelse board;
        if (!std.mem.startsWith(u8, txt, "telinha://") or board.len > a.pasted.len) return;
        if (std.mem.eql(u8, board, a.pasted[0..a.pasted_len])) return; // esse já foi colado
        @memcpy(a.pasted[0..board.len], board);
        a.pasted_len = board.len;
        a.takeInvite(txt);
        a.home_error_len = 0;
        a.paste_hint_until = c.igGetTime() + 8;
    }

    /// Põe um convite nos campos de entrar (o endereço à vista; senha, canal e
    /// impressão do servidor guardados).
    fn takeInvite(a: *App, txt: []const u8) void {
        const inv = connect_mod.splitInvite(txt);
        config.setStr(&a.cfg.join_addr, inv.addrs);
        config.setStr(&a.cfg.join_pass, inv.password orelse "");
        config.setStr(&a.cfg.join_channel, inv.channel orelse "");
        config.setStr(&a.cfg.join_fp, inv.fingerprint orelse "");
        config.setStr(&a.cfg.join_fp_for, if (inv.fingerprint != null) inv.addrs else "");
        a.home_tab = 0;
    }

    /// Convite colado no campo do nome (a senha ia virar o nome, à vista de
    /// todo mundo): vai pro endereço e o nome fica vazio.
    fn nameIsInvite(a: *App) void {
        if (c.igIsItemActive()) return; // ainda digitando: confere quando sair do campo
        const name = std.mem.trim(u8, std.mem.sliceTo(&a.cfg.name, 0), " \t\r\n");
        const web = std.mem.indexOf(u8, name, "/j/#i=") != null; // o link https da página de convite
        if (!std.ascii.startsWithIgnoreCase(name, "telinha://") and !web) return;
        // o campo do nome é curto: se o convite não coube inteiro, não dá pra usar
        // (o campo usa name.len - 1 bytes com o zero: cheio = pode ter cortado;
        // aí vale o da área de transferência, se for o mesmo convite inteiro)
        const len = std.mem.indexOfScalar(u8, &a.cfg.name, 0) orelse a.cfg.name.len;
        var full: []const u8 = if (len < a.cfg.name.len - 2) name else "";
        if (full.len == 0) if (@as(?[*:0]const u8, c.glfwGetClipboardString(a.window))) |cb| {
            const t = std.mem.trim(u8, std.mem.span(cb), " \t\r\n");
            if (std.mem.startsWith(u8, t, name)) full = t;
        };
        var wb: [1024]u8 = undefined;
        if (full.len > 0) a.takeInvite(connect_mod.fromWebLink(full, &wb) orelse full);
        config.setStr(&a.cfg.name, "");
        a.toast("Isso é o convite: ele vai no endereço da sala. Escolha um nome.", .{}, true);
    }

    /// Tela inicial: em janela larga, uma vitrine animada (uma "telinha" com
    /// gente assistindo) na esquerda e o cartão de entrar/criar na direita;
    /// em janela estreita, só o cartão. A animação só roda com o telinha em
    /// foco e as animações ligadas (Aparência); sem isso a tela fica parada.
    /// "Clima da sala": a cor de baixo do palco. A cada 3 s olha a sala (quieta,
    /// gente falando, música ou chuva de reações) e, se mudou, troca de tom em
    /// 0,5 s; fora isso é uma cor parada (nada redesenha por causa dela).
    fn moodColor(a: *App, cl: *Client) u32 {
        if (!a.cfg.mood or a.cfg.eco) return col.bg_dark;
        const now = c.igGetTime();
        if (now >= a.mood_next) {
            a.mood_next = now + 3;
            const v = cl.recentVoices(3_000_000);
            cl.mutex.lock();
            const reacts = cl.chat_react_gen -% a.mood_react_gen;
            const msgs = cl.chat_count -% a.mood_chat_count;
            a.mood_react_gen = cl.chat_react_gen;
            a.mood_chat_count = cl.chat_count;
            cl.mutex.unlock();
            // som de transmissão tocando conta como música
            var stream_sound = false;
            const now_us = sync.nowUs();
            for (a.views.items) |vw| if (vw.audio_registered and vw.audio_ring.last_write_us != 0 and now_us -| vw.audio_ring.last_write_us < 3_000_000 and vw.audio_ring.level > 0.02) {
                stream_sound = true;
            };
            const level: u8 = if (v.bot or stream_sound or reacts >= 3) 2 else if (v.people > 0 or msgs >= 3) 1 else 0;
            if (level != a.mood_level) {
                a.mood_from = a.moodNow(now);
                a.mood_level = level;
                a.mood_t0 = now;
            }
            redrawIn(3.0);
        }
        return a.moodNow(now);
    }

    fn moodNow(a: *App, now: f64) u32 {
        const tints = [_]u32{ rgba(0x2563eb, 255), rgba(0x9333ea, 255), rgba(0xd946ef, 255) }; // calma, conversa, festa
        const target = lerpColor(col.bg_dark, tints[a.mood_level], 0.16);
        const k: f32 = @floatCast(std.math.clamp((now - a.mood_t0) / 0.5, 0, 1));
        if (k < 1) redrawIn(1.0 / 30.0); // só durante a troca
        return lerpColor(if (a.mood_from == 0) target else a.mood_from, target, k);
    }

    /// Animações valendo (desligadas no modo econômico).
    fn animOn(a: *const App) bool {
        return a.cfg.animations and !a.cfg.eco;
    }

    fn drawHome(a: *App, size: c.ImVec2_c) void {
        a.pasteInvite();
        const d = drawList();
        const now = c.igGetTime();
        // voltou pra tela inicial (abriu o app, saiu da sala): entrada animada
        if (a.home_last_frame + 1 != a.frame_no or !a.recent_loaded) {
            a.home_enter_at = now;
            a.n_recent = recent.load(&a.recent);
            a.recent_loaded = true;
        }
        a.home_last_frame = a.frame_no;
        // anima só com alguém mexendo (12 s depois do último movimento ou com
        // um campo em uso), em foco; parada, a tela congela onde estava e o
        // telinha volta a dormir até o próximo evento
        const io = c.igGetIO_Nil();
        // (sem igIsAnyItemActive: um campo com foco mantinha a vitrine a 30 q/s
        // pra sempre; digitar continua animando)
        const active = now - a.mouse_moved_at < 12 or io.*.InputQueueCharacters.Size > 0;
        const animate = a.animOn() and !a.away() and active;
        if (animate) a.home_anim_t += @min(io.*.DeltaTime, 0.1);
        const t = a.home_anim_t;
        const enter = if (a.animOn()) easeOut(@floatCast(std.math.clamp((now - a.home_enter_at) / 0.55, 0, 1))) else 1;
        // indicador da aba deslizando
        const tab_goal: f32 = @floatFromInt(a.home_tab);
        if (!a.animOn()) a.home_tab_anim = tab_goal;
        a.home_tab_anim += (tab_goal - a.home_tab_anim) * @min(1, io.*.DeltaTime * 14);
        if (@abs(tab_goal - a.home_tab_anim) < 0.002) a.home_tab_anim = tab_goal;
        const switching = a.home_tab_anim != tab_goal or (a.animOn() and now - a.home_switch_at < 0.3);
        if (animate) redrawIn(1.0 / 30.0) else if (enter < 1 or switching) redrawIn(0.016);

        // fundo: o degradê do tema e três brilhos que passeiam devagar
        c.ImDrawList_AddRectFilledMultiColor(d, v2(0, 0), size, col.home_grad[0], col.home_grad[1], col.home_grad[2], col.home_grad[3]);
        drawPattern(d, 0, 0, size.x, size.y);
        glow(d, v2(size.x * (0.22 + 0.05 * @sin(t * 0.13)), size.y * (0.30 + 0.06 * @cos(t * 0.11))), S(360), col.blurple, 60);
        glow(d, v2(size.x * (0.78 + 0.04 * @cos(t * 0.09)), size.y * (0.78 + 0.05 * @sin(t * 0.12))), S(300), col.green, 30);
        glow(d, v2(size.x * (0.55 + 0.06 * @sin(t * 0.07 + 2)), size.y * (0.05 + 0.04 * @sin(t * 0.1))), S(240), col.red, 22);

        const wide = size.x >= S(1000) and size.y >= S(600);
        const card_w = if (wide) S(420) else @min(S(440), size.x - S(32));
        const card_area = if (wide) @max(S(500), size.x * 0.4) else size.x;
        if (wide) a.drawShowcase(d, v2(0, 0), v2(size.x - card_area, size.y), t, enter);
        const card_h = a.home_card_h + S(56);
        // o cartão rola se a janela for baixa demais pra ele
        c.igSetCursorPos(v2(0, 0));
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        _ = c.igBeginChild_Str("homescroll", size, 0, 0);
        const sy = c.igGetScrollY();
        // em pixel inteiro: a altura medida depende de onde os itens caem
        // (o ImGui arredonda), e ela decide a posição do próximo quadro; com
        // fração, os dois ficavam se corrigindo e o cartão tremia
        const x0 = @round((size.x - card_area) + @max(S(16), (card_area - card_w) / 2) - (if (wide) S(24) else 0));
        const y0 = @round(@max(S(16), (size.y - card_h) / 2) + (1 - enter) * S(22) - sy);
        a.drawHomeCard(drawList(), x0, y0, card_w, card_h, !wide, enter);
        c.igSetCursorScreenPos(v2(x0, y0 + card_h));
        c.igDummy(v2(card_w, S(18)));
        // as salas em que já entrou, embaixo do cartão: um clique entra de novo
        if (a.n_recent > 0 and a.home_tab == 0) {
            c.igSetCursorScreenPos(v2(x0, y0 + card_h + S(18)));
            a.drawRecent(drawList(), card_w);
        }
        c.igDummy(v2(card_w, S(10)));
        // configurações também antes de entrar numa sala (atualização, histórico,
        // idioma...). Dentro da área que rola: fora dela, a área ficava por cima e
        // a engrenagem não recebia o clique
        const gs = S(34);
        c.igSetCursorScreenPos(v2(size.x - gs - S(14), S(12)));
        if (iconButton("##homegear", ic.gear, gs, col.muted, col.hover, tr("Configurações"))) a.openSettings();
        // versão nova: o mesmo botão de atualizar da sala, do lado da engrenagem
        const uw = a.updateButton(0, 0, gs, false);
        if (uw > 0) _ = a.updateButton(size.x - gs - S(22), S(12), gs, true);
        c.igEndChild();
        c.igPopStyleColor(2);
        if (a.settings_modal) a.drawSettingsModal();
    }

    /// A vitrine da esquerda: marca, uma tela "ao vivo" com código rolando,
    /// seta passeando, gente assistindo, reações subindo e uma mensagem.
    fn drawShowcase(a: *App, d: *c.ImDrawList, o: c.ImVec2_c, size: c.ImVec2_c, t: f32, enter: f32) void {
        _ = a;
        c.ImDrawList_PushClipRect(d, o, v2(o.x + size.x, o.y + size.y), true);
        defer c.ImDrawList_PopClipRect(d);
        const ak = enter;
        const mw = @min(S(540), size.x - S(140));
        const mh = mw * 0.6;
        const brand_h = S(96);
        const chips_h = S(34);
        const total = brand_h + S(34) + mh + S(46) + chips_h;
        const cx = o.x + size.x / 2;
        var y = o.y + @max(S(24), (size.y - total) / 2);

        // marca
        {
            const lz = S(64);
            const bob = @sin(t * 1.6) * S(3);
            const tw = textSizeF(font_bold, 38, "telinha").x;
            const bx = cx - (lz + S(16) + tw) / 2;
            if (logo_tex == 0) gl.upload(&logo_tex, logo_rgba, 128, 128, gl.RGBA);
            c.ImDrawList_AddImageRounded(d, texRef(logo_tex), v2(bx, y + bob), v2(bx + lz, y + lz + bob), v2(0, 0), v2(1, 1), fa(col.white, ak), S(16), 0);
            drawTextF(d, font_bold, 38, v2(bx + lz + S(16), y + S(2)), fa(col.header, ak), "telinha");
            const tag = tr("compartilha a tela com a galera");
            drawTextF(d, font_regular, 15, v2(bx + lz + S(18), y + S(46)), fa(col.muted, ak), tag);
            y += brand_h + S(34);
        }

        // a telinha
        const mx = cx - mw / 2;
        const rise = (1 - enter) * S(30);
        const my = y + rise;
        rectFill(d, mx + S(4), my + S(10), mx + mw + S(4), my + mh + S(10), fa(rgba(0x000000, 90), ak), S(16));
        rectFill(d, mx, my, mx + mw, my + mh, fa(col.bg_main, ak), S(16));
        c.ImDrawList_AddRect(d, v2(mx, my), v2(mx + mw, my + mh), fa(withAlpha(col.text, 26), ak), S(16) * col.round, S(1), 0);
        // barra de título
        const bar = S(30);
        for ([_]u32{ rgb(0xFF5F57), rgb(0xFEBC2E), rgb(0x28C840) }, 0..) |dc, i| {
            c.ImDrawList_AddCircleFilled(d, v2(mx + S(18) + @as(f32, @floatFromInt(i)) * S(16), my + bar / 2), S(4.5), fa(dc, ak), 0);
        }
        drawTextF(d, font_semibold, 12, v2(mx + S(76), my + S(8)), fa(col.muted, ak), demo_title);
        rectFill(d, mx, my + bar, mx + mw, my + bar + S(1), fa(withAlpha(col.text, 18), ak), 0);
        // conteúdo: barra de arquivos e código rolando
        const ix0 = mx + S(1);
        const iy0 = my + bar + S(1);
        const ix1 = mx + mw - S(1);
        const iy1 = my + mh - S(8);
        c.ImDrawList_PushClipRect(d, v2(ix0, iy0), v2(ix1, iy1), true);
        const side = mw * 0.2;
        rectFill(d, ix0, iy0, ix0 + side, iy1 + S(8), fa(withAlpha(col.text, 8), ak), 0);
        for (0..7) |i| {
            const fi: f32 = @floatFromInt(i);
            const w = side * (0.35 + 0.4 * hash01(@intCast(i * 7 + 3)));
            const ry = iy0 + S(16) + fi * S(20);
            if (i == 3) rectFill(d, ix0, ry - S(6), ix0 + side, ry + S(12), fa(withAlpha(col.blurple, 50), ak), 0);
            rectFill(d, ix0 + S(14) + (if (i % 3 == 0) 0 else S(10)), ry, ix0 + S(14) + w, ry + S(6), fa(withAlpha(col.text, 60), ak), S(3));
        }
        const lh = S(19);
        const scroll = @mod(t * S(9), lh * 32);
        const code_x = ix0 + side + S(18);
        const palette = [_]u32{ col.blurple, col.green, col.yellow, col.red, col.text };
        var li: usize = 0;
        while (li < 40) : (li += 1) {
            const ly = iy0 + S(14) + @as(f32, @floatFromInt(li)) * lh - scroll;
            if (ly > iy1) break;
            if (ly < iy0 - lh) continue;
            const k: u32 = @intCast(li % 32);
            if (hash01(k * 13 + 1) < 0.12) continue; // linha em branco
            const indent = @as(f32, @floatFromInt(@as(u32, @intFromFloat(hash01(k * 5 + 2) * 3)))) * S(22);
            var sx = code_x + indent;
            const parts: u32 = 1 + @as(u32, @intFromFloat(hash01(k * 3 + 7) * 3));
            for (0..parts) |pi| {
                const seg_w = S(24) + hash01(k * 17 + @as(u32, @intCast(pi)) * 31) * S(90);
                if (sx + seg_w > ix1 - S(16)) break;
                const pc = palette[@as(usize, @intFromFloat(hash01(k * 11 + @as(u32, @intCast(pi)) * 7) * 4.99))];
                rectFill(d, sx, ly, sx + seg_w, ly + S(7), fa(withAlpha(pc, 150), ak), S(3.5));
                sx += seg_w + S(8);
            }
        }
        // a seta de quem transmite passeando
        {
            const px = ix0 + side + (ix1 - ix0 - side) * (0.5 + 0.32 * @sin(t * 0.55));
            const py = iy0 + (iy1 - iy0) * (0.5 + 0.3 * @sin(t * 0.83 + 1));
            arrowShape(d, v2(px, py), S(1), false, fa(col.white, ak));
        }
        c.ImDrawList_PopClipRect(d);
        // AO VIVO piscando
        const pulse = 0.5 + 0.5 * @sin(t * 3.2);
        const lb = v2(mx + S(14), my + mh - S(30));
        c.ImDrawList_AddCircleFilled(d, v2(lb.x + S(4), lb.y + S(8)), S(6) + S(4) * pulse, fa(withAlpha(col.red, @intFromFloat(70 * (1 - pulse))), ak), 0);
        _ = liveBadge(d, v2(lb.x + S(14), lb.y));

        // quem assiste, embaixo da tela (um falando)
        const names = [_][]const u8{ "Ana", "Bruno", "Carol", "Davi" };
        const r = S(17);
        const ay = my + mh + S(2);
        const ax0 = mx + mw - S(30) - @as(f32, @floatFromInt(names.len - 1)) * S(30);
        for (names, 0..) |nm, i| {
            const fi: f32 = @floatFromInt(i);
            const p = v2(ax0 + fi * S(30), ay + @sin(t * 2 + fi * 1.3) * S(2.5));
            c.ImDrawList_AddCircleFilled(d, p, r + S(3), fa(col.bg_dark, ak), 0);
            if (i == 1) {
                const ring = @mod(t * 0.9, 1);
                c.ImDrawList_AddCircle(d, p, r + S(3) + ring * S(9), fa(withAlpha(col.green, @intFromFloat(200 * (1 - ring))), ak), 0, S(2), 0);
            }
            drawAvatarSpeaking(d, p, r, @intCast(i + 1), nm, false, i == 1);
        }
        // reações subindo
        for (0..5) |k| {
            const fk: f32 = @floatFromInt(k);
            const ph = @mod(t * 0.32 + fk * 0.2, 1);
            const alpha = @sin(ph * std.math.pi);
            const rx = mx + mw - S(58) + @sin(ph * 7 + fk * 2) * S(12) + fk * S(6);
            const ry = my + mh - S(20) - ph * S(170);
            const e = (k * 2 + 1) % proto.reactions;
            drawTextF(d, font_regular, 18 + 4 * alpha, v2(rx, ry), fa(withAlpha(reaction_colors[e], @intFromFloat(230 * alpha)), ak), reaction_icons[e]);
        }
        // uma mensagem do chat que aparece e some (troca a cada 4 s)
        {
            const msgs = [_][]const u8{ tr("olha esse refactor"), tr("boa, manda ver!"), tr("da um zoom na linha 84?") };
            const cyc = @mod(t / 4.0, @as(f32, msgs.len));
            const idx: usize = @intFromFloat(@floor(cyc));
            const ph = cyc - @floor(cyc);
            const vis = if (t == 0) 1 else std.math.clamp(@min(ph / 0.12, (1 - ph) / 0.12), 0, 1);
            const msg = msgs[@min(idx, msgs.len - 1)];
            const who = names[(idx + 2) % names.len];
            const ts = textSizeF(font_regular, 13, msg);
            const bw = ts.x + S(52);
            const bh = S(40);
            const bx = @max(o.x + S(12), mx - S(34));
            const by = my + mh * 0.18 - (1 - vis) * S(8);
            const k = ak * vis;
            rectFill(d, bx + S(2), by + S(4), bx + bw + S(2), by + bh + S(4), fa(rgba(0x000000, 70), k), S(12));
            rectFill(d, bx, by, bx + bw, by + bh, fa(col.bg_side, k), S(12));
            c.ImDrawList_AddRect(d, v2(bx, by), v2(bx + bw, by + bh), fa(withAlpha(col.text, 24), k), S(12) * col.round, S(1), 0);
            c.ImDrawList_AddCircleFilled(d, v2(bx + S(20), by + bh / 2), S(11), fa(avatarColor(@intCast((idx + 2) % names.len + 1)), k), 0);
            var ib: [5]u8 = undefined;
            const ini = initial(who, &ib);
            const is = textSizeF(font_semibold, 11, ini);
            drawTextF(d, font_semibold, 11, v2(bx + S(20) - is.x / 2, by + bh / 2 - is.y / 2), fa(col.white, k), ini);
            drawTextF(d, font_regular, 13, v2(bx + S(38), by + (bh - ts.y) / 2), fa(col.text, k), msg);
        }

        // o que tem de bom
        {
            const chips = [_][2][]const u8{
                .{ ic.gauge, tr("Direto pela placa de vídeo") },
                .{ ic.lock, tr("Conexão criptografada") },
                .{ ic.user_plus, tr("Sem conta: é só o convite") },
            };
            var widths: [chips.len]f32 = undefined;
            var tw: f32 = 0;
            for (chips, 0..) |ch, i| {
                widths[i] = textSizeF(font_semibold, 12.5, ch[1]).x + S(44);
                tw += widths[i] + (if (i > 0) S(10) else 0);
            }
            var chx = cx - tw / 2;
            const chy = my + mh + S(46);
            if (tw < size.x - S(24)) for (chips, 0..) |ch, i| {
                const k = ak * easeOut(std.math.clamp(enter * 1.6 - 0.25 * @as(f32, @floatFromInt(i)), 0, 1));
                rectFill(d, chx, chy, chx + widths[i], chy + chips_h, fa(withAlpha(col.text, 10), k), chips_h / 2);
                c.ImDrawList_AddRect(d, v2(chx, chy), v2(chx + widths[i], chy + chips_h), fa(withAlpha(col.text, 22), k), chips_h / 2 * col.round, S(1), 0);
                drawTextF(d, font_regular, 13, v2(chx + S(14), chy + (chips_h - S(16)) / 2), fa(col.blurple, k), ch[0]);
                drawTextF(d, font_semibold, 12.5, v2(chx + S(34), chy + (chips_h - S(16)) / 2), fa(col.text, k), ch[1]);
                chx += widths[i] + S(10);
            };
        }
    }

    /// O cartão de entrar/criar. `brand`: com a marca em cima (janela estreita,
    /// sem a vitrine).
    fn drawHomeCard(a: *App, d: *c.ImDrawList, x0: f32, y0: f32, card_w: f32, card_h: f32, brand: bool, enter: f32) void {
        const ak = enter;
        const cr = S(18) * @max(col.round, 0.3);
        // filete de cor no topo e o brilho, na cor da aba (violeta entrar, verde criar)
        const accent = mixCol(col.blurple, col.green, a.home_tab_anim);
        fx.shadow(d, x0, y0 + S(8), x0 + card_w, y0 + card_h + S(8), cr, S(26), fa(rgba(0x000000, 150), ak));
        if (col.glow > 0.01) fx.glow(d, x0, y0, x0 + card_w, y0 + card_h, cr, S(18), accent, 0.22 * ak * col.glow);
        fx.gradRect(d, x0, y0, x0 + card_w, y0 + card_h, fa(mixCol(col.bg_main, accent, 0.06), ak), fa(col.bg_main, ak), cr, .vertical);
        c.ImDrawList_AddRect(d, v2(x0, y0), v2(x0 + card_w, y0 + card_h), fa(col.border, ak), cr, col.border_w, 0);
        fx.edgeLine(d, x0 + cr, x0 + card_w - cr, y0, S(2), fa(accent, ak), fa(if (a.home_tab == 0) col.accent2 else col.green, ak));

        c.igPushStyleVar_Float(c.ImGuiStyleVar_Alpha, @max(0.01, ak));
        defer c.igPopStyleVar(1);
        const pad = S(30);
        const inner = card_w - pad * 2;
        c.igSetCursorScreenPos(v2(x0 + pad, y0 + S(28)));
        c.igBeginGroup();

        if (brand) {
            const p = c.igGetCursorScreenPos();
            const isz = S(44);
            if (logo_tex == 0) gl.upload(&logo_tex, logo_rgba, 128, 128, gl.RGBA);
            c.ImDrawList_AddImageRounded(d, texRef(logo_tex), p, v2(p.x + isz, p.y + isz), v2(0, 0), v2(1, 1), fa(col.white, ak), S(12), 0);
            drawTextF(d, font_heading, 26, v2(p.x + isz + S(14), p.y - S(1)), fa(col.header, ak), "telinha");
            drawTextF(d, font_regular, 13.5, v2(p.x + isz + S(15), p.y + S(27)), fa(col.muted, ak), tr("compartilha a tela com a galera"));
            c.igDummy(v2(inner, isz + S(22)));
        }
        a.drawUpdateBanner(inner);

        // saudação
        {
            const p = c.igGetCursorScreenPos();
            const nm = std.mem.sliceTo(&a.cfg.name, 0);
            const hello = if (nm.len > 0) fmtZ("Oi, {s}!", .{nm[0..@min(nm.len, 24)]}) else fmtZ("Bem-vindo ao telinha", .{});
            drawTextF(d, font_heading, 22, p, fa(col.header, ak), hello);
            const sub = if (a.home_tab == 0) tr("Cola o convite que te mandaram e entra.") else tr("Abre uma sala aqui e chama a galera.");
            drawTextF(d, font_regular, 13.5, v2(p.x, p.y + S(32)), fa(col.muted, ak), sub);
            c.igDummy(v2(inner, S(60)));
        }

        // escolha: entrar ou criar (o destaque desliza)
        {
            const p = c.igGetCursorScreenPos();
            const h = S(46);
            const half = (inner - S(8)) / 2;
            rectFill(d, p.x, p.y, p.x + inner, p.y + h, fa(col.input, ak), S(12));
            const hx = p.x + S(4) + a.home_tab_anim * (half + S(0));
            rectFill(d, hx, p.y + S(4), hx + half, p.y + h - S(4), fa(accent, ak), S(9));
            const opts = [_][2][]const u8{ .{ ic.arrow_right, tr("Entrar numa sala") }, .{ ic.plus, tr("Criar sala") } };
            for (opts, 0..) |op, i| {
                const fi: f32 = @floatFromInt(i);
                const bx = p.x + S(4) + fi * half;
                c.igSetCursorScreenPos(v2(bx, p.y + S(4)));
                var lb: [96]u8 = undefined;
                const id = std.fmt.bufPrintZ(&lb, "{s}###seg{d}", .{ op[1], i }) catch "###seg";
                if (c.igInvisibleButton(id.ptr, v2(half, h - S(8)), 0) and a.home_tab != @as(i32, @intCast(i))) {
                    a.home_tab = @intCast(i);
                    a.home_error_len = 0;
                    a.home_switch_at = c.igGetTime();
                }
                const sel_k = 1 - @abs(a.home_tab_anim - fi); // 1 = em cima do destaque
                const hovered = c.igIsItemHovered(0);
                const tc = mixCol(if (hovered) col.header else col.muted, theme.textOn(accent), sel_k);
                const iw = textSizeF(font_regular, 13, op[0]).x;
                const tw = textSizeF(font_semibold, 14, op[1]).x;
                const tx = bx + (half - iw - S(9) - tw) / 2;
                const ty = p.y + (h - S(18)) / 2;
                drawTextF(d, font_regular, 13, v2(tx, ty + S(1)), fa(tc, ak), op[0]);
                drawTextF(d, font_semibold, 14, v2(tx + iw + S(9), ty), fa(tc, ak), op[1]);
            }
            c.igSetCursorScreenPos(v2(p.x, p.y + h));
            c.igDummy(v2(inner, S(18)));
        }

        // o conteúdo da aba entra deslizando de lado
        const since: f32 = @floatCast(c.igGetTime() - a.home_switch_at);
        const sw = if (a.animOn()) easeOut(std.math.clamp(since / 0.3, 0, 1)) else 1;
        const dir: f32 = if (a.home_tab == 1) 1 else -1;
        c.igPushStyleVar_Float(c.ImGuiStyleVar_Alpha, @max(0.01, ak * sw));
        defer c.igPopStyleVar(1);
        const base_x = c.igGetCursorScreenPos().x;
        c.igSetCursorScreenPos(v2(base_x + (1 - sw) * S(18) * dir, c.igGetCursorScreenPos().y));
        c.igBeginGroup();
        const ck = ak * sw;

        fieldLabel("SEU NOME");
        _ = iconField(d, "##name", ic.users, "como a galera vai te ver", a.cfg.name[0 .. a.cfg.name.len - 1], inner, false, accent, ck);
        a.nameIsInvite();
        c.igDummy(v2(0, S(8)));

        var go = false;
        if (a.home_tab == 0) {
            fieldLabel("ENDEREÇO DA SALA");
            if (iconField(d, "##addr", ic.link, "ex.: 0.tcp.sa.ngrok.io:12345 ou o convite telinha://...", &a.cfg.join_addr, inner, false, accent, ck)) go = true;
            if (c.igGetTime() < a.paste_hint_until) {
                pushFont(font_regular, 12.5);
                textColored(col.green, tr("Convite colado da área de transferência. É só clicar em Entrar."));
                popFont();
            }
            c.igDummy(v2(0, S(8)));
            // senha e canal lado a lado (o canal é opcional: vazio = o padrão do servidor)
            const half = (inner - S(12)) / 2;
            const row = c.igGetCursorScreenPos();
            fieldLabel("SENHA");
            if (iconField(d, "##pass", ic.lock, "senha da sala", &a.cfg.join_pass, half, true, accent, ck)) go = true;
            const after = c.igGetCursorScreenPos();
            c.igSetCursorScreenPos(v2(row.x + half + S(12), row.y));
            fieldLabel("CANAL");
            c.igSetCursorScreenPos(v2(row.x + half + S(12), c.igGetCursorScreenPos().y));
            if (iconField(d, "##chan", ic.comments, "opcional", &a.cfg.join_channel, half, false, accent, ck)) go = true;
            if (c.igIsItemHovered(0)) tooltipText(tr("Num servidor com canais (como no IRC), entra direto nesse; vazio = o padrão. Dá pra trocar depois no painel ou com /join no chat."));
            c.igSetCursorScreenPos(after);
            c.igDummy(v2(0, S(6)));
            // opções avançadas (token de admin de servidor dedicado)
            {
                const tx = fmtZ("Opções avançadas  {s}", .{if (a.show_advanced) ic.chev_up else ic.chev_down});
                pushFont(font_semibold, 12.5);
                const ts = textSize(tx);
                const p = c.igGetCursorScreenPos();
                if (c.igInvisibleButton("##adv", v2(ts.x, ts.y + S(4)), 0)) a.show_advanced = !a.show_advanced;
                drawText(d, p, fa(if (c.igIsItemHovered(0)) col.header else col.muted, ck), tx);
                popFont();
            }
            if (a.show_advanced) {
                c.igDummy(v2(0, S(4)));
                fieldLabel("TOKEN DE ADMIN (só em servidor dedicado)");
                if (iconField(d, "##tok", ic.shield, "deixe vazio se não souber o que é", &a.cfg.admin_token, inner, true, accent, ck)) go = true;
            }
            c.igDummy(v2(0, S(16)));
            if (goButton(d, tr("Entrar##go"), inner, col.blurple, col.blurple_hover, col.blurple_active, ck)) go = true;
            if (go) a.joinRoom();
        } else {
            fieldLabel("NOME DA SALA");
            _ = iconField(d, "##room", ic.tv, "ex.: Sala do Gabriel", &a.cfg.room_name, inner, false, accent, ck);
            c.igDummy(v2(0, S(8)));
            const half = (inner - S(12)) / 2;
            const row = c.igGetCursorScreenPos();
            fieldLabel("PORTA");
            _ = iconField(d, "##port", ic.tower, "7777", &a.port_buf, half, false, accent, ck);
            const after = c.igGetCursorScreenPos();
            c.igSetCursorScreenPos(v2(row.x + half + S(12), row.y));
            fieldLabel("SENHA");
            c.igSetCursorScreenPos(v2(row.x + half + S(12), c.igGetCursorScreenPos().y));
            if (iconField(d, "##hpass", ic.lock, "vazio = sem senha", &a.cfg.host_pass, half, true, accent, ck)) go = true;
            c.igSetCursorScreenPos(after);
            c.igDummy(v2(0, S(18)));
            if (goButton(d, tr("Criar sala##go"), inner, col.green, col.green_hover, col.green_active, ck)) go = true;
            c.igDummy(v2(0, S(12)));
            c.igPushTextWrapPos(c.igGetCursorPosX() + inner);
            pushFont(font_regular, 12.5);
            textColored(col.muted, tr("Pra galera de fora entrar: na sala tem o botão de criar um link público (funciona em qualquer rede) ou de abrir a porta no roteador."));
            popFont();
            c.igPopTextWrapPos();
            if (go) a.createRoom();
        }

        if (a.home_error_len > 0) {
            c.igDummy(v2(0, S(12)));
            const p = c.igGetCursorScreenPos();
            pushFont(font_regular, 13.5);
            const ts = c.igCalcTextSize(a.home_error[0..].ptr, a.home_error[0..].ptr + a.home_error_len, false, inner - S(40));
            popFont();
            const eh = ts.y + S(20);
            rectFill(d, p.x, p.y, p.x + inner, p.y + eh, fa(withAlpha(col.red, 30), ck), S(10));
            c.ImDrawList_AddRect(d, v2(p.x, p.y), v2(p.x + inner, p.y + eh), fa(withAlpha(col.red, 90), ck), S(10) * col.round, S(1), 0);
            drawTextF(d, font_regular, 14, v2(p.x + S(12), p.y + S(10)), fa(col.red, ck), ic.warn);
            c.igSetCursorScreenPos(v2(p.x + S(34), p.y + S(10)));
            c.igPushTextWrapPos(c.igGetCursorPosX() + inner - S(44));
            pushFont(font_regular, 13.5);
            textColored(col.text, a.home_error[0..a.home_error_len]);
            popFont();
            c.igPopTextWrapPos();
            c.igSetCursorScreenPos(v2(p.x, p.y + eh));
            c.igDummy(v2(inner, 0));
            if (a.trust_fp_len > 0 and a.home_tab == 0) {
                c.igDummy(v2(0, S(6)));
                if (secondaryButton(fmtZ("{s}  Confiar na identidade nova ({s})###trustid", .{ ic.shield, a.trust_fp[0..a.trust_fp_len] }), v2(inner, S(38)))) {
                    known.remember(a.conn_addrs[0..a.conn_addrs_len], a.trust_fp[0..a.trust_fp_len]);
                    a.trust_fp_len = 0;
                    a.joinRoom();
                }
            }
        }
        c.igEndGroup();

        // rodapé
        c.igDummy(v2(0, S(16)));
        {
            const p = c.igGetCursorScreenPos();
            const ft = fmtZ("telinha {s}  ·  {s} X25519 + ChaCha20", .{ version_string, ic.lock });
            const fw = textSizeF(font_regular, 11.5, ft).x;
            drawTextF(d, font_regular, 11.5, v2(p.x + (inner - fw) / 2, p.y), fa(col.faint, ak), ft);
            c.igDummy(v2(inner, S(14)));
        }
        c.igEndGroup();
        // a altura decide onde o cartão fica no próximo quadro: mudou, desenha
        // de novo já (parada, a tela só redesenharia no próximo movimento do
        // mouse, com tudo fora do lugar até lá)
        const ch = c.igGetItemRectSize().y;
        if (@abs(ch - a.home_card_h) > 0.5) redrawIn(0);
        a.home_card_h = ch;
    }


    /// As salas em que a pessoa entrou por último, embaixo do cartão: o nome,
    /// onde, e Entrar (um clique) ou tirar da lista.
    fn drawRecent(a: *App, d: *c.ImDrawList, w: f32) void {
        const p = c.igGetCursorScreenPos();
        _ = termHeader(d, v2(p.x + S(6), p.y), tr("SALAS RECENTES"));
        c.igDummy(v2(w, S(22)));
        const rh = S(44);
        var forget_i: ?usize = null;
        var go_i: ?usize = null;
        for (a.recent[0..a.n_recent], 0..) |*r, i| {
            c.igPushID_Int(@intCast(i));
            defer c.igPopID();
            const y = c.igGetCursorScreenPos().y;
            const x = p.x;
            // o botão em cima da linha desenhada (o cursor volta pra margem da
            // janela a cada linha: sem isso o clique ficava no canto esquerdo)
            c.igSetCursorScreenPos(v2(x, y));
            c.igSetNextItemAllowOverlap();
            const hit = c.igInvisibleButton("###recent", v2(w, rh), 0);
            const hov = c.igIsItemHovered(c.ImGuiHoveredFlags_AllowWhenOverlappedByItem);
            const k = fx.smooth(fx.idMix(@intCast(i), 0x5ec), if (hov) 1 else 0, 14);
            const r0 = S(10) * col.round;
            rectFill(d, x, y, x + w, y + rh, mixCol(withAlpha(col.bg_main, 200), col.hover, k), r0);
            c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + rh), mixCol(col.border, withAlpha(col.blurple, 180), k), r0, col.border_w, 0);
            const ts = textSizeF(font_regular, 13, ic.tv);
            drawTextF(d, font_regular, 13, v2(x + S(14), y + (rh - ts.y) / 2), col.blurple, ic.tv);
            // o x e o "Entrar" na direita
            const xs = S(24);
            c.igSetCursorScreenPos(v2(x + w - xs - S(8), y + (rh - xs) / 2));
            if (iconButton("##recentx", ic.xmark, xs, col.faint, col.hover, tr("Tirar da lista"))) forget_i = i;
            const el = fmtZ("{s}  {s}", .{ tr("Entrar"), ic.arrow_right });
            const ew = textSizeF(font_semibold, 12, el).x + S(18);
            const ex = x + w - xs - S(14) - ew;
            const ey = y + (rh - S(26)) / 2;
            rectFill(d, ex, ey, ex + ew, ey + S(26), if (hov) col.blurple else withAlpha(col.blurple, 40), S(8));
            drawTextF(d, font_semibold, 12, v2(ex + S(9), ey + (S(26) - S(15)) / 2), if (hov) theme.textOn(col.blurple) else col.header, el);
            // a sala: o nome e, menor, onde (e o canal)
            const tx = x + S(38);
            const max_w = ex - tx - S(8);
            var nb: [96]u8 = undefined;
            const title = if (r.name_len > 0) r.nameSlice() else r.addrSlice();
            drawTextF(d, font_semibold, 13.5, v2(tx, y + S(5)), col.header, ellipsizeMiddle(font_semibold, 13.5, title, max_w, &nb));
            var sb: [200]u8 = undefined;
            const sub = if (r.chan_len > 0) std.fmt.bufPrint(&sb, "{s}  ·  #{s}", .{ r.addrSlice(), r.chanSlice() }) catch "" else r.addrSlice();
            var eb: [200]u8 = undefined;
            drawTextF(d, font_regular, 11.5, v2(tx, y + S(23)), col.faint, ellipsizeMiddle(font_regular, 11.5, sub, max_w, &eb));
            if (hov and forget_i == null) tooltipText(fmtZ("Entrar de novo em {s}", .{title}));
            if (hit and forget_i == null) go_i = i;
            c.igSetCursorScreenPos(v2(x, y + rh + S(6)));
            c.igDummy(v2(w, 0));
        }
        if (forget_i) |i| {
            recent.forget(a.recent[i].addrSlice());
            a.n_recent = recent.load(&a.recent);
        } else if (go_i) |i| {
            const r = &a.recent[i];
            config.setStr(&a.cfg.join_addr, r.addrSlice());
            config.setStr(&a.cfg.join_pass, r.passSlice());
            config.setStr(&a.cfg.join_channel, r.chanSlice());
            a.joinRoom();
        }
    }

    // ------------------------------------------------------------------ sala

    fn drawRoom(a: *App, size: c.ImVec2_c) void {
        const cl = a.client orelse return;
        // "Sair" no meio do quadro solta a referência da interface; o resto do
        // quadro ainda desenha com `cl`
        _ = cl.retain();
        defer cl.release();
        cl.mutex.lock();
        const status = cl.status;
        cl.mutex.unlock();

        // em cima a sala e os canais; no meio o palco (as telas) com a barra de
        // controles; do lado o painel (chat ou pessoas), que entra e sai
        // deslizando. Cinema/tela cheia: só o palco.
        const top_h = if (a.theater) 0 else S(54);
        const body_h = size.y - top_h;
        const want_open = !a.theater and a.cfg.show_chat;
        const pw = std.math.clamp(S(@floatFromInt(a.cfg.panel_w)), S(300), @max(S(300), size.x * 0.55));
        // o painel abre e fecha numa curva de começo e fim suaves (0,26 s), a
        // partir de onde estava (clicou no meio do caminho: volta dali)
        if (!a.panel_init) {
            // entrou na sala: o painel já está onde a configuração diz
            a.panel_init = true;
            a.panel_open_was = want_open;
            a.panel_k = if (want_open) 1 else 0;
            a.panel_from = a.panel_k;
        }
        if (want_open != a.panel_open_was) {
            a.panel_from = a.panel_k;
            a.panel_t0 = c.igGetTime();
            a.panel_open_was = want_open;
        }
        const k = fx.tween(a.panel_from, if (want_open) 1 else 0, a.panel_t0, 0.26);
        a.panel_k = k;
        // janela estreita: o painel passa por cima do palco em vez de apertar
        const over = size.x - pw < S(600);
        const shown = pw * k;
        a.chat_visible = want_open and a.cfg.panel_page == 0;
        a.side_visible = want_open and a.cfg.panel_page == 1;
        const left = a.cfg.swap_sides;
        const stage_w = if (over) size.x else size.x - shown;
        const stage_x: f32 = if (left and !over) shown else 0;
        a.stage_x0 = stage_x;
        // a barra de controles escolhe o formato pela largura final do palco
        // (no meio da animação ela trocava de forma e dava um tranco)
        a.dock_fit_w = if (over or !want_open) size.x else size.x - pw;
        a.tour_rects = .{};
        if (top_h > 0) {
            c.igSetCursorPos(v2(0, 0));
            a.drawTopBar(cl, v2(size.x, top_h));
        }
        c.igSetCursorPos(v2(stage_x, top_h));
        a.drawMain(cl, v2(stage_w, body_h));
        if (k > 0.005) {
            const px = if (left) shown - pw else size.x - shown;
            c.igSetCursorPos(v2(px, top_h));
            a.drawPanel(cl, v2(pw, body_h), left, over);
        }
        a.drawChanPrompt(cl);
        // as janelas entram animadas cada vez que abrem
        if (a.help_open and !a.help_was) fx.reset(fx.idOf("##help-appear"));
        a.help_was = a.help_open;
        if (a.share_modal and !a.share_was) fx.reset(fx.idOf("##share-appear"));
        a.share_was = a.share_modal;

        const overlay = status == .connecting or (status == .failed and (a.was_connected or a.reconnect.attempt > 0));
        if (status == .connecting) a.drawConnecting(size);
        if (status == .failed and (a.was_connected or a.reconnect.attempt > 0)) a.drawDropped(cl, size);
        if (overlay) {
            // a camada por cima pega o foco a cada quadro, o que fecharia a
            // janela (e ela reabriria invisível, travando os cliques)
            a.closeModals();
        } else {
            if (a.share_modal) a.drawShareModal() else if (a.thumbs_live) a.freeThumbs();
            if (a.settings_modal) a.drawSettingsModal();
            if (a.leave_confirm) a.drawLeaveConfirm();
            if (a.img_ready != null) a.drawImageConfirm(cl);
            if (a.stats_open) a.drawStatsModal(cl, size);
            if (a.img_view != null) a.drawImageViewer(size);
            if (a.help_open) a.drawHelp(size);
            a.tourTick(cl, size);
        }
    }

    /// Abre o painel do lado nessa página (0 chat, 1 pessoas); já aberto nela, fecha.
    fn togglePanel(a: *App, page: u8) void {
        if (a.cfg.show_chat and a.cfg.panel_page == page) {
            a.cfg.show_chat = false;
        } else {
            a.cfg.show_chat = true;
            a.cfg.panel_page = page;
            if (page == 0) a.focus_chat = true;
        }
        config.save(&a.cfg);
    }

    /// A borda de um painel do lado do palco: arrastar muda a largura (só um
    /// botão invisível por quadro; nada roda sem o mouse em cima). Desenhada
    /// dentro do painel (a janela dele pega o mouse; por baixo, não chegava).
    /// `panel_left`: o painel fica na esquerda da janela. Duplo clique: `normal`.
    fn splitter(a: *App, id: [:0]const u8, panel_left: bool, w_cfg: *i32, min: i32, max: i32, normal: i32, tip: [:0]const u8) void {
        const o = c.igGetWindowPos();
        const sz = c.igGetWindowSize();
        const strip = S(6);
        const x0 = if (panel_left) o.x + sz.x - strip else o.x;
        c.igSetCursorScreenPos(v2(x0, o.y + S(12)));
        _ = c.igInvisibleButton(id.ptr, v2(strip, sz.y - S(24)), 0);
        const hot = c.igIsItemHovered(0) or c.igIsItemActive();
        if (hot) {
            c.igSetMouseCursor(c.ImGuiMouseCursor_ResizeEW);
            const lx = if (panel_left) x0 + strip - S(2) else x0;
            rectFill(drawList(), lx, o.y + S(12), lx + S(2), o.y + sz.y - S(12), withAlpha(col.blurple, 220), S(1));
            if (!c.igIsItemActive()) tooltipText(tip);
        }
        // só arrastando (o duplo clique também deixa o botão ativo: sem isso o
        // mouse parado na borda desfazia a volta ao normal)
        if (c.igIsItemActive() and c.igIsMouseDragging(0, -1)) {
            const mx = c.igGetIO_Nil().*.MousePos.x;
            const vp = c.igGetMainViewport();
            const want = if (panel_left) mx - vp.*.Pos.x else vp.*.Pos.x + vp.*.Size.x - mx;
            w_cfg.* = @intFromFloat(std.math.clamp(want / scale, @as(f32, @floatFromInt(min)), @as(f32, @floatFromInt(max))));
        }
        if (c.igIsItemDeactivated()) config.save(&a.cfg);
        if (c.igIsItemHovered(0) and c.igIsMouseDoubleClicked_Nil(0)) {
            w_cfg.* = normal;
            config.save(&a.cfg);
        }
    }

    // ------------------------------------------------------- barra de cima

    /// O que a barra de cima precisa do cliente (copiado com o mutex travado).
    const TopInfo = struct {
        room: [64]u8 = undefined,
        room_len: usize = 0,
        ping: u32 = 0,
        route: u8 = 0,
        locked: bool = false,
        admin: bool = false,
        owner: bool = false,
        n_bans: usize = 0,
        has_chans: bool = false,
        calls_known: bool = false,
        cur: [proto.channel_name_max]u8 = undefined,
        cur_len: usize = 0,
        call: [proto.channel_name_max]u8 = undefined,
        call_len: usize = 0,
        n_chans: usize = 0,
        web_link: bool = false,
        fn roomName(t: *const TopInfo) []const u8 {
            return if (t.room_len > 0) t.room[0..t.room_len] else "telinha";
        }
    };

    fn topInfo(cl: *Client, chans: []client_mod.ChanInfo) TopInfo {
        cl.mutex.lock();
        defer cl.mutex.unlock();
        var t: TopInfo = .{};
        t.room_len = @min(cl.room_name_len, t.room.len);
        @memcpy(t.room[0..t.room_len], cl.room_name[0..t.room_len]);
        t.ping = cl.ping_ms;
        t.route = cl.route;
        t.locked = cl.room_locked;
        t.admin = cl.is_admin;
        t.n_bans = if (cl.is_admin) cl.bans_n else 0;
        t.has_chans = cl.chans_supported;
        t.calls_known = cl.calls_known;
        t.cur_len = if (cl.chans_supported) cl.chan_name_len else 0;
        @memcpy(t.cur[0..t.cur_len], cl.chan_name[0..t.cur_len]);
        t.call_len = cl.call_name_len;
        @memcpy(t.call[0..t.call_len], cl.call_name[0..t.call_len]);
        t.n_chans = @min(cl.n_chans, chans.len);
        @memcpy(chans[0..t.n_chans], cl.chans[0..t.n_chans]);
        t.web_link = cl.web_link_len > 0;
        // estatísticas do servidor: só quem entrou com o token de admin, em servidor que tem
        t.owner = cl.chans_supported and for (cl.members.items) |*m| {
            if (m.id == cl.my_id) break m.owner;
        } else false;
        return t;
    }

    fn drawTopBar(a: *App, cl: *Client, size: c.ImVec2_c) void {
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        // tema chapado: a cor dos painéis; senão, vidro escuro com um toque do
        // destaque e a linha neon embaixo
        if (fx.flat) {
            rectFill(d, o.x, o.y, o.x + size.x, o.y + size.y, col.bg_side, 0);
        } else {
            fx.gradRect(d, o.x, o.y, o.x + size.x, o.y + size.y, mixCol(col.bg_dark, col.bg_side, 0.55), col.bg_dark, 0, .vertical);
            fx.gradRect(d, o.x, o.y, o.x + size.x * 0.5, o.y + size.y, withAlpha(col.blurple, 14), withAlpha(col.blurple, 0), 0, .horizontal);
        }
        rectFill(d, o.x, o.y + size.y - 1, o.x + size.x, o.y + size.y, col.border, 0);
        fx.edgeLine(d, o.x, o.x + size.x, o.y + size.y - S(1), S(1), withAlpha(col.blurple, 200), withAlpha(col.accent2, 200));

        var chans: [proto.max_channels]client_mod.ChanInfo = undefined;
        const t = topInfo(cl, &chans);
        const cur = t.cur[0..t.cur_len];
        const my_call = t.call[0..t.call_len];

        // direita, da borda pra dentro: configurações, ajuda, convidar e atualizar
        const bs = S(36);
        const by = o.y + (size.y - bs) / 2;
        var rx = o.x + size.x - S(12) - bs;
        c.igSetCursorScreenPos(v2(rx, by));
        if (iconButton("##gear", ic.gear, bs, col.muted, col.hover, tr("Configurações"))) a.openSettings();
        rx -= bs + S(4);
        c.igSetCursorScreenPos(v2(rx, by));
        if (iconButton("##help", ic.question, bs, if (a.help_open) col.header else col.muted, col.hover, tr("Como usar o telinha (F1)"))) a.help_open = !a.help_open;
        // o convite cheio, com nome: é o primeiro passo de quem cria a sala
        const inv_t = fmtZ("{s}  {s}##invite", .{ ic.user_plus, tr("Convidar") });
        const inv_w = textSizeF(font_semibold, 15, visibleLabel(inv_t)).x + S(30);
        rx -= inv_w + S(10);
        c.igSetCursorScreenPos(v2(rx, by));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(9) * col.round);
        if (primaryButton(inv_t, v2(inv_w, bs), col.blurple, col.blurple_hover, col.blurple_active)) a.copyInvite();
        c.igPopStyleVar(1);
        if (c.igIsItemHovered(0)) tooltipText(tr("Copiar o convite da sala: manda pra galera e ela entra"));
        a.tour_rects.invite = .{ rx, by, rx + inv_w, by + bs };
        // versão nova: o botão de atualizar, o mais à mão possível
        const upd_w = a.updateButton(0, 0, bs, false);
        if (upd_w > 0) {
            rx -= upd_w + S(8);
            _ = a.updateButton(rx + upd_w, by, bs, true);
        }
        const right_start = rx - S(12);

        // esquerda: o husky, o nome da sala e a conexão. É um botão: abre o
        // menu da sala (convite, admin, sair)
        const lz = S(32);
        const lx = o.x + S(14);
        const ly = o.y + (size.y - lz) / 2;
        const tx = lx + lz + S(11);
        const title = t.roomName();
        var tb: [80]u8 = undefined;
        const title_s = ellipsizeMiddle(font_heading, 15, title, S(220), &tb);
        // o número do ping só muda quando muda de verdade (5 ms ou 20%) ou a
        // cada 10 s: quem compartilha a tela inteira com o telinha à vista
        // mandava um quadro de vídeo a cada medida que mexia um dígito
        const now_t = c.igGetTime();
        const diff = if (t.ping > a.ping_shown) t.ping - a.ping_shown else a.ping_shown - t.ping;
        if (a.ping_shown == 0 or diff >= @max(5, a.ping_shown / 5) or now_t - a.ping_shown_at > 10) {
            a.ping_shown = t.ping;
            a.ping_shown_at = now_t;
        }
        const ping = a.ping_shown;
        const pc = if (ping < 80) col.green else if (ping < 200) col.yellow else col.red;
        const where = if (a.server) |sv|
            fmtZ("{s} anfitrião · porta {d}", .{ ic.crown, sv.port })
        else if (t.route == proto.route_tunnel)
            fmtZ("{s} via link público", .{ic.globe})
        else
            fmtZ("{s}", .{a.connect_label[0..@min(a.connect_label_len, 40)]});
        var wb: [96]u8 = undefined;
        const where_s = std.fmt.bufPrint(&wb, "{s}", .{where}) catch "";
        const pt = fmtZ("{d} ms", .{ping});
        // a largura do bloco não depende do ping (de "9 ms" pra "10 ms" as abas
        // andavam pro lado, a linha da aba animava e a tela mudava à toa)
        const line_w = S(16) + textSizeF(font_regular, 11.5, "999 ms").x + S(28) + textSizeF(font_regular, 11.5, where_s).x;
        const name_w = textSizeF(font_heading, 15, title_s).x + S(22);
        const block_w = @min(@max(name_w, line_w), @max(S(80), right_start - tx - S(200)));
        const hit_x1 = tx + block_w + S(8);
        c.igSetCursorScreenPos(v2(lx - S(6), o.y + S(6)));
        if (c.igInvisibleButton("##roommenu", v2(hit_x1 - lx + S(6), size.y - S(12)), 0)) _ = c.igOpenPopup_Str("##roommenupop", 0);
        const room_hov = c.igIsItemHovered(0) or c.igIsPopupOpen_Str("##roommenupop", 0);
        if (room_hov) rectFill(d, lx - S(6), o.y + S(6), hit_x1, o.y + size.y - S(6), col.hover, S(10));
        if (c.igIsItemHovered(0)) tooltipText(tr("Menu da sala: convite, conexão e (se você for admin) trancar e limpar"));
        if (logo_tex == 0) gl.upload(&logo_tex, logo_rgba, 128, 128, gl.RGBA);
        c.ImDrawList_AddImageRounded(d, texRef(logo_tex), v2(lx, ly), v2(lx + lz, ly + lz), v2(0, 0), v2(1, 1), col.white, S(9), 0);
        c.ImDrawList_PushClipRect(d, v2(tx, o.y), v2(hit_x1, o.y + size.y), true);
        drawTextF(d, font_heading, 15, v2(tx, o.y + S(11)), col.header, title_s);
        var nx = tx + textSizeF(font_heading, 15, title_s).x + S(6);
        if (t.locked) {
            drawTextF(d, font_regular, 11, v2(nx, o.y + S(14)), col.yellow, ic.lock);
            nx += S(14);
        }
        drawTextF(d, font_regular, 10, v2(nx, o.y + S(15)), if (room_hov) col.header else col.faint, ic.chev_down);
        const sy = o.y + S(33);
        var sx = tx;
        drawTextF(d, font_regular, 11.5, v2(sx, sy), pc, ic.signal);
        sx += S(16);
        drawTextF(d, font_regular, 11.5, v2(sx, sy), col.muted, pt);
        sx += textSizeF(font_regular, 11.5, "999 ms").x + S(10);
        drawTextF(d, font_regular, 11, v2(sx, sy + S(1)), col.green, ic.lock);
        sx += S(18);
        drawTextF(d, font_regular, 11.5, v2(sx, sy), col.faint, where_s);
        c.ImDrawList_PopClipRect(d);
        a.drawRoomMenu(cl, &t);
        if (a.open_bans) {
            a.open_bans = false;
            _ = c.igOpenPopup_Str("##banlist", 0);
        }
        drawBanList(cl);

        // as abas dos canais: cada uma é o chat, a voz e as telas de lá
        if (!t.has_chans) {
            c.igSetCursorScreenPos(o);
            c.igDummy(size);
            return;
        }
        var x = hit_x1 + S(14);
        rectFill(d, x - S(7), o.y + S(16), x - S(6), o.y + size.y - S(16), withAlpha(col.text, 26), 0);
        const tabs_x0 = x;
        a.tabs_x = x;
        const th = S(34);
        const ty = o.y + (size.y - th) / 2;
        const plus_w = S(32);
        const more_w = S(64);
        var shown: usize = 0;
        var cur_tab_x: f32 = -1;
        var cur_tab_w: f32 = 0;
        var hidden_live = false;
        for (chans[0..t.n_chans], 0..) |*ch, i| {
            const name = ch.nameSlice();
            const here = std.mem.eql(u8, name, cur);
            const call_here = t.calls_known and std.mem.eql(u8, name, my_call);
            const live = ch.flags & proto.chan_live != 0;
            const locked = ch.flags & (proto.chan_locked | proto.chan_password) != 0;
            var nb: [proto.channel_name_max + 2]u8 = undefined;
            const label = std.fmt.bufPrint(&nb, "#{s}", .{name}) catch name;
            const fnt = if (here) font_bold else font_semibold;
            const lw = textSizeF(fnt, 13.5, label).x;
            const cnt = fmtZ("{d}", .{ch.people});
            const cw = if (ch.people > 0) S(16) + textSizeF(font_semibold, 11, cnt).x else 0;
            const tw = S(14) + lw + (if (locked) S(14) else 0) + (if (live) S(14) else 0) + (if (call_here and !here) S(18) else 0) + cw + S(14);
            // não cabe: o resto vai pro "mais" (a aba em que estou sempre aparece)
            const left_after = t.n_chans - i - 1;
            if (x + tw + plus_w + (if (left_after > 0) more_w else 0) > right_start and !here) {
                if (live) hidden_live = true;
                continue;
            }
            c.igPushID_Int(@intCast(i));
            c.igSetCursorScreenPos(v2(x, ty));
            var idb: [proto.channel_name_max + 16]u8 = undefined;
            const id = std.fmt.bufPrintZ(&idb, "#{s}###ch{d}", .{ name, i }) catch "###ch";
            const clicked = c.igInvisibleButton(id.ptr, v2(tw, th), 0);
            const hov = c.igIsItemHovered(0);
            const rclick = c.igIsItemClicked(1);
            c.igPopID();
            // (fora do PushID: o menu abre no mesmo lugar onde ele é desenhado)
            if (rclick) a.openChanMenu(&t, ch, i == 0);
            const k = fx.smooth(fx.idMix(@intCast(i), 0x7ab), if (here) 1 else 0, 14);
            if (k > 0.01) {
                if (fx.flat) {
                    rectFill(d, x, ty, x + tw, ty + th, fa(col.hover, k), S(9));
                } else {
                    fx.gradRect(d, x, ty, x + tw, ty + th, fa(mixCol(withAlpha(col.blurple, 70), withAlpha(col.accent2, 50), 0.4), k), fa(withAlpha(col.blurple, 38), k), S(9), .vertical);
                    c.ImDrawList_AddRect(d, v2(x, ty), v2(x + tw, ty + th), fa(withAlpha(col.blurple, 170), k), S(9) * col.round, S(1), 0);
                }
            }
            if (here) {
                cur_tab_x = x;
                cur_tab_w = tw;
            }
            if (hov and !here) rectFill(d, x, ty, x + tw, ty + th, col.hover, S(9));
            var cx = x + S(14);
            const text_y = ty + (th - S(17)) / 2;
            drawTextF(d, fnt, 13.5, v2(cx, text_y), if (here) col.header else if (hov) col.text else col.muted, label);
            cx += lw + S(4);
            if (locked) {
                drawTextF(d, font_regular, 10, v2(cx, text_y + S(3)), if (ch.flags & proto.chan_locked != 0) col.yellow else col.faint, ic.lock);
                cx += S(14);
            }
            if (live) {
                c.ImDrawList_AddCircleFilled(d, v2(cx + S(5), ty + th / 2), S(4), col.red, 0);
                cx += S(14);
            }
            if (call_here and !here) {
                drawTextF(d, font_regular, 11, v2(cx + S(2), text_y + S(2)), col.green, ic.headphones);
                cx += S(18);
            }
            if (ch.people > 0) {
                drawTextF(d, font_regular, 10, v2(cx + S(2), text_y + S(3)), col.faint, ic.users);
                drawTextF(d, font_semibold, 11, v2(cx + S(16), text_y + S(1.5)), col.faint, cnt);
            }
            if (hov) {
                const topic = ch.topicSlice();
                const what: []const u8 = if (here and (call_here or !t.calls_known)) tr("Você está aqui") else if (here) tr("Você está lendo o chat daqui, fora da call: clique pra voltar pra call") else if (live) tr("Ir pra lá: tem gente ao vivo (o chat, a voz e as telas de lá)") else tr("Ir pra lá: o chat, a voz e as telas de lá");
                tooltipText(fmtZ("#{s}\n{s}{s}{s}\n{s}", .{ name, what, if (topic.len > 0) "\n" else "", topic, tr("Clique direito: mais opções") }));
            }
            if (clicked and (!here or (t.calls_known and !call_here))) a.askChannel(cl, name, .both);
            x += tw + S(4);
            shown += 1;
        }
        // os que não couberam
        if (shown < t.n_chans) {
            c.igSetCursorScreenPos(v2(x, ty));
            const ml = fmtZ("+{d} {s}###chmore", .{ t.n_chans - shown, ic.chev_down });
            if (c.igInvisibleButton(ml.ptr, v2(more_w - S(6), th), 0)) _ = c.igOpenPopup_Str("##chmorepop", 0);
            const mh = c.igIsItemHovered(0);
            rectFill(d, x, ty, x + more_w - S(6), ty + th, if (mh) col.hover else withAlpha(col.text, 10), S(9));
            drawTextF(d, font_semibold, 12.5, v2(x + S(10), ty + (th - S(16)) / 2), if (hidden_live) col.red else col.muted, visibleLabel(ml));
            if (mh) tooltipText(tr("Mais canais"));
            menuPush();
            if (c.igBeginPopup("##chmorepop", 0)) {
                for (chans[0..t.n_chans], 0..) |*ch, i| {
                    const name = ch.nameSlice();
                    if (std.mem.eql(u8, name, cur)) continue;
                    const live = ch.flags & proto.chan_live != 0;
                    if (menuItem(fmtZ("{s}  #{s}{s}###chm{d}", .{ if (live) ic.circle else ic.comments, name, if (live) tr("  (ao vivo)") else "", i }), 0)) a.askChannel(cl, name, .both);
                }
                c.igEndPopup();
            }
            menuPop();
            x += more_w;
        }
        // a linha da aba em que estou: anda até a aba nova quando troca de canal
        if (cur_tab_x >= 0) {
            const ux = fx.smooth(fx.idOf("##tab-x"), cur_tab_x, 16);
            const uw = fx.smooth(fx.idOf("##tab-w"), cur_tab_w, 16);
            rectFill(d, ux + S(10), o.y + size.y - S(3), ux + uw - S(10), o.y + size.y, col.accent2, S(1.5));
        }
        c.igSetCursorScreenPos(v2(x, ty + (th - plus_w) / 2));
        if (iconButton("##newchan", ic.plus, plus_w, if (a.new_chan_open) col.header else col.muted, col.hover, tr("Criar um canal ou entrar num (no chat: /join nome)"))) {
            a.new_chan_open = !a.new_chan_open;
            a.focus_new_chan = a.new_chan_open;
        }
        a.tour_rects.tabs = .{ tabs_x0, ty, x + plus_w, ty + th };
        a.chanMenu(cl);
        c.igSetCursorScreenPos(o);
        c.igDummy(size);
    }

    /// Clique direito numa aba: o menu do canal (pra todo mundo; o que é de
    /// admin e OP aparece só pra eles).
    fn openChanMenu(a: *App, t: *const TopInfo, ch: *const client_mod.ChanInfo, default: bool) void {
        const name = ch.nameSlice();
        a.chan_menu_admin = t.admin;
        a.chan_menu_default = default;
        a.chan_menu_delete = false;
        a.chan_menu_len = @min(name.len, a.chan_menu.len);
        @memcpy(a.chan_menu[0..a.chan_menu_len], name[0..a.chan_menu_len]);
        a.chan_menu_flags = ch.flags;
        _ = c.igOpenPopup_Str("##chanmenu", 0);
    }

    /// Menu da sala (clique no nome dela): convite, link do navegador e, pra
    /// quem é admin, trancar, limpar o chat, banidos e estatísticas; sair.
    fn drawRoomMenu(a: *App, cl: *Client, t: *const TopInfo) void {
        menuPush();
        defer menuPop();
        if (!c.igBeginPopup("##roommenupop", 0)) return;
        defer c.igEndPopup();
        menuHeader(t.roomName(), if (a.server != null) tr("Você é quem hospeda essa sala") else routeText(t.route), col.muted);
        if (menuItem(fmtZ("{s}  Copiar o convite###rm_invite", .{ic.user_plus}), 0)) a.copyInvite();
        if (t.web_link and menuItem(fmtZ("{s}  Copiar o link pra assistir no navegador###weblink", .{ic.tv}), 0)) a.copyWebLink(cl);
        if (t.admin) {
            menuSection(tr("ADMIN"), col.blurple);
            if (menuItem(if (t.locked) fmtZ("{s}  Destrancar a sala###lockroom", .{ic.lock_open}) else fmtZ("{s}  Trancar a sala (ninguém novo entra)###lockroom", .{ic.lock}), 0))
                cl.admin(proto.admin_lock, 0, @intFromBool(!t.locked));
            // limpar o chat da sala (todos os canais e os arquivos): dois cliques
            const now = c.igGetTime();
            const armed = now - a.clear_armed_at < 4;
            if (armed) redrawIn(4 - (now - a.clear_armed_at));
            if (armed) c.igPushStyleColor_U32(c.ImGuiCol_Text, col.red);
            const clear_hit = menuItem(if (armed) fmtZ("{s}  Clique de novo: apaga o chat de todos os canais###clearchat", .{ic.eraser}) else fmtZ("{s}  Limpar o chat da sala…###clearchat", .{ic.eraser}), c.ImGuiSelectableFlags_NoAutoClosePopups);
            if (armed) c.igPopStyleColor(1);
            if (clear_hit) {
                if (armed) {
                    cl.admin(proto.admin_clear_chat, 0, 0);
                    a.clear_armed_at = -10;
                    c.igCloseCurrentPopup();
                } else a.clear_armed_at = now;
            }
            if (t.n_bans > 0 and menuItem(fmtZ("{s}  Banidos ({d})…###bans", .{ ic.gavel, t.n_bans }), 0)) a.open_bans = true;
        }
        if (t.owner and menuItem(fmtZ("{s}  Estatísticas do servidor###srvstats", .{ic.gauge}), 0)) a.setStatsOpen(cl, !a.stats_open);
        menuSection("", 0);
        c.igPushStyleColor_U32(c.ImGuiCol_Text, col.red);
        if (menuItem(if (a.server != null) fmtZ("{s}  Fechar a sala###leaveroom", .{ic.leave}) else fmtZ("{s}  Sair da sala###leaveroom", .{ic.leave}), 0)) a.askLeave();
        c.igPopStyleColor(1);
    }

    /// Campo flutuante embaixo das abas: canal novo, senha que o canal pediu,
    /// ou a senha/o tópico que o admin está mudando.
    fn drawChanPrompt(a: *App, cl: *Client) void {
        const which: u8 = if (a.chan_pw_len > 0) 1 else if (a.chan_edit != .none) 2 else if (a.new_chan_open) 3 else 0;
        if (which == 0) return;
        const w = S(330);
        const wp = c.igGetWindowPos();
        c.igSetNextWindowPos(v2(@max(wp.x + S(8), a.tabs_x - S(6)), wp.y + S(58) + S(6)), 0, v2(0, 0));
        c.igSetNextWindowSize(v2(w, 0), 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(12)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(12) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, S(1));
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, col.bg_float);
        c.igPushStyleColor_U32(c.ImGuiCol_Border, withAlpha(col.blurple, 150));
        _ = c.igBegin("##chanprompt", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_AlwaysAutoResize);
        c.igPopStyleColor(2);
        c.igPopStyleVar(3);
        defer c.igEnd();
        const ld = drawList();
        const fw = w - S(28);
        switch (which) {
            1 => {
                // o canal pediu senha: pergunta aqui (e manda o mesmo pedido de novo)
                pushFont(font_semibold, 13);
                textColored(col.yellow, fmtZ("{s}  O #{s} tem senha", .{ ic.lock, a.chan_pw_for[0..a.chan_pw_len] }));
                popFont();
                c.igDummy(v2(0, S(4)));
                if (a.focus_chan_pw) {
                    c.igSetKeyboardFocusHere(0);
                    a.focus_chan_pw = false;
                }
                if (iconField(ld, "##chanpw", ic.lock, "senha (Enter entra, Esc desiste)", &a.chan_pw_buf, fw, true, col.yellow, 1)) {
                    const pw = std.mem.sliceTo(&a.chan_pw_buf, 0);
                    a.sendChannel(cl, a.chan_pw_for[0..a.chan_pw_len], pw, a.chan_pw_how);
                    @memset(&a.chan_pw_buf, 0);
                    a.chan_pw_len = 0;
                }
                if (c.igIsItemActive() and c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) a.chan_pw_len = 0;
            },
            2 => {
                // admin/OP mudando a senha ou o tópico de um canal
                const pw_edit = a.chan_edit == .password;
                pushFont(font_semibold, 13);
                textColored(col.header, if (pw_edit) fmtZ("Senha nova do #{s}", .{a.chan_edit_for[0..a.chan_edit_len]}) else fmtZ("Tópico do #{s}", .{a.chan_edit_for[0..a.chan_edit_len]}));
                popFont();
                pushFont(font_regular, 12);
                textColored(col.faint, if (pw_edit) tr("Vazio = sem senha") else tr("Vazio = sem tópico"));
                popFont();
                c.igDummy(v2(0, S(4)));
                if (a.focus_chan_edit) {
                    c.igSetKeyboardFocusHere(0);
                    a.focus_chan_edit = false;
                }
                if (iconField(ld, "##chanedit", if (pw_edit) ic.lock else ic.pen, "Enter salva, Esc desiste", &a.chan_edit_buf, fw, pw_edit, col.blurple, 1)) {
                    cl.chanAdmin(if (pw_edit) proto.chan_act_password else proto.chan_act_topic, a.chan_edit_for[0..a.chan_edit_len], std.mem.sliceTo(&a.chan_edit_buf, 0), 0);
                    @memset(&a.chan_edit_buf, 0);
                    a.chan_edit = .none;
                }
                if (c.igIsItemActive() and c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) a.chan_edit = .none;
            },
            else => {
                pushFont(font_semibold, 13);
                textColored(col.header, tr("Criar um canal ou entrar num"));
                popFont();
                pushFont(font_regular, 12);
                textColored(col.faint, tr("Se ele não existir, é criado (e você manda nele)."));
                popFont();
                c.igDummy(v2(0, S(4)));
                if (a.focus_new_chan) {
                    c.igSetKeyboardFocusHere(0);
                    a.focus_new_chan = false;
                }
                if (iconField(ld, "##chanin", ic.plus, "nome do canal (Enter entra)", &a.new_chan_buf, fw, false, col.blurple, 1)) {
                    const nm = std.mem.trim(u8, std.mem.sliceTo(&a.new_chan_buf, 0), " #");
                    if (nm.len > 0) a.askChannel(cl, nm, .both);
                    @memset(&a.new_chan_buf, 0);
                    a.new_chan_open = false;
                }
                if (c.igIsItemActive() and c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) a.new_chan_open = false;
            },
        }
    }

    // ------------------------------------------------------- os painéis

    /// O cartão de vidro dos painéis (lista e chat). Devolve o retângulo de dentro.
    fn panelCard(d: *c.ImDrawList, x0: f32, y0: f32, x1: f32, y1: f32) void {
        const pr = S(16) * @max(col.round, 0.25);
        fx.shadow(d, x0, y0 + S(2), x1, y1 + S(2), pr, S(14), rgba(0x000000, 110));
        fx.gradRect(d, x0, y0, x1, y1, mixCol(col.bg_side, col.blurple, 0.05), col.bg_side, pr, .vertical);
        c.ImDrawList_AddRect(d, v2(x0, y0), v2(x1, y1), col.border, pr, col.border_w, 0);
        fx.edgeLine(d, x0 + pr, x1 - pr, y0, S(1.2), withAlpha(col.blurple, 170), withAlpha(col.accent2, 170));
    }

    /// Uma transmissão na lista da esquerda.
    const LiveItem = struct {
        m: Member,
        kind: u8,
        viewers: u16,
        who: [120]u8 = undefined, // quem está assistindo (nomes, pro meu cartão)
        who_len: usize = 0,
    };

    /// A página Pessoas do painel: quem está ao vivo (com o botão de
    /// assistir), ao vivo em outros canais e quem está no canal.
    fn drawPeople(a: *App, cl: *Client, size: c.ImVec2_c) void {
        const inner_w = size.x;

        cl.mutex.lock();
        const my_id = cl.my_id;
        const i_am_admin = cl.is_admin;
        var chat_ppl: [64]Member = undefined;
        const n_chat = @min(cl.chan_members.items.len, chat_ppl.len);
        @memcpy(chat_ppl[0..n_chat], cl.chan_members.items[0..n_chat]);
        var bot_ppl: [16]Member = undefined;
        const n_bots_away = @min(cl.room_bots.items.len, bot_ppl.len);
        @memcpy(bot_ppl[0..n_bots_away], cl.room_bots.items[0..n_bots_away]);
        var call_ppl: [64]Member = undefined;
        var n_call: usize = 0;
        var lives: [24]LiveItem = undefined;
        var n_lives: usize = 0;
        for (cl.members.items) |m| {
            if (m.in_call and n_call < call_ppl.len) {
                call_ppl[n_call] = m;
                n_call += 1;
            }
            // só dá pra assistir quem está na mesma call (o servidor manda a lista certa)
            if (!m.in_call and cl.calls_known) continue;
            for ([_]u8{ proto.kind_screen, proto.kind_camera }) |kind| {
                const on = if (kind == proto.kind_screen) m.streaming else m.camera();
                if (!on or n_lives == lives.len) continue;
                const stream = proto.streamId(m.id, kind);
                lives[n_lives] = .{ .m = m, .kind = kind, .viewers = 0 };
                const li = &lives[n_lives];
                for (cl.members.items) |*w| {
                    if (!w.isWatching(stream)) continue;
                    li.viewers += 1;
                    // os nomes de quem assiste (o meu cartão mostra no mouse)
                    if (m.id != cl.my_id) continue;
                    const nm = w.nameSlice();
                    const sep: []const u8 = if (li.who_len > 0) ", " else "";
                    if (li.who_len + sep.len + nm.len > li.who.len) continue;
                    @memcpy(li.who[li.who_len..][0..sep.len], sep);
                    li.who_len += sep.len;
                    @memcpy(li.who[li.who_len..][0..nm.len], nm);
                    li.who_len += nm.len;
                }
                n_lives += 1;
            }
        }
        const has_chans = cl.chans_supported;
        var chans: [proto.max_channels]client_mod.ChanInfo = undefined;
        const n_chans = cl.n_chans;
        @memcpy(chans[0..n_chans], cl.chans[0..n_chans]);
        var cur_buf: [proto.channel_name_max]u8 = undefined;
        const cur_len = cl.chan_name_len;
        @memcpy(cur_buf[0..cur_len], cl.chan_name[0..cur_len]);
        var call_buf: [proto.channel_name_max]u8 = undefined;
        const call_len = cl.call_name_len;
        @memcpy(call_buf[0..call_len], cl.call_name[0..call_len]);
        const calls_known = cl.calls_known;
        cl.mutex.unlock();
        const cur = cur_buf[0..cur_len];
        const my_call = call_buf[0..call_len];

        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_ItemSpacing, v2(0, 0));
        _ = c.igBeginChild_Str("sidelist", size, 0, 0);
        c.igPopStyleVar(1);
        defer {
            c.igEndChild();
            c.igPopStyleColor(1);
        }
        const ld = drawList();
        const cw = inner_w - S(16);

        // ---- ao vivo agora
        var p = c.igGetCursorScreenPos();
        _ = termHeader(ld, v2(p.x + S(12), p.y), fmtZ("AO VIVO AGORA · {d}", .{n_lives}));
        c.igDummy(v2(cw, S(24)));
        if (n_lives == 0) {
            // ninguém: um lugar tracejado dizendo o que vai aparecer aqui
            p = c.igGetCursorScreenPos();
            const bx = p.x + S(8);
            const bw = cw;
            const msg = tr("Ninguém ao vivo agora. Quando alguém compartilhar a tela, ela aparece aqui: é só clicar pra assistir.");
            pushFont(font_regular, 12.5);
            const ms = c.igCalcTextSize(msg.ptr, msg.ptr + msg.len, false, bw - S(28));
            popFont();
            const bh = ms.y + S(26);
            dashedRect(ld, bx, p.y, bx + bw, p.y + bh, withAlpha(col.text, 50), S(10));
            drawTextWrapF(ld, font_regular, 12.5, v2(bx + S(14), p.y + S(13)), col.muted, msg, bw - S(28));
            c.igDummy(v2(cw, bh + S(6)));
        }
        for (lives[0..n_lives]) |*li| a.liveCard(li, my_id, cw);
        if (n_lives > 1) {
            var unwatched: usize = 0;
            for (lives[0..n_lives]) |*li| {
                if (li.m.id != my_id and a.findView(proto.streamId(li.m.id, li.kind)) == null) unwatched += 1;
            }
            if (unwatched > 0) {
                c.igSetCursorPosX(S(8));
                c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(9) * col.round);
                if (secondaryButton(fmtZ("{s}  Assistir todas ({d})###watchallside", .{ ic.eye, unwatched }), v2(cw, S(32)))) a.watchAll(cl);
                c.igPopStyleVar(1);
                c.igDummy(v2(0, S(6)));
            }
        }
        // ao vivo em outro canal: um clique leva pra lá e já assiste
        if (has_chans and calls_known) {
            var any_else = false;
            for (chans[0..n_chans], 0..) |*ch, i| {
                if (ch.flags & proto.chan_live == 0 or std.mem.eql(u8, ch.nameSlice(), my_call)) continue;
                if (!any_else) {
                    c.igDummy(v2(0, S(4)));
                    p = c.igGetCursorScreenPos();
                    _ = termHeader(ld, v2(p.x + S(12), p.y), tr("AO VIVO EM OUTROS CANAIS"));
                    c.igDummy(v2(cw, S(22)));
                    any_else = true;
                }
                c.igSetCursorPosX(S(8));
                p = c.igGetCursorScreenPos();
                const rh = S(34);
                if (c.igInvisibleButton(fmtZ("##else{d}", .{i}).ptr, v2(cw, rh), 0)) {
                    a.askChannel(cl, ch.nameSlice(), .both);
                    a.watch_first_live = true;
                }
                const hov = c.igIsItemHovered(0);
                if (hov) tooltipText(fmtZ("Ir pro #{s} e assistir", .{ch.nameSlice()}));
                rectFill(ld, p.x, p.y, p.x + cw, p.y + rh, if (hov) col.hover else withAlpha(col.red, 18), S(8));
                c.ImDrawList_AddCircleFilled(ld, v2(p.x + S(14), p.y + rh / 2), S(4), col.red, 0);
                drawTextF(ld, font_semibold, 13, v2(p.x + S(26), p.y + (rh - S(16)) / 2), col.text, fmtZ("#{s}", .{ch.nameSlice()}));
                const go = fmtZ("ir e assistir {s}", .{ic.arrow_right});
                const gs = textSizeF(font_semibold, 11.5, go);
                drawTextF(ld, font_semibold, 11.5, v2(p.x + cw - gs.x - S(10), p.y + (rh - gs.y) / 2), if (hov) col.header else col.muted, go);
                c.igDummy(v2(cw, S(4)));
            }
        }

        // ---- quem está no canal; embaixo, quem está na minha call e não está
        // no chat (a call é de outro canal, ou a pessoa foi ler outro)
        c.igDummy(v2(0, S(10)));
        p = c.igGetCursorScreenPos();
        rectFill(ld, p.x + S(10), p.y, p.x + inner_w - S(10), p.y + S(1), withAlpha(col.text, 18), 0);
        c.igDummy(v2(0, S(12)));
        var w_call: usize = 0;
        for (call_ppl[0..n_call]) |m| {
            const in_chat = for (chat_ppl[0..n_chat]) |x| {
                if (x.id == m.id) break true;
            } else false;
            if (!in_chat) {
                call_ppl[w_call] = m;
                w_call += 1;
            }
        }
        n_call = w_call;
        const same_call = std.mem.eql(u8, my_call, cur);
        const other_call = has_chans and calls_known and call_len > 0 and n_call > 0;
        p = c.igGetCursorScreenPos();
        _ = termHeader(ld, v2(p.x + S(12), p.y), if (has_chans) fmtZ("NO #{s} · {d}", .{ cur, n_chat }) else fmtZ("NA SALA · {d}", .{n_chat}));
        c.igDummy(v2(cw, S(22)));
        const chat_op: OpCtx = .{ .mask = proto.member_kind_op_chan, .where = cur, .mine = chanFlags(chans[0..n_chans], cur) & proto.chan_mine != 0 };
        const call_op: OpCtx = .{ .mask = proto.member_kind_op_call, .where = my_call, .mine = chanFlags(chans[0..n_chans], my_call) & proto.chan_mine != 0 };
        for (chat_ppl[0..n_chat]) |*m| a.memberRow(m, my_id, inner_w, i_am_admin, chat_op);
        if (other_call) {
            c.igDummy(v2(0, S(6)));
            c.igSetCursorPosX(S(12));
            pushFont(font_bold, 11);
            textColored(col.green, if (same_call) fmtZ("{s}  NA CALL, LENDO OUTRO CANAL · {d}", .{ ic.headphones, n_call }) else fmtZ("{s}  NA CALL #{s} · {d}", .{ ic.headphones, my_call, n_call }));
            popFont();
            c.igDummy(v2(0, S(2)));
            for (call_ppl[0..n_call]) |*m| a.memberRow(m, my_id, inner_w, i_am_admin, call_op);
        }
        // bots que estão em outro canal: clique direito → chamar pra minha call
        if (n_bots_away > 0) {
            c.igDummy(v2(0, S(6)));
            c.igSetCursorPosX(S(12));
            pushFont(font_bold, 11);
            textColored(col.muted, fmtZ("BOTS EM OUTROS CANAIS · {d}", .{n_bots_away}));
            popFont();
            c.igDummy(v2(0, S(2)));
            for (bot_ppl[0..n_bots_away]) |*m| a.memberRow(m, my_id, inner_w, i_am_admin, .{});
        }
        c.igDummy(v2(0, S(8)));
        // o menu de alguém (clique direito) vale pras três listas
        var all: [128]Member = undefined;
        var n_all: usize = 0;
        for (chat_ppl[0..n_chat]) |m| {
            all[n_all] = m;
            n_all += 1;
        }
        for ([_][]const Member{ call_ppl[0..n_call], bot_ppl[0..n_bots_away] }) |list| for (list) |m| {
            const dup = for (all[0..n_all]) |x| {
                if (x.id == m.id) break true;
            } else false;
            if (!dup and n_all < all.len) {
                all[n_all] = m;
                n_all += 1;
            }
        };
        a.memberMenu(cl, all[0..n_all]);
        a.botPanelPopup(cl);
    }

    /// Um cartão de quem está ao vivo: quem, o quê, quantos assistem e o
    /// botão (Assistir / Assistindo / Parar). O cartão inteiro é o botão.
    fn liveCard(a: *App, li: *const LiveItem, my_id: u32, w: f32) void {
        const d = drawList();
        const m = &li.m;
        const stream = proto.streamId(m.id, li.kind);
        const me = m.id == my_id;
        const camera = li.kind == proto.kind_camera;
        const watching = !me and a.findView(stream) != null;
        const h = S(60);
        c.igSetCursorPosX(S(8));
        const p = c.igGetCursorScreenPos();
        c.igPushID_Int(@bitCast(stream));
        defer c.igPopID();
        const clicked = c.igInvisibleButton("live", v2(w, h), 0);
        const hov = c.igIsItemHovered(0);
        if (a.n_live_rects < a.live_rects.len) {
            a.live_rects[a.n_live_rects] = .{ .stream = stream, .x0 = p.x, .y0 = p.y, .x1 = p.x + w, .y1 = p.y + h };
            a.n_live_rects += 1;
        }
        const r = S(12) * col.round;
        const k = fx.smooth(fx.idMix(stream, 0x11e), if (hov or watching) 1 else 0, 14);
        fx.gradRect(d, p.x, p.y, p.x + w, p.y + h, mixCol(col.bg_main, withAlpha(col.red, 40), 0.25 + 0.2 * k), col.bg_main, r, .horizontal);
        c.ImDrawList_AddRect(d, v2(p.x, p.y), v2(p.x + w, p.y + h), mixCol(withAlpha(col.red, 90), if (watching) withAlpha(col.green, 200) else withAlpha(col.blurple, 220), k), r, S(1), 0);
        rectFill(d, p.x + S(1), p.y + S(12), p.x + S(4), p.y + h - S(12), if (watching) col.green else col.live, S(2));
        drawAvatar(d, v2(p.x + S(28), p.y + h / 2), S(15), m.id, m.nameSlice(), true);
        c.ImDrawList_AddCircleFilled(d, v2(p.x + S(39), p.y + h / 2 + S(10)), S(5), col.live, 0);
        // o botão da direita
        const btn_full = w >= S(230);
        const label: []const u8 = if (me) (if (btn_full) fmtZ("{s}  Parar", .{ic.stop}) else ic.stop) else if (watching and hov) (if (btn_full) fmtZ("{s}  Parar", .{ic.eye_slash}) else ic.eye_slash) else if (watching) (if (btn_full) fmtZ("{s}  Assistindo", .{ic.check}) else ic.check) else if (btn_full) fmtZ("{s}  Assistir", .{ic.eye}) else ic.eye;
        const bts = textSizeF(font_semibold, 12.5, label);
        const bw = bts.x + S(22);
        const bh = S(28);
        const bx = p.x + w - bw - S(10);
        const byy = p.y + (h - bh) / 2;
        const fill = if (me or (watching and hov)) col.red else if (watching) withAlpha(col.green, 50) else if (hov) col.blurple_hover else col.blurple;
        if (!watching or hov) {
            if (col.glow > 0.01 and !watching) fx.glow(d, bx, byy, bx + bw, byy + bh, S(8), S(8), col.blurple, 0.25 * col.glow);
            rectFill(d, bx, byy, bx + bw, byy + bh, fill, S(8));
        } else {
            rectFill(d, bx, byy, bx + bw, byy + bh, fill, S(8));
            c.ImDrawList_AddRect(d, v2(bx, byy), v2(bx + bw, byy + bh), withAlpha(col.green, 200), S(8) * col.round, S(1), 0);
        }
        drawTextF(d, font_semibold, 12.5, v2(bx + (bw - bts.x) / 2, byy + (bh - bts.y) / 2), if (watching and !hov) col.green else col.white, label);
        // quem (com quantos assistem do lado) e o quê
        const tx = p.x + S(52);
        const max_w = bx - tx - S(8);
        var vb: [24]u8 = undefined;
        const vt = std.fmt.bufPrint(&vb, "{s} {d}", .{ ic.eye, li.viewers }) catch "";
        const vw = textSizeF(font_semibold, 11, vt).x;
        var nb: [64]u8 = undefined;
        const nm = if (me) tr("Você") else m.nameSlice();
        const nm_s = ellipsizeMiddle(font_semibold, 14, nm, max_w - vw - S(8), &nb);
        drawTextF(d, font_semibold, 14, v2(tx, p.y + S(11)), col.header, nm_s);
        const vx = tx + textSizeF(font_semibold, 14, nm_s).x + S(7);
        drawTextF(d, font_semibold, 11, v2(vx, p.y + S(13.5)), if (li.viewers > 0) col.muted else col.faint, vt);
        var sb: [96]u8 = undefined;
        const what = if (camera)
            std.fmt.bufPrint(&sb, "{s}  {s}", .{ ic.video, tr("câmera") }) catch ""
        else if (m.h > 0 and m.fps > 0)
            std.fmt.bufPrint(&sb, "{s}  {d}p · {d} q/s", .{ ic.desktop, m.h, m.fps }) catch ""
        else if (m.h > 0)
            std.fmt.bufPrint(&sb, "{s}  {d}p", .{ ic.desktop, m.h }) catch ""
        else
            std.fmt.bufPrint(&sb, "{s}  {s}", .{ ic.desktop, tr("tela") }) catch "";
        var eb: [120]u8 = undefined;
        drawTextF(d, font_regular, 11.5, v2(tx, p.y + S(33)), col.muted, ellipsizeMiddle(font_regular, 11.5, what, max_w, &eb));
        if (hov) {
            const tip: [:0]const u8 = if (me and li.who_len > 0)
                fmtZ("Assistindo você: {s}\nClique pra parar de compartilhar", .{li.who[0..li.who_len]})
            else if (me)
                tr("Você está ao vivo (ninguém assistindo ainda): clique pra parar de compartilhar")
            else if (watching) tr("Clique pra parar de assistir") else fmtZ("Clique pra assistir {s}", .{m.nameSlice()});
            tooltipText(tip);
        }
        if (clicked) {
            if (me) {
                if (camera) a.stopCamera() else a.stopSharing();
            } else if (watching) a.unwatch(stream) else a.watch(stream);
        }
        c.igDummy(v2(w, S(6)));
    }

    /// Assiste todo mundo ao vivo na minha call que eu ainda não assisto.
    fn watchAll(a: *App, cl: *Client) void {
        var ids: [24]u32 = undefined;
        var n: usize = 0;
        cl.mutex.lock();
        const my_id = cl.my_id;
        for (cl.members.items) |*m| {
            if (m.id == my_id or (!m.in_call and cl.calls_known)) continue;
            if (m.streaming and n < ids.len) {
                ids[n] = proto.streamId(m.id, proto.kind_screen);
                n += 1;
            }
        }
        cl.mutex.unlock();
        for (ids[0..n]) |st| a.watch(st);
    }

    fn unwatchAll(a: *App) void {
        while (a.views.items.len > 0) a.unwatch(a.views.items[a.views.items.len - 1].stream);
    }

    /// O painel do lado do palco: as abas Chat e Pessoas em cima e a página
    /// escolhida embaixo. `left`: fica na esquerda; `over`: passa por cima do
    /// palco (janela estreita), com sombra.
    fn drawPanel(a: *App, cl: *Client, size: c.ImVec2_c, left: bool, over: bool) void {
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_ItemSpacing, v2(0, 0));
        _ = c.igBeginChild_Str("panel", size, 0, c.ImGuiWindowFlags_NoScrollbar | c.ImGuiWindowFlags_NoScrollWithMouse);
        defer {
            c.igEndChild();
            c.igPopStyleVar(2);
            c.igPopStyleColor(1);
        }
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        const x0 = o.x + if (left) S(10) else S(0);
        const y0 = o.y + S(10);
        const x1 = o.x + size.x - if (left) S(0) else S(10);
        const y1 = o.y + size.y - S(10);
        if (over) fx.shadow(d, x0, y0, x1, y1, S(14), S(22), rgba(0x000000, 160));
        panelCard(d, x0, y0, x1, y1);
        a.splitter("##panelsplit", left, &a.cfg.panel_w, 300, 900, 350, tr("Arraste pra mudar a largura do painel (duplo clique: normal)"));

        // as abas: Chat e Pessoas (com quantos ao vivo), e fechar
        cl.mutex.lock();
        const n_people = cl.chan_members.items.len;
        var topic_buf: [proto.chan_topic_max]u8 = undefined;
        var topic_len: usize = 0;
        for (cl.chans[0..cl.n_chans]) |*ch| if (std.mem.eql(u8, ch.nameSlice(), cl.chan_name[0..cl.chan_name_len])) {
            topic_len = @min(ch.topic_len, topic_buf.len);
            @memcpy(topic_buf[0..topic_len], ch.topicSlice()[0..topic_len]);
        };
        cl.mutex.unlock();
        const th = S(46);
        const tabs_x = x0 + S(10);
        const tab_y = y0 + S(4);
        var tab_x = tabs_x;
        const labels = [2][:0]const u8{ tr("Chat###ptab0"), tr("Pessoas###ptab1") };
        var tx_pos: [2]f32 = undefined;
        var tx_w: [2]f32 = undefined;
        for (labels, 0..) |lb, i| {
            const page: u8 = @intCast(i);
            const here = a.cfg.panel_page == page;
            const text = visibleLabel(lb);
            var extra: f32 = 0;
            var badge_buf: [8]u8 = undefined;
            const badge: []const u8 = if (i == 0 and a.chat_unread > 0 and !here)
                std.fmt.bufPrint(&badge_buf, "{d}", .{@min(a.chat_unread, 99)}) catch ""
            else if (i == 1)
                std.fmt.bufPrint(&badge_buf, "{d}", .{n_people}) catch ""
            else
                "";
            const bw = if (badge.len > 0) textSizeF(font_bold, 10.5, badge).x + S(12) else 0;
            if (badge.len > 0) extra = bw + S(6);
            const tw = textSizeF(font_semibold, 14, text).x + extra + S(24);
            c.igSetCursorScreenPos(v2(tab_x, tab_y));
            if (c.igInvisibleButton(lb.ptr, v2(tw, th - S(4)), 0) and !here) {
                a.cfg.panel_page = page;
                if (page == 0) a.focus_chat = true;
                config.save(&a.cfg);
            }
            const hov = c.igIsItemHovered(0);
            drawTextF(d, font_semibold, 14, v2(tab_x + S(12), tab_y + (th - S(4) - S(18)) / 2), if (here) col.header else if (hov) col.text else col.muted, text);
            if (badge.len > 0) {
                const bx = tab_x + S(12) + textSizeF(font_semibold, 14, text).x + S(6);
                const by = tab_y + (th - S(4)) / 2 - S(9);
                const unread = i == 0;
                rectFill(d, bx, by, bx + bw, by + S(18), if (unread) col.red else withAlpha(col.text, 20), S(9));
                drawTextF(d, font_bold, 10.5, v2(bx + S(6), by + S(2)), if (unread) col.white else col.muted, badge);
            }
            tx_pos[i] = tab_x;
            tx_w[i] = tw;
            tab_x += tw + S(2);
        }
        // a linha embaixo da aba escolhida anda até ela
        const sel: usize = a.cfg.panel_page;
        const ux = fx.smooth(fx.idOf("##ptab-x"), tx_pos[sel], 16);
        const uw = fx.smooth(fx.idOf("##ptab-w"), tx_w[sel], 16);
        rectFill(d, x0 + S(12), y0 + th, x1 - S(12), y0 + th + S(1), col.border, 0);
        rectFill(d, ux + S(8), y0 + th - S(2), ux + uw - S(8), y0 + th + S(1), col.accent2, S(1.5));
        c.igSetCursorScreenPos(v2(x1 - S(40), y0 + S(9)));
        if (iconButton("##hidechat", ic.xmark, S(30), col.muted, col.hover, tr("Fechar o painel (Ctrl+J)"))) {
            a.cfg.show_chat = false;
            config.save(&a.cfg);
        }
        var top = y0 + th + S(4);
        if (a.cfg.panel_page == 0) {
            // o tópico do canal, em cima do chat
            if (topic_len > 0) {
                var eb: [proto.chan_topic_max + 8]u8 = undefined;
                const tt = ellipsizeMiddle(font_regular, 12, topic_buf[0..topic_len], x1 - x0 - S(36), &eb);
                drawTextF(d, font_regular, 12, v2(x0 + S(18), top + S(6)), col.faint, tt);
                if (c.igIsMouseHoveringRect(v2(x0, top), v2(x1, top + S(24)), true)) tooltipText(fmtZ("{s}", .{topic_buf[0..topic_len]}));
                top += S(24);
            }
            c.igSetCursorScreenPos(v2(x0 + S(4), top));
            a.drawChat(cl, v2(x1 - x0 - S(8), y1 - top - S(4)));
        } else {
            c.igSetCursorScreenPos(v2(x0 + S(4), top + S(8)));
            a.drawPeople(cl, v2(x1 - x0 - S(8), y1 - top - S(12)));
        }
        a.tour_rects.chat = .{ x0, y0, x1, y1 };
    }

    // ------------------------------------------------------- ajuda e tour

    /// Como usar: os cinco passos com desenho, os atalhos e o tour de novo.
    fn drawHelp(a: *App, size: c.ImVec2_c) void {
        const w = @min(S(760), size.x - S(40));
        const h = @min(S(620), size.y - S(40));
        const wp = c.igGetWindowPos();
        // aparece subindo, com o fundo escurecendo; clicar fora fecha
        const appear = fx.enter(fx.idOf("##help-appear"), 0, 1, 13);
        c.igSetNextWindowPos(wp, 0, v2(0, 0));
        c.igSetNextWindowSize(size, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 0);
        _ = c.igBegin("##helpdim", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoBackground | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove);
        c.igPopStyleVar(2);
        rectFill(drawList(), wp.x, wp.y, wp.x + size.x, wp.y + size.y, withAlpha(col.black, @intFromFloat(150 * appear)), 0);
        if (c.igInvisibleButton("##helpdimbtn", size, 0)) a.help_open = false;
        c.igEnd();
        c.igSetNextWindowPos(v2(wp.x + (size.x - w) / 2, wp.y + (size.y - h) / 2 + (1 - appear) * S(18)), 0, v2(0, 0));
        c.igSetNextWindowSize(v2(w, h), 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(26), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(16) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, S(1));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_Alpha, @max(0.05, appear));
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, col.bg_float);
        c.igPushStyleColor_U32(c.ImGuiCol_Border, col.border);
        _ = c.igBegin("##help", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove);
        c.igPopStyleColor(2);
        c.igPopStyleVar(4);
        defer c.igEnd();
        if (c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) a.help_open = false;
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        const cw = w - S(52);
        drawTextF(d, font_heading, 20, o, col.header, tr("Como usar o telinha"));
        drawTextF(d, font_regular, 13, v2(o.x, o.y + S(30)), col.muted, tr("Cinco coisas e você já sabe tudo."));
        c.igSetCursorScreenPos(v2(o.x + cw - S(32), o.y - S(4)));
        if (iconButton("##helpclose", ic.xmark, S(32), col.muted, col.hover, tr("Fechar (Esc)"))) a.help_open = false;
        c.igSetCursorScreenPos(v2(o.x, o.y + S(62)));
        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        _ = c.igBeginChild_Str("helpbody", v2(cw, h - S(44) - S(62) - S(58)), 0, 0);
        const bd = drawList();
        const steps = [_]struct { []const u8, u32, [:0]const u8, [:0]const u8 }{
            .{ ic.eye, col.blurple, tr("Assistir"), tr("Quem está ao vivo aparece no meio da tela e em Pessoas (na barra de baixo). Clique em Assistir. Dá pra assistir várias telas ao mesmo tempo, e clicar de novo para.") },
            .{ ic.desktop, col.green, tr("Compartilhar a sua tela"), tr("Clique em Compartilhar tela, na barra de baixo. Escolha a tela ou a janela e comece. Pra parar, o botão vermelho do lado.") },
            .{ ic.comments, col.accent2, tr("Conversar"), tr("O botão Chat, na barra de baixo, abre o chat do canal do lado. O microfone começa desligado: clique em Microfone (ou Ctrl+M) pra falar.") },
            .{ ic.hashtag, col.yellow, tr("Canais"), tr("As abas em cima são os canais. Cada um tem o seu chat, a sua voz e as suas telas: clique numa aba pra ir pra lá.") },
            .{ ic.user_plus, col.red, tr("Chamar a galera"), tr("Clique em Convidar (em cima, na direita) e mande o convite. Quem receber cola na tela inicial do telinha e entra.") },
        };
        const two = cw >= S(560);
        const card_w = if (two) (cw - S(14)) / 2 else cw;
        var y: f32 = c.igGetCursorScreenPos().y;
        const x0 = c.igGetCursorScreenPos().x;
        var row_h: f32 = 0;
        for (steps, 0..) |st, i| {
            const col_i = if (two) i % 2 else 0;
            const x = x0 + @as(f32, @floatFromInt(col_i)) * (card_w + S(14));
            pushFont(font_regular, 13);
            const body = c.igCalcTextSize(st[3].ptr, st[3].ptr + st[3].len, false, card_w - S(74));
            popFont();
            const ch = @max(S(86), body.y + S(46));
            rectFill(bd, x, y, x + card_w, y + ch, withAlpha(col.text, 8), S(12));
            c.ImDrawList_AddRect(bd, v2(x, y), v2(x + card_w, y + ch), withAlpha(st[1], 70), S(12) * col.round, S(1), 0);
            // o número e o ícone
            c.ImDrawList_AddCircleFilled(bd, v2(x + S(32), y + S(32)), S(19), withAlpha(st[1], 40), 0);
            const is = textSizeF(font_regular, 16, st[0]);
            drawTextF(bd, font_regular, 16, v2(x + S(32) - is.x / 2, y + S(32) - is.y / 2), st[1], st[0]);
            const num = fmtZ("{d}", .{i + 1});
            c.ImDrawList_AddCircleFilled(bd, v2(x + S(46), y + S(18)), S(8), st[1], 0);
            const ns = textSizeF(font_bold, 10, num);
            drawTextF(bd, font_bold, 10, v2(x + S(46) - ns.x / 2, y + S(18) - ns.y / 2), theme.textOn(st[1]), num);
            drawTextF(bd, font_semibold, 15, v2(x + S(64), y + S(14)), col.header, st[2]);
            drawTextWrapF(bd, font_regular, 13, v2(x + S(64), y + S(36)), col.text, st[3], card_w - S(74));
            row_h = @max(row_h, ch);
            if (!two or col_i == 1 or i == steps.len - 1) {
                y += row_h + S(12);
                row_h = 0;
            }
        }
        // atalhos
        y += S(8);
        _ = termHeader(bd, v2(x0, y), tr("ATALHOS"));
        y += S(24);
        const keys = [_]struct { [:0]const u8, [:0]const u8 }{
            .{ "Ctrl+M", tr("liga e desliga o microfone") },
            .{ "Ctrl+D", tr("para de ouvir a call (e volta)") },
            .{ "Ctrl+J", tr("abre e fecha o chat") },
            .{ "Ctrl+B", tr("abre e fecha Pessoas (quem está ao vivo)") },
            .{ "F11", tr("tela cheia") },
            .{ "F1", tr("esta ajuda") },
            .{ "Esc", tr("sai da tela cheia e do cinema") },
        };
        for (keys, 0..) |kk, i| {
            const col_i = if (two) i % 2 else 0;
            const x = x0 + @as(f32, @floatFromInt(col_i)) * (card_w + S(14));
            const ks = textSizeF(monoFont(), 12, kk[0]);
            rectFill(bd, x, y, x + ks.x + S(14), y + S(22), withAlpha(col.text, 16), S(5));
            c.ImDrawList_AddRect(bd, v2(x, y), v2(x + ks.x + S(14), y + S(22)), withAlpha(col.text, 40), S(5), S(1), 0);
            drawTextF(bd, monoFont(), 12, v2(x + S(7), y + (S(22) - ks.y) / 2), col.header, kk[0]);
            drawTextF(bd, font_regular, 13, v2(x + ks.x + S(24), y + S(3)), col.muted, kk[1]);
            if (!two or col_i == 1 or i == keys.len - 1) y += S(30);
        }
        c.igSetCursorScreenPos(v2(x0, y));
        c.igDummy(v2(cw - S(4), S(4)));
        c.igEndChild();
        c.igPopStyleColor(1);
        // embaixo: o tour de novo, o guia completo e fechar
        const by = o.y + h - S(44) - S(44);
        c.igSetCursorScreenPos(v2(o.x, by));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(10) * col.round);
        if (secondaryButton(fmtZ("{s}  Fazer o tour de novo###tourreplay", .{ic.hand_pointer}), v2(S(220), S(40)))) {
            a.help_open = false;
            a.tour_step = 0;
            a.tour_on = true;
            a.tour_fresh = true;
        }
        c.igSameLine(0, S(10));
        if (secondaryButton(fmtZ("{s}  Guia completo###helpguide", .{ic.link}), v2(S(180), S(40)))) openGuide();
        c.igSameLine(0, S(10));
        c.igSetCursorScreenPos(v2(o.x + cw - S(150), by));
        if (primaryButton(tr("Entendi###helpok"), v2(S(150), S(40)), col.blurple, col.blurple_hover, col.blurple_active)) a.help_open = false;
        c.igPopStyleVar(1);
    }

    /// Os passos do tour (o que mostrar e onde).
    const TourStep = struct { title: [:0]const u8, body: [:0]const u8 };

    /// O tour da primeira vez numa sala: escurece tudo menos um pedaço da
    /// tela e explica ele. Parado: só redesenha quando a pessoa clica.
    fn tourTick(a: *App, cl: *Client, size: c.ImVec2_c) void {
        if (!a.tour_on) {
            // primeira vez numa sala (já conectado e com a tela montada)
            if (a.cfg.tour_done or a.tour_offered or noTourInQa()) return;
            cl.mutex.lock();
            const ok = cl.status == .connected;
            cl.mutex.unlock();
            if (!ok) return;
            if (a.tour_wait_at == 0) {
                a.tour_wait_at = c.igGetTime() + 0.8;
                redrawIn(0.85);
                return;
            }
            if (c.igGetTime() < a.tour_wait_at) return;
            a.tour_offered = true;
            a.tour_on = true;
            a.tour_fresh = true;
            a.tour_step = 0;
        }
        const steps = [_]TourStep{
            .{ .title = tr("Quem está ao vivo"), .body = tr("Em Pessoas fica quem está na sala e quem está compartilhando a tela, com o botão Assistir. Quando alguém transmite, aparece também no meio da tela.") },
            .{ .title = tr("Compartilhar a sua tela"), .body = tr("Clique aqui pra mostrar a sua tela ou uma janela. Você escolhe o que antes de começar.") },
            .{ .title = tr("O chat"), .body = tr("Aqui abre e fecha o chat do canal (Ctrl+J). O microfone começa desligado: o botão Microfone fica aqui na barra.") },
            .{ .title = tr("Os canais"), .body = tr("Cada aba é um canal, com o seu chat, a sua voz e as suas telas. Clique numa aba pra ir pra lá; o + cria um canal.") },
            .{ .title = tr("Chamar a galera"), .body = tr("Copie o convite e mande pra quem vai assistir. Pronto: é só isso. A ajuda (o ? aqui do lado) explica tudo de novo.") },
        };
        const rects = [_]?[4]f32{ a.tour_rects.side, a.tour_rects.share, a.tour_rects.chat, a.tour_rects.tabs, a.tour_rects.invite };
        // pula o passo sem lugar na tela (lista escondida, servidor sem canais)
        while (a.tour_step < steps.len and rects[a.tour_step] == null) a.tour_step += 1;
        if (a.tour_step >= steps.len) {
            a.endTour();
            return;
        }
        const r = rects[a.tour_step].?;
        const st = steps[a.tour_step];
        const wp = c.igGetWindowPos();
        // uma janela por cima de tudo (menos o balão) que escurece e pega os
        // cliques: o resto da tela não responde durante o tour
        c.igSetNextWindowPos(wp, 0, v2(0, 0));
        c.igSetNextWindowSize(size, 0);
        // pra frente só quando aparece (o balão vem depois, por cima): pedir o
        // foco a cada quadro soltaria o clique no balão no meio
        if (a.tour_fresh) c.igSetNextWindowFocus();
        a.tour_fresh = false;
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 0);
        _ = c.igBegin("##tourblock", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoBackground | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove);
        c.igPopStyleVar(2);
        _ = c.igInvisibleButton("##tourcatch", size, 0);
        const fg = drawList();
        const pad = S(6);
        const rx0 = r[0] - pad;
        const ry0 = r[1] - pad;
        const rx1 = r[2] + pad;
        const ry1 = r[3] + pad;
        const dim = rgba(0x000000, 170);
        const W = wp.x + size.x;
        const H = wp.y + size.y;
        // escurece em volta do destaque (quatro retângulos) e contorna ele
        rectFill(fg, wp.x, wp.y, W, ry0, dim, 0);
        rectFill(fg, wp.x, ry1, W, H, dim, 0);
        rectFill(fg, wp.x, ry0, rx0, ry1, dim, 0);
        rectFill(fg, rx1, ry0, W, ry1, dim, 0);
        if (col.glow > 0.01) fx.glow(fg, rx0, ry0, rx1, ry1, S(12), S(14), col.blurple, 0.6);
        c.ImDrawList_AddRect(fg, v2(rx0, ry0), v2(rx1, ry1), col.blurple, S(12), S(2), 0);
        // o balão: do lado que tem espaço
        const bw = S(330);
        const bh = S(170);
        var bx: f32 = undefined;
        var by: f32 = undefined;
        if (rx1 + S(16) + bw < W - S(10)) {
            bx = rx1 + S(16);
            by = std.math.clamp((ry0 + ry1) / 2 - bh / 2, wp.y + S(10), H - bh - S(10));
        } else if (rx0 - S(16) - bw > wp.x + S(10)) {
            bx = rx0 - S(16) - bw;
            by = std.math.clamp((ry0 + ry1) / 2 - bh / 2, wp.y + S(10), H - bh - S(10));
        } else if (ry1 + S(16) + bh < H - S(10)) {
            bx = std.math.clamp((rx0 + rx1) / 2 - bw / 2, wp.x + S(10), W - bw - S(10));
            by = ry1 + S(16);
        } else {
            bx = std.math.clamp((rx0 + rx1) / 2 - bw / 2, wp.x + S(10), W - bw - S(10));
            by = @max(wp.y + S(10), ry0 - S(16) - bh);
        }
        c.igEnd();
        c.igSetNextWindowPos(v2(bx, by), 0, v2(0, 0));
        c.igSetNextWindowSize(v2(bw, bh), 0);
        c.igSetNextWindowFocus();
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(18), S(16)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(14) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, S(1.5));
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, col.bg_float);
        c.igPushStyleColor_U32(c.ImGuiCol_Border, col.blurple);
        _ = c.igBegin("##tour", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove);
        c.igPopStyleColor(2);
        c.igPopStyleVar(3);
        defer c.igEnd();
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        const iw = bw - S(36);
        const cnt = fmtZ("{d} / {d}", .{ a.tour_step + 1, steps.len });
        const cs = textSizeF(font_semibold, 11.5, cnt);
        drawTextF(d, font_semibold, 11.5, v2(o.x + iw - cs.x, o.y + S(3)), col.faint, cnt);
        drawTextF(d, font_heading, 16, o, col.header, st.title);
        drawTextWrapF(d, font_regular, 13, v2(o.x, o.y + S(28)), col.text, st.body, iw);
        const btn_y = o.y + bh - S(32) - S(36);
        c.igSetCursorScreenPos(v2(o.x, btn_y));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(9) * col.round);
        if (secondaryButton(tr("Pular###tourskip"), v2(S(90), S(34)))) a.endTour();
        const last = a.tour_step + 1 >= steps.len;
        c.igSetCursorScreenPos(v2(o.x + iw - S(130), btn_y));
        if (primaryButton(if (last) tr("Entendi!###tournext") else tr("Próximo###tournext"), v2(S(130), S(34)), col.blurple, col.blurple_hover, col.blurple_active) or c.igIsKeyPressed_Bool(c.ImGuiKey_Enter, false) or c.igIsKeyPressed_Bool(c.ImGuiKey_RightArrow, false)) {
            a.tour_step += 1;
            if (last) a.endTour();
        }
        c.igPopStyleVar(1);
        if (c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) a.endTour();
    }

    fn endTour(a: *App) void {
        a.tour_on = false;
        if (!a.cfg.tour_done) {
            a.cfg.tour_done = true;
            config.save(&a.cfg);
        }
    }

    // ------------------------------------------------- estatísticas do servidor

    fn setStatsOpen(a: *App, cl: *Client, on: bool) void {
        a.stats_open = on;
        cl.wantStats(on);
        if (on) {
            a.stats_hist_n = 0;
            a.stats_seen = 0;
        }
    }

    /// Guarda no histórico (gráfico) cada estatística nova que chega.
    fn takeStats(a: *App, cl: *Client) ?client_mod.ServerStats {
        cl.mutex.lock();
        defer cl.mutex.unlock();
        if (cl.stats_gen == 0) return null;
        const st = cl.stats;
        if (cl.stats_gen != a.stats_seen) {
            a.stats_seen = cl.stats_gen;
            if (st.window_ms > 0) {
                if (a.stats_hist_n == a.stats_hist.len) {
                    std.mem.copyForwards(u16, a.stats_hist[0 .. a.stats_hist.len - 1], a.stats_hist[1..]);
                    std.mem.copyForwards(u32, a.stats_out_hist[0 .. a.stats_out_hist.len - 1], a.stats_out_hist[1..]);
                    a.stats_hist_n -= 1;
                }
                a.stats_hist[a.stats_hist_n] = @intCast(@min(65535, st.cpu_permille));
                a.stats_out_hist[a.stats_hist_n] = st.out_bps;
                a.stats_hist_n += 1;
            }
        }
        return st;
    }

    fn mbit(bps: u32) f32 {
        return @as(f32, @floatFromInt(bps)) * 8 / 1_000_000;
    }

    /// Um número grande com rótulo, explicação e (se tiver) o gráfico.
    fn statTile(d: *c.ImDrawList, x: f32, y: f32, w: f32, h: f32, label: []const u8, value: []const u8, sub: []const u8, tint: u32, hist: ?[]const f32) void {
        rectFill(d, x, y, x + w, y + h, col.bg_side, S(12));
        c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), withAlpha(col.text, 16), S(12) * col.round, S(1), 0);
        if (hist) |hs| if (hs.len > 1) {
            // gráfico ocupando o pé do cartão
            var mx: f32 = 0.0001;
            for (hs) |v| mx = @max(mx, v);
            const gx0 = x + S(10);
            const gx1 = x + w - S(10);
            // faixa embaixo do texto (o texto ocupa até ~y + 74)
            const gy1 = y + h - S(8);
            const gh = @max(S(8), h - S(84));
            var pts: [61]c.ImVec2_c = undefined;
            const n = @min(hs.len, 60);
            for (hs[hs.len - n ..], 0..) |v, i| {
                const fxp = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, n - 1)));
                pts[i] = v2(gx0 + (gx1 - gx0) * fxp, gy1 - gh * (v / mx));
            }
            // área embaixo da linha
            for (0..n - 1) |i| {
                c.ImDrawList_AddQuadFilled(d, pts[i], pts[i + 1], v2(pts[i + 1].x, gy1), v2(pts[i].x, gy1), withAlpha(tint, 28));
            }
            c.ImDrawList_AddPolyline(d, &pts, @intCast(n), withAlpha(tint, 220), S(1.6), 0);
        };
        drawTextF(d, font_bold, 10.5, v2(x + S(14), y + S(12)), col.muted, label);
        drawTextF(d, font_bold, 24, v2(x + S(14), y + S(28)), col.header, value);
        drawTextF(d, font_regular, 11.5, v2(x + S(14), y + S(60)), col.faint, sub);
    }

    fn drawStatsModal(a: *App, cl: *Client, size: c.ImVec2_c) void {
        _ = c.igOpenPopup_Str(tr("Servidor###srvstatsw"), 0);
        const vp = c.igGetMainViewport();
        const w = @min(S(900), size.x - S(32));
        const h = @min(S(680), size.y - S(32));
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(w, h), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(22), S(20)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(14) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 150));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        if (!c.igBeginPopupModal(tr("Servidor###srvstatsw"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove)) return;
        defer c.igEndPopup();
        const d = drawList();
        const inner = w - S(44);
        const o = c.igGetCursorScreenPos();
        // título
        drawTextF(d, font_regular, 18, v2(o.x, o.y + S(2)), col.blurple, ic.gauge);
        drawTextF(d, font_bold, 19, v2(o.x + S(30), o.y), col.header, tr("Servidor"));
        c.igSetCursorScreenPos(v2(o.x + inner - S(32), o.y - S(4)));
        if (iconButton("##statsclose", ic.xmark, S(32), col.muted, col.hover, tr("Fechar")) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            a.setStatsOpen(cl, false);
            c.igCloseCurrentPopup();
            return;
        }
        const st = a.takeStats(cl) orelse {
            c.igSetCursorScreenPos(v2(o.x, o.y + S(40)));
            textColored(col.muted, tr("Pedindo as estatísticas pro servidor…"));
            redrawIn(0.25);
            return;
        };
        const up = st.uptime_s;
        const upt = if (up >= 86400)
            fmtZ("no ar há {d} d {d} h", .{ up / 86400, up / 3600 % 24 })
        else if (up >= 3600)
            fmtZ("no ar há {d} h {d} min", .{ up / 3600, up / 60 % 60 })
        else
            fmtZ("no ar há {d} min", .{up / 60});
        var ub: [64]u8 = undefined;
        const upt_s = std.fmt.bufPrint(&ub, "{s}", .{upt}) catch "";
        drawTextF(d, font_regular, 12.5, v2(o.x + S(30), o.y + S(26)), col.muted, fmtZ("{s} · atualiza a cada 2 s", .{upt_s}));
        var y = o.y + S(56);

        // os quatro números
        const gap = S(12);
        const cols: usize = if (inner >= S(640)) 4 else 2;
        const tw = (inner - gap * @as(f32, @floatFromInt(cols - 1))) / @as(f32, @floatFromInt(cols));
        const th = S(118);
        const cores: f32 = @floatFromInt(@max(1, st.cores));
        const cpu_core = @as(f32, @floatFromInt(st.cpu_permille)) / 1000; // em núcleos
        const cpu_pct = cpu_core / cores * 100;
        var cpu_h: [60]f32 = undefined;
        var out_h: [60]f32 = undefined;
        for (0..a.stats_hist_n) |i| {
            cpu_h[i] = @floatFromInt(a.stats_hist[i]);
            out_h[i] = @floatFromInt(a.stats_out_hist[i]);
        }
        var vb: [4][32]u8 = undefined;
        var sb: [4][64]u8 = undefined;
        const tiles = [_]struct { []const u8, []const u8, []const u8, u32, ?[]const f32 }{
            .{ tr("CPU"), (if (cpu_pct < 10) std.fmt.bufPrint(&vb[0], "{d:.1}%", .{cpu_pct}) else std.fmt.bufPrint(&vb[0], "{d:.0}%", .{cpu_pct})) catch "", i18n.bufPrint(&sb[0], "{d:.2} de {d} núcleos", .{ cpu_core, st.cores }) catch "", if (cpu_pct >= 85) col.red else if (cpu_pct >= 60) col.yellow else col.green, cpu_h[0..a.stats_hist_n] },
            .{ tr("MEMÓRIA"), std.fmt.bufPrint(&vb[1], "{d} MB", .{st.rss_kb / 1024}) catch "", tr("usada pelo processo"), col.blurple, null },
            .{ tr("SAINDO"), std.fmt.bufPrint(&vb[2], "{d:.1} Mbit/s", .{mbit(st.out_bps)}) catch "", tr("pra quem assiste e ouve"), col.blurple, out_h[0..a.stats_hist_n] },
            .{ tr("CHEGANDO"), std.fmt.bufPrint(&vb[3], "{d:.1} Mbit/s", .{mbit(st.in_bps)}) catch "", tr("de quem transmite e fala"), col.green, null },
        };
        for (tiles, 0..) |t, i| {
            const cx = o.x + @as(f32, @floatFromInt(i % cols)) * (tw + gap);
            const cy = y + @as(f32, @floatFromInt(i / cols)) * (th + gap);
            statTile(d, cx, cy, tw, th, t[0], t[1], t[2], t[3], t[4]);
        }
        y += @as(f32, @floatFromInt((tiles.len + cols - 1) / cols)) * (th + gap) + S(4);

        // pílulas: gente, UDP, canais, sala
        {
            var px = o.x;
            var pb: [5][64]u8 = undefined;
            const pills = [_][]const u8{
                i18n.bufPrint(&pb[0], "{s}  {d} de {d} pessoas", .{ ic.users, st.conns, st.max_members }) catch "",
                i18n.bufPrint(&pb[1], "{s}  {d} por UDP", .{ ic.signal, st.udp_conns }) catch "",
                i18n.bufPrint(&pb[2], "#  {d} canais", .{st.channels}) catch "",
                if (st.flags & 2 != 0) (i18n.bufPrint(&pb[3], "{s}  trancada", .{ic.lock}) catch "") else "",
                if (st.hosted()) (i18n.bufPrint(&pb[4], "{s}  dentro do seu telinha", .{ic.laptop}) catch "") else "",
            };
            for (pills) |pt| {
                if (pt.len == 0) continue;
                const pw = textSizeF(font_semibold, 12, pt).x + S(22);
                if (px + pw > o.x + inner) break;
                rectFill(d, px, y, px + pw, y + S(26), withAlpha(col.text, 10), S(13));
                drawTextF(d, font_semibold, 12, v2(px + S(11), y + S(5)), col.text, pt);
                px += pw + S(8);
            }
            y += S(38);
        }

        // gargalos
        drawTextF(d, font_bold, 11, v2(o.x, y), col.muted, tr("GARGALOS"));
        y += S(20);
        {
            var lines: [10]struct { u32, [200]u8, usize } = undefined;
            var nl: usize = 0;
            const addLine = struct {
                fn f(ls: *[10]struct { u32, [200]u8, usize }, n: *usize, color: u32, comptime fmt: []const u8, args: anytype) void {
                    if (n.* == ls.len) return;
                    const t = i18n.bufPrint(&ls[n.*][1], fmt, args) catch return;
                    ls[n.*][0] = color;
                    ls[n.*][2] = t.len;
                    n.* += 1;
                }
            }.f;
            var late: usize = 0;
            var thin: usize = 0;
            var viewers: usize = 0;
            var late_names: [120]u8 = undefined;
            var ln_len: usize = 0;
            var big_q: ?*const client_mod.ServerStats.Person = null;
            var tcp_names: usize = 0;
            for (st.people[0..st.n_people]) |*p| {
                if (p.watching > 0) viewers += 1;
                if (p.flags & proto.stats_late != 0) {
                    late += 1;
                    const part = std.fmt.bufPrint(late_names[ln_len..], "{s}{s}", .{ if (ln_len > 0) ", " else "", p.nameSlice() }) catch "";
                    ln_len += part.len;
                }
                if (p.flags & proto.stats_thin != 0) thin += 1;
                if (p.queued > 1024 * 1024 and (big_q == null or p.queued > big_q.?.queued)) big_q = p;
                if (!p.udp and st.udp_conns > 0) tcp_names += 1;
            }
            if (cpu_pct >= 85) {
                addLine(&lines, &nl, col.red, "CPU do servidor no limite ({d:.0}% de {d} núcleos): ele não dá conta de repassar pra todo mundo.", .{ cpu_pct, st.cores });
            } else if (cpu_pct >= 60) addLine(&lines, &nl, col.yellow, "CPU do servidor alta ({d:.0}%). Se subir mais, começa a atrasar todo mundo.", .{cpu_pct});
            if (late > 0 and viewers > 0 and late * 2 > viewers) {
                addLine(&lines, &nl, col.red, "A maioria de quem assiste está atrasando: o gargalo deve ser o upload do servidor (saindo {d:.1} Mbit/s) ou de quem transmite.", .{mbit(st.out_bps)});
            } else if (late > 0) addLine(&lines, &nl, col.yellow, "Atrasando: {s}. Provavelmente a internet dessa pessoa (o resto está em dia).", .{late_names[0..ln_len]});
            if (thin > 0) addLine(&lines, &nl, col.yellow, "{d} recebendo só metade dos quadros (a rede ou o PC delas não deu conta).", .{thin});
            if (big_q) |p| addLine(&lines, &nl, col.yellow, "Fila grande pra {s} ({d} KB esperando pra sair): a conexão dela está lenta.", .{ p.nameSlice(), p.queued / 1024 });
            if (st.resyncs > 0) addLine(&lines, &nl, col.muted, "{d} recomeço(s) de quadro-chave nos últimos {d} s (alguém atrasou e voltou do zero).", .{ st.resyncs, @max(1, st.window_ms / 1000) });
            if (st.slow > 0) addLine(&lines, &nl, col.muted, "Pediu {d} vez(es) pra quem transmite baixar a taxa.", .{st.slow});
            if (st.rss_kb > 1536 * 1024) addLine(&lines, &nl, col.yellow, "Memória alta ({d} MB).", .{st.rss_kb / 1024});
            if (st.max_members > 0 and st.conns + 1 >= st.max_members) addLine(&lines, &nl, col.yellow, "Sala quase cheia ({d} de {d}).", .{ st.conns, st.max_members });
            if (tcp_names > 0) addLine(&lines, &nl, col.muted, "{d} pessoa(s) só pelo TCP (o UDP não passou na rede delas): perda de pacote vira atraso.", .{tcp_names});
            if (nl == 0) addLine(&lines, &nl, col.green, "Tudo tranquilo: nenhum gargalo agora.", .{});
            if (st.hosted()) addLine(&lines, &nl, col.muted, "A sala roda dentro do seu telinha: a CPU e a memória são do app inteiro (inclui transmitir e assistir).", .{});
            for (lines[0..nl]) |*ln| {
                const text = ln[1][0..ln[2]];
                c.ImDrawList_AddCircleFilled(d, v2(o.x + S(6), y + S(8)), S(4), ln[0], 0);
                pushFont(font_regular, 13);
                const ts = c.igCalcTextSize(text.ptr, text.ptr + text.len, false, inner - S(24));
                popFont();
                drawTextWrapF(d, font_regular, 13, v2(o.x + S(20), y), col.text, text, inner - S(24));
                y += ts.y + S(6);
            }
        }
        y += S(10);

        // quem está conectado
        drawTextF(d, font_bold, 11, v2(o.x, y), col.muted, fmtZ("QUEM ESTÁ CONECTADO · {d}", .{st.conns}));
        y += S(20);
        const col_x = [_]f32{ 0, 0.27, 0.44, 0.60, 0.72, 0.84, 0.92 };
        const heads = [_][]const u8{ tr("NOME"), tr("CANAL"), tr("CAMINHO"), tr("PRA ELA"), tr("DELA"), tr("FILA"), "" };
        for (heads, 0..) |hd, i| drawTextF(d, font_bold, 10.5, v2(o.x + inner * col_x[i], y), col.faint, hd);
        y += S(18);
        // a tabela rola junto com o resto se não couber
        c.igSetCursorScreenPos(v2(o.x, y));
        const table_h = @max(S(80), (o.y + h - S(40)) - y);
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        _ = c.igBeginChild_Str("statsppl", v2(inner, table_h), 0, 0);
        const td = drawList();
        for (st.people[0..st.n_people], 0..) |*p, i| {
            const rp = c.igGetCursorScreenPos();
            const rh = S(30);
            if (i % 2 == 0) rectFill(td, rp.x, rp.y, rp.x + inner, rp.y + rh, withAlpha(col.text, 6), S(6));
            const ty = rp.y + (rh - S(16)) / 2;
            drawAvatar(td, v2(rp.x + S(12), rp.y + rh / 2), S(9), p.id, p.nameSlice(), p.flags & (proto.stats_streaming | proto.stats_camera) != 0);
            drawTextF(td, font_semibold, 13, v2(rp.x + S(28), ty), col.header, p.nameSlice());
            if (p.flags & proto.stats_owner != 0) drawTextF(td, font_regular, 11, v2(rp.x + S(32) + textSizeF(font_semibold, 13, p.nameSlice()).x, ty + S(1)), col.yellow, ic.crown);
            drawTextF(td, font_regular, 12.5, v2(rp.x + inner * col_x[1], ty), col.muted, fmtZ("#{s}", .{p.chanSlice()}));
            const route = if (p.udp and p.rtt_ms > 0) fmtZ("UDP · {d} ms", .{p.rtt_ms}) else if (p.udp) fmtZ("UDP · {s}", .{routeShort(p.route)}) else fmtZ("TCP · {s}", .{routeShort(p.route)});
            c.ImDrawList_PushClipRect(td, v2(rp.x + inner * col_x[2], rp.y), v2(rp.x + inner * col_x[3] - S(8), rp.y + rh), true);
            drawTextF(td, font_regular, 12.5, v2(rp.x + inner * col_x[2], ty), if (p.udp) col.text else col.muted, route);
            c.ImDrawList_PopClipRect(td);
            drawTextF(td, font_regular, 12.5, v2(rp.x + inner * col_x[3], ty), col.text, fmtZ("{d:.2} Mbit/s", .{mbit(p.tx_bps)}));
            drawTextF(td, font_regular, 12.5, v2(rp.x + inner * col_x[4], ty), col.text, fmtZ("{d:.2} Mbit/s", .{mbit(p.rx_bps)}));
            drawTextF(td, font_regular, 12.5, v2(rp.x + inner * col_x[5], ty), if (p.queued > 1024 * 1024) col.yellow else col.muted, fmtZ("{d} KB", .{p.queued / 1024}));
            const sit: []const u8 = if (p.flags & proto.stats_late != 0) tr("atrasando") else if (p.flags & proto.stats_thin != 0) tr("metade") else if (p.flags & proto.stats_streaming != 0) tr("ao vivo") else "";
            const sc = if (p.flags & proto.stats_late != 0) col.red else if (p.flags & proto.stats_thin != 0) col.yellow else col.red;
            if (sit.len > 0) drawTextF(td, font_semibold, 11.5, v2(rp.x + inner * col_x[6], ty + S(1)), sc, sit);
            c.igDummy(v2(inner, rh));
        }
        c.igEndChild();
        c.igPopStyleColor(1);
        redrawIn(0.5); // números novos chegam a cada 2 s (a rede acorda também)
    }

    fn closeModals(a: *App) void {
        if (a.settings_modal) config.save(&a.cfg); // o que o "Fechar" faria
        a.ptt_capture = false;
        a.key_capture = null;
        a.settings_modal = false;
        a.share_modal = false;
        a.leave_confirm = false;
        if (a.stats_open) {
            a.stats_open = false;
            if (a.client) |cl| cl.wantStats(false);
        }
    }

    /// O telinha travou da última vez: manda o relatório? (gofile, ou o
    /// webhook se ele estiver escolhido e configurado em Depuração)
    fn drawCrashPrompt(a: *App) void {
        _ = c.igOpenPopup_Str(tr("O telinha travou###travou"), 0);
        const vp = c.igGetMainViewport();
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(S(440), 0), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(24), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 170));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        if (!c.igBeginPopupModal(tr("O telinha travou###travou"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_AlwaysAutoResize)) return;
        defer c.igEndPopup();
        const w = S(392);
        pushFont(font_bold, 19);
        textColored(col.header, tr("O telinha fechou do nada da última vez"));
        popFont();
        c.igDummy(v2(0, S(6)));
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 14);
        textColored(col.muted, tr("Dá pra mandar o relatório (o que deu errado e, se estava ligado, o fim do log de depuração) pra ajudar a consertar. Ele não tem senha nenhuma."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(18)));
        const bw = (w - S(10)) / 2;
        if (secondaryButton(tr("Agora não###travounao"), v2(bw, S(40))) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            crash.dismiss();
            a.crash_prompt = false;
            c.igCloseCurrentPopup();
        }
        c.igSameLine(0, S(10));
        if (primaryButton(fmtZ("{s}  Mandar###travoumandar", .{ic.send}), v2(bw, S(40)), col.blurple, col.blurple_hover, col.blurple_active)) {
            a.sendCrashReport();
            a.crash_prompt = false;
            c.igCloseCurrentPopup();
        }
    }

    // ------------------------------------------------------ atualização

    /// O app abriu numa versão diferente da última vez: mostra as novidades.
    /// Primeira vez na máquina: nada (só anota a versão).
    fn noteVersion(a: *App) void {
        const last = config.getStr(&a.cfg.last_version);
        if (std.mem.eql(u8, last, version_string)) return;
        if (!config.fresh and (last.len == 0 or update.isNewer(version_string, last))) {
            a.whatsnew = true;
            a.whatsnew_after_len = @min(last.len, a.whatsnew_after.len);
            @memcpy(a.whatsnew_after[0..a.whatsnew_after_len], last[0..a.whatsnew_after_len]);
        }
        config.setStr(&a.cfg.last_version, version_string);
        config.save(&a.cfg);
    }

    /// A cada quadro: checa de novo de vez em quando, abre o aviso quando
    /// aparece versão nova (ou instala sozinho, se a pessoa quis).
    fn updateTick(a: *App) void {
        if (!a.cfg.check_updates) return;
        update.recheckIfStale(build_options.repo, version_string, i18n.english());
        const st = update.getState();
        if (st == .newer) {
            var vb: [32]u8 = undefined;
            const v = update.latest(&vb);
            if (!std.mem.eql(u8, v, a.update_seen[0..a.update_seen_len])) {
                @memcpy(a.update_seen[0..v.len], v);
                a.update_seen_len = v.len;
                if (a.cfg.update_auto and update.canInstall()) {
                    debuglog.line("versão nova {s}: instalando sozinho", .{v});
                    update.installAsync();
                    a.update_auto_started = true;
                } else if (!std.mem.eql(u8, v, config.getStr(&a.cfg.update_skip))) {
                    debuglog.line("versão nova {s}: avisando", .{v});
                    a.updateNotice(.newer, v);
                }
            }
        }
        if (a.update_auto_started and (st == .installed or st == .install_failed)) {
            a.update_auto_started = false;
            a.updateNotice(if (st == .installed) .installed else .failed, "");
        }
        // o aviso que ficou pra depois da sala
        if (a.update_later and a.screen != .room) {
            a.update_later = false;
            a.update_modal = true;
        }
        if (st == .downloading or st == .checking) redrawIn(0.25);
    }

    fn ownChangelog() []const u8 {
        return if (i18n.english()) changelog_en else changelog_pt;
    }

    /// Seções do CHANGELOG (markdown) desenhadas: título da versão, subtítulos,
    /// itens. `collapse`: cada versão abre e fecha (o histórico inteiro).
    fn drawChangelog(text: []const u8, w: f32, comptime id: []const u8, collapse: bool) void {
        var it: changelog.Iter = .{ .text = text };
        var k: u32 = 0;
        var scratch: [4096]u8 = undefined;
        // sem "## versão" (as notas da release, quando o CHANGELOG não veio): as linhas direto
        noteEmoji(text); // os Destaques têm emoji: carrega a fonte deles
        if (!changelog.hasSections(text)) {
            drawChangelogLines(text, w, &scratch);
            return;
        }
        while (it.next()) |sec| : (k += 1) {
            if (collapse) {
                const flags: c.ImGuiTreeNodeFlags = if (k == 0) c.ImGuiTreeNodeFlags_DefaultOpen else 0;
                pushFont(font_semibold, 15);
                const open = c.igCollapsingHeader_TreeNodeFlags(fmtZ("{s}###" ++ id ++ "{d}", .{ i18n.dynamic(sec.title, &scratch), k }), flags);
                popFont();
                if (!open) continue;
            } else {
                pushFont(font_bold, 17);
                textColored(col.header, sec.title);
                popFont();
            }
            drawChangelogLines(sec.body, w, &scratch);
            c.igDummy(v2(0, S(10)));
        }
    }

    fn drawChangelogLines(body: []const u8, w: f32, scratch: []u8) void {
        var li: changelog.LineIter = .{ .body = body, .scratch = scratch };
        while (li.next()) |l| switch (l) {
            .gap => c.igDummy(v2(0, S(3))),
            .sub => |t| {
                pushFont(font_semibold, 14);
                textColored(col.muted, t);
                popFont();
            },
            .bullet => |t| richParagraph(t, w, true),
            .para => |t| richParagraph(t, w, false),
        };
    }

    fn richParagraph(t: []const u8, w: f32, bullet: bool) void {
        const d = drawList();
        const p0 = c.igGetCursorScreenPos();
        const fs: f32 = 13.5;
        const lh = textSizeF(font_regular, fs, "Ag").y;
        const indent: f32 = if (bullet) S(16) else 0;
        if (bullet) drawTextF(d, font_regular, fs, v2(p0.x + S(4), p0.y), col.muted, "•");
        const bottom = richInline(d, t, p0.x + indent, p0.x + w, p0.y, fs, lh);
        c.igSetCursorScreenPos(p0);
        c.igDummy(v2(w, @max(lh, bottom - p0.y) + S(2)));
    }

    /// Versão nova: o que muda (todas as versões entre a sua e a nova) e o botão
    /// de atualizar (ou de abrir a página, quando não dá pra instalar sozinho).
    fn drawUpdateModal(a: *App) void {
        const st = update.getState();
        if (st != .newer and st != .downloading and st != .installed and st != .install_failed) {
            a.update_modal = false;
            return;
        }
        _ = c.igOpenPopup_Str(tr("Versão nova###atualizar"), 0);
        const vp = c.igGetMainViewport();
        const mw = @min(S(600), vp.*.Size.x - S(40));
        const mh = @min(S(640), vp.*.Size.y - S(40));
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(mw, mh), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(24), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 170));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        if (!c.igBeginPopupModal(tr("Versão nova###atualizar"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoScrollbar)) return;
        defer c.igEndPopup();
        const w = mw - S(48);
        var vb: [32]u8 = undefined;
        const v = update.latest(&vb);
        pushFont(font_bold, 20);
        if (st == .installed)
            textColored(col.header, fmtZ("telinha {s} instalado", .{v}))
        else
            textColored(col.header, fmtZ("telinha {s} saiu", .{v}));
        popFont();
        pushFont(font_regular, 13.5);
        textColored(col.muted, fmtZ("Você está na {s}. O que muda:", .{version_string}));
        popFont();
        c.igDummy(v2(0, S(6)));

        // o que muda (rola)
        const footer_h = S(118);
        const notes_h = @max(S(80), c.igGetContentRegionAvail().y - footer_h);
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, col.bg_side);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(12)));
        if (c.igBeginChild_Str("##updnotes", v2(w, notes_h), c.ImGuiChildFlags_AlwaysUseWindowPadding, 0)) {
            const nt = update.notes();
            if (nt.len == 0) {
                pushFont(font_regular, 13.5);
                textColored(col.muted, tr("As novidades estão na página da versão."));
                popFont();
            } else drawChangelog(nt, w - S(40), "upd", false);
        }
        c.igEndChild();
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
        c.igDummy(v2(0, S(8)));

        // situação + botões
        pushFont(font_regular, 13);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        switch (st) {
            .downloading => {
                const p = update.progress();
                const pp = c.igGetCursorScreenPos();
                const d = c.igGetWindowDrawList();
                rectFill(d, pp.x, pp.y + S(4), pp.x + w, pp.y + S(10), withAlpha(col.text, 30), S(3));
                rectFill(d, pp.x, pp.y + S(4), pp.x + w * p, pp.y + S(10), col.green, S(3));
                c.igDummy(v2(w, S(14)));
                textColored(col.muted, fmtZ("Baixando... {d}%", .{@as(u32, @intFromFloat(p * 100))}));
            },
            .installed => textColored(col.green, tr("Pronto. A versão nova abre quando o telinha reiniciar.")),
            .install_failed => {
                var eb: [300]u8 = undefined;
                textColored(col.red, fmtZ("Não deu pra atualizar: {s}", .{i18n.dynamic(update.installError(), &eb)}));
            },
            else => if (!update.canInstall()) {
                var eb: [300]u8 = undefined;
                textColored(col.muted, fmtZ("Atualizar daqui não dá ({s}): é só baixar pela página.", .{i18n.dynamic(update.whyNot(), &eb)}));
            } else c.igDummy(v2(0, 0)),
        }
        c.igPopTextWrapPos();
        popFont();
        c.igSetCursorPosY(mh - S(22) - S(40) - S(30));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Instalar as próximas versões sozinho###updauto2"), &a.cfg.update_auto)) config.save(&a.cfg);
        c.igPopStyleColor(1);
        c.igSetCursorPosY(mh - S(22) - S(40));
        const bw = (w - S(20)) / 3;
        var close = c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false);
        switch (st) {
            .installed => {
                if (secondaryButton(tr("Depois###updlater"), v2(bw, S(40)))) close = true;
                c.igSameLine(0, S(10));
                if (primaryButton(fmtZ("{s}  Reiniciar agora###updrestart", .{ic.arrow_right}), v2(bw * 2 + S(10), S(40)), col.green, col.green_hover, col.green_active)) {
                    a.restartForUpdate();
                    close = true;
                }
            },
            .downloading => {
                if (secondaryButton(tr("Continuar usando###updbg"), v2(w, S(40)))) close = true;
            },
            else => {
                if (secondaryButton(tr("Pular esta versão###updskip"), v2(bw, S(40)))) {
                    config.setStr(&a.cfg.update_skip, v);
                    config.save(&a.cfg);
                    close = true;
                }
                c.igSameLine(0, S(10));
                if (secondaryButton(tr("Depois###updlater"), v2(bw, S(40)))) close = true;
                c.igSameLine(0, S(10));
                if (update.canInstall()) {
                    const label = if (st == .install_failed) fmtZ("{s}  Tentar de novo###updgo", .{ic.arrow_right}) else fmtZ("{s}  Atualizar agora###updgo", .{ic.arrow_right});
                    if (primaryButton(label, v2(bw, S(40)), col.green, col.green_hover, col.green_active)) {
                        debuglog.line("atualizando pra {s}", .{v});
                        update.installAsync();
                    }
                } else if (primaryButton(tr("Abrir a página###updpage"), v2(bw, S(40)), col.blurple, col.blurple_hover, col.blurple_active)) {
                    openReleases();
                    close = true;
                }
            },
        }
        if (close) {
            a.update_modal = false;
            config.save(&a.cfg);
            c.igCloseCurrentPopup();
        }
    }

    /// Acabou de atualizar: o que mudou desde a versão de antes.
    fn drawWhatsNew(a: *App) void {
        const text = if (a.whatsnew_after_len > 0)
            changelog.between(ownChangelog(), a.whatsnew_after[0..a.whatsnew_after_len], version_string)
        else
            changelog.section(ownChangelog(), version_string);
        if (text.len == 0) {
            a.whatsnew = false;
            return;
        }
        _ = c.igOpenPopup_Str(tr("Novidades###novidades"), 0);
        const vp = c.igGetMainViewport();
        const mw = @min(S(600), vp.*.Size.x - S(40));
        const mh = @min(S(600), vp.*.Size.y - S(40));
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(mw, mh), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(24), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 170));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        if (!c.igBeginPopupModal(tr("Novidades###novidades"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoScrollbar)) return;
        defer c.igEndPopup();
        const w = mw - S(48);
        pushFont(font_bold, 20);
        textColored(col.header, fmtZ("Novidades do telinha {s}", .{version_string}));
        popFont();
        c.igDummy(v2(0, S(6)));
        const notes_h = @max(S(80), c.igGetContentRegionAvail().y - S(56));
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, col.bg_side);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(12)));
        if (c.igBeginChild_Str("##newnotes", v2(w, notes_h), c.ImGuiChildFlags_AlwaysUseWindowPadding, 0)) drawChangelog(text, w - S(40), "new", false);
        c.igEndChild();
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
        c.igSetCursorPosY(mh - S(22) - S(40));
        const bw = (w - S(10)) / 2;
        var close = c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false);
        if (secondaryButton(tr("Histórico de versões###newhist"), v2(bw, S(40)))) {
            close = true;
            a.settings_page = .sobre;
            a.openSettings();
        }
        c.igSameLine(0, S(10));
        if (primaryButton(tr("Valeu###newok"), v2(bw, S(40)), col.blurple, col.blurple_hover, col.blurple_active)) close = true;
        if (close) {
            a.whatsnew = false;
            c.igCloseCurrentPopup();
        }
    }

    fn sendCrashReport(a: *App) void {
        const hook = config.getStr(&a.cfg.debug_webhook);
        const in_room = if (a.client) |cl| cl.isConnected() else false;
        // pela sala só dá conectado (o aviso costuma aparecer ao abrir o app): senão gofile
        const method: debuglog.Method = if (a.cfg.debug_send == 1 and debuglog.validUrl(hook)) .webhook else if (a.cfg.debug_send == 2 and in_room and a.server == null) .room else .gofile;
        a.debug_sent_via = method;
        debuglog.sendWhat(method, .crash, hook, config.getStr(&a.cfg.name)) catch {
            a.toast("Já tem um envio em andamento; tenta de novo daqui a pouco.", .{}, true);
            return;
        };
        a.crash_sending = true;
    }

    /// O relatório mandado pelo aviso terminou: diz como foi (e copia o link).
    fn watchCrashSend(a: *App) void {
        if (!a.crash_sending) return;
        switch (debuglog.sendState()) {
            .sending, .idle => redrawIn(0.25),
            .failed => {
                a.crash_sending = false;
                var rb: [512]u8 = undefined;
                var eb: [300]u8 = undefined;
                a.toast("Não consegui mandar o relatório: {s}", .{i18n.dynamic(debuglog.sendResult(&rb), &eb)}, true);
            },
            .done => {
                a.crash_sending = false;
                var rb: [520]u8 = undefined;
                const link = debuglog.sendResult(rb[0..512]);
                if (a.debug_sent_via == .room) {
                    a.toast("Relatório entregue pro dono da sala. Valeu!", .{}, false);
                } else if (link.len == 0) {
                    a.toast("Relatório mandado pro webhook. Valeu!", .{}, false);
                } else {
                    rb[link.len] = 0;
                    c.igSetClipboardText(@ptrCast(&rb));
                    a.toast("Relatório mandado: {s} (link copiado, manda pra quem vai consertar)", .{link}, false);
                }
            },
        }
    }

    fn drawLeaveConfirm(a: *App) void {
        _ = c.igOpenPopup_Str(tr("Fechar a sala###fecharsala"), 0);
        const vp = c.igGetMainViewport();
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(S(400), 0), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(24), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 170));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        if (!c.igBeginPopupModal(tr("Fechar a sala###fecharsala"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_AlwaysAutoResize)) return;
        defer c.igEndPopup();
        const w = S(352);
        pushFont(font_bold, 19);
        textColored(col.header, tr("Fechar a sala?"));
        popFont();
        c.igDummy(v2(0, S(6)));
        const others = if (a.server) |sv| sv.memberCount() -| 1 else 0;
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 14);
        textColored(col.muted, if (others == 1)
            fmtZ("A sala é sua: fechando, a pessoa que está aqui sai da sala (e fica sabendo que você fechou).", .{})
        else
            fmtZ("A sala é sua: fechando, as {d} pessoas que estão aqui saem da sala (e fica sabendo que você fechou).", .{others}));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(18)));
        const bw = (w - S(10)) / 2;
        if (secondaryButton(tr("Cancelar###sair"), v2(bw, S(40))) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            a.leave_confirm = false;
            c.igCloseCurrentPopup();
        }
        c.igSameLine(0, S(10));
        if (primaryButton(tr("Fechar a sala###fecharsalabtn"), v2(bw, S(40)), col.red, col.red_hover, col.red_hover)) {
            c.igCloseCurrentPopup();
            a.leaveRoom();
        }
    }

    /// Prévia da imagem antes de mandar no chat: Enviar (Enter) ou Cancelar (Esc).
    fn drawImageConfirm(a: *App, cl: *Client) void {
        const r = a.img_ready orelse return;
        _ = c.igOpenPopup_Str(tr("Mandar imagem###mandarimg"), 0);
        const vp = c.igGetMainViewport();
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(22), S(20)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10) * col.round);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, rgba(0x000000, 170));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(2);
        }
        // tamanho automático: o ImGui esconde a janela no primeiro quadro (mede),
        // e sem evento o telinha dormiria antes do segundo
        if (a.img_ready_frames < 3) {
            a.img_ready_frames += 1;
            redrawIn(0.016);
        }
        if (!c.igBeginPopupModal(tr("Mandar imagem###mandarimg"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_AlwaysAutoResize)) return;
        defer c.igEndPopup();
        pushFont(font_bold, 18);
        textColored(col.header, if (cl.chans_supported) fmtZ("Mandar no #{s}?", .{cl.chan_name[0..cl.chan_name_len]}) else tr("Mandar no chat?"));
        popFont();
        c.igDummy(v2(0, S(8)));
        // a prévia, inteira, cabendo em 440 x 300
        const tw: f32 = @floatFromInt(r.tw);
        const th: f32 = @floatFromInt(r.th);
        const k = @min(S(440) / tw, S(300) / th);
        const iw = tw * k;
        const ih = th * k;
        const p = c.igGetCursorScreenPos();
        const box_w = @max(iw, S(300));
        const d = drawList();
        rectFill(d, p.x, p.y, p.x + box_w, p.y + ih, col.input, S(8));
        c.ImDrawList_AddImageRounded(d, texRef(a.img_ready_tex), v2(p.x + (box_w - iw) / 2, p.y), v2(p.x + (box_w - iw) / 2 + iw, p.y + ih), v2(0, 0), v2(1, 1), 0xFFFFFFFF, S(8), 0);
        c.igDummy(v2(box_w, ih));
        pushFont(font_regular, 12.5);
        textColored(col.faint, fmtZ("{d} × {d}", .{ r.w, r.h }));
        popFont();
        c.igDummy(v2(0, S(10)));
        const bw = (box_w - S(10)) / 2;
        var done = false;
        if (secondaryButton(tr("Cancelar (Esc)###imgcancel"), v2(bw, S(40))) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            chatsend.drop(r);
            done = true;
        }
        c.igSameLine(0, S(10));
        if (!done and (primaryButton(fmtZ("{s}  Enviar (Enter)###imgsend", .{ic.send}), v2(bw, S(40)), col.blurple, col.blurple_hover, col.blurple_active) or
            c.igIsKeyPressed_Bool(c.ImGuiKey_Enter, false) or c.igIsKeyPressed_Bool(c.ImGuiKey_KeypadEnter, false)))
        {
            chatsend.send(cl, r, "");
            done = true;
        }
        if (done) {
            a.img_ready = null;
            c.igCloseCurrentPopup();
        }
    }

    /// Janela por cima de tudo (recebe clique, diferente da foreground draw list).
    fn beginOverlay(id: [:0]const u8, size: c.ImVec2_c, bg: u32) *c.ImDrawList {
        c.igSetNextWindowPos(v2(0, 0), c.ImGuiCond_Always, v2(0, 0));
        c.igSetNextWindowSize(size, c.ImGuiCond_Always);
        c.igSetNextWindowFocus();
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, bg);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        _ = c.igBegin(id.ptr, null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoResize);
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
        return drawList();
    }

    fn drawConnecting(a: *App, size: c.ImVec2_c) void {
        const d = beginOverlay("##connecting", size, withAlpha(col.bg_dark, 240));
        defer c.igEnd();
        const t = if (a.reconnect.attempt > 0)
            fmtZ("Reconectando em {s}... (tentativa {d} de {d})", .{ a.connect_label[0..a.connect_label_len], a.reconnect.attempt, max_reconnect })
        else
            fmtZ("Conectando em {s}...", .{a.connect_label[0..a.connect_label_len]});
        const ts = textSizeF(font_semibold, 18, t);
        // bolinhas animadas
        const tm: f32 = @floatCast(c.igGetTime());
        for (0..3) |i| {
            const fi: f32 = @floatFromInt(i);
            const s = 0.5 + 0.5 * @sin(tm * 5 - fi * 0.8);
            c.ImDrawList_AddCircleFilled(d, v2(size.x / 2 + (fi - 1) * S(22), size.y / 2 - S(30)), S(5) + S(3) * s, col.blurple, 0);
        }
        drawTextF(d, font_semibold, 18, v2((size.x - ts.x) / 2, size.y / 2), col.header, t);
        c.igSetCursorScreenPos(v2(size.x / 2 - S(60), size.y / 2 + S(40)));
        if (secondaryButton(tr("Cancelar###cancelconn"), v2(S(120), S(36)))) a.leaveRoom();
        redrawIn(0.05); // mantém a animação (20 q/s bastam)
    }

    fn drawDropped(a: *App, cl: *Client, size: c.ImVec2_c) void {
        const d = beginOverlay("##dropped", size, withAlpha(col.bg_dark, 225));
        defer c.igEnd();
        var eb: [400]u8 = undefined;
        const t = i18n.dynamic(cl.errSlice(), &eb);
        const ts = textSizeF(font_semibold, 18, t);
        const it = textSizeF(font_regular, 36, ic.warn);
        drawTextF(d, font_regular, 36, v2((size.x - it.x) / 2, size.y / 2 - S(70)), col.yellow, ic.warn);
        drawTextF(d, font_semibold, 18, v2((size.x - ts.x) / 2, size.y / 2 - S(10)), col.header, t);
        if (a.reconnect.waiting) {
            // contagem até a próxima tentativa automática
            const left = @max(0, a.reconnect.at - c.igGetTime());
            const sub = fmtZ("Tentando de novo em {d:.0} s... (tentativa {d} de {d})", .{ @ceil(left), a.reconnect.attempt, max_reconnect });
            const ss = textSizeF(font_regular, 14, sub);
            drawTextF(d, font_regular, 14, v2((size.x - ss.x) / 2, size.y / 2 + S(16)), col.muted, sub);
            c.igSetCursorScreenPos(v2(size.x / 2 - S(130), size.y / 2 + S(50)));
            if (primaryButton(tr("Tentar agora###tentar"), v2(S(125), S(38)), col.blurple, col.blurple_hover, col.blurple_active)) a.reconnect.at = 0;
            c.igSameLine(0, S(10));
            if (secondaryButton(tr("Sair###sair"), v2(S(125), S(38)))) a.leaveRoom();
            redrawIn(0.25); // mantém a contagem andando
            return;
        }
        cl.mutex.lock();
        const final = cl.final;
        cl.mutex.unlock();
        if (final) {
            // expulso, sala fechada, link desligado: reconectar não adianta
            c.igSetCursorScreenPos(v2(size.x / 2 - S(80), size.y / 2 + S(30)));
            if (primaryButton(tr("Voltar ao início###inicio"), v2(S(160), S(38)), col.blurple, col.blurple_hover, col.blurple_active)) a.leaveRoom();
            return;
        }
        c.igSetCursorScreenPos(v2(size.x / 2 - S(130), size.y / 2 + S(30)));
        if (primaryButton(tr("Reconectar###reconectar"), v2(S(125), S(38)), col.blurple, col.blurple_hover, col.blurple_active)) {
            const was_host = a.server != null;
            a.leaveRoom();
            if (was_host) a.createRoom() else a.joinRoom();
            return;
        }
        c.igSameLine(0, S(10));
        if (secondaryButton(tr("Sair###sair"), v2(S(125), S(38)))) a.leaveRoom();
    }

    fn sectionHeader(text: []const u8) void {
        c.igDummy(v2(0, S(14)));
        c.igSetCursorPosX(S(16));
        pushFont(font_bold, 11.5);
        textColored(col.muted, text);
        popFont();
        c.igDummy(v2(0, S(2)));
    }

    /// Quanto a barra de controles tira do palco em cada lado (recolhida ela
    /// flutua por cima e não tira nada).
    const DockSpace = struct { bottom: f32 = 0, left: f32 = 0, right: f32 = 0 };
    fn dockSpace(a: *const App) DockSpace {
        if (a.theater or a.cfg.dock_mini) return .{};
        return switch (a.cfg.dock_side) {
            1 => .{ .left = S(80) },
            2 => .{ .right = S(80) },
            else => .{ .bottom = S(96) },
        };
    }

    /// Barra de controles da sala: você, microfone, surdo, call, compartilhar,
    /// câmera e sair. Embaixo, na esquerda ou na direita do palco (arrasta pela
    /// alça; clique na alça troca de lado), num espaço só dela; recolhida vira
    /// uma pílula pequena por cima do vídeo.
    fn drawDock(a: *App, cl: *Client, o: c.ImVec2_c, size: c.ImVec2_c) void {
        cl.mutex.lock();
        // fora da call: o botão de voltar pra ela no lugar do Ouvir
        const calls = cl.chans_supported and cl.calls_known;
        const in_call = cl.call_name_len > 0;
        var text_buf: [proto.channel_name_max]u8 = undefined;
        const text_len = cl.chan_name_len;
        @memcpy(text_buf[0..text_len], cl.chan_name[0..text_len]);
        // quantos ao vivo (o número no Pessoas)
        var n_live: usize = 0;
        for (cl.members.items) |*m| {
            if (m.id != cl.my_id and (m.in_call or !cl.calls_known) and m.streaming) n_live += 1;
        }
        cl.mutex.unlock();
        const live = a.sharer != null;
        const vertical = a.cfg.dock_side != 0;
        const mini = a.cfg.dock_mini;
        const bs = S(42);
        const gap = S(4);
        const sep = S(12); // espaço entre os grupos (voz | compartilhar | painel | sair)
        const grip = S(18);
        // recolhida: só microfone, ouvir e compartilhar; aberta: câmera, chat,
        // pessoas e sair também
        const n_small: f32 = if (mini) 2 else 6;
        const full_share = if (live) S(176) else S(196);
        // ao vivo: o botão de parar fica sempre à mão, do lado
        const stop_len: f32 = if (live) bs + gap else 0;
        // a alça, os espaços, o parar e o recolher: o que vai sempre
        const n_seps: f32 = if (mini) 1 else 3;
        const fixed = S(8) + grip + S(6) + sep * n_seps + stop_len + S(8) + bs + S(10);
        const lbw = S(62); // botão com nome
        const avail = (if (a.dock_fit_w > 0) a.dock_fit_w else size.x) - S(24);
        // o que couber, nessa ordem: nomes e o "Compartilhar tela" por extenso;
        // sem os nomes; só ícones
        const flat = !vertical and !mini;
        const fit_full = flat and fixed + n_small * (lbw + gap) + full_share <= avail;
        const fit_share = flat and fixed + n_small * (bs + gap) + full_share <= avail;
        const labels = fit_full;
        const wide_share = fit_full or fit_share;
        const bw: f32 = if (labels) lbw else bs; // largura de cada botão pequeno
        const bh: f32 = if (labels) S(54) else bs;
        const thick: f32 = if (labels) S(66) else S(56); // a grossura da cápsula
        const share_len = if (wide_share) full_share else bs;
        const length = fixed + n_small * (bw + gap) + share_len;

        // onde fica a cápsula
        var x0: f32 = undefined;
        var y0: f32 = undefined;
        var w: f32 = undefined;
        var h: f32 = undefined;
        if (vertical) {
            w = thick;
            h = length;
            x0 = if (a.cfg.dock_side == 1) o.x + S(11) else o.x + size.x - thick - S(11);
            y0 = o.y + @max(S(8), (size.y - h) / 2);
        } else {
            w = length;
            h = thick;
            x0 = o.x + @max(S(8), (size.x - w) / 2);
            y0 = o.y + size.y - h - S(14);
        }
        // numa janela própria, por cima do palco: recolhida ela flutua sobre o
        // vídeo e o clique tem que ser dela, não do quadro embaixo
        c.igSetNextWindowPos(v2(x0 - S(4), y0 - S(4)), 0, v2(0, 0));
        c.igSetNextWindowSize(v2(w + S(10), h + S(12)), 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 0);
        _ = c.igBegin("##dock", null, c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoBackground | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoMove |
            c.ImGuiWindowFlags_NoFocusOnAppearing | c.ImGuiWindowFlags_NoNav | c.ImGuiWindowFlags_NoScrollWithMouse | c.ImGuiWindowFlags_NoScrollbar);
        c.igPopStyleVar(2);
        defer c.igEnd();
        const d = drawList();
        // recolhida flutua por cima do vídeo: meio apagada até o mouse chegar
        const over = c.igIsMouseHoveringRect(v2(x0 - S(20), y0 - S(20)), v2(x0 + w + S(20), y0 + h + S(20)), false);
        const solid = fx.smooth(fx.idOf("##dock-solid"), if (mini and !over) 0 else 1, 10);
        const dr = @min(thick / 2, S(18) * @max(col.round, 0.35));
        fx.shadow(d, x0, y0 + S(3), x0 + w, y0 + h + S(3), dr, S(14), withAlpha(col.black, @intFromFloat(90 * solid)));
        // a cápsula (no tema chapado, uma cor só; senão, vidro com a linha neon)
        const glass = withAlpha(col.bg_user, @intFromFloat(170 + 85 * solid));
        fx.gradRect(d, x0, y0, x0 + w, y0 + h, mixCol(glass, withAlpha(col.blurple, @intFromFloat(170 + 80 * solid)), 0.07), glass, dr, if (vertical) .horizontal else .vertical);
        c.ImDrawList_AddRect(d, v2(x0, y0), v2(x0 + w, y0 + h), fa(col.border, 0.6 + 0.4 * solid), dr, col.border_w, 0);
        if (!vertical) fx.edgeLine(d, x0 + dr, x0 + w - dr, y0, S(1.5), fa(col.blurple, solid), fa(col.accent2, solid));

        // o cursor anda pela cápsula: na horizontal x, na vertical y
        var at = (if (vertical) y0 else x0) + S(8);
        const cross = if (vertical) x0 + (w - bs) / 2 else y0 + (h - bs) / 2; // onde os botões ficam no outro eixo
        const cross_small = if (vertical) cross else y0 + (h - bh) / 2;
        const Place = struct {
            fn pos(vert: bool, along: f32, across: f32) c.ImVec2_c {
                return if (vert) v2(across, along) else v2(along, across);
            }
        };
        // um divisor fino entre os grupos
        const divider = struct {
            fn f(dl: *c.ImDrawList, vert: bool, along: f32, bx0: f32, by0: f32, bw0: f32, bh0: f32) void {
                if (vert) rectFill(dl, bx0 + S(14), along, bx0 + bw0 - S(14), along + S(1), withAlpha(col.text, 22), 0) else rectFill(dl, along, by0 + S(14), along + S(1), by0 + bh0 - S(14), withAlpha(col.text, 22), 0);
            }
        }.f;

        // alça: arrastar muda de lado; clique troca pro próximo
        {
            const gp = Place.pos(vertical, at, if (vertical) x0 + (w - S(30)) / 2 else y0 + (h - S(30)) / 2);
            const gsz = if (vertical) v2(S(30), grip) else v2(grip, S(30));
            c.igSetCursorScreenPos(gp);
            _ = c.igInvisibleButton("##dockgrip", gsz, 0);
            const ghov = c.igIsItemHovered(0);
            const gact = c.igIsItemActive();
            if (ghov or gact) c.igSetMouseCursor(c.ImGuiMouseCursor_ResizeAll);
            if (ghov and !gact) tooltipText(tr("Arraste pra levar a barra pra baixo, pra esquerda ou pra direita (clique: troca de lado)"));
            // seis pontinhos
            const gc = if (ghov or gact) col.header else withAlpha(col.text, 90);
            const cx = gp.x + gsz.x / 2;
            const cy = gp.y + gsz.y / 2;
            for (0..3) |i| for (0..2) |j| {
                const along_off = (@as(f32, @floatFromInt(j)) - 0.5) * S(5);
                const across_off = (@as(f32, @floatFromInt(i)) - 1) * S(5);
                const pt = if (vertical) v2(cx + across_off, cy + along_off) else v2(cx + along_off, cy + across_off);
                c.ImDrawList_AddCircleFilled(d, pt, S(1.6), gc, 8);
            };
            const io = c.igGetIO_Nil();
            const drag = gact and c.igIsMouseDragging(0, S(8));
            if (drag) {
                a.dock_dragging = true;
                // os três lugares, com o que está embaixo do mouse aceso
                const target = dockTarget(o, size, io.*.MousePos);
                const zones = [_]struct { u8, c.ImVec2_c, c.ImVec2_c }{
                    .{ 0, v2(o.x + S(80), o.y + size.y - S(90)), v2(o.x + size.x - S(80), o.y + size.y - S(6)) },
                    .{ 1, v2(o.x + S(6), o.y + S(40)), v2(o.x + S(84), o.y + size.y - S(40)) },
                    .{ 2, v2(o.x + size.x - S(84), o.y + S(40)), v2(o.x + size.x - S(6), o.y + size.y - S(40)) },
                };
                const fg = c.igGetForegroundDrawList_ViewportPtr(c.igGetMainViewport());
                for (zones) |z| {
                    const lit = z[0] == target;
                    rectFill(fg, z[1].x, z[1].y, z[2].x, z[2].y, withAlpha(col.blurple, if (lit) 70 else 22), S(14));
                    c.ImDrawList_AddRect(fg, z[1], z[2], withAlpha(col.blurple, if (lit) 220 else 90), S(14) * col.round, S(if (lit) 2 else 1), 0);
                }
            }
            if (c.igIsItemDeactivated()) {
                const io2 = c.igGetIO_Nil();
                a.cfg.dock_side = if (a.dock_dragging) dockTarget(o, size, io2.*.MousePos) else (a.cfg.dock_side + 1) % 3;
                a.dock_dragging = false;
                config.save(&a.cfg);
            }
            at += grip + S(6);
        }

        // microfone e ouvir (fora da call, o Entrar no lugar do ouvir: sem call
        // não tem voz nem transmissão)
        c.igSetCursorScreenPos(Place.pos(vertical, at, cross_small));
        const mic_on = a.mic != null;
        const mic_tip: [:0]const u8 = if (a.admin_muted) tr("O admin silenciou seu microfone") else if (mic_on) tr("Desligar o microfone (Ctrl+M)") else tr("Ligar o microfone (Ctrl+M)");
        if (dockButton("##mic", if (mic_on) ic.mic else ic.mic_slash, if (labels) (if (mic_on) tr("Microfone") else tr("Mudo")) else "", bw, bh, if (mic_on) col.text else col.red, col.hover, mic_tip, false, false)) a.toggleMic(via_clique);
        at += bw + gap;
        c.igSetCursorScreenPos(Place.pos(vertical, at, cross_small));
        if (calls and !in_call) {
            if (dockButton("##callbtn", ic.phone, if (labels) tr("Entrar") else "", bw, bh, col.green, col.hover, fmtZ("Entrar na call do #{s} (a voz e as transmissões)", .{text_buf[0..text_len]}), false, false))
                a.askChannel(cl, text_buf[0..text_len], .call);
        } else if (dockButton("##deaf", ic.headphones, if (labels) (if (a.deaf) tr("Surdo") else tr("Ouvir")) else "", bw, bh, if (a.deaf) col.red else col.text, col.hover, if (a.deaf) tr("Voltar a ouvir a call (Ctrl+D)") else tr("Parar de ouvir a call (surdo; o som das transmissões continua) (Ctrl+D)"), a.deaf, false)) a.toggleDeaf(via_clique);
        at += bw + gap;
        if (!mini) {
            c.igSetCursorScreenPos(Place.pos(vertical, at, cross_small));
            const cam_on = a.camera != null;
            if (dockButton("##camera", if (cam_on) ic.video else ic.video_slash, if (labels) tr("Câmera") else "", bw, bh, if (cam_on) col.green else col.text, col.hover, if (cam_on) tr("Desligar a câmera") else tr("Ligar a câmera"), false, false)) a.toggleCamera();
            at += bw + gap;
        }
        at += sep / 2 - gap;
        divider(d, vertical, at, x0, y0, w, h);
        at += sep / 2;

        // compartilhar (estreita, de lado ou recolhida: o botão redondo com o ícone)
        const sh = if (wide_share) S(42) else bs;
        c.igSetCursorScreenPos(Place.pos(vertical, at, if (vertical) x0 + (w - sh) / 2 else y0 + (h - sh) / 2));
        var since_buf: [24]u8 = undefined;
        const since = if (live) liveClock(a.share_started_at, &since_buf) else "";
        const lbl = if (!wide_share) fmtZ("{s}##share", .{ic.desktop}) else if (live and since.len == 0) fmtZ("{s}  Ao vivo##share", .{ic.circle}) else if (live) fmtZ("{s}  Ao vivo · {s}##share", .{ ic.circle, since }) else fmtZ("{s}  Compartilhar tela##share", .{ic.desktop});
        c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, sh / 2 * @max(col.round * 0.6, 0.35));
        if (if (live)
            primaryButton(lbl, v2(share_len, sh), col.live, mixCol(col.live, col.white, 0.12), col.red_active)
        else
            primaryButton(lbl, v2(share_len, sh), col.blurple, col.blurple_hover, col.blurple_active)) a.openShareModal();
        c.igPopStyleVar(1);
        {
            const sr0 = c.igGetItemRectMin();
            const sr1 = c.igGetItemRectMax();
            a.tour_rects.share = .{ sr0.x, sr0.y, sr1.x, sr1.y };
        }
        if (c.igIsItemHovered(0)) tooltipText(if (live) tr("Ao vivo: clique pra trocar a tela, o som ou a qualidade") else tr("Compartilhar tela"));
        at += share_len + gap;
        if (live) {
            // parar: sempre do lado, vermelho, um clique
            c.igSetCursorScreenPos(Place.pos(vertical, at, cross));
            if (stopButton("##stopshare", bs, tr("Parar de compartilhar a tela"))) a.stopSharing();
            at += bs + gap;
            // o relógio do "ao vivo": próximo minuto
            redrawIn(60 - @mod(c.igGetTime() - a.share_started_at, 60) + 0.05);
        }

        // o painel do lado: chat e pessoas (aceso = aberto nessa página), e sair
        if (!mini) {
            at += sep / 2 - gap;
            divider(d, vertical, at, x0, y0, w, h);
            at += sep / 2;
            const chat_open = a.cfg.show_chat and a.cfg.panel_page == 0;
            const ppl_open = a.cfg.show_chat and a.cfg.panel_page == 1;
            var p = Place.pos(vertical, at, cross_small);
            c.igSetCursorScreenPos(p);
            if (dockButton("##chatbtn", ic.comments, if (labels) tr("Chat") else "", bw, bh, if (chat_open) col.blurple else col.text, col.hover, if (chat_open) tr("Fechar o chat (Ctrl+J)") else tr("Abrir o chat (Ctrl+J)"), false, chat_open)) a.togglePanel(0);
            if (a.chat_unread > 0 and !chat_open) dockBadge(d, p.x + bw - S(14), p.y + S(6), fmtZ("{d}", .{@min(a.chat_unread, 99)}), col.red);
            a.tour_rects.chat = .{ p.x, p.y, p.x + bw, p.y + bh };
            at += bw + gap;
            p = Place.pos(vertical, at, cross_small);
            c.igSetCursorScreenPos(p);
            if (dockButton("##peoplebtn", ic.users, if (labels) tr("Pessoas") else "", bw, bh, if (ppl_open) col.blurple else col.text, col.hover, if (ppl_open) tr("Fechar a lista de pessoas (Ctrl+B)") else tr("Quem está na sala e quem está ao vivo, pra assistir (Ctrl+B)"), false, ppl_open)) a.togglePanel(1);
            if (n_live > 0) dockBadge(d, p.x + bw - S(14), p.y + S(6), fmtZ("{d}", .{n_live}), col.live);
            a.tour_rects.side = .{ p.x, p.y, p.x + bw, p.y + bh };
            at += bw + gap;
            at += sep / 2 - gap;
            divider(d, vertical, at, x0, y0, w, h);
            at += sep / 2;
            c.igSetCursorScreenPos(Place.pos(vertical, at, cross_small));
            if (dockButton("##leave", ic.leave, if (labels) tr("Sair") else "", bw, bh, col.red, withAlpha(col.red, 40), if (a.server != null) tr("Fechar a sala") else tr("Sair da sala"), false, false)) a.askLeave();
            at += bw + gap;
        }
        at += S(4);

        // recolher / abrir
        c.igSetCursorScreenPos(Place.pos(vertical, at, cross));
        const chev: []const u8 = if (vertical)
            (if ((a.cfg.dock_side == 1) == mini) &iconArr(0xF054) else &iconArr(0xF053))
        else if (mini) ic.chev_up else ic.chev_down;
        if (iconButton("##dockmini", chev, bs, col.muted, col.hover, if (mini) tr("Abrir a barra") else tr("Recolher a barra (o vídeo ganha o espaço dela)"))) {
            a.cfg.dock_mini = !mini;
            config.save(&a.cfg);
        }
    }

    /// Pra que lado a barra vai, pelo lugar onde ela foi solta.
    fn dockTarget(o: c.ImVec2_c, size: c.ImVec2_c, m: c.ImVec2_c) u8 {
        if (m.x < o.x + size.x * 0.25) return 1;
        if (m.x > o.x + size.x * 0.75) return 2;
        return 0;
    }

    /// Nome curto da rota (tabela das estatísticas).
    fn routeShort(route: u8) [:0]const u8 {
        return switch (route) {
            proto.route_local => tr("esta máquina"),
            proto.route_lan => tr("rede local"),
            proto.route_internet => tr("internet"),
            proto.route_internet6 => tr("IPv6"),
            proto.route_tunnel => tr("link público"),
            else => "?",
        };
    }

    fn routeText(route: u8) [:0]const u8 {
        return switch (route) {
            proto.route_local => tr("Nessa mesma máquina"),
            proto.route_lan => tr("Rede local (ou VPN tipo Tailscale)"),
            proto.route_internet => tr("Direto pela internet (IPv4)"),
            proto.route_internet6 => tr("Direto pela internet (IPv6)"),
            proto.route_tunnel => tr("Pelo link público (túnel)"),
            proto.route_web => tr("Assistindo pelo navegador"),
            else => "",
        };
    }

    fn routeIcon(route: u8) []const u8 {
        return switch (route) {
            proto.route_local => ic.laptop,
            proto.route_lan => ic.house,
            proto.route_tunnel => ic.globe,
            proto.route_web => ic.tv,
            proto.route_internet, proto.route_internet6 => ic.link,
            else => "",
        };
    }

    /// De que canal é a lista em que a pessoa aparece (pra coroa de OP).
    const OpCtx = struct {
        mask: u8 = 0, // proto.member_kind_op_chan / _op_call (0 = lista sem canal)
        where: []const u8 = "",
        mine: bool = false, // eu sou OP desse canal
    };

    fn chanFlags(chans: []const client_mod.ChanInfo, name: []const u8) u8 {
        if (name.len == 0) return 0;
        for (chans) |*ch| if (std.mem.eql(u8, ch.nameSlice(), name)) return ch.flags;
        return 0;
    }

    fn memberRow(a: *App, m: *const Member, my_id: u32, width: f32, i_am_admin: bool, op: OpCtx) void {
        const d = drawList();
        const h = S(42);
        c.igPushID_Int(@intCast(m.id));
        defer c.igPopID();
        c.igSetCursorPosX(S(8));
        const p = c.igGetCursorScreenPos();
        const row_w = width - S(16);
        // bot fora da minha call: o botão "Chamar" fica por cima da linha (só
        // nela: a sobreposição atrasa o mouse da linha em um quadro)
        const bot_call = if (a.client) |cl| m.bot and !m.in_call and cl.server_features & proto.srv_dm != 0 and cl.chans_supported and cl.inCall() else false;
        if (bot_call) c.igSetNextItemAllowOverlap();
        const left_click = c.igInvisibleButton("m", v2(row_w, h), c.ImGuiButtonFlags_MouseButtonLeft | c.ImGuiButtonFlags_MouseButtonRight) and c.igIsMouseReleased_Nil(0);
        const hovered = c.igIsItemHovered(0);
        // quem está ao vivo: clicar assiste (o clique não fazia nada, e a lista
        // é o primeiro lugar onde o recém-chegado clica); de novo, para
        const live_stream: ?u32 = if (m.id == my_id) null else if (m.streaming) proto.streamId(m.id, proto.kind_screen) else if (m.camera()) proto.streamId(m.id, proto.kind_camera) else null;
        // bot com painel: o que ele mostra (o título) embaixo do nome; clicar
        // abre os controles dele (de qualquer canal)
        var sub_buf: [120]u8 = undefined;
        var sub_len: usize = 0;
        var has_panel = false;
        if (m.bot) if (a.client) |cl| {
            cl.mutex.lock();
            defer cl.mutex.unlock();
            if (cl.panelOf(m.id)) |pe| {
                has_panel = true;
                const t = if (pe.title.len > 0) pe.title else pe.kicker;
                sub_len = @min(t.len, sub_buf.len);
                while (sub_len > 0 and sub_len < t.len and t[sub_len] & 0xC0 == 0x80) sub_len -= 1;
                @memcpy(sub_buf[0..sub_len], t[0..sub_len]);
            }
        };
        if (left_click) {
            if (live_stream) |st| {
                if (a.findView(st) != null) a.unwatch(st) else a.watch(st);
            } else if (has_panel) {
                a.panel_bot = m.id;
                a.open_panel = true;
            }
        }
        if (a.n_member_rects < a.member_rects.len) {
            a.member_rects[a.n_member_rects] = .{ .id = m.id, .x0 = p.x, .y0 = p.y, .x1 = p.x + row_w, .y1 = p.y + h };
            a.n_member_rects += 1;
        }
        if (hovered) rectFill(d, p.x, p.y, p.x + row_w, p.y + h, col.hover, S(6));
        if (hovered) {
            var tip: [200]u8 = undefined;
            const route = routeText(m.route);
            const action: []const u8 = if (m.id == my_id) "" else if (i_am_admin) tr("Clique direito: volume da voz e ações de admin") else if (op.mine) tr("Clique direito: volume da voz e ações de OP") else tr("Clique direito: volume da voz");
            var ob: [96]u8 = undefined;
            const op_line: []const u8 = if (m.kind & (op.mask << 2) != 0)
                i18n.bufPrint(&ob, "Criou o #{s}: é OP nele", .{op.where}) catch ""
            else if (m.kind & op.mask != 0)
                i18n.bufPrint(&ob, "OP do #{s}: manda no canal", .{op.where}) catch ""
            else
                "";
            const watch_line: []const u8 = if (live_stream) |st| (if (a.findView(st) != null) tr("Clique: parar de assistir") else tr("Clique: assistir")) else if (has_panel) tr("Clique: abrir os controles") else "";
            const t = std.fmt.bufPrintZ(&tip, "{s}{s}{s}{s}{s}{s}{s}{s}", .{
                watch_line,                       if (watch_line.len > 0 and op_line.len + route.len + action.len > 0) "\n" else "",
                op_line,                          if (op_line.len > 0 and route.len + action.len > 0) "\n" else "",
                if (route.len > 0) tr("Conectado: ") else "", route, if (route.len > 0 and action.len > 0) "\n" else "", action,
            }) catch "";
            if (t.len > 0) tooltipText(t);
            if (m.id != my_id and c.igIsItemClicked(1)) {
                a.menu_target = m.id;
                a.open_member_menu = true; // abre fora do PushID do membro
            }
        }
        const speaking = if (m.id == my_id)
            (if (a.mic) |mc| mc.speaking.load(.monotonic) else false)
        else if (a.client) |cl| cl.speaking(m.id) else false;
        drawAvatarSpeaking(d, v2(p.x + S(22), p.y + h / 2), S(15), m.id, m.nameSlice(), m.streaming, speaking);
        if (speaking) redrawIn(0.15); // a bolinha apaga sozinha quando a pessoa para
        const name_col = if (m.id == my_id) col.header else col.text;
        const name_y = if (sub_len > 0) p.y + S(4) else p.y + (h - S(18)) / 2;
        drawTextF(d, font_semibold, 14.5, v2(p.x + S(46), name_y), name_col, m.nameSlice());
        const ns = textSizeF(font_semibold, 14.5, m.nameSlice());
        var tx = p.x + S(50) + ns.x;
        if (m.bot) tx += botBadge(d, v2(tx, name_y + S(2))) + S(6);
        if (m.owner) {
            drawTextF(d, font_regular, 11, v2(tx, p.y + (h - S(13)) / 2), col.yellow, ic.crown);
            tx += S(18);
        } else if (m.admin) {
            drawTextF(d, font_regular, 11, v2(tx, p.y + (h - S(13)) / 2), col.blurple, ic.shield);
            tx += S(18);
        }
        // OP do canal dessa lista: coroa azul
        if (m.kind & op.mask != 0) {
            drawTextF(d, font_regular, 11, v2(tx, p.y + (h - S(13)) / 2), op_blue, ic.crown);
            tx += S(18);
        }
        if (m.id == my_id) drawTextF(d, font_regular, 12, v2(tx, p.y + (h - S(15)) / 2), col.faint, tr("(você)"));
        var rx = p.x + row_w - S(10);
        if (m.streaming) rx -= liveBadge(d, v2(rx - liveBadgeWidth(), p.y + (h - S(15)) / 2)) + S(14);
        // bot fora da minha call: "Chamar" à vista (era só no clique direito,
        // e ninguém achava o "/msg Bot !join")
        if (a.client) |cl| if (bot_call) {
            const label = fmtZ("{s}  Chamar", .{ic.phone});
            const bw = textSizeF(font_semibold, 12, label).x + S(18);
            const bh = S(24);
            const bx = rx - bw;
            const by = p.y + (h - bh) / 2;
            c.igSetCursorScreenPos(v2(bx, by));
            const clicked = c.igInvisibleButton("##botcall", v2(bw, bh), 0);
            const bhov = c.igIsItemHovered(0);
            if (bhov) {
                c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
                tooltipText(tr("Chamar o bot pra sua call (ele entra e toca pra vocês)"));
            }
            rectFill(d, bx, by, bx + bw, by + bh, if (bhov) col.blurple_hover else withAlpha(col.blurple, 60), S(12));
            drawTextF(d, font_semibold, 12, v2(bx + S(9), by + S(4)), col.white, label);
            if (clicked) {
                cl.sendChat("!join", 0, m.id);
                a.toast("Chamando {s} pra sua call...", .{m.nameSlice()}, false);
            }
            rx = bx - S(10);
        };
        if (sub_len > 0) {
            const sy = p.y + S(23);
            drawTextF(d, font_regular, 10, v2(p.x + S(46), sy + S(1.5)), if (hovered) col.blurple_hover else col.blurple, ic.music);
            var eb: [160]u8 = undefined;
            const sx = p.x + S(46) + S(15);
            drawTextF(d, font_regular, 11.5, v2(sx, sy), col.muted, ellipsizeMiddle(font_regular, 11.5, sub_buf[0..sub_len], @max(S(20), rx - S(24) - sx), &eb));
        }
        // câmera, microfone desligado / silenciado pelo admin, surdo, rota
        const iy = p.y + (h - S(14)) / 2;
        if (m.camera()) {
            const gs = textSizeF(font_regular, 13, ic.video);
            rx -= gs.x;
            drawTextF(d, font_regular, 13, v2(rx, iy), col.green, ic.video);
            rx -= S(8);
        }
        if (m.deaf()) {
            const gs = textSizeF(font_regular, 13, ic.headphones);
            rx -= gs.x;
            drawTextF(d, font_regular, 13, v2(rx, iy), col.red, ic.headphones);
            slash(d, v2(rx - S(2), iy - S(2)), gs.x + S(4));
            rx -= S(8);
        }
        if (m.muted()) {
            const gs = textSizeF(font_regular, 13, ic.mic_slash);
            rx -= gs.x;
            drawTextF(d, font_regular, 13, v2(rx, iy), col.red, ic.mic_slash);
            rx -= S(8);
        } else if (!m.micOn()) {
            const gs = textSizeF(font_regular, 13, ic.mic_slash);
            rx -= gs.x;
            drawTextF(d, font_regular, 13, v2(rx, iy), col.faint, ic.mic_slash);
            rx -= S(8);
        }
        if (m.route == proto.route_tunnel or m.route == proto.route_local) {
            const glyph = routeIcon(m.route);
            const gs = textSizeF(font_regular, 11, glyph);
            rx -= gs.x;
            drawTextF(d, font_regular, 11, v2(rx, iy + S(1)), col.faint, glyph);
        }
    }

    fn memberMenu(a: *App, cl: *Client, members: []const Member) void {
        menuPush();
        defer menuPop();
        if (a.open_member_menu) {
            _ = c.igOpenPopup_Str("membermenu", 0);
            a.open_member_menu = false;
        }
        if (!c.igBeginPopup("membermenu", 0)) return;
        defer c.igEndPopup();
        const target = for (members) |*m| {
            if (m.id == a.menu_target) break m;
        } else {
            // a pessoa saiu com o menu aberto
            c.igCloseCurrentPopup();
            return;
        };
        const name = target.nameSlice();
        menuHeader(name, routeText(target.route), col.faint);
        if (target.id != cl.my_id and cl.server_features & proto.srv_dm != 0 and
            menuItem(fmtZ("{s}  Mensagem privada###mdmember", .{ic.lock}), 0))
        {
            a.startDm(target.id, name);
            a.cfg.show_chat = true;
            a.cfg.panel_page = 0;
            a.focus_chat = true;
            c.igCloseCurrentPopup();
        }
        // bot fora da minha call: chama ele pra cá (o "/msg Bot !join" sem precisar saber)
        if (target.bot and !target.in_call and cl.server_features & proto.srv_dm != 0 and cl.chans_supported and cl.inCall() and
            menuItem(fmtZ("{s}  Chamar pra minha call###mbotjoin", .{ic.phone}), 0))
        {
            cl.sendChat("!join", 0, target.id);
            c.igCloseCurrentPopup();
        }
        // o painel do bot (embed fixo dele): controla daqui, de qualquer canal
        if (target.bot and cl.hasPanel(target.id) and
            menuItem(fmtZ("{s}  Abrir os controles###mbotpanel", .{ic.sliders}), 0))
        {
            a.panel_bot = target.id;
            a.open_panel = true;
            c.igCloseCurrentPopup();
        }
        menuSection("", 0);
        // volume da voz dessa pessoa, só pra mim (0–200%): ícone e nome na
        // coluna dos itens, a porcentagem na direita e a régua embaixo
        var pct: i32 = @intFromFloat(@round(cl.voiceVolume(a.menu_target) * 100));
        const before = pct;
        const vp = c.igGetCursorScreenPos();
        const vh = S(22);
        c.igDummy(v2(S(menu_w), vh));
        c.igSetCursorScreenPos(v2(vp.x + S(23), vp.y + vh));
        _ = menuSlider("##vvol", &pct, 0, 200, S(menu_w) - S(26));
        // salva no arquivo quando solta a régua (não a cada quadro do arrasto)
        var save = c.igIsItemDeactivated();
        var new_pct: ?i32 = if (pct != before) pct else null;
        {
            const vd = c.igGetWindowDrawList();
            const vi = if (pct == 0) ic.volume_off else ic.volume;
            const is = textSizeF(font_regular, 13, vi);
            drawTextF(vd, font_regular, 13, v2(@round(vp.x + S(8) + (S(16) - is.x) / 2), @round(vp.y + (vh - is.y) / 2)), col.blurple, vi);
            const lbl = tr("Volume da voz");
            const ls = textSizeF(font_regular, 13.5, lbl);
            drawTextF(vd, font_regular, 13.5, v2(vp.x + S(30), @round(vp.y + (vh - ls.y) / 2)), col.text, lbl);
            var pb: [8]u8 = undefined;
            const ps = std.fmt.bufPrint(&pb, "{d}%", .{pct}) catch "";
            const pz = textSizeF(monoFont(), 12, ps);
            drawTextF(vd, monoFont(), 12, v2(vp.x + S(menu_w) - S(8) - pz.x, @round(vp.y + (vh - pz.y) / 2)), if (pct == 100) col.muted else col.header, ps);
        }
        const muted = pct == 0;
        c.igDummy(v2(0, S(2)));
        if (menuItem(if (muted) fmtZ("{s}  Voltar a ouvir###vmute", .{ic.volume}) else fmtZ("{s}  Silenciar pra mim###vmute", .{ic.volume_off}), 0)) {
            new_pct = if (muted) 100 else 0;
            save = true;
        }
        if (new_pct) |np| cl.setVoiceVolume(a.menu_target, @as(f32, @floatFromInt(std.math.clamp(np, 0, 200))) / 100);
        if (save) {
            // lembra pelo nome (vale na próxima sala também)
            const v: u16 = @intCast(std.math.clamp(@as(i32, @intFromFloat(@round(cl.voiceVolume(a.menu_target) * 100))), 0, 200));
            a.volumes.set(name, v);
            a.volumes.save();
        }
        // ações de admin: dono pode tudo; admin promovido não mexe em admin
        cl.mutex.lock();
        const i_am_admin = cl.is_admin;
        const my_id = cl.my_id;
        const ops_known = cl.server_features & proto.srv_chan_op != 0;
        var chans: [proto.max_channels]client_mod.ChanInfo = undefined;
        const n_chans = if (cl.chans_supported) cl.n_chans else 0;
        @memcpy(chans[0..n_chans], cl.chans[0..n_chans]);
        // o canal da pessoa em que eu mando: o meu de texto (se ela está nele)
        // ou o da minha call. Do padrão (o primeiro) ninguém é tirado nem é OP:
        // é pra onde vai quem sai.
        var op_buf: [proto.channel_name_max]u8 = undefined;
        var op_len: usize = 0;
        var op_mask: u8 = 0;
        const default_name = if (n_chans > 0) chans[0].nameSlice() else "";
        for ([_]struct { bool, []const u8, u8 }{
            .{ target.in_chan, cl.chan_name[0..cl.chan_name_len], proto.member_kind_op_chan },
            .{ target.in_call and cl.calls_known, cl.call_name[0..cl.call_name_len], proto.member_kind_op_call },
        }) |cand| {
            if (!cand[0] or cand[1].len == 0 or std.mem.eql(u8, cand[1], default_name)) continue;
            // servidor sem OP: só quem criou, e só o canal de texto
            if (!ops_known and cand[2] != proto.member_kind_op_chan) continue;
            if (!i_am_admin and chanFlags(chans[0..n_chans], cand[1]) & proto.chan_mine == 0) continue;
            op_len = cand[1].len;
            @memcpy(op_buf[0..op_len], cand[1]);
            op_mask = cand[2];
            break;
        }
        cl.mutex.unlock();
        const op_chan = op_buf[0..op_len];
        const op_fl = chanFlags(chans[0..n_chans], op_chan);
        const t_op = target.kind & op_mask != 0;
        const t_creator = target.kind & (op_mask << 2) != 0;
        const i_created = op_fl & proto.chan_creator != 0;
        // OP não mexe em admin nem em quem criou; em outro OP, só quem criou
        const op_over = !target.owner and !target.admin and !t_creator and (!t_op or i_created);
        const me = for (members) |*m| {
            if (m.id == my_id) break m;
        } else null;
        const i_am_owner = me != null and me.?.owner;
        // dar ou tirar o OP (tirar: quem criou e admin); levar e tirar do canal:
        // o admin tem os dele embaixo
        const can_op = ops_known and !target.bot and target.route != proto.route_web and !t_creator and (!t_op or i_created or i_am_admin);
        const can_manage = !i_am_admin and op_over;
        if (op_len > 0 and target.id != my_id and (can_op or can_manage)) {
            menuSection(fmtZ("{s}  OP DO #{s}", .{ ic.crown, op_chan }), op_blue);
            if (can_op and menuItem(if (t_op) fmtZ("{s}  Tirar o OP do #{s}###cop", .{ ic.crown, op_chan }) else fmtZ("{s}  Dar OP no #{s}###cop", .{ ic.crown, op_chan }), 0))
                cl.chanAdmin(proto.chan_act_op, op_chan, if (t_op) "0" else "1", target.id);
            if (can_manage) {
                if (ops_known and menuSub(ic.arrow_right, tr("Levar pro canal"), "###cmove")) {
                    // os abertos e os que eu mando (nos outros o servidor não deixa)
                    for (chans[0..n_chans], 0..) |*ch, i| {
                        if (std.mem.eql(u8, ch.nameSlice(), op_chan)) continue;
                        if (ch.flags & proto.chan_mine == 0 and ch.flags & (proto.chan_locked | proto.chan_password) != 0) continue;
                        if (menuItem(fmtZ("{s}  #{s}###omv{d}", .{ ic.comments, ch.nameSlice(), i }), 0)) cl.chanAdmin(proto.chan_act_move, ch.nameSlice(), "", target.id);
                    }
                    menuSubEnd();
                }
                c.igPushStyleColor_U32(c.ImGuiCol_Text, col.red);
                if (menuItem(fmtZ("{s}  Tirar do #{s} (não volta)###cban", .{ ic.ban, op_chan }), 0))
                    cl.chanAdmin(proto.chan_act_ban, op_chan, "", target.id);
                c.igPopStyleColor(1);
            }
        }
        if (!i_am_admin or target.owner or (target.admin and !i_am_owner)) return;
        menuSection(tr("ADMIN"), col.muted);
        if (menuItem(if (target.muted()) fmtZ("{s}  Liberar o microfone###amute", .{ic.mic}) else fmtZ("{s}  Silenciar o microfone (pra todos)###amute", .{ic.mic_slash}), 0))
            cl.admin(proto.admin_mute, target.id, @intFromBool(!target.muted()));
        if (target.streaming and menuItem(fmtZ("{s}  Parar a transmissão###astop", .{ic.stop}), 0))
            cl.admin(proto.admin_stop_stream, target.id, proto.kind_screen);
        if (target.camera() and menuItem(fmtZ("{s}  Desligar a câmera###acam", .{ic.video_slash}), 0))
            cl.admin(proto.admin_stop_stream, target.id, proto.kind_camera);
        if (i_am_owner and menuItem(if (target.admin) fmtZ("{s}  Tirar o admin###aadmin", .{ic.shield}) else fmtZ("{s}  Dar admin###aadmin", .{ic.shield}), 0))
            cl.admin(proto.admin_set_admin, target.id, @intFromBool(!target.admin));
        // sala com --coletar-logs: o log dele vem sem precisar pedir (ele foi avisado ao entrar)
        if (i_am_owner and cl.server_features & proto.srv_logs != 0 and !target.bot and target.route != proto.route_web and
            menuItem(fmtZ("{s}  Pegar o log###alog", .{ic.bug}), 0))
        {
            cl.sendLogRequest(target.id, proto.log_req_ask, 0);
            a.toast("Pedi o log de {s}: chega em logs-recebidos (se não vier, aparece aqui o porquê).", .{name}, false);
        }
        if (menuItem(if (target.noDraw()) fmtZ("{s}  Devolver o pincel###adraw", .{ic.pen}) else fmtZ("{s}  Tirar o pincel (apaga os desenhos)###adraw", .{ic.pen}), 0))
            cl.admin(proto.admin_draw, target.id, @intFromBool(target.noDraw()));
        // levar pra outro canal (o chat e a call)
        if (cl.chans_supported and menuSub(ic.arrow_right, tr("Levar pro canal"), "###amove")) {
            cl.mutex.lock();
            var names: [proto.max_channels][proto.channel_name_max]u8 = undefined;
            var lens: [proto.max_channels]usize = undefined;
            const nch = cl.n_chans;
            for (cl.chans[0..nch], 0..) |*ch, i| {
                lens[i] = ch.name_len;
                @memcpy(names[i][0..ch.name_len], ch.nameSlice());
            }
            cl.mutex.unlock();
            for (0..nch) |i| {
                if (menuItem(fmtZ("{s}  #{s}###mv{d}", .{ ic.comments, names[i][0..lens[i]], i }), 0)) cl.chanAdmin(proto.chan_act_move, names[i][0..lens[i]], "", target.id);
            }
            menuSubEnd();
        }
        // o que tira a pessoa: vermelho, separado do resto
        menuSection("", 0);
        c.igPushStyleColor_U32(c.ImGuiCol_Text, col.red);
        if (op_len > 0 and menuItem(fmtZ("{s}  Tirar do #{s} (não volta)###cban", .{ ic.ban, op_chan }), 0))
            cl.chanAdmin(proto.chan_act_ban, op_chan, "", target.id);
        if (menuItem(fmtZ("{s}  Expulsar da sala###akick", .{ic.ban}), 0)) cl.admin(proto.admin_kick, target.id, 0);
        if (menuItem(fmtZ("{s}  Banir (não volta mais)###aban", .{ic.gavel}), 0)) cl.admin(proto.admin_ban, target.id, 0);
        c.igPopStyleColor(1);
    }

    /// Os controles de um bot (o painel dele, bot_panel): o cartão flutuando
    /// com os botões, que funciona de qualquer canal.
    fn botPanelPopup(a: *App, cl: *Client) void {
        if (a.open_panel) {
            _ = c.igOpenPopup_Str("botpanel", 0);
            a.open_panel = false;
        }
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(6), S(6)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_PopupRounding, S(12) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_PopupBorderSize, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_float);
        defer {
            c.igPopStyleColor(1);
            c.igPopStyleVar(3);
        }
        if (!c.igBeginPopup("botpanel", 0)) return;
        defer c.igEndPopup();
        cl.mutex.lock();
        defer cl.mutex.unlock();
        // o bot saiu ou tirou o painel
        const e = cl.panelOf(a.panel_bot) orelse return c.igCloseCurrentPopup();
        a.panel_shown = a.frame_no;
        const d = drawList();
        c.ImDrawList_ChannelsSplit(d, 2);
        c.ImDrawList_ChannelsSetCurrent(d, 1);
        a.drawEmbed(cl, null, e, S(400), a.panel_bot);
        c.ImDrawList_ChannelsMerge(d);
    }

    fn drawUpnpState(a: *App, m: *upnp.Mapper, d: *c.ImDrawList, inner: f32) void {
        const st = m.status();
        const bh = S(38);
        switch (st.state) {
            .working => {
                spinnerTitle(d, tr("Pedindo pro roteador abrir a porta…"));
                wrapText(col.muted, 13, tr("Procurando o roteador na rede (UPnP). Leva uns segundos."), inner);
                c.igDummy(v2(0, S(2)));
                if (secondaryButton(tr("Cancelar##upnp"), v2(S(120), bh))) a.stopUpnp();
            },
            .ready => {
                var abuf: [64]u8 = undefined;
                cardTitle(d, ic.tower, col.green, tr("Porta aberta no roteador"));
                wrapText(col.muted, 13, tr("Conexão direta, sem túnel. Manda o convite pra galera:"), inner);
                addrBox(d, m.address(&abuf), inner);
                const half = (inner - S(10)) / 2;
                if (primaryButton(fmtZ("{s}  Copiar convite##upnp", .{ic.user_plus}), v2(half, bh), col.blurple, col.blurple_hover, col.blurple_active)) a.copyInvite();
                c.igSameLine(0, S(10));
                if (secondaryButton(fmtZ("{s}  Fechar porta###upnpclose", .{ic.power}), v2(half, bh))) a.stopUpnp();
            },
            .failed => {
                cardTitle(d, ic.warn, col.red, tr("Não deu pra abrir a porta"));
                var eb: [300]u8 = undefined;
                wrapText(col.muted, 12.5, i18n.dynamic(st.err, &eb), inner);
                c.igDummy(v2(0, S(2)));
                if (primaryButton(fmtZ("{s}  Criar link público##upnp", .{ic.globe}), v2(S(210), bh), col.blurple, col.blurple_hover, col.blurple_active)) {
                    a.stopUpnp();
                    a.startTunnel();
                }
                c.igSameLine(0, S(10));
                if (secondaryButton(tr("Fechar##upnp"), v2(S(110), bh))) a.stopUpnp();
            },
        }
    }

    /// Todos os caminhos pra essa sala, em ordem de preferência (cada pessoa
    /// entra pelo mais rápido que funcionar pra ela, ver connect.zig).
    fn inviteAddrs(a: *App, buf: []u8) []const u8 {
        var w: std.Io.Writer = .fixed(buf);
        var n: usize = 0;
        const sep = struct {
            fn put(wr: *std.Io.Writer, count: *usize) void {
                if (count.* > 0) wr.writeByte(',') catch {};
                count.* += 1;
            }
        }.put;
        const srv = a.server orelse {
            // quem entrou: passa adiante os caminhos que usou
            w.writeAll(config.getStr(&a.cfg.join_addr)) catch {};
            return w.buffered();
        };
        const port = srv.port;
        // 1. rede local (mesmo Wi-Fi: o mais rápido; de fora, falha rápido)
        if (net.primaryIp4()) |ip| {
            sep(&w, &n);
            w.print("{d}.{d}.{d}.{d}:{d}", .{ ip[0], ip[1], ip[2], ip[3], port }) catch {};
        }
        // 2. porta aberta no roteador
        if (a.upnp) |m| {
            var ub: [64]u8 = undefined;
            const ua = m.address(&ub);
            if (ua.len > 0) {
                sep(&w, &n);
                w.writeAll(ua) catch {};
            }
        }
        // 3. IPv6 direto (sem CGNAT; o roteador pode bloquear, aí esse falha e os outros seguem)
        var v6: [2][16]u8 = undefined;
        const n6 = net.globalIp6(&v6);
        for (v6[0..n6]) |ip| {
            var fb: [48]u8 = undefined;
            sep(&w, &n);
            w.print("{s}:{d}", .{ net.fmtIp6(ip, &fb), port }) catch {};
        }
        // 4. túnel digitado (ngrok etc.)
        const typed = std.mem.trim(u8, config.getStr(&a.cfg.public_addr), " ");
        if (typed.len > 0 and a.tunnel == null) {
            sep(&w, &n);
            w.writeAll(typed) catch {};
        }
        // 5. link público (funciona em qualquer rede: fica por último)
        if (a.tunnel) |t| {
            var tb: [300]u8 = undefined;
            const ta = t.address(&tb);
            if (ta.len > 0) {
                sep(&w, &n);
                w.writeAll(ta) catch {};
            }
        }
        return w.buffered();
    }

    /// O convite tem algum caminho que funciona de fora (não só rede local)?
    fn inviteReachesOutside(a: *App) bool {
        if (a.server == null) return true;
        if (a.tunnel) |t| if (t.status().state == .ready) return true;
        if (a.upnp) |m| if (m.status().state == .ready) return true;
        if (std.mem.trim(u8, config.getStr(&a.cfg.public_addr), " ").len > 0) return true;
        var v6: [1][16]u8 = undefined;
        return net.globalIp6(&v6) > 0;
    }

    /// O link da página do servidor pra assistir no navegador, com a senha e o
    /// canal no fim (depois do "#": não vai pro servidor nem pro túnel no pedido).
    fn copyWebLink(a: *App, cl: *Client) void {
        var lb: [300]u8 = undefined;
        var cb: [proto.channel_name_max]u8 = undefined;
        cl.mutex.lock();
        const link = lb[0..cl.web_link_len];
        @memcpy(link, cl.web_link[0..cl.web_link_len]);
        const chan = cb[0..cl.chan_name_len];
        @memcpy(chan, cl.chan_name[0..cl.chan_name_len]);
        cl.mutex.unlock();
        const pass = if (a.server != null) config.getStr(&a.cfg.host_pass) else config.getStr(&a.cfg.join_pass);
        var out: [1200]u8 = undefined;
        var w: std.Io.Writer = .fixed(&out);
        w.print("{s}/#", .{std.mem.trimEnd(u8, link, "/")}) catch return;
        if (pass.len > 0) {
            w.writeAll("s=") catch return;
            percentEncode(&w, pass) catch return;
            w.writeByte('&') catch return;
        }
        w.writeAll("c=") catch return;
        percentEncode(&w, chan) catch return;
        w.writeByte(0) catch return;
        const z = w.buffered();
        c.igSetClipboardText(@ptrCast(z.ptr));
        a.toast("Link copiado: quem abrir assiste pelo navegador, sem instalar nada.", .{}, false);
    }

    fn copyInvite(a: *App) void {
        var addr_buf: [600]u8 = undefined;
        const addrs = a.inviteAddrs(&addr_buf);
        if (addrs.len == 0) {
            a.toast("Não achei nenhum endereço dessa sala. Cria o link público no card \"Chamando a galera de fora\".", .{}, true);
            return;
        }
        const pass = if (a.server != null) config.getStr(&a.cfg.host_pass) else config.getStr(&a.cfg.join_pass);
        // fora do canal padrão (o primeiro da lista): o convite leva pro canal
        var chan_buf: [proto.channel_name_max + 1]u8 = undefined;
        var chan: []const u8 = "";
        if (a.client) |cl| {
            cl.mutex.lock();
            if (cl.chans_supported and cl.n_chans > 0 and !std.mem.eql(u8, cl.chans[0].nameSlice(), cl.chan_name[0..cl.chan_name_len]))
                chan = std.fmt.bufPrint(&chan_buf, "/{s}", .{cl.chan_name[0..cl.chan_name_len]}) catch "";
            cl.mutex.unlock();
        }
        // a identidade do servidor: quem receber confere que é ele mesmo
        var fp_buf: [crypto.fp_len + 1]u8 = undefined;
        var fp: []const u8 = "";
        if (a.server) |sv| {
            if (sv.fingerprint()) |f| fp = std.fmt.bufPrint(&fp_buf, "!{s}", .{&f}) catch "";
        } else if (a.client) |cl| {
            if (cl.id_state == .verified) fp = std.fmt.bufPrint(&fp_buf, "!{s}", .{&cl.server_fp}) catch "";
        }
        var buf: [800]u8 = undefined;
        const inv = (if (pass.len > 0)
            std.fmt.bufPrintZ(&buf, "telinha://{s}{s}{s}#{s}", .{ addrs, chan, fp, pass })
        else
            std.fmt.bufPrintZ(&buf, "telinha://{s}{s}{s}", .{ addrs, chan, fp })) catch return;
        // link https da página de convite do site (clicável no Discord; abre o
        // app ou ensina a instalar); sem site conhecido, o telinha:// mesmo
        var sb: [200]u8 = undefined;
        var lb: [2400]u8 = undefined;
        var as_link = false;
        if (inviteSite(&sb)) |site| {
            if (connect_mod.toWebLink(site, i18n.english(), inv, lb[0 .. lb.len - 1])) |link| {
                lb[link.len] = 0;
                c.igSetClipboardText(@ptrCast(&lb));
                as_link = true;
            } else c.igSetClipboardText(inv.ptr);
        } else c.igSetClipboardText(inv.ptr);
        const n_paths = std.mem.count(u8, addrs, ",") + 1;
        if (!a.inviteReachesOutside())
            a.toast("Convite copiado, mas só funciona na mesma rede. Pra galera de fora: link público ou porta no roteador.", .{}, true)
        else if (n_paths > 1)
            a.toast("Convite copiado ({d} caminhos: cada um entra pelo mais rápido que funcionar).", .{n_paths}, false)
        else if (as_link)
            a.toast("Convite copiado! O link abre o telinha (ou mostra como instalar).", .{}, false)
        else
            a.toast("Convite copiado! Quem receber cola no campo de endereço.", .{}, false);
    }

    /// Liga/desliga os clipes das transmissões que já estão sendo assistidas.
    fn applyClips(a: *App) void {
        const cl = a.client orelse return;
        for (a.views.items) |v| {
            const on = a.cfg.clips;
            // (só liga em quem não tinha; desligar mantém o buffer até parar de assistir,
            // e pra de pedir IDR periódico)
            if (on and v.clip == null) v.clip = clip.Buffer.create() catch null;
            cl.sendWatch(v.stream, true, if (on) proto.watch_clips else 0);
        }
    }

    fn openSettings(a: *App) void {
        a.n_mic_names = @intCast(audio.c.audio_list_mics(&a.mic_names, a.mic_names.len));
        a.n_cams = @intCast(@max(0, c.cam_list(&a.cams, a.cams.len)));
        a.settings_modal = true;
    }

    fn openShareModal(a: *App) void {
        a.ensureInCall();
        a.n_sources = @intCast(c.cap_list_sources(&a.sources, a.sources.len));
        if (a.source_idx >= @as(i32, @intCast(a.n_sources))) a.source_idx = 0;
        a.n_audio_apps = audio.listApps(&a.audio_apps);
        a.share_modal = true;
    }

    // ------------------------------------------------------------ transmissões

    const Tile = struct {
        stream: u32, // minhas prévias: proto.streamId(0, tipo)
        tex: u32,
        tw: u32,
        th: u32,
        name: []const u8,
        stats: [:0]const u8,
        loading: bool,
        ring: ?*audio.Ring = null, // áudio dessa transmissão (null = sem áudio / minha prévia)
        view: ?*View = null, // null = minha prévia
        clipbuf: ?*clip.Buffer = null, // últimos 30 s + gravação dessa transmissão
        /// Stream de verdade (o ponteiro "olha aqui" vai com ele; nas minhas
        /// prévias é o meu id + tipo).
        ptr_stream: u32 = 0,
        cur_x: u16 = proto.coord_none, // ponta do cursor de quem transmite
        cur_y: u16 = proto.coord_none,
        health: Health = .{},
        audio: AudioState = .ok,
    };

    /// Saúde da transmissão (bolinha verde/amarela/vermelha no nome) e, quando
    /// não está boa, de quem é a culpa.
    const Health = struct {
        level: u8 = 0, // 0 bem, 1 engasgando, 2 ruim
        cause: []const u8 = "",
    };

    /// O som da transmissão, pro ícone no nome (quem não ouve nada sabe se é
    /// falta de som de quem transmite ou se não está chegando).
    const AudioState = enum { ok, none, not_arrived };

    /// Quem assiste: atraso, o decoder daqui e a rede daqui; o resto é do outro lado.
    fn viewHealth(a: *const App, v: *const View, who: []const u8, buf: []u8) Health {
        // decoder daqui não dá conta (cada quadro leva quase o intervalo entre eles)
        const fps = @max(v.shownFps(), 1);
        if (v.decode_ms > 0 and (v.decode_ms * fps > 850 or v.decode_ms > 60))
            return .{ .level = if (v.decode_ms * fps > 1000) 2 else 1, .cause = tr("seu PC (decodificar está pesado)") };
        if (a.net_loss_level > 0) return .{ .level = a.net_loss_level, .cause = tr("sua internet (pacotes se perdendo)") };
        if (v.waiting_key and v.last_frame_ms.load(.monotonic) != 0)
            return .{ .level = 2, .cause = tr("esperando um quadro completo") };
        // imagem chegando atrasada sem culpa daqui: o PC ou a internet de quem transmite
        if (v.shownFps() >= 0.5 and v.latency_ms > 400)
            return .{ .level = if (v.latency_ms > 1000) 2 else 1, .cause = i18n.bufPrint(buf, "o PC ou a internet de {s}", .{who}) catch "" };
        return .{};
    }

    // ------------------------------------------------------------ diagnóstico

    /// Uma etapa do caminho do vídeo: cor (0 bem, 1 atenção, 2 problema, 3
    /// sem dado), o número e o porquê.
    const DiagRow = struct { level: u8, title: []const u8, value: []const u8, note: []const u8 };
    const Diag = struct {
        rows: [6]DiagRow = undefined,
        n: usize = 0,
        bufs: [6][2][256]u8 = undefined,
        tip: []const u8 = "",
        tip_buf: [320]u8 = undefined,
        title: []const u8 = "",
        title_buf: [96]u8 = undefined,

        fn add(dg: *Diag, level: u8, title: []const u8, comptime vf: []const u8, va: anytype, comptime nf: []const u8, na: anytype) void {
            if (dg.n == dg.rows.len) return;
            const i = dg.n;
            const v = i18n.bufPrint(&dg.bufs[i][0], vf, va) catch "";
            const nt = i18n.bufPrint(&dg.bufs[i][1], nf, na) catch "";
            dg.rows[i] = .{ .level = level, .title = title, .value = v, .note = nt };
            dg.n += 1;
        }
        fn setTip(dg: *Diag, comptime f: []const u8, args: anytype) void {
            dg.tip = i18n.bufPrint(&dg.tip_buf, f, args) catch "";
        }
        fn worst(dg: *const Diag) u8 {
            var w: u8 = 0;
            for (dg.rows[0..dg.n]) |r| if (r.level < 3) {
                w = @max(w, r.level);
            };
            return w;
        }
    };

    fn openDiag(a: *App, stream: u32, name: []const u8) void {
        a.diag_stream = stream;
        a.diag_next = 0;
        a.diag_name_len = @min(name.len, a.diag_name.len);
        @memcpy(a.diag_name[0..a.diag_name_len], name[0..a.diag_name_len]);
        redrawIn(0);
    }

    /// Com o diagnóstico aberto (e o log desligado): fecha os tempos a cada 2 s.
    fn diagTick(a: *App) void {
        const now = c.igGetTime();
        if (now < a.diag_next) {
            redrawIn(a.diag_next - now);
            return;
        }
        a.diag_next = now + 2;
        redrawIn(2);
        for (a.views.items) |v| v.takeTimes();
        for ([_]?*Sharer{ a.sharer, a.camera }) |m| if (m) |sh| {
            sh.mutex.lock();
            sh.takeTimes();
            sh.mutex.unlock();
        };
    }

    fn usMs(us: u32) f32 {
        return @as(f32, @floatFromInt(us)) / 1000;
    }

    /// Quem assiste: cada etapa até a imagem aparecer aqui.
    fn diagView(a: *App, v: *View, dg: *Diag) void {
        const who = a.diag_name[0..a.diag_name_len];
        dg.title = i18n.bufPrint(&dg.title_buf, "Assistindo {s}", .{who}) catch "";
        const fps = v.shownFps();
        const fps_c = @max(fps, 1);
        // seu PC decodificando
        const dec_lvl: u8 = if (v.decode_ms <= 0) 3 else if (v.decode_ms * fps_c > 1000) 2 else if (v.decode_ms * fps_c > 850 or v.decode_ms > 60) 1 else 0;
        // sua internet
        const cl = a.client;
        const udp_on = if (cl) |x| (if (x.udp.load(.acquire)) |l| l.isActive() else false) else false;
        const ping = if (cl) |x| x.ping_ms else 0;
        // atraso e engasgo na tela
        const lat_lvl: u8 = if (fps < 0.5) 3 else if (v.latency_ms > 1000) 2 else if (v.latency_ms > 400) 1 else 0;
        const g = v.sum_gap;
        // engasgo = pico bem acima do ritmo da própria transmissão (10 q/s de
        // propósito não é engasgo); quase parada (captura por evento), não diz nada
        const gap_lvl: u8 = if (g.n == 0 or fps < 5) 3 else if (g.p95 > g.p50 * 4 and g.p95 > 150_000) 2 else if (g.p95 > g.p50 * 5 / 2 and g.p95 > 80_000) 1 else 0;

        dg.add(lat_lvl, tr("Imagem chegando"), "{d:.0} q/s · {d:.0} kbit/s", .{ fps, v.shownKbps() * 8 }, "{d}x{d} {s}. Da captura de {s} até a sua tela: {d:.0} ms (mediana/p95/máx {f}).", .{ v.w, v.h, v.codec.name(), who, v.latency_ms, v.sum_lat });
        if (a.net_loss_d > 0)
            dg.add(a.net_loss_level, tr("Sua internet"), "ping {d} ms · {s}", .{ ping, if (udp_on) "UDP" else "TCP" }, "{d} pacotes perdidos ou pedidos de novo nos últimos 2 s.", .{a.net_loss_d})
        else
            dg.add(0, tr("Sua internet"), "ping {d} ms · {s}", .{ ping, if (udp_on) "UDP" else "TCP" }, "Nenhum pacote perdido nos últimos 2 s.{s}", .{if (udp_on) "" else tr(" Pelo TCP, perda vira atraso em vez de buraco.")});
        const why = std.mem.sliceTo(&v.decoder_why, 0);
        dg.add(dec_lvl, tr("Seu PC decodificando"), "{d:.1} ms por quadro", .{v.decode_ms}, "{s}{s}{s}. Mediana/p95/máx {f}; dá conta de ~{d:.0} q/s. Fila do decoder: aliviou {d}x, jogou fora {d}x.", .{
            v.decoder_name, if (why.len > 0) ": " else "", why, v.sum_decode, if (v.decode_ms > 0) 1000 / v.decode_ms else 0, v.backlog_relieved.load(.monotonic), v.backlog_flushes.load(.monotonic),
        });
        dg.add(gap_lvl, tr("Na sua tela"), "{d:.0} ms entre quadros", .{usMs(g.p50)}, "Mediana/p95/máx {f}. Pico bem acima da mediana é o engasgo que você vê.", .{g});
        var sync_lvl: u8 = 0;
        if (v.audio_registered) {
            if (v.avSyncMs()) |off| {
                // a partir de ~+90 ms (som atrasado) ou −45 ms (adiantado) a boca descola
                sync_lvl = if (off > 200 or off < -120) 2 else if (off > 90 or off < -45) 1 else 0;
                dg.add(sync_lvl, tr("Som e imagem"), "{s}{d:.0} ms", .{ if (off >= 0) "+" else "", off }, "O som {s} {d:.0} ms {s} da imagem (sem contar a saída de som do sistema, ~10-30 ms). {d} pacotes perdidos remendados pelo Opus desde que começou a assistir.", .{
                    tr("chega"), @abs(off), if (off >= 0) tr("depois") else tr("antes"), v.audio_concealed,
                });
            } else dg.add(3, tr("Som e imagem"), "medindo", .{}, "{d} pacotes perdidos remendados pelo Opus desde que começou a assistir.", .{v.audio_concealed});
        }

        if (dec_lvl > 0 and dec_lvl < 3)
            dg.setTip("Seu PC está no limite pra decodificar. Tente: sair da tela cheia (vídeo menor), assistir uma tela só, ou pedir pra {s} usar 30 q/s ou 720p. Se o decoder não é da placa, Configurações → Depuração diz por quê.", .{who})
        else if (a.net_loss_level > 0)
            dg.setTip("Sua internet está perdendo pacotes. Wi-Fi longe do roteador costuma ser isso; cabo resolve. Se continuar, o telinha passa pro TCP sozinho.", .{})
        else if (v.waiting_key and v.last_frame_ms.load(.monotonic) != 0)
            dg.setTip("Esperando um quadro completo: normal logo ao entrar ou depois de uma perda grande. Passa sozinho.", .{})
        else if (lat_lvl > 0 and lat_lvl < 3)
            dg.setTip("Daqui está tudo em dia: o atraso vem de antes, do PC ou do upload de {s}. Peça pra {s} clicar na bolinha da própria tela e ver o diagnóstico de lá.", .{ who, who })
        else if (sync_lvl > 0)
            dg.setTip("Som e imagem descolados: é medição por enquanto (a correção vem depois). Copie este diagnóstico e mande junto com o log, com o tipo de vídeo (jogo, filme, voz).", .{})
        else if (gap_lvl > 0 and gap_lvl < 3)
            dg.setTip("A imagem chega em dia, mas com picos entre os quadros. Copie este diagnóstico e mande junto com o log (Configurações → Depuração).", .{})
        else if (fps < 0.5)
            dg.setTip("Nenhum quadro novo nos últimos segundos: a tela de {s} pode só estar parada (tela parada não manda quadro).", .{who})
        else
            dg.setTip("Nada a fazer: tudo fluindo.", .{});
    }

    /// Quem transmite: captura, encoder, a subida e quem assiste.
    fn diagShare(sh: *Sharer, dg: *Diag) void {
        dg.title = i18n.bufPrint(&dg.title_buf, "Sua transmissão ({s})", .{if (sh.kind == proto.kind_camera) tr("câmera") else tr("tela")}) catch "";
        const tfps: f32 = @floatFromInt(@max(sh.target_fps.load(.monotonic), 1));
        const budget = 1000 / tfps;
        const enc_lvl: u8 = if (sh.encode_ms <= 0) 3 else if (sh.encode_ms > budget * 1.1) 2 else if (sh.encode_ms > budget * 0.9) 1 else 0;
        dg.add(0, tr("Captura"), "{d:.0} q/s", .{sh.shownFps()}, "{s}, {d}x{d}. Entre capturas, mediana/p95/máx {f}. Tela parada não gera quadro: o número cair com a tela parada é normal.", .{ sh.backendSlice(), sh.w, sh.h, sh.sum_cap });
        dg.add(enc_lvl, tr("Encoder"), "{d:.1} ms de {d:.1} ms", .{ sh.encode_ms, budget }, "{s} a {d:.0} q/s (cada quadro tem {d:.1} ms). Mediana/p95/máx {f}.", .{ sh.encoder_name, tfps, budget, sh.sum_enc });
        dg.add(if (sh.congested) 2 else 0, tr("Sua internet (subida)"), "{d:.0} de {d} kbit/s", .{ sh.shownKbps() * 8, sh.bitrate_kbps }, "{s}", .{if (sh.congested) tr("A fila de envio está crescendo: o controle de taxa está baixando a qualidade pra caber na sua subida.") else tr("Cabendo: o controle de taxa está em dia.")});
        dg.add(if (sh.slow_viewer) 1 else 0, tr("Quem assiste"), "{s}", .{if (sh.slow_viewer) tr("alguém atrasado") else tr("todos em dia")}, "{s}", .{if (sh.slow_viewer) tr("Alguém com PC ou internet lenta pediu menos: dá pra ver quem no diagnóstico da pessoa ou nas estatísticas do servidor.") else tr("Ninguém pediu pra baixar.")});
        if (sh.congested)
            dg.setTip("Sua subida não está dando conta. Tente: 30 q/s, 720p, ou fechar o que está usando a internet (download, outro vídeo, nuvem).", .{})
        else if (enc_lvl > 0 and enc_lvl < 3)
            dg.setTip("O encoder está no limite. Com o openh264 (sem placa), 30 q/s ou 720p aliviam; Configurações → Depuração diz por que não está na placa.", .{})
        else if (sh.slow_viewer)
            dg.setTip("Do seu lado está tudo bem: quem está atrasado é alguém assistindo. Peça pra essa pessoa abrir o diagnóstico da sua tela no app dela.", .{})
        else
            dg.setTip("Nada a fazer: tudo fluindo.", .{});
    }

    fn drawDiag(a: *App, size: c.ImVec2_c) void {
        const sid = a.diag_stream orelse return;
        var dg: Diag = .{};
        var found = false;
        if (proto.memberOf(sid) == 0) {
            const m = if (proto.kindOf(sid) == proto.kind_camera) a.camera else a.sharer;
            if (m) |sh| {
                sh.mutex.lock();
                defer sh.mutex.unlock();
                diagShare(sh, &dg);
                found = true;
            }
        } else for (a.views.items) |v| if (v.stream == sid) {
            a.diagView(v, &dg);
            found = true;
            break;
        };
        if (!found) {
            a.diag_stream = null; // a transmissão acabou
            return;
        }
        const w = S(480);
        c.igSetNextWindowPos(v2(size.x - w - S(24), S(76)), c.ImGuiCond_Appearing, v2(0, 0));
        c.igSetNextWindowSize(v2(w, 0), 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(18), S(16)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(10));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 1);
        c.igPushStyleColor_U32(c.ImGuiCol_WindowBg, col.bg_float);
        c.igPushStyleColor_U32(c.ImGuiCol_Border, withAlpha(col.blurple, 110));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(3);
        }
        const flags = c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoCollapse | c.ImGuiWindowFlags_AlwaysAutoResize | c.ImGuiWindowFlags_NoScrollbar;
        defer c.igEnd();
        if (!c.igBegin("##diagwin", null, flags)) return;
        const d = drawList();
        const inner = w - S(36);
        const o = c.igGetCursorScreenPos();
        const lvl_cols = [_]u32{ col.green, col.yellow, col.red, col.faint };
        const worst = dg.worst();

        // título, veredito e fechar
        drawTextF(d, font_regular, 17, v2(o.x, o.y + S(2)), col.blurple, ic.gauge);
        drawTextF(d, font_bold, 17, v2(o.x + S(28), o.y), col.header, dg.title);
        c.igSetCursorScreenPos(v2(o.x + inner - S(28), o.y - S(4)));
        if (iconButton("##diagclose", ic.xmark, S(28), col.muted, col.hover, tr("Fechar"))) {
            a.diag_stream = null;
            return;
        }
        const verdict = switch (worst) {
            0 => tr("Fluindo bem"),
            1 => tr("Engasgando um pouco"),
            else => tr("Engasgando"),
        };
        const vy = o.y + S(28);
        const vw = textSizeF(font_semibold, 12, verdict).x + S(22);
        rectFill(d, o.x, vy, o.x + vw, vy + S(22), withAlpha(lvl_cols[worst], 40), S(11));
        drawTextF(d, font_semibold, 12, v2(o.x + S(11), vy + S(3)), lvl_cols[worst], verdict);
        drawTextF(d, font_regular, 12, v2(o.x + vw + S(10), vy + S(3)), col.faint, tr("atualiza a cada 2 s"));
        var y = vy + S(36);

        // as etapas, na ordem em que o vídeo passa
        drawTextF(d, font_bold, 11, v2(o.x, y), col.muted, tr("O CAMINHO DO VÍDEO"));
        y += S(20);
        for (dg.rows[0..dg.n], 0..) |r, i| {
            const lc = lvl_cols[@min(r.level, 3)];
            // linha ligando as etapas
            if (i + 1 < dg.n) rectFill(d, o.x + S(5), y + S(14), o.x + S(7), y + S(56), withAlpha(col.text, 18), 0);
            c.ImDrawList_AddCircleFilled(d, v2(o.x + S(6), y + S(8)), S(5), lc, 0);
            drawTextF(d, font_semibold, 13.5, v2(o.x + S(22), y), col.text, r.title);
            const vs = textSizeF(font_semibold, 13.5, r.value);
            drawTextF(d, font_semibold, 13.5, v2(o.x + inner - vs.x, y), if (r.level == 0 or r.level == 3) col.header else lc, r.value);
            y += S(20);
            pushFont(font_regular, 12.5);
            const ns = c.igCalcTextSize(r.note.ptr, r.note.ptr + r.note.len, false, inner - S(22));
            popFont();
            drawTextWrapF(d, font_regular, 12.5, v2(o.x + S(22), y), col.muted, r.note, inner - S(22));
            y += ns.y + S(12);
        }

        // o que fazer
        pushFont(font_regular, 13);
        const ts = c.igCalcTextSize(dg.tip.ptr, dg.tip.ptr + dg.tip.len, false, inner - S(28));
        popFont();
        const box_h = ts.y + S(40);
        rectFill(d, o.x, y, o.x + inner, y + box_h, withAlpha(lvl_cols[worst], 22), S(8));
        rectFill(d, o.x, y, o.x + S(3), y + box_h, lvl_cols[worst], S(2));
        drawTextF(d, font_bold, 11, v2(o.x + S(14), y + S(10)), col.muted, tr("O QUE FAZER"));
        drawTextWrapF(d, font_regular, 13, v2(o.x + S(14), y + S(28)), col.text, dg.tip, inner - S(28));
        y += box_h + S(14);

        // copiar (pra mandar junto do relato)
        c.igSetCursorScreenPos(v2(o.x, y));
        if (secondaryButton(fmtZ("{s}  Copiar diagnóstico###diagcopy", .{ic.copy}), v2(S(190), S(32)))) {
            var cb: [2400]u8 = undefined;
            var cw: std.Io.Writer = .fixed(cb[0 .. cb.len - 1]);
            cw.print("{s} ({s})\n", .{ dg.title, verdict }) catch {};
            for (dg.rows[0..dg.n]) |r| cw.print("- {s}: {s}. {s}\n", .{ r.title, r.value, r.note }) catch {};
            cw.print("{s}\ntelinha {s}\n", .{ dg.tip, version_string }) catch {};
            const n = cw.buffered().len;
            cb[n] = 0;
            c.igSetClipboardText(@ptrCast(&cb));
            a.toast("Diagnóstico copiado.", .{}, false);
        }
        c.igSetCursorScreenPos(v2(o.x, y + S(32)));
        c.igDummy(v2(inner, 0));
    }

    /// Quem transmite: a rede pra subir, o encoder e quem assiste devagar.
    fn shareHealth(s: *const Sharer) Health {
        if (s.congested) return .{ .level = 2, .cause = tr("sua internet (subindo devagar)") };
        const fps: f32 = @floatFromInt(@max(s.target_fps.load(.monotonic), 1));
        if (s.encode_ms > 900 / fps) return .{ .level = 1, .cause = tr("seu PC (o encoder não dá conta)") };
        if (s.slow_viewer) return .{ .level = 1, .cause = tr("alguém assistindo com PC ou internet lenta") };
        return .{};
    }

    /// Zoom de uma transmissão (rodinha aproxima, arrastar move).
    const Zoom = struct {
        stream: u32 = 0,
        used: bool = false,
        z: f32 = 1, // 1 = inteira, até 8x
        cx: f32 = 0.5, // centro da vista, em coordenadas da imagem (0..1)
        cy: f32 = 0.5,
        follow: bool = false, // segue o cursor de quem transmite

        fn clamp(zm: *Zoom) void {
            zm.z = std.math.clamp(zm.z, 1, 8);
            const half = 0.5 / zm.z;
            zm.cx = std.math.clamp(zm.cx, half, 1 - half);
            zm.cy = std.math.clamp(zm.cy, half, 1 - half);
        }
    };

    /// Painel de bot: o cartão mais novo que ele marcou como painel
    /// (embed_mod.flag_panel) fica encaixado embaixo da transmissão dele
    /// quando ela está sozinha ou em destaque no palco. Os botões funcionam
    /// como os do chat. Retorna a altura que ocupou (0 = nenhum).
    fn drawStagePanel(a: *App, cl: *Client, tiles: []const Tile, x: f32, bottom: f32, w: f32) f32 {
        if (a.theater or tiles.len == 0) return 0;
        const big: ?usize = if (a.focused) |fo| (for (tiles, 0..) |t, i| {
            if (t.stream == fo) break i;
        } else null) else if (tiles.len == 1) 0 else null;
        const bi = big orelse return 0;
        const t = tiles[bi];
        if (t.view == null or proto.kindOf(t.stream) != proto.kind_screen) return 0;
        const member = proto.memberOf(t.stream);
        cl.mutex.lock();
        defer cl.mutex.unlock();
        var i = cl.chat.items.len;
        const line = while (i > 0) {
            i -= 1;
            const l = &cl.chat.items[i];
            if (l.from != member) continue;
            if (l.embed) |em| if (em.flags & embed_mod.flag_panel != 0) break l;
        } else return 0;
        const h = if (a.panel_h > 0) a.panel_h else S(130);
        const pw = @min(w, S(520));
        const top = bottom - h + S(10);
        c.igSetCursorScreenPos(v2(x + (w - pw) / 2, top));
        const d = drawList();
        c.ImDrawList_ChannelsSplit(d, 2);
        c.ImDrawList_ChannelsSetCurrent(d, 1);
        a.drawEmbed(cl, line, line.embed.?, pw, 0);
        c.ImDrawList_ChannelsMerge(d);
        a.panel_h = c.igGetCursorScreenPos().y - top + S(10);
        return h;
    }

    fn zoomFor(a: *App, stream: u32) *Zoom {
        for (&a.zooms) |*zm| if (zm.used and zm.stream == stream) return zm;
        // vaga: uma sem uso, ou uma que está sem zoom
        for (&a.zooms) |*zm| if (!zm.used or (zm.z <= 1.001 and !zm.follow)) {
            zm.* = .{ .stream = stream, .used = true };
            return zm;
        };
        a.zooms[0] = .{ .stream = stream, .used = true };
        return &a.zooms[0];
    }

    fn drawMain(a: *App, cl: *Client, size: c.ImVec2_c) void {
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, if (a.theater) col.black else col.bg_main);
        _ = c.igBeginChild_Str("main", size, 0, c.ImGuiWindowFlags_NoScrollbar | c.ImGuiWindowFlags_NoScrollWithMouse);
        defer {
            c.igEndChild();
            c.igPopStyleColor(1);
        }
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        if (!a.theater) {
            // palco: um degradê leve com o tom do clima da sala embaixo (tema
            // chapado: a cor do palco, e o clima só se estiver ligado)
            const low = if (fx.flat) col.bg_main else a.moodColor(cl);
            if (low == col.bg_main) rectFill(d, o.x, o.y, o.x + size.x, o.y + size.y, col.bg_main, 0) else c.ImDrawList_AddRectFilledMultiColor(d, o, v2(o.x + size.x, o.y + size.y), col.bg_main, col.bg_main, low, low);
            drawPattern(d, o.x, o.y, o.x + size.x, o.y + size.y);
        }
        // a barra de controles tem o espaço dela (nada fica por baixo), embaixo
        // ou de lado; recolhida, flutua e o vídeo ganha tudo
        const ds = a.dockSpace();
        defer if (!a.theater) a.drawDock(cl, o, size);

        // monta a lista de quadros
        var tiles: [33]Tile = undefined;
        var n: usize = 0;
        var stat_bufs: [33][128]u8 = undefined;
        var lat_bufs: [33][48]u8 = undefined;
        var name_bufs: [33][48]u8 = undefined;
        var cause_bufs: [33][80]u8 = undefined;
        a.updateNetLoss(cl);
        cl.mutex.lock();
        for (a.views.items) |v| {
            if (n >= tiles.len - 2) break; // os dois últimos são das minhas prévias (tela e câmera)
            // cópia: a thread de rede troca a lista de membros a qualquer hora
            var astate: AudioState = .ok;
            const name = for (cl.members.items) |*m| {
                if (m.id == v.member()) {
                    // tela: sem som ligado, ou com som que não chegou em 3 s (câmera não tem som)
                    if (v.kind() == proto.kind_screen) {
                        if (!m.audio) astate = .none else if (!v.audio_registered and sync.nowMs() -| v.born_ms > 3000) astate = .not_arrived;
                    }
                    break std.fmt.bufPrint(&name_bufs[n], "{s}{s}", .{ m.nameSlice()[0..@min(m.name_len, 32)], if (v.kind() == proto.kind_camera) tr(" (câmera)") else "" }) catch "?";
                }
            } else "?";
            const st = i18n.bufPrintZ(&stat_bufs[n], "{d}x{d} · {d:.0} fps · {d:.0} KB/s · {s}", .{ v.tex_w, v.tex_h, v.shownFps(), v.shownKbps(), latencyText(&lat_bufs[n], v) }) catch "";
            tiles[n] = .{
                .stream = v.stream,
                .tex = v.tex,
                .tw = v.tex_w,
                .th = v.tex_h,
                .name = name,
                .stats = st,
                .loading = v.tex == 0,
                .ring = if (v.audio_registered) &v.audio_ring else null,
                .audio = astate,
                .view = v,
                .clipbuf = v.clip,
                .ptr_stream = v.stream,
                .cur_x = v.cursor_x.load(.monotonic),
                .cur_y = v.cursor_y.load(.monotonic),
                .health = a.viewHealth(v, name, &cause_bufs[n]),
            };
            n += 1;
        }
        const my_id = cl.my_id;
        cl.mutex.unlock();
        if (a.sharer) |s| {
            s.mutex.lock();
            const st = i18n.bufPrintZ(&stat_bufs[n], "{d}x{d} · {d:.0} fps · {d} kbit/s{s} · {s} {d:.1} ms · {s}", .{ s.w, s.h, s.shownFps(), s.bitrate_kbps, if (s.congested) tr(" (rede lenta)") else if (s.slow_viewer) tr(" (espectador lento)") else "", s.encoder_name, s.encode_ms, s.backendSlice() }) catch "";
            tiles[n] = .{ .stream = proto.streamId(0, proto.kind_screen), .tex = s.preview_tex, .tw = s.preview_w, .th = s.preview_h, .name = tr("Você"), .stats = st, .loading = s.preview_tex == 0, .ptr_stream = proto.streamId(my_id, proto.kind_screen), .clipbuf = s.clip, .health = shareHealth(s) };
            s.mutex.unlock();
            n += 1;
        }
        if (a.camera) |s| {
            s.mutex.lock();
            const st = i18n.bufPrintZ(&stat_bufs[n], "câmera · {d}x{d} · {d:.0} fps · {d} kbit/s · {s} · {s}", .{ s.w, s.h, s.shownFps(), s.bitrate_kbps, s.encoder_name, s.backendSlice() }) catch "";
            tiles[n] = .{ .stream = proto.streamId(0, proto.kind_camera), .tex = s.preview_tex, .tw = s.preview_w, .th = s.preview_h, .name = tr("Você (câmera)"), .stats = st, .loading = s.preview_tex == 0, .ptr_stream = proto.streamId(my_id, proto.kind_camera), .clipbuf = s.clip };
            s.mutex.unlock();
            n += 1;
        }

        // a barra do palco (o que está passando e os botões de assistir), em cima
        const top_h: f32 = if (n > 0 and !a.theater) S(46) else 0;
        if (top_h > 0) a.drawStageBar(cl, tiles[0..n], o.x + ds.left + S(12), o.y + S(8), size.x - ds.left - ds.right - S(24));
        // margem do palco: fina quando a barra está recolhida (tela pro vídeo)
        const margin = S(if (a.theater) 0 else if (a.cfg.dock_mini) 8 else 16);
        const area_x = o.x + margin + ds.left;
        const area_y = o.y + top_h + margin;
        const area_w = size.x - margin * 2 - ds.left - ds.right;
        var area_h = size.y - top_h - margin * 2 - ds.bottom;
        area_h -= a.drawStagePanel(cl, tiles[0..n], area_x, area_y + area_h, area_w);

        if (n == 0) {
            a.drawEmpty(cl, v2(o.x + ds.left, o.y + top_h), v2(size.x - ds.left - ds.right, size.y - top_h - ds.bottom));
            return;
        }

        // destaque: um grande + tira de miniaturas
        if (a.focused) |fo| {
            const fi = for (tiles[0..n], 0..) |t, i| {
                if (t.stream == fo) break i;
            } else null;
            if (fi) |idx| {
                const others = n > 1 and !a.theater;
                const hidden = others and a.cfg.hide_strip;
                // escondidas: sobra uma faixa fina com "mostrar"
                const strip_h = if (!others) 0 else if (hidden) S(26) else S(130);
                const gap = if (strip_h > 0) S(12) else 0;
                a.drawTile(&tiles[idx], area_x, area_y, area_w, area_h - strip_h - gap, true);
                if (hidden) {
                    const label = fmtZ("{s}  {d} {s}", .{ ic.chev_up, n - 1, if (n == 2) tr("outra tela") else tr("outras telas") });
                    const lw = textSizeF(font_semibold, 12, label).x + S(24);
                    const bx = area_x + (area_w - lw) / 2;
                    const by = area_y + area_h - strip_h;
                    c.igSetCursorScreenPos(v2(bx, by));
                    if (c.igInvisibleButton("##strip_show", v2(lw, strip_h), 0)) {
                        a.cfg.hide_strip = false;
                        config.save(&a.cfg);
                    }
                    const hov = c.igIsItemHovered(0);
                    if (hov) tooltipText(tr("Mostrar as outras telas embaixo"));
                    const dl = drawList();
                    rectFill(dl, bx, by, bx + lw, by + strip_h, withAlpha(col.text, if (hov) 26 else 12), S(13));
                    drawTextF(dl, font_semibold, 12, v2(bx + S(12), by + S(5)), if (hov) col.text else col.muted, label);
                } else if (strip_h > 0) {
                    // o botão de esconder fica à direita, fora das miniaturas
                    const bsz = S(28);
                    const room_w = area_w - bsz - S(12);
                    const tw = @min(S(230), (room_w - S(12) * @as(f32, @floatFromInt(n - 2))) / @as(f32, @floatFromInt(n - 1)));
                    var x = area_x + (room_w - (tw * @as(f32, @floatFromInt(n - 1)) + S(12) * @as(f32, @floatFromInt(n - 2)))) / 2;
                    for (tiles[0..n], 0..) |*t, i| {
                        if (i == idx) continue;
                        a.drawTile(t, x, area_y + area_h - strip_h, tw, strip_h, false);
                        x += tw + S(12);
                    }
                    c.igSetCursorScreenPos(v2(area_x + area_w - bsz, area_y + area_h - strip_h));
                    if (iconButton("##strip_hide", ic.chev_down, bsz, col.muted, withAlpha(col.text, 20), tr("Esconder as outras telas"))) {
                        a.cfg.hide_strip = true;
                        config.save(&a.cfg);
                    }
                }
                return;
            }
            a.focused = null;
        }

        // grade automática: testa todas as quantidades de colunas e fica com a
        // que deixa os vídeos (16:9) maiores na tela
        const gap = S(12);
        var cols: usize = 1;
        var best_area: f32 = 0;
        for (1..n + 1) |cc| {
            const rr = (n + cc - 1) / cc;
            const cw = (area_w - gap * @as(f32, @floatFromInt(cc - 1))) / @as(f32, @floatFromInt(cc));
            const ch = (area_h - gap * @as(f32, @floatFromInt(rr - 1))) / @as(f32, @floatFromInt(rr));
            if (cw <= 0 or ch <= 0) continue;
            const vw = @min(cw, ch * 16.0 / 9.0);
            const area = vw * (vw * 9.0 / 16.0);
            if (area > best_area + 1) {
                best_area = area;
                cols = cc;
            }
        }
        const rows = (n + cols - 1) / cols;
        const tw = (area_w - gap * @as(f32, @floatFromInt(cols - 1))) / @as(f32, @floatFromInt(cols));
        const th = (area_h - gap * @as(f32, @floatFromInt(rows - 1))) / @as(f32, @floatFromInt(rows));
        for (tiles[0..n], 0..) |*t, i| {
            const cx = i % cols;
            const cy = i / cols;
            // última linha centralizada
            const in_row = if (cy == rows - 1) n - cy * cols else cols;
            const row_off = (area_w - (tw * @as(f32, @floatFromInt(in_row)) + gap * @as(f32, @floatFromInt(in_row - 1)))) / 2;
            a.drawTile(t, area_x + row_off + @as(f32, @floatFromInt(cx)) * (tw + gap), area_y + @as(f32, @floatFromInt(cy)) * (th + gap), tw, th, false);
        }
    }

    /// A barra em cima do palco: o que está passando, grade ou destaque, e
    /// assistir todas / parar de assistir / cinema (com nome, à vista).
    fn drawStageBar(a: *App, cl: *Client, tiles: []const Tile, x: f32, y: f32, w: f32) void {
        const d = drawList();
        const h = S(34);
        cl.mutex.lock();
        var unwatched: usize = 0;
        for (cl.members.items) |*m| {
            if (m.id == cl.my_id or (!m.in_call and cl.calls_known) or !m.streaming) continue;
            if (a.findView(proto.streamId(m.id, proto.kind_screen)) == null) unwatched += 1;
        }
        cl.mutex.unlock();
        const n_views = a.views.items.len;
        // o que está passando
        const what = if (n_views == 0) tr("Você está ao vivo: essa é a sua tela") else if (n_views == 1) fmtZ("{s}  Assistindo {s}", .{ ic.eye, tiles[0].name }) else fmtZ("{s}  Assistindo {d} telas", .{ ic.eye, n_views });
        var wb: [96]u8 = undefined;
        const what_s = ellipsizeMiddle(font_semibold, 13, what, w * 0.38, &wb);
        drawTextF(d, font_semibold, 13, v2(x + S(4), y + (h - S(16)) / 2), col.muted, what_s);
        var lx = x + S(4) + textSizeF(font_semibold, 13, what_s).x + S(16);
        // grade ou destaque (com mais de uma tela)
        if (tiles.len > 1) {
            var mode: i32 = if (a.focused != null) 1 else 0;
            c.igSetCursorScreenPos(v2(lx, y - S(1)));
            if (segmented("##viewmode", &.{ "Grade", "Destaque" }, &mode, S(180))) {
                a.focused = if (mode == 1) tiles[0].stream else null;
            }
            lx += S(196);
        }
        // direita: cinema, parar de assistir, assistir todas
        var rx = x + w;
        c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(9) * col.round);
        defer c.igPopStyleVar(1);
        const cin = fmtZ("{s}  Cinema###theater", .{ic.tv});
        const cin_w = textSizeF(font_semibold, 15, visibleLabel(cin)).x + S(28);
        rx -= cin_w;
        c.igSetCursorScreenPos(v2(rx, y));
        if (secondaryButton(cin, v2(cin_w, h))) a.theater = true;
        if (c.igIsItemHovered(0)) tooltipText(tr("Só o vídeo, sem barras nem painéis (Esc volta)"));
        if (n_views > 0) {
            const stop = fmtZ("{s}  Parar de assistir###unwatchall", .{ic.eye_slash});
            const sw = textSizeF(font_semibold, 15, visibleLabel(stop)).x + S(28);
            if (rx - sw - S(8) > lx) {
                rx -= sw + S(8);
                c.igSetCursorScreenPos(v2(rx, y));
                if (secondaryButton(stop, v2(sw, h))) a.unwatchAll();
                if (c.igIsItemHovered(0)) tooltipText(tr("Para de assistir todas as telas"));
            }
        }
        if (unwatched > 0) {
            const all = fmtZ("{s}  Assistir {s} ({d})###watchall", .{ ic.eye, if (unwatched == 1) tr("a outra") else tr("todas"), unwatched });
            const aw = textSizeF(font_semibold, 15, visibleLabel(all)).x + S(28);
            if (rx - aw - S(8) > lx) {
                rx -= aw + S(8);
                c.igSetCursorScreenPos(v2(rx, y));
                if (primaryButton(all, v2(aw, h), col.blurple, col.blurple_hover, col.blurple_active)) a.watchAll(cl);
            }
        }
    }

    /// Perda de pacotes na minha conexão (UDP), medida a cada 2 s: 0 nenhuma,
    /// 1 alguma, 2 muita. Fica valendo até a próxima medida.
    fn updateNetLoss(a: *App, cl: *Client) void {
        const now = sync.nowMs();
        if (now < a.net_loss_at) return;
        a.net_loss_at = now + 2000;
        const l = cl.udp.load(.acquire) orelse {
            a.net_loss_level = 0;
            return;
        };
        const lost = l.ep.stats.lost_msgs + l.ep.stats.nacks_sent;
        const d = lost -| a.net_loss_prev;
        a.net_loss_prev = lost;
        a.net_loss_d = d;
        a.net_loss_level = if (d > 20) 2 else if (d > 3) 1 else 0;
    }

    fn latencyText(buf: *[48]u8, v: *const View) []const u8 {
        // sem quadro novo: diz há quanto tempo (tela parada de quem transmite,
        // ou a imagem parou de chegar); a contagem anda sozinha
        const idle = v.idleMs();
        if (idle > 3000) {
            return i18n.bufPrint(buf, "sem imagem nova há {d} s", .{idle / 1000}) catch "";
        }
        if (v.shownFps() < 0.5) return tr("tela parada");
        const dec = if (std.mem.eql(u8, v.decoder_name, "nenhum")) tr("nenhum") else v.decoder_name;
        return i18n.bufPrint(buf, "atraso {d:.0} ms · {s} ({s}) {d:.1} ms", .{ v.latency_ms, v.codec.name(), dec, v.decode_ms }) catch "";
    }

    fn drawTile(a: *App, t: *const Tile, cell_x: f32, cell_y: f32, cell_w: f32, cell_h: f32, big: bool) void {
        // minha prévia na tela: a captura continua gerando a miniatura
        // (minimizado não: ninguém vê, e a miniatura subindo pra placa sem a tela
        // ser trocada fazia o driver da AMD juntar centenas de MB)
        if (t.view == null and !a.iconified) {
            const sh = if (proto.kindOf(t.stream) == proto.kind_camera) a.camera else a.sharer;
            if (sh) |x| x.preview_wanted_ms.store(sync.nowMs(), .monotonic);
        }
        const d = drawList();
        const io = c.igGetIO_Nil();
        // o quadro tem o formato do vídeo (sem faixas pretas dentro da célula)
        const ar: f32 = if (t.tw > 0 and t.th > 0) @as(f32, @floatFromInt(t.tw)) / @as(f32, @floatFromInt(t.th)) else 16.0 / 9.0;
        var w = cell_w;
        var h = cell_h;
        if (!(a.theater and big)) {
            if (w / h > ar) w = h * ar else h = w / ar;
        }
        const x = cell_x + (cell_w - w) / 2;
        const y = cell_y + (cell_h - h) / 2;
        const round = if (a.theater and big) 0 else S(8) * col.round;
        c.igPushID_Int(@bitCast(t.stream));
        defer c.igPopID();
        if (a.n_tile_rects < a.tile_rects.len) {
            a.tile_rects[a.n_tile_rects] = .{ .stream = t.stream, .x0 = x, .y0 = y, .x1 = x + w, .y1 = y + h };
            a.n_tile_rects += 1;
        }
        c.igSetCursorScreenPos(v2(x, y));
        // os botões por cima (fechar, destacar, volume...) ganham o mouse do quadro
        c.igSetNextItemAllowOverlap();
        _ = c.igInvisibleButton("tile", v2(w, h), 0);
        const tile_active = c.igIsItemActive(); // apertou no quadro (arrastar = mover o zoom)
        // Mouse em cima do quadro, inclusive sobre um botão dele ou arrastando o
        // volume. Com o hover simples, o clique num botão por cima "tirava" o
        // mouse do quadro: os botões sumiam no meio do clique e nada funcionava.
        const over = c.igIsItemHovered(c.ImGuiHoveredFlags_AllowWhenOverlappedByItem | c.ImGuiHoveredFlags_AllowWhenBlockedByActiveItem);
        const on_tile = c.igIsItemHovered(0); // no quadro em si, não num botão dele
        const clicked = c.igIsItemClicked(0);
        const dbl = on_tile and c.igIsMouseDoubleClicked_Nil(0);
        // arrastando o volume pra fora do quadro: os controles continuam
        if (a.tile_controls) |o| {
            if (o == t.stream and !c.igIsMouseDown_Nil(0)) a.tile_controls = null;
        }
        const hovered = !a.controls_hidden and (over or (a.tile_controls != null and a.tile_controls.? == t.stream));
        // a moldura (fora do recorte do vídeo): sombra, brilho com o mouse em
        // cima e os cantos de visor
        if (!a.theater) {
            const hk = fx.smooth(fx.idMix(t.stream, 0x71e), if (hovered or big) 1 else 0, 12);
            fx.shadow(d, x, y, x + w, y + h, round, S(16), rgba(0x000000, 120));
            if (col.glow > 0.01) fx.glow(d, x, y, x + w, y + h, round, S(12), col.blurple, 0.30 * hk * col.glow);
            c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), mixCol(col.border, withAlpha(col.blurple, 150), hk), round, col.border_w, 0);
            viewfinder(d, x, y, x + w, y + h, mixCol(withAlpha(col.blurple, 120), withAlpha(col.accent2, 235), hk));
        }

        c.ImDrawList_PushClipRect(d, v2(x, y), v2(x + w, y + h), true);
        defer c.ImDrawList_PopClipRect(d);
        rectFill(d, x, y, x + w, y + h, col.black, round);

        // imagem (com zoom)
        var iw = w;
        var ih = w / ar;
        if (ih > h) {
            ih = h;
            iw = h * ar;
        }
        var ix = x + (w - iw) / 2;
        var iy = y + (h - ih) / 2;
        const zm = a.zoomFor(t.stream);
        if (zm.z <= 1.001) {
            // sem zoom: o retângulo em pixels inteiros da tela. Em coordenada
            // fracionária (o meio de um quadro de largura ímpar, escala 1,25)
            // cada pixel do vídeo caía entre dois e o texto borrava mesmo em 1:1
            const fbs = io.*.DisplayFramebufferScale;
            const px0 = @round(ix * fbs.x);
            const py0 = @round(iy * fbs.y);
            const pw = @round(iw * fbs.x);
            const ph = @round(ih * fbs.y);
            ix = px0 / fbs.x;
            iy = py0 / fbs.y;
            iw = pw / fbs.x;
            ih = ph / fbs.y;
        }
        // o tamanho em que esse vídeo aparece (com o zoom): a conversão de cor sai nele
        if (t.view) |vw| {
            const fbs = io.*.DisplayFramebufferScale;
            vw.disp_px_w = @max(vw.disp_px_w, @as(u32, @intFromFloat(iw * zm.z * fbs.x)));
            vw.disp_px_h = @max(vw.disp_px_h, @as(u32, @intFromFloat(ih * zm.z * fbs.y)));
        }
        if (zm.follow and zm.z > 1.001 and t.cur_x != proto.coord_none) {
            // segue a ponta do cursor de quem transmite, suave
            const tx = @as(f32, @floatFromInt(t.cur_x)) / 65534.0;
            const ty = @as(f32, @floatFromInt(t.cur_y)) / 65534.0;
            const dx = tx - zm.cx;
            const dy = ty - zm.cy;
            const half_now = 0.5 / zm.z;
            // só anda quando o cursor sai do miolo da vista (não fica balançando)
            if (@abs(dx) > half_now * 0.35 or @abs(dy) > half_now * 0.35) {
                zm.cx += dx * 0.18;
                zm.cy += dy * 0.18;
                wakeUi();
            }
        }
        const mouse = io.*.MousePos;
        const in_img = mouse.x >= ix and mouse.x < ix + iw and mouse.y >= iy and mouse.y < iy + ih;
        // rodinha: aproxima no ponto do mouse (o ponto embaixo dele fica parado)
        if (over and in_img and io.*.MouseWheel != 0 and t.tex != 0) {
            const half0 = 0.5 / zm.z;
            const mu = (mouse.x - ix) / iw;
            const mv = (mouse.y - iy) / ih;
            const u = zm.cx - half0 + mu * 2 * half0;
            const vv = zm.cy - half0 + mv * 2 * half0;
            zm.z = std.math.clamp(zm.z * std.math.pow(f32, 1.25, io.*.MouseWheel), 1, 8);
            const half1 = 0.5 / zm.z;
            zm.cx = u - (mu - 0.5) * 2 * half1;
            zm.cy = vv - (mv - 0.5) * 2 * half1;
            if (zm.z <= 1.001) zm.follow = false;
        }
        // arrastar com zoom: move a imagem (e para de seguir o cursor)
        const tool_on = (a.draw_tile != null and a.draw_tile.? == t.stream) or (a.crop_tile != null and a.crop_tile.? == t.stream);
        if (tile_active and zm.z > 1.001 and !tool_on and c.igIsMouseDragging(0, -1)) {
            const half0 = 0.5 / zm.z;
            zm.cx -= io.*.MouseDelta.x / iw * 2 * half0;
            zm.cy -= io.*.MouseDelta.y / ih * 2 * half0;
            zm.follow = false;
        }
        zm.clamp();
        const half = 0.5 / zm.z;
        const uv0 = v2(zm.cx - half, zm.cy - half);
        const uv1 = v2(zm.cx + half, zm.cy + half);
        if (t.tex != 0 and t.tw > 0 and t.th > 0) {
            c.ImDrawList_AddImageRounded(d, texRef(t.tex), v2(ix, iy), v2(ix + iw, iy + ih), uv0, uv1, col.white, round, 0);
        } else {
            const msg = tr("Carregando...");
            const ts = textSizeF(font_semibold, 14, msg);
            drawTextF(d, font_semibold, 14, v2(x + (w - ts.x) / 2, y + (h - ts.y) / 2), col.muted, msg);
        }
        if (zm.z > 1.001) {
            // minimapa: onde a vista está na imagem inteira
            const mw = S(72);
            const mh = mw / ar;
            const mx0 = x + S(10);
            const my0 = y + h - mh - S(46);
            rectFill(d, mx0, my0, mx0 + mw, my0 + mh, rgba(0x000000, 150), S(3));
            c.ImDrawList_AddRect(d, v2(mx0 + uv0.x * mw, my0 + uv0.y * mh), v2(mx0 + uv1.x * mw, my0 + uv1.y * mh), col.white, 0, S(1.5), 0);
        }

        // cursor de quem transmite, quando ele vem fora do vídeo (feat_cursor)
        if (t.view) |tv| if (tv.cursor_apart.load(.acquire)) drawRemoteCursor(tv, ix, iy, iw, ih, uv0, uv1);
        // ponteiros "olha aqui" de quem está assistindo junto
        a.drawPointers(t, ix, iy, iw, ih, uv0, uv1);
        // o meu, quando o modo ponteiro está ligado nesse quadro
        const pointing = a.pointer_tile != null and a.pointer_tile.? == t.stream;
        if (pointing) a.updatePointer(t, over and in_img and on_tile, ix, iy, iw, ih, uv0, uv1, mouse);
        // traços desenhados por cima (de todo mundo) e o meu, se estiver desenhando aqui
        a.drawStrokes(t, ix, iy, iw, ih, uv0, uv1);
        const drawing = a.draw_tile != null and a.draw_tile.? == t.stream;
        if (drawing) {
            // a paleta fica por cima: clicar nela não risca
            const pr = paletteRect(w, x, y, h);
            const on_palette = mouse.x >= pr[0] and mouse.x < pr[2] and mouse.y >= pr[1] and mouse.y < pr[3];
            a.updateDraw(t, over and in_img and on_tile and !on_palette, ix, iy, iw, ih, uv0, uv1, mouse);
            if (a.client) |dcl| if (a.draw_tile != null) a.drawPalette(dcl, t, pr, w);
        }
        // pediu "só um pedaço" no modal: a ferramenta de recorte abre sozinha na primeira imagem
        if (a.crop_on_start and t.view == null and proto.kindOf(t.stream) == proto.kind_screen and a.sharer != null and t.tex != 0) {
            a.crop_on_start = false;
            a.stopTools();
            a.crop_tile = t.stream;
            a.crop_seen_frame = a.frame_no;
            if (a.sharer) |sh| sh.preview_full.store(true, .release);
        }
        const cropping = a.crop_tile != null and a.crop_tile.? == t.stream;
        if (cropping) a.updateCrop(over and in_img and on_tile, ix, iy, iw, ih, uv0, uv1, mouse);
        const tool = pointing or drawing or cropping; // o clique é da ferramenta, não do quadro

        // etiqueta com o nome
        const small = h < S(160);
        const name_size: f32 = if (small) 12.5 else 14;
        const ns = textSizeF(font_semibold, name_size, t.name);
        const lx = x + S(10);
        const ly = y + h - ns.y - S(16);
        // saúde: bolinha no fim do nome; engasgando, o porquê do lado (se couber)
        const health_cols = [_]u32{ col.green, col.yellow, col.red };
        const hc = health_cols[@min(t.health.level, 2)];
        const cause_w = if (t.health.level > 0 and !small) textSizeF(font_regular, 12, t.health.cause).x + S(12) else 0;
        const audio_w: f32 = if (t.audio != .ok) S(22) else 0;
        const label_w = @min(ns.x + S(84) + cause_w + audio_w, w - S(20));
        glassChip(d, lx, ly, lx + label_w, ly + ns.y + S(8), false);
        const bw = liveBadge(d, v2(lx + S(6), ly + S(4) + (ns.y - S(14)) / 2));
        drawTextF(d, font_semibold, name_size, v2(lx + S(12) + bw, ly + S(4)), col.white, t.name);
        const dot = v2(lx + S(12) + bw + ns.x + S(9), ly + S(4) + ns.y / 2);
        c.ImDrawList_AddCircleFilled(d, dot, S(4), hc, 0);
        // bolinha e causa: clicar abre o diagnóstico detalhado (o quadro embaixo deixa: AllowOverlap)
        c.igSetCursorScreenPos(v2(dot.x - S(8), ly));
        if (c.igInvisibleButton("##diag", v2(S(16) + cause_w, ns.y + S(8)), 0)) a.openDiag(t.stream, t.name);
        if (c.igIsItemHovered(0)) {
            c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
            tooltipText(if (t.health.level == 0) tr("A transmissão está fluindo bem · clique pro diagnóstico") else fmtZ("Engasgando: {s} · clique pro diagnóstico", .{t.health.cause}));
        }
        if (cause_w > 0) {
            c.ImDrawList_PushClipRect(d, v2(lx, ly), v2(lx + label_w - S(4), ly + ns.y + S(8)), true);
            drawTextF(d, font_regular, 12, v2(dot.x + S(10), ly + S(4) + (ns.y - S(15)) / 2), hc, t.health.cause);
            c.ImDrawList_PopClipRect(d);
        }
        if (t.audio != .ok) {
            // sem som, ou som que não chegou (o porquê no mouse em cima)
            const ap = v2(dot.x + S(10) + cause_w, ly + S(4) + (ns.y - S(14)) / 2);
            drawTextF(d, font_regular, 12, ap, if (t.audio == .none) col.faint else col.yellow, ic.volume_off);
            if (c.igIsMouseHoveringRect(ap, v2(ap.x + S(16), ap.y + S(16)), true))
                tooltipText(if (t.audio == .none) tr("Sem som: quem transmite não ligou o som da tela") else tr("O som ainda não chegou (quem transmite ligou o som, mas nada veio)"));
            if (t.audio == .not_arrived) redrawIn(1.0);
        }
        if (zm.z > 1.001) {
            const zt = fmtZ("{d:.1}x", .{zm.z});
            drawTextF(d, font_semibold, 12, v2(lx + label_w + S(8), ly + S(5)), col.white, zt);
        }

        if (t.clipbuf) |cb| {
            const rs = cb.recState();
            if (rs.active) {
                const now_room: u64 = if (a.client) |cl| cl.serverNowUs() else 0;
                const secs = (if (rs.waiting or now_room == 0) rs.ms else cb.recMsAt(now_room)) / 1000;
                const rt = if (rs.waiting) fmtZ("REC (esperando quadro completo)", .{}) else fmtZ("REC {d:0>2}:{d:0>2}", .{ secs / 60, secs % 60 });
                const rts = textSizeF(font_bold, 11, rt);
                const rx0 = x + w - rts.x - S(28);
                const ry0 = y + h - S(70);
                glassChip(d, rx0, ry0, rx0 + rts.x + S(20), ry0 + rts.y + S(8), false);
                const phase = @mod(c.igGetTime(), 1.0);
                const blink = phase < 0.6;
                if (blink) c.ImDrawList_AddCircleFilled(d, v2(rx0 + S(8), ry0 + (rts.y + S(8)) / 2), S(4), col.red, 0);
                drawTextF(d, font_bold, 11, v2(rx0 + S(15), ry0 + S(4)), col.white, rt);
                // próxima troca do pisca (e o tempo da gravação andando)
                redrawIn(if (blink) 0.6 - phase else 1.0 - phase);
            }
        }
        if ((hovered or a.cfg.stats_always) and !small) {
            const ss = textSizeF(font_regular, 12, t.stats);
            glassChip(d, x + S(10), y + S(10), x + S(22) + ss.x, y + S(16) + ss.y, false);
            drawTextF(d, font_regular, 12, v2(x + S(16), y + S(13)), col.text, t.stats);
            // estatística à mostra de uma transmissão parada: a contagem
            // "sem imagem nova há N s" anda (só enquanto ela aparece)
            if (t.view) |tv| if (tv.idleMs() > 3000) redrawIn(1.0);
            // os números andam com o vídeo, mas o quadro só de vídeo não
            // refaz o texto: 2 vezes por segundo basta
            redrawIn(0.5);
        }
        if (hovered) {
            // botões no canto (da direita pra esquerda)
            const bs = S(32);
            var bx = x + w - bs - S(8);
            const by = y + S(8);
            const save = c.igGetCursorScreenPos();
            if (proto.memberOf(t.stream) != 0) {
                c.igSetCursorScreenPos(v2(bx, by));
                glassChip(d, bx, by, bx + bs, by + bs, false);
                if (iconButton("##close", ic.xmark, bs, col.white, withAlpha(col.red, 200), tr("Parar de assistir"))) {
                    a.unwatch(t.stream);
                    return;
                }
                bx -= bs + S(6);
            }
            c.igSetCursorScreenPos(v2(bx, by));
            glassChip(d, bx, by, bx + bs, by + bs, false);
            // tela cheia (o botão de cantos; F11 e duplo clique também)
            if (iconButton("##fullscreen", if (a.fullscreen) ic.compress else ic.expand, bs, col.white, withAlpha(col.blurple, 200), if (a.fullscreen) tr("Sair da tela cheia (Esc)") else tr("Tela cheia (F11 ou duplo clique)"))) {
                if (a.fullscreen) {
                    a.theater = false;
                    a.toggleFullscreen();
                } else {
                    a.focused = t.stream;
                    a.theater = true;
                    a.toggleFullscreen();
                }
            }
            bx -= bs + S(6);
            c.igSetCursorScreenPos(v2(bx, by));
            glassChip(d, bx, by, bx + bs, by + bs, false);
            const focused = a.focused != null and a.focused.? == t.stream;
            if (iconButton("##focus", if (focused) ic.unspotlight else ic.spotlight, bs, col.white, withAlpha(col.blurple, 200), if (focused) tr("Voltar pra grade") else tr("Destacar na sala"))) {
                a.focused = if (focused) null else t.stream;
            } else if (dbl and !tool) {
                a.focused = t.stream;
                a.theater = !a.theater;
                if (a.theater != a.fullscreen) a.toggleFullscreen();
            } else if (clicked and !big and !tool) {
                // (com o ponteiro ligado, o clique é o "olha aqui", não destacar)
                a.focused = t.stream;
            }
            bx -= bs + S(6);
            if (!small) {
                // ponteiro "olha aqui"
                c.igSetCursorScreenPos(v2(bx, by));
                glassChip(d, bx, by, bx + bs, by + bs, pointing);
                if (iconButton("##pointer", ic.hand_pointer, bs, col.white, withAlpha(col.blurple, 200), if (pointing) tr("Desligar o ponteiro") else tr("Ponteiro: quem assiste vê onde você aponta (clique chama atenção)"))) {
                    if (pointing) a.stopPointer() else {
                        a.stopTools();
                        a.pointer_tile = t.stream;
                    }
                }
                bx -= bs + S(6);
                // desenhar por cima (todo mundo vê; some sozinho)
                c.igSetCursorScreenPos(v2(bx, by));
                glassChip(d, bx, by, bx + bs, by + bs, drawing);
                const no_draw = if (a.client) |dcl| a.myNoDraw(dcl) else false;
                if (iconButton("##draw", ic.pen, bs, if (no_draw) col.faint else col.white, withAlpha(col.blurple, 200), if (no_draw) tr("O admin tirou o seu pincel") else if (drawing) tr("Parar de desenhar (botão direito apaga os seus traços)") else tr("Desenhar por cima: quem assiste e quem transmite veem; some sozinho em alguns segundos"))) {
                    if (no_draw) {
                        a.toast("O admin tirou o seu pincel.", .{}, true);
                    } else if (drawing) a.draw_tile = null else {
                        a.stopTools();
                        a.draw_tile = t.stream;
                    }
                }
                bx -= bs + S(6);
                // a minha tela: transmitir só um pedaço
                if (t.view == null and proto.kindOf(t.stream) == proto.kind_screen and a.sharer != null) {
                    const cropped = a.crop[0] > 0 or a.crop[1] > 0 or a.crop[2] < 1 or a.crop[3] < 1;
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, cropping or cropped);
                    if (iconButton("##crop", ic.crop, bs, col.white, withAlpha(col.blurple, 200), if (cropping) tr("Cancelar o recorte") else tr("Transmitir só um pedaço da tela"))) {
                        if (cropping) a.cancelCrop() else {
                            a.stopTools();
                            // a prévia (só aqui) mostra a tela inteira pra escolher; quem
                            // assiste continua vendo o recorte de antes até confirmar
                            a.crop_tile = t.stream;
                            a.crop_seen_frame = a.frame_no;
                            if (a.sharer) |sh| sh.preview_full.store(true, .release);
                        }
                    }
                    bx -= bs + S(6);
                }
                // janela flutuante (só transmissões de outras pessoas)
                if (t.view != null) {
                    const open = a.findPip(t.stream) != null;
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, open);
                    if (iconButton("##pip", ic.window_restore, bs, col.white, withAlpha(col.blurple, 200), if (open) tr("Fechar a janela flutuante") else tr("Abrir numa janela flutuante (por cima das outras)"))) a.togglePip(t.stream, t.name);
                    bx -= bs + S(6);
                }
                // print (PNG em resolução cheia)
                if (t.view) |vw| {
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, false);
                    if (iconButton("##print", ic.camera_photo, bs, col.white, withAlpha(col.blurple, 200), tr("Print (PNG, na resolução da transmissão)"))) a.savePrint(vw, t.name);
                    bx -= bs + S(6);
                }
                // clipe (últimos 30 s) e gravação
                if (t.clipbuf) |cb| {
                    const rs = cb.recState();
                    c.igSetCursorScreenPos(v2(bx, by));
                    rectFill(d, bx, by, bx + bs, by + bs, if (rs.active) col.red else col.overlay, S(6));
                    if (iconButton("##rec", ic.record, bs, col.white, withAlpha(col.red, 200), if (rs.active) tr("Parar de gravar (salva o arquivo)") else tr("Gravar (MP4, com o som da transmissão, a partir de agora)"))) {
                        if (rs.active) a.stopRecording(cb, t.name) else a.startRecording(cb, t.name);
                    }
                    bx -= bs + S(6);
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, false);
                    if (iconButton("##clip", ic.scissors, bs, col.white, withAlpha(col.blurple, 200), fmtZ("Salvar clipe dos últimos {d} s", .{clip.keep_secs.load(.monotonic)}))) a.saveClip(cb, t.name);
                    bx -= bs + S(6);
                }
                // zoom: seguir o cursor de quem transmite / voltar pro tamanho normal
                if (t.view != null) {
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, zm.follow);
                    const can_follow = t.cur_x != proto.coord_none;
                    if (iconButton("##follow", ic.crosshairs, bs, if (can_follow) col.white else col.faint, withAlpha(col.blurple, 200), if (zm.follow) tr("Parar de seguir o cursor") else if (can_follow) tr("Zoom seguindo o cursor de quem transmite (rodinha: aproximar)") else tr("Seguir o cursor (quem transmite está sem cursor)"))) {
                        zm.follow = !zm.follow and can_follow;
                        if (zm.follow and zm.z < 2) zm.z = 2;
                    }
                    bx -= bs + S(6);
                }
                if (zm.z > 1.001) {
                    c.igSetCursorScreenPos(v2(bx, by));
                    glassChip(d, bx, by, bx + bs, by + bs, false);
                    if (iconButton("##zoomreset", ic.compress, bs, col.white, withAlpha(col.blurple, 200), tr("Voltar pro tamanho normal (sem zoom)"))) {
                        zm.* = .{ .stream = t.stream, .used = true };
                    }
                    bx -= bs + S(6);
                }
            }
            // volume dessa transmissão (canto de baixo)
            if (t.ring) |rg| {
                const vh = S(30);
                const vw = S(150);
                const vx = x + w - vw - S(10);
                const vy = y + h - vh - S(10);
                glassChip(d, vx, vy, vx + vw, vy + vh, false);
                c.igSetCursorScreenPos(v2(vx + S(2), vy));
                const rg_muted = rg.isMuted();
                if (iconButton("##mute", if (rg_muted) ic.volume_off else ic.volume, vh, if (rg_muted) col.red else col.white, rgba(0xFFFFFF, 30), if (rg_muted) tr("Ativar som") else tr("Silenciar"))) rg.setMuted(!rg_muted);
                c.igSameLine(0, S(4));
                c.igSetCursorScreenPos(v2(vx + vh + S(6), vy + S(7)));
                c.igSetNextItemWidth(vw - vh - S(14));
                c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, rgba(0xFFFFFF, 30));
                c.igPushStyleColor_U32(c.ImGuiCol_FrameBgHovered, rgba(0xFFFFFF, 45));
                c.igPushStyleColor_U32(c.ImGuiCol_FrameBgActive, rgba(0xFFFFFF, 45));
                c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(4), S(2)));
                var vol_pct: f32 = rg.getVolume() * 100;
                if (c.igSliderFloat("##vol", &vol_pct, 0, 200, "%.0f%%", c.ImGuiSliderFlags_AlwaysClamp)) rg.setVolume(vol_pct / 100);
                if (c.igIsItemActive()) a.tile_controls = t.stream;
                c.igPopStyleVar(1);
                c.igPopStyleColor(3);
            }
            c.igSetCursorScreenPos(save);
            c.igDummy(v2(0, 0));
            c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), rgba(0xFFFFFF, 40), round, S(1.5), 0);
        }
        // contorno verde: quem transmite está falando (voz), ou a transmissão
        // está tocando som (mais fraco)
        const talking = if (proto.memberOf(t.stream) == 0)
            (if (a.mic) |m| m.speaking.load(.monotonic) else false)
        else if (a.client) |cl| cl.speaking(proto.memberOf(t.stream)) else false;
        const ring_level = if (t.ring) |rg| rg.takeLevel() else 0; // decai um pouco a cada quadro
        if (talking) {
            c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), col.green, round, S(3), 0);
            redrawIn(0.2); // apaga quando parar
        } else if (t.ring) |rg| {
            if (!rg.isMuted() and ring_level > 0.02) {
                c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), withAlpha(col.green, 160), round, S(2), 0);
                redrawIn(0.35);
            }
        }
        if (pointing) c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), col.blurple, round, S(2), 0);
    }

    /// Ponto da imagem inteira (0..65534) → tela, considerando o zoom. null = fora da vista.
    fn mapPoint(px: u16, py: u16, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) ?c.ImVec2_c {
        const u = @as(f32, @floatFromInt(px)) / 65534.0;
        const vv = @as(f32, @floatFromInt(py)) / 65534.0;
        if (u < uv0.x or u > uv1.x or vv < uv0.y or vv > uv1.y) return null;
        return v2(ix + (u - uv0.x) / (uv1.x - uv0.x) * iw, iy + (vv - uv0.y) / (uv1.y - uv0.y) * ih);
    }

    /// Seta de cursor clássica (preta com borda branca), ponta em `at`; `k` = escala (1 ≈ 22 px).
    fn drawArrow(d: *c.ImDrawList, at: c.ImVec2_c, k: f32) void {
        arrowShape(d, at, k * 1.05, true, col.white);
    }

    /// Seta com o nome de quem aponta (cor do avatar dela).
    fn drawPointerAt(d: *c.ImDrawList, p: c.ImVec2_c, color: u32, name: []const u8, ping_age_s: f32) void {
        if (ping_age_s >= 0 and ping_age_s < 0.9) {
            // clique: anel que cresce e some
            const k = ping_age_s / 0.9;
            redrawIn(0.016); // o anel do "olha aqui" anima por 0,9 s
            c.ImDrawList_AddCircle(d, p, S(8) + S(34) * k, (color & 0x00FFFFFF) | (@as(u32, @intFromFloat((1 - k) * 230)) << 24), 0, S(3), 0);
        }
        const tip = p;
        const pts = [_]c.ImVec2_c{ tip, v2(tip.x + S(4), tip.y + S(17)), v2(tip.x + S(8.5), tip.y + S(11.5)), v2(tip.x + S(15), tip.y + S(11)) };
        // seta côncava: dois triângulos
        c.ImDrawList_AddTriangleFilled(d, pts[0], pts[1], pts[2], color);
        c.ImDrawList_AddTriangleFilled(d, pts[0], pts[2], pts[3], color);
        c.ImDrawList_AddPolyline(d, &pts, pts.len, col.white, S(1.5), c.ImDrawFlags_Closed);
        const ts = textSizeF(font_semibold, 12, name);
        const lx = tip.x + S(14);
        const ly = tip.y + S(16);
        rectFill(d, lx, ly, lx + ts.x + S(12), ly + ts.y + S(6), color, S(5));
        drawTextF(d, font_semibold, 12, v2(lx + S(6), ly + S(3)), col.white, name);
    }

    /// A seta do cursor de quem transmite (o vídeo vem sem ela), no tamanho
    /// em que um cursor apareceria nessa imagem (~22 px numa tela de 1080).
    fn drawRemoteCursor(v: *View, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) void {
        const x = v.cursor_x.load(.monotonic);
        const y = v.cursor_y.load(.monotonic);
        if (x == proto.coord_none or y == proto.coord_none) return;
        const at = mapPoint(x, y, ix, iy, iw, ih, uv0, uv1) orelse return;
        const full_h = ih / @max(0.01, uv1.y - uv0.y); // a imagem inteira, com zoom
        drawArrow(drawList(), at, std.math.clamp(full_h / 1080.0, 0.45, 2.5));
    }

    fn drawPointers(a: *App, t: *const Tile, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) void {
        const cl = a.client orelse return;
        const now = sync.nowUs();
        var buf: [16]client_mod.Pointer = undefined;
        var names: [16][32]u8 = undefined;
        var name_lens: [16]usize = undefined;
        var n: usize = 0;
        cl.mutex.lock();
        for (cl.pointers.items) |p| {
            if (p.stream != t.ptr_stream or n == buf.len) continue;
            if (p.flags & proto.pointer_visible == 0 or now - p.at_us > 4_000_000) continue;
            buf[n] = p;
            name_lens[n] = 0;
            for (cl.members.items) |*m| if (m.id == p.from) {
                name_lens[n] = @min(m.name_len, 32);
                @memcpy(names[n][0..name_lens[n]], m.name[0..name_lens[n]]);
            };
            n += 1;
        }
        cl.mutex.unlock();
        const d = drawList();
        for (buf[0..n], 0..) |p, i| {
            const at = mapPoint(p.x, p.y, ix, iy, iw, ih, uv0, uv1) orelse continue;
            const ping_age: f32 = if (p.ping_us != 0) @as(f32, @floatFromInt(now - p.ping_us)) / 1e6 else -1;
            drawPointerAt(d, at, avatarColor(p.from), names[i][0..name_lens[i]], ping_age);
        }
        if (n > 0) redrawIn(0.25); // some sozinho depois de parado
    }

    /// Modo ponteiro ligado nesse quadro: manda a posição do mouse (até ~30x/s) e
    /// o clique; mostra o próprio ponteiro na hora (o servidor não devolve).
    fn updatePointer(a: *App, t: *const Tile, inside: bool, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c, mouse: c.ImVec2_c) void {
        const cl = a.client orelse return;
        const now = sync.nowUs();
        if (!inside) {
            if (a.pointer_shown) {
                cl.sendPointer(t.ptr_stream, proto.coord_none, proto.coord_none, 0);
                a.pointer_shown = false;
            }
            return;
        }
        const u = uv0.x + (mouse.x - ix) / iw * (uv1.x - uv0.x);
        const vv = uv0.y + (mouse.y - iy) / ih * (uv1.y - uv0.y);
        const px: u16 = @intFromFloat(std.math.clamp(u, 0, 1) * 65534);
        const py: u16 = @intFromFloat(std.math.clamp(vv, 0, 1) * 65534);
        const ping = c.igIsMouseClicked_Bool(0, false);
        const io = c.igGetIO_Nil();
        const moved = io.*.MouseDelta.x != 0 or io.*.MouseDelta.y != 0;
        if (ping or (moved and now - a.pointer_sent_us > 33_000) or now - a.pointer_sent_us > 1_000_000) {
            cl.sendPointer(t.ptr_stream, px, py, proto.pointer_visible | @as(u8, if (ping) proto.pointer_ping else 0));
            a.pointer_sent_us = now;
            a.pointer_stream_sent = t.ptr_stream;
            a.pointer_shown = true;
            if (ping) a.my_ping_us = now;
        }
        c.igSetMouseCursor(c.ImGuiMouseCursor_None);
        const ping_age: f32 = if (a.my_ping_us != 0) @as(f32, @floatFromInt(now - a.my_ping_us)) / 1e6 else -1;
        drawPointerAt(drawList(), mouse, col.blurple, tr("você"), ping_age);
    }

    // ------------------------------------------------------ clipes e gravação

    /// Escrita de um clipe numa thread (o arquivo pode ter dezenas de MB).
    /// Print de uma transmissão: converte o último quadro e grava o PNG numa thread.
    const PrintJob = struct {
        done: std.atomic.Value(bool) = .init(false),
        ok: bool = false,
        path: [512:0]u8 = undefined,
        pic: client_mod.Pic,

        fn run(j: *PrintJob) void {
            defer {
                std.heap.c_allocator.free(j.pic.data);
                j.done.store(true, .release);
                wakeUi();
            }
            const w: usize = j.pic.w;
            const h: usize = j.pic.h;
            const px = if (j.pic.layout == .rgba) j.pic.data else std.heap.c_allocator.alloc(u8, w * h * 4) catch return;
            defer if (j.pic.layout != .rgba) std.heap.c_allocator.free(px);
            const n = w * h;
            switch (j.pic.layout) {
                .rgba => {},
                .i420 => codec.toRgba(j.pic.data.ptr, j.pic.data.ptr + n, j.pic.data.ptr + n + n / 4, w, w / 2, w, h, px),
                .nv12, .nv12_dev => codec.nv12ToRgba(j.pic.data.ptr, j.pic.data.ptr + n, w, h, px),
            }
            // o PNG não usa o canal alfa: tudo opaco
            var i: usize = 3;
            while (i < px.len) : (i += 4) px[i] = 255;
            j.ok = c.img_write_png(&j.path, px.ptr, @intCast(w), @intCast(h)) == 0;
        }
    };

    fn savePrint(a: *App, v: *View, who: []const u8) void {
        if (a.print_job != null) return;
        const f = &v.front;
        if (f.w == 0) {
            a.toast("Ainda não chegou imagem dessa transmissão.", .{}, true);
            return;
        }
        const j = std.heap.c_allocator.create(PrintJob) catch return;
        const data = if (f.layout == .nv12_dev) blk: {
            // quadro na placa: traz os planos pra CPU (uma vez, só pro print)
            const db = f.dev orelse {
                std.heap.c_allocator.destroy(j);
                return;
            };
            const n = @as(usize, f.w) * f.h;
            const d = std.heap.c_allocator.alloc(u8, n + n / 2) catch {
                std.heap.c_allocator.destroy(j);
                return;
            };
            if (gl.cudagl_dev_to_host(gl.cudagl, db.ptr, @intCast(db.pitch), d.ptr, @intCast(f.w), @intCast(f.w), @intCast(f.h)) != 0 or
                gl.cudagl_dev_to_host(gl.cudagl, db.uv(), @intCast(db.pitch), d.ptr + n, @intCast(f.w), @intCast(f.w), @intCast(f.h / 2)) != 0)
            {
                std.heap.c_allocator.free(d);
                std.heap.c_allocator.destroy(j);
                a.toast("Não consegui ler o quadro da placa pro print.", .{}, true);
                return;
            }
            break :blk d;
        } else std.heap.c_allocator.dupe(u8, f.data) catch {
            std.heap.c_allocator.destroy(j);
            return;
        };
        j.* = .{ .pic = .{ .data = data, .layout = if (f.layout == .nv12_dev) .nv12 else f.layout, .w = f.w, .h = f.h } };
        _ = clip.newPathExt(&j.path, if (who.len > 0) who else tr("print"), tr("_print"), ".png") catch {
            std.heap.c_allocator.free(data);
            std.heap.c_allocator.destroy(j);
            a.toast("Não achei a pasta de vídeos pra salvar o print.", .{}, true);
            return;
        };
        sync.spawn(PrintJob.run, .{j}) catch {
            std.heap.c_allocator.free(data);
            std.heap.c_allocator.destroy(j);
            return;
        };
        a.print_job = j;
    }

    fn checkPrintJob(a: *App) void {
        const j = a.print_job orelse return;
        if (!j.done.load(.acquire)) return;
        const path = std.mem.sliceTo(&j.path, 0);
        if (j.ok) {
            a.rememberSaved(path);
            a.toast("Print salvo: {s}", .{baseName(path)}, false);
        } else a.toast("Não consegui salvar o print em {s}", .{path}, true);
        std.heap.c_allocator.destroy(j);
        a.print_job = null;
    }

    const ClipJob = struct {
        done: std.atomic.Value(bool) = .init(false),
        ok: bool = false,
        secs: f32 = 0,
        path: [512:0]u8 = undefined,
        snap: clip.Buffer.Snapshot,
        parts: usize = 1,

        fn run(j: *ClipJob) void {
            const n = std.mem.len(@as([*:0]const u8, &j.path));
            // um arquivo por tamanho (o tamanho mudou no meio: "_2", "_3"...)
            var ok = true;
            for (j.snap.runs[0..j.snap.n_runs], 1..) |r, part| {
                var buf: [530]u8 = undefined;
                const path = if (part == 1) j.path[0..n :0] else clip.partName(&buf, j.path[0..n], @intCast(part)) catch break;
                mp4.writeClip(path, r.w, r.h, j.snap.video[r.from..r.to], j.snap.audio) catch {
                    ok = false;
                };
            }
            j.ok = ok;
            j.parts = j.snap.n_runs;
            j.snap.deinit();
            j.done.store(true, .release);
            wakeUi();
        }
    };

    fn saveClip(a: *App, cb: *clip.Buffer, who: []const u8) void {
        const slot = for (&a.clip_jobs) |*sl| {
            if (sl.* == null) break sl;
        } else {
            a.toast("Calma: ainda salvando os clipes anteriores.", .{}, true);
            return;
        };
        const secs = cb.seconds();
        var snap = cb.snapshot() catch {
            a.toast("Ainda não tem nada pra clipar (espera uns segundos).", .{}, true);
            return;
        };
        const j = std.heap.c_allocator.create(ClipJob) catch {
            snap.deinit();
            return;
        };
        j.* = .{ .snap = snap, .secs = @min(secs, @as(f32, @floatFromInt(clip.keep_secs.load(.monotonic)))) };
        const path = clip.newPath(&j.path, if (who.len > 0) who else tr("clipe"), tr("_clipe")) catch {
            j.snap.deinit();
            std.heap.c_allocator.destroy(j);
            a.toast("Não achei a pasta de vídeos pra salvar o clipe.", .{}, true);
            return;
        };
        _ = path;
        sync.spawn(ClipJob.run, .{j}) catch {
            j.snap.deinit();
            std.heap.c_allocator.destroy(j);
            return;
        };
        slot.* = j;
        a.toast("Salvando o clipe...", .{}, false);
    }

    /// Clipes que terminaram de ser escritos (todo quadro).
    fn checkClipJobs(a: *App) void {
        for (&a.clip_jobs) |*sl| {
            const j = sl.* orelse continue;
            if (!j.done.load(.acquire)) continue;
            const path = std.mem.sliceTo(&j.path, 0);
            if (j.ok) {
                a.rememberSaved(path);
                if (j.parts > 1)
                    a.toast("Clipe salvo ({d:.0} s, em {d} partes: o tamanho mudou no meio): {s}", .{ j.secs, j.parts, baseName(path) }, false)
                else
                    a.toast("Clipe salvo ({d:.0} s): {s}", .{ j.secs, baseName(path) }, false);
            } else a.toast("Não consegui salvar o clipe em {s}", .{path}, true);
            std.heap.c_allocator.destroy(j);
            sl.* = null;
        }
    }

    fn startRecording(a: *App, cb: *clip.Buffer, who: []const u8) void {
        var buf: [512:0]u8 = undefined;
        const path = clip.newPath(&buf, if (who.len > 0) who else tr("gravacao"), tr("_gravacao")) catch {
            a.toast("Não achei a pasta de vídeos pra gravar.", .{}, true);
            return;
        };
        cb.startRecording(path);
        // a gravação começa no próximo quadro completo: pede um agora
        for (a.views.items) |v| if (v.clip == cb) if (a.client) |cl| cl.sendKeyreqReason(v.stream, proto.keyreq_record);
        for ([_]?*Sharer{ a.sharer, a.camera }) |maybe| if (maybe) |sh| if (sh.clip == cb) sh.client.keyreq[sh.kind].store(true, .release);
        const rs = cb.recState();
        if (rs.failed) a.toast("Não consegui criar o arquivo da gravação em {s}", .{path}, true) else a.toast("Gravando: {s}", .{baseName(path)}, false);
        a.rememberSaved(path);
    }

    fn stopRecording(a: *App, cb: *clip.Buffer, who: []const u8) void {
        _ = who;
        const ms = cb.stopRecording(if (a.client) |cl| cl.serverNowUs() else 0);
        if (ms == 0) {
            a.toast("Gravação cancelada (não chegou nenhum quadro completo).", .{}, true);
            return;
        }
        var pb: [528]u8 = undefined;
        a.rememberSaved(cb.recPath(&pb));
        const parts = cb.recParts();
        if (parts > 1)
            a.toast("Gravação salva ({d}:{d:0>2}) em {d} partes (a resolução mudou no meio): {s}", .{ ms / 60000, (ms / 1000) % 60, parts, baseName(a.last_saved[0..a.last_saved_len]) }, false)
        else
            a.toast("Gravação salva ({d}:{d:0>2}): {s}", .{ ms / 60000, (ms / 1000) % 60, baseName(a.last_saved[0..a.last_saved_len]) }, false);
    }

    fn rememberSaved(a: *App, path: []const u8) void {
        a.last_saved_len = @min(path.len, a.last_saved.len);
        @memcpy(a.last_saved[0..a.last_saved_len], path[0..a.last_saved_len]);
    }

    fn baseName(path: []const u8) []const u8 {
        const i = std.mem.findLastAny(u8, path, "/\\") orelse return path;
        return path[i + 1 ..];
    }

    // ------------------------------------------------------ janela flutuante

    fn findPip(a: *App, stream: u32) ?*pip.Pip {
        for (a.pips) |maybe| if (maybe) |p| if (p.stream == stream) return p;
        return null;
    }

    fn togglePip(a: *App, stream: u32, name: []const u8) void {
        for (&a.pips) |*sl| if (sl.*) |p| if (p.stream == stream) {
            p.close(a.window);
            sl.* = null;
            return;
        };
        const slot = for (&a.pips) |*sl| {
            if (sl.* == null) break sl;
        } else {
            a.toast("No máximo 4 janelas flutuantes.", .{}, true);
            return;
        };
        var title: [96]u8 = undefined;
        const t = std.fmt.bufPrintZ(&title, "telinha · {s}", .{name}) catch "telinha";
        slot.* = pip.Pip.open(a.window, stream, t, scale) catch {
            a.toast("Não consegui abrir a janela flutuante.", .{}, true);
            return;
        };
    }

    /// Desenha as janelas flutuantes (depois da principal, a cada volta do loop).
    pub fn drawPips(a: *App) void {
        for (&a.pips) |*sl| {
            const p = sl.* orelse continue;
            const v = a.findView(p.stream) orelse {
                // pararam de transmitir (ou paramos de assistir): fecha
                p.close(a.window);
                sl.* = null;
                continue;
            };
            var name_buf: [64]u8 = undefined;
            var name: []const u8 = "";
            if (a.client) |cl| {
                cl.mutex.lock();
                for (cl.members.items) |*m| if (m.id == v.member()) {
                    name = std.fmt.bufPrint(&name_buf, "{s}{s}", .{ m.nameSlice()[0..@min(m.name_len, 40)], if (v.kind() == proto.kind_camera) tr(" (câmera)") else "" }) catch "";
                };
                cl.mutex.unlock();
            }
            // a janela flutuante também conta no tamanho da conversão de cor
            var pw: c_int = 0;
            var ph: c_int = 0;
            c.glfwGetFramebufferSize(p.win, &pw, &ph);
            v.disp_px_w = @max(v.disp_px_w, @as(u32, @intCast(@max(0, pw))));
            v.disp_px_h = @max(v.disp_px_h, @as(u32, @intCast(@max(0, ph))));
            switch (p.frame(a.window, v.tex, v.tex_w, v.tex_h, name, if (v.audio_registered) &v.audio_ring else null)) {
                .none => {},
                .close => {
                    p.close(a.window);
                    sl.* = null;
                },
                .back => {
                    p.close(a.window);
                    sl.* = null;
                    c.glfwFocusWindow(a.window);
                },
            }
        }
    }

    pub fn closePips(a: *App) void {
        for (&a.pips) |*sl| if (sl.*) |p| {
            p.close(a.window);
            sl.* = null;
        };
    }

    /// Abre a pasta dos clipes no gerenciador de arquivos.
    /// Fora da sala abre o aviso de versão nova; dentro, só um toast (o modal
    /// escurecia o vídeo de quem assiste) e o aviso abre ao voltar pro início.
    fn updateNotice(a: *App, what: enum { newer, installed, failed }, v: []const u8) void {
        if (a.screen != .room) {
            a.update_modal = true;
            return;
        }
        // na sala: o botão "Atualizar" aparece no alto (nada de janela por cima)
        fx.reset(fx.idOf("##update-attn"));
        switch (what) {
            .newer => a.toast("telinha {s} saiu: é só clicar em Atualizar, lá em cima.", .{v}, false),
            .installed => a.toast("Versão nova baixada: clique em Reiniciar, lá em cima (você volta pra esta sala).", .{}, false),
            .failed => a.toast("Não consegui instalar a versão nova: o botão lá em cima tenta de novo.", .{}, true),
        }
    }

    /// "Versão nova disponível" (checagem no GitHub), com ação direta de atualizar/reiniciar.
    fn drawUpdateBanner(a: *App, w: f32) void {
        const ust = update.getState();
        if (ust != .newer and ust != .downloading and ust != .installed and ust != .install_failed) return;
        var vb: [32]u8 = undefined;
        const v = update.latest(&vb);
        const can = update.canInstall();
        const d = drawList();
        const p = c.igGetCursorScreenPos();
        const h = S(42);
        const accent = if (ust == .install_failed) col.red else col.green;
        rectFill(d, p.x, p.y, p.x + w, p.y + h, withAlpha(accent, 38), S(9));
        if (ust == .downloading) {
            const pct = std.math.clamp(update.progress(), 0, 1);
            if (pct > 0.01) rectFill(d, p.x, p.y, p.x + w * pct, p.y + h, withAlpha(col.blurple, 70), S(9));
            redrawIn(0.25);
        }
        c.ImDrawList_AddRect(d, p, v2(p.x + w, p.y + h), withAlpha(accent, 110), S(9), S(1), 0);
        const pct_i: u32 = @intFromFloat(std.math.clamp(update.progress(), 0, 1) * 100);
        const msg = switch (ust) {
            .downloading => fmtZ("{s}  Baixando {s}... {d}%", .{ ic.download, v, pct_i }),
            .installed => fmtZ("{s}  telinha {s} pronto!", .{ ic.rotate, v }),
            .install_failed => fmtZ("{s}  Falha ao atualizar", .{ic.rotate}),
            else => fmtZ("{s}  telinha {s} saiu", .{ ic.download, v }),
        };
        drawTextF(d, font_semibold, 14, v2(p.x + S(12), p.y + S(12)), col.header, msg);
        const bh = h - S(12);
        const by = p.y + S(6);
        switch (ust) {
            .installed => {
                const bw = S(96);
                c.igSetCursorScreenPos(v2(p.x + w - bw - S(6), by));
                if (primaryButton(tr("Reiniciar##update"), v2(bw, bh), col.green, col.green_hover, col.green_active)) a.restartForUpdate();
            },
            .downloading => {
                const bw = S(58);
                c.igSetCursorScreenPos(v2(p.x + w - bw - S(6), by));
                if (secondaryButton(tr("Ver##update"), v2(bw, bh))) a.update_modal = true;
            },
            .install_failed => {
                const b1 = S(74);
                const b2 = S(48);
                c.igSetCursorScreenPos(v2(p.x + w - b1 - b2 - S(12), by));
                if (secondaryButton(tr("Ver##update"), v2(b2, bh))) a.update_modal = true;
                c.igSetCursorScreenPos(v2(p.x + w - b1 - S(6), by));
                if (primaryButton(tr("Tentar##update"), v2(b1, bh), col.red, col.red_hover, col.red_active)) update.installAsync();
            },
            else => {
                if (can) {
                    const b1 = S(88);
                    const b2 = S(48);
                    c.igSetCursorScreenPos(v2(p.x + w - b1 - b2 - S(12), by));
                    if (secondaryButton(tr("Ver##update"), v2(b2, bh))) a.update_modal = true;
                    c.igSetCursorScreenPos(v2(p.x + w - b1 - S(6), by));
                    if (primaryButton(tr("Atualizar##update"), v2(b1, bh), col.green, col.green_hover, col.green_active)) update.installAsync();
                } else {
                    const bw = S(78);
                    c.igSetCursorScreenPos(v2(p.x + w - bw - S(6), by));
                    if (primaryButton(tr("Ver##update"), v2(bw, bh), col.green, col.green_hover, col.green_active)) a.update_modal = true;
                }
            },
        }
        c.igSetCursorScreenPos(v2(p.x, p.y + h));
        c.igDummy(v2(w, S(12)));
    }

    /// O app está mais velho que a sala (`v`: a versão dela, se souber):
    /// procura a atualização na hora (mesmo com a checagem automática
    /// desligada) e avisa uma vez por sessão.
    fn noteOutdated(a: *App, v: []const u8) void {
        a.update_hint = true;
        update.checkAsync(build_options.repo, version_string, i18n.english());
        if (a.outdated_told) return;
        a.outdated_told = true;
        if (v.len > 0)
            a.toast("A sala está no telinha {s} e você no {s}: o botão Atualizar aparece lá em cima.", .{ v, version_string }, false)
        else
            a.toast("Seu telinha está desatualizado: o botão Atualizar aparece lá em cima.", .{}, false);
    }

    /// Reinicia na versão que acabou de ser baixada e volta pra mesma sala
    /// (entrando de novo, ou criando de novo quem hospeda).
    fn restartForUpdate(a: *App) void {
        debuglog.line("reiniciando na versão nova", .{});
        if (a.screen == .room) sync.setEnv("TELINHA_VOLTAR_SALA", if (a.server != null) "criar" else "entrar");
        config.save(&a.cfg);
        if (update.restart()) {
            // para transmissão/câmera na hora e acorda o loop pra este processo
            // morrer imediatamente (não ficar compartilhando em segundo plano)
            a.stopSharing();
            a.stopCamera();
            c.glfwSetWindowShouldClose(a.window, 1);
            wakeUi();
            return;
        }
        sync.setEnv("TELINHA_VOLTAR_SALA", "");
        if (update.getState() == .install_failed)
            a.toast("{s}", .{update.installError()}, true)
        else
            a.toast("Não consegui abrir a versão nova: feche e abra o telinha.", .{}, true);
    }

    /// Botão de atualizar (barra de cima da sala e da tela inicial). Só
    /// aparece com versão nova: um clique baixa (o botão enche com o progresso),
    /// outro reinicia já na sala. Botão direito: o que muda. Desenha terminando
    /// em `right`; devolve a largura (0 = não aparece). `draw` false só mede.
    fn updateButton(a: *App, right: f32, y: f32, h: f32, draw: bool) f32 {
        const st = update.getState();
        if (st != .newer and st != .downloading and st != .installed and st != .install_failed) return 0;
        var vb: [32]u8 = undefined;
        const v = update.latest(&vb);
        const can = update.canInstall();
        const pct: u32 = @intFromFloat(std.math.clamp(update.progress(), 0, 1) * 100);
        var lb: [96]u8 = undefined;
        const text: []const u8 = switch (st) {
            .downloading => i18n.bufPrint(&lb, "Baixando {d}%", .{pct}) catch "",
            .installed => tr("Reiniciar e atualizar"),
            .install_failed => tr("Tentar de novo"),
            else => if (can) i18n.bufPrint(&lb, "Atualizar · {s}", .{v}) catch "" else i18n.bufPrint(&lb, "Baixar o {s}", .{v}) catch "",
        };
        const glyph: []const u8 = switch (st) {
            .installed, .install_failed => ic.rotate,
            else => ic.download,
        };
        const gs = textSizeF(font_regular, 14, glyph);
        const ts = textSizeF(font_semibold, 13.5, text);
        const w = gs.x + ts.x + S(34);
        if (!draw) return w;
        const x = right - w;
        const d = drawList();
        c.igSetCursorScreenPos(v2(x, y));
        const clicked = c.igInvisibleButton("##update", v2(w, h), c.ImGuiButtonFlags_MouseButtonLeft | c.ImGuiButtonFlags_MouseButtonRight);
        const hov = c.igIsItemHovered(0);
        const right_click = hov and c.igIsMouseReleased_Nil(1);
        const k = fx.smooth(c.igGetItemID(), if (hov) 1 else 0, 14);
        // chegou agora: brilha forte e vai assentando (uma vez; nada de piscar sem parar)
        const attn = fx.enter(fx.idOf("##update-attn"), 1, 0, 1.6);
        const ready = st == .installed;
        const base = if (st == .install_failed) col.red else if (ready) col.green else col.blurple;
        const r = h / 2 * @max(col.round, 0.4);
        fx.glow(d, x, y, x + w, y + h, r, S(10) + S(10) * attn, base, (0.35 + 0.4 * k + 0.6 * attn) * @max(col.glow, 0.35));
        if (st == .downloading) {
            rectFill(d, x, y, x + w, y + h, withAlpha(base, 60), r);
            fx.gradRect(d, x, y, x + w * update.progress(), y + h, mixCol(base, col.accent2, 0.3), base, r, .horizontal);
            redrawIn(0.25);
        } else fx.gradRect(d, x, y, x + w, y + h, mixCol(base, if (base == col.blurple) col.accent2 else col.white, 0.3), mixCol(base, col.white, 0.08 * k), r, .diagonal);
        c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), withAlpha(col.white, @intFromFloat(30 + 40 * k)), r, S(1), 0);
        const fg = theme.textOn(base);
        drawTextF(d, font_regular, 14, v2(x + S(13), y + (h - gs.y) / 2), fg, glyph);
        drawTextF(d, font_semibold, 13.5, v2(x + S(21) + gs.x, y + (h - ts.y) / 2), fg, text);
        if (hov) tooltipText(fmtZ("telinha {s} saiu (você tem o {s}).\nClique pra {s}. Botão direito: o que muda.", .{ v, version_string, switch (st) {
            .installed => tr("reiniciar já na versão nova (você volta pra mesma sala)"),
            .downloading => tr("ver o progresso"),
            else => if (can) tr("baixar e instalar (confere a assinatura)") else tr("abrir a página de download"),
        } }));
        if (right_click) a.update_modal = true;
        if (clicked and !right_click) switch (st) {
            .newer, .install_failed => if (can) {
                debuglog.line("atualizando pra {s} (botão de cima)", .{v});
                update.installAsync();
            } else openReleases(),
            .installed => a.restartForUpdate(),
            else => a.update_modal = true,
        };
        return w;
    }

    fn openClipsFolder(a: *App) void {
        var buf: [512]u8 = undefined;
        const dir = clip.folder(&buf);
        if (dir.len == 0) return;
        if (!openPath(dir)) a.toast("Pasta dos clipes: {s}", .{dir}, false);
    }

    /// Desliga ponteiro, desenho e recorte (um de cada vez).
    fn stopTools(a: *App) void {
        a.stopPointer();
        a.draw_tile = null;
        a.draw_active = false;
        if (a.crop_tile != null) a.cancelCrop();
    }

    // -------------------------------------------- desenho por cima

    const stroke_life_us: u64 = 6_000_000; // o traço some 6 s depois do último ponto
    const stroke_widths = [4]f32{ 3, 1.8, 6, 16 }; // normal, fina, grossa, marca-texto

    /// Estilo do meu pincel nas flags do desenho (proto.draw_*_shift).
    fn drawStyle(a: *App) u8 {
        return (a.cfg.draw_color << proto.draw_color_shift) | (a.cfg.draw_size << proto.draw_size_shift);
    }

    /// Onde fica a paleta do pincel num quadro (embaixo, no meio).
    fn paletteRect(w: f32, x: f32, y: f32, h: f32) [4]f32 {
        const cols: f32 = if (w >= S(700)) 16 else 8;
        const rows: f32 = if (w >= S(700)) 1 else 2;
        const sw = S(26);
        const pw = cols * sw + S(12) + 4 * S(26) + S(12) + 2 * S(30) + S(16);
        const ph = rows * sw + S(12);
        const px = x + @max(S(8), (w - pw) / 2);
        const py = y + h - ph - S(52);
        return .{ px, py, px + @min(pw, w - S(16)), py + ph };
    }

    /// A paleta: cores (a primeira = a minha cor), espessuras, mostrar/esconder
    /// os desenhos dos outros e apagar os meus.
    fn drawPalette(a: *App, cl: *Client, t: *const Tile, r: [4]f32, w: f32) void {
        const d = drawList();
        rectFill(d, r[0], r[1], r[2], r[3], withAlpha(col.bg_dark, 225), S(12));
        c.ImDrawList_AddRect(d, v2(r[0], r[1]), v2(r[2], r[3]), withAlpha(col.text, 30), S(12) * col.round, S(1), 0);
        const cols: usize = if (w >= S(700)) 16 else 8;
        const sw = S(26);
        const back = c.igGetCursorScreenPos();
        defer c.igSetCursorScreenPos(back);
        var x = r[0] + S(6);
        const y = r[1] + S(6);
        for (0..16) |i| {
            const cx = x + @as(f32, @floatFromInt(i % cols)) * sw;
            const cy = y + @as(f32, @floatFromInt(i / cols)) * sw;
            c.igSetCursorScreenPos(v2(cx, cy));
            if (c.igInvisibleButton(fmtZ("##dcol{d}", .{i}).ptr, v2(sw, sw), 0)) {
                a.cfg.draw_color = @intCast(i);
                config.save(&a.cfg);
            }
            const hov = c.igIsItemHovered(0);
            const ctr = v2(cx + sw / 2, cy + sw / 2);
            const colr = if (i == 0) avatarColor(cl.my_id) else rgbRuntime(proto.draw_colors[i]);
            if (a.cfg.draw_color == i) c.ImDrawList_AddCircle(d, ctr, S(10.5), col.white, 0, S(2), 0);
            c.ImDrawList_AddCircleFilled(d, ctr, if (hov) S(8.5) else S(7.5), colr, 0);
            c.ImDrawList_AddCircle(d, ctr, S(7.5), withAlpha(col.black, 90), 0, S(1), 0);
            if (i == 0) {
                const ts = textSizeF(font_bold, 9, "A");
                drawTextF(d, font_bold, 9, v2(ctr.x - ts.x / 2, ctr.y - ts.y / 2), col.white, "A");
                if (hov) tooltipText(tr("A minha cor (a do meu avatar)"));
            }
        }
        x += @as(f32, @floatFromInt(cols)) * sw + S(6);
        rectFill(d, x, r[1] + S(8), x + S(1), r[3] - S(8), withAlpha(col.text, 30), 0);
        x += S(6);
        const my_col = if (a.cfg.draw_color == 0) avatarColor(cl.my_id) else rgbRuntime(proto.draw_colors[a.cfg.draw_color]);
        const size_tips = [4][:0]const u8{ tr("Traço normal"), tr("Traço fino"), tr("Traço grosso"), tr("Marca-texto") };
        const ym = (r[1] + r[3]) / 2;
        for (0..4) |i| {
            const sx = x + @as(f32, @floatFromInt(i)) * S(26);
            c.igSetCursorScreenPos(v2(sx, ym - S(13)));
            if (c.igInvisibleButton(fmtZ("##dsize{d}", .{i}).ptr, v2(S(26), S(26)), 0)) {
                a.cfg.draw_size = @intCast(i);
                config.save(&a.cfg);
            }
            if (c.igIsItemHovered(0)) tooltipText(size_tips[i]);
            if (a.cfg.draw_size == i) rectFill(d, sx + S(2), ym - S(11), sx + S(24), ym + S(11), withAlpha(col.text, 30), S(6));
            const rad = @min(S(9), S(stroke_widths[i]) / 2 + S(1));
            c.ImDrawList_AddCircleFilled(d, v2(sx + S(13), ym), rad, if (i == 3) withAlpha(my_col, 110) else my_col, 0);
        }
        x += 4 * S(26) + S(6);
        rectFill(d, x, r[1] + S(8), x + S(1), r[3] - S(8), withAlpha(col.text, 30), 0);
        x += S(6);
        c.igSetCursorScreenPos(v2(x, ym - S(15)));
        if (iconButton("##dothers", if (a.cfg.show_drawings) ic.eye else ic.eye_slash, S(30), if (a.cfg.show_drawings) col.white else col.yellow, col.hover, if (a.cfg.show_drawings) tr("Esconder os desenhos dos outros (só pra você)") else tr("Mostrar os desenhos dos outros"))) {
            a.cfg.show_drawings = !a.cfg.show_drawings;
            config.save(&a.cfg);
        }
        x += S(32);
        c.igSetCursorScreenPos(v2(x, ym - S(15)));
        if (iconButton("##dclear", ic.eraser, S(30), col.white, col.hover, tr("Apagar os meus traços (ou botão direito)"))) {
            cl.addDraw(cl.my_id, t.ptr_stream, proto.draw_clear, &.{});
            cl.sendDraw(t.ptr_stream, proto.draw_clear, &.{});
        }
    }

    fn strokePoint(p: [2]u16, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) c.ImVec2_c {
        const u = @as(f32, @floatFromInt(p[0])) / 65535.0;
        const v = @as(f32, @floatFromInt(p[1])) / 65535.0;
        return v2(ix + (u - uv0.x) / (uv1.x - uv0.x) * iw, iy + (v - uv0.y) / (uv1.y - uv0.y) * ih);
    }

    fn drawStrokes(a: *App, t: *const Tile, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) void {
        const cl = a.client orelse return;
        const d = drawList();
        const now = sync.nowUs();
        var next: f64 = std.math.inf(f64);
        var pts: [client_mod.Stroke.max_points]c.ImVec2_c = undefined;
        cl.mutex.lock();
        defer cl.mutex.unlock();
        for (cl.strokes.items) |*st| {
            if (st.stream != t.ptr_stream or st.n == 0) continue;
            const age = now -| st.last_us;
            if (age >= stroke_life_us) continue;
            const fade_from = stroke_life_us - 1_000_000;
            const alpha: u8 = if (age < fade_from) 230 else @intCast(230 * (stroke_life_us - age) / 1_000_000);
            // redesenha quando começar a sumir (e durante o sumiço)
            next = @min(next, if (age < fade_from) @as(f64, @floatFromInt(fade_from - age)) / 1e6 else 0.04);
            // desenhos dos outros escondidos (só do meu lado)
            if (!a.cfg.show_drawings and st.from != cl.my_id) continue;
            for (st.pts[0..st.n], 0..) |p, i| pts[i] = strokePoint(p, ix, iy, iw, ih, uv0, uv1);
            const ci = st.style >> proto.draw_color_shift;
            const size = (st.style >> proto.draw_size_shift) & 3;
            const base = if (ci == 0) avatarColor(st.from) else rgbRuntime(proto.draw_colors[ci]);
            // marca-texto: grosso e meio transparente
            const color = withAlpha(base, if (size == 3) alpha / 3 else alpha);
            const thick = S(stroke_widths[size]);
            a.strokes_drawn += 1;
            if (st.n == 1) {
                c.ImDrawList_AddCircleFilled(d, pts[0], thick * 0.8, color, 0);
            } else c.ImDrawList_AddPolyline(d, &pts, st.n, color, thick, 0);
        }
        if (next != std.math.inf(f64)) redrawIn(next);
    }

    fn updateDraw(a: *App, t: *const Tile, inside: bool, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c, mouse: c.ImVec2_c) void {
        const cl = a.client orelse return;
        const now = sync.nowUs();
        // o admin tirou o pincel: nada de desenhar
        if (a.myNoDraw(cl)) {
            a.draw_tile = null;
            a.draw_active = false;
            return;
        }
        // botão direito: apaga os meus traços nessa transmissão
        if (inside and c.igIsMouseClicked_Bool(1, false)) {
            cl.addDraw(cl.my_id, t.ptr_stream, proto.draw_clear, &.{});
            cl.sendDraw(t.ptr_stream, proto.draw_clear, &.{});
        }
        const down = c.igIsMouseDown_Nil(0);
        if (down and (a.draw_active or (inside and c.igIsMouseClicked_Bool(0, false)))) {
            if (!a.draw_active) {
                a.draw_active = true;
                a.draw_n = 0;
                a.draw_new = true;
            }
            const u = uv0.x + std.math.clamp((mouse.x - ix) / iw, 0, 1) * (uv1.x - uv0.x);
            const v = uv0.y + std.math.clamp((mouse.y - iy) / ih, 0, 1) * (uv1.y - uv0.y);
            const p = [2]u16{ @intFromFloat(std.math.clamp(u, 0, 1) * 65535), @intFromFloat(std.math.clamp(v, 0, 1) * 65535) };
            const moved = a.draw_n == 0 or @abs(@as(i32, p[0]) - @as(i32, a.draw_pts[a.draw_n - 1][0])) + @abs(@as(i32, p[1]) - @as(i32, a.draw_pts[a.draw_n - 1][1])) > 80;
            if (moved and a.draw_n < a.draw_pts.len) {
                a.draw_pts[a.draw_n] = p;
                a.draw_n += 1;
            }
        }
        // manda em pedacinhos (quem assiste vê o traço nascendo)
        if (a.draw_n > 0 and (a.draw_n == a.draw_pts.len or now - a.draw_sent_us > 33_000 or !down)) {
            const flags: u8 = (if (a.draw_new) proto.draw_new else 0) | a.drawStyle();
            cl.addDraw(cl.my_id, t.ptr_stream, flags, a.draw_pts[0..a.draw_n]);
            cl.sendDraw(t.ptr_stream, flags, a.draw_pts[0..a.draw_n]);
            // o próximo pedaço continua do último ponto (sem buraco no traço)
            a.draw_pts[0] = a.draw_pts[a.draw_n - 1];
            a.draw_n = if (down) 1 else 0;
            a.draw_new = false;
            a.draw_sent_us = now;
        }
        if (!down) a.draw_active = false;
    }

    // -------------------------------------------- recorte (um pedaço da tela)

    fn applyCrop(a: *App) void {
        if (a.sharer) |s| s.update(a.shareSettings());
    }

    fn cancelCrop(a: *App) void {
        a.crop_tile = null;
        a.crop_from = null;
        if (a.sharer) |sh| sh.preview_full.store(false, .release);
    }

    /// Escolheu: a transmissão passa a sair com esse recorte.
    fn finishCrop(a: *App, r: [4]f32) void {
        a.crop = r;
        a.cancelCrop();
        a.applyCrop();
    }

    fn updateCrop(a: *App, inside: bool, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c, mouse: c.ImVec2_c) void {
        const d = drawList();
        const norm = struct {
            fn f(m: c.ImVec2_c, x0: f32, y0: f32, w: f32, h: f32, a0: c.ImVec2_c, a1: c.ImVec2_c) [2]f32 {
                return .{
                    std.math.clamp(a0.x + std.math.clamp((m.x - x0) / w, 0, 1) * (a1.x - a0.x), 0, 1),
                    std.math.clamp(a0.y + std.math.clamp((m.y - y0) / h, 0, 1) * (a1.y - a0.y), 0, 1),
                };
            }
        }.f;
        rectFill(d, ix, iy, ix + iw, iy + ih, rgba(0x000000, 120), 0);
        const msg = tr("Arraste pra escolher o pedaço · botão direito: tela inteira · Esc: cancelar");
        const ms = textSizeF(font_semibold, 13, msg);
        rectFill(d, ix + (iw - ms.x) / 2 - S(10), iy + S(10), ix + (iw + ms.x) / 2 + S(10), iy + S(18) + ms.y, col.overlay, S(6));
        drawTextF(d, font_semibold, 13, v2(ix + (iw - ms.x) / 2, iy + S(14)), col.white, msg);
        a.crop_seen_frame = a.frame_no;
        if (c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) return a.cancelCrop();
        if (inside and c.igIsMouseClicked_Bool(1, false)) return a.finishCrop(.{ 0, 0, 1, 1 });
        if (inside and c.igIsMouseClicked_Bool(0, false)) a.crop_from = norm(mouse, ix, iy, iw, ih, uv0, uv1);
        const from = a.crop_from orelse return;
        const to = norm(mouse, ix, iy, iw, ih, uv0, uv1);
        const r = [4]f32{ @min(from[0], to[0]), @min(from[1], to[1]), @max(from[0], to[0]), @max(from[1], to[1]) };
        const p0 = strokePointF(r[0], r[1], ix, iy, iw, ih, uv0, uv1);
        const p1 = strokePointF(r[2], r[3], ix, iy, iw, ih, uv0, uv1);
        rectFill(d, p0.x, p0.y, p1.x, p1.y, withAlpha(col.blurple, 50), 0);
        c.ImDrawList_AddRect(d, p0, p1, col.blurple, 0, S(2), 0);
        if (!c.igIsMouseDown_Nil(0)) {
            a.crop_from = null;
            if (r[2] - r[0] >= 0.04 and r[3] - r[1] >= 0.04) a.finishCrop(r);
        }
    }

    fn strokePointF(u: f32, v: f32, ix: f32, iy: f32, iw: f32, ih: f32, uv0: c.ImVec2_c, uv1: c.ImVec2_c) c.ImVec2_c {
        return v2(ix + (u - uv0.x) / (uv1.x - uv0.x) * iw, iy + (v - uv0.y) / (uv1.y - uv0.y) * ih);
    }

    fn stopPointer(a: *App) void {
        if (a.pointer_tile) |_| {
            if (a.pointer_shown) if (a.client) |cl| {
                // esconde nos dois tipos de stream possíveis desse quadro: manda pro último usado
                cl.sendPointer(a.pointer_stream_sent, proto.coord_none, proto.coord_none, 0);
            };
        }
        a.pointer_tile = null;
        a.pointer_shown = false;
    }

    fn drawEmpty(a: *App, cl: *Client, o: c.ImVec2_c, size: c.ImVec2_c) void {
        cl.mutex.lock();
        var live: [16]Member = undefined;
        var n_live: usize = 0;
        const my_id = cl.my_id;
        for (cl.members.items) |m| {
            if (m.streaming and m.id != my_id and n_live < live.len) {
                live[n_live] = m;
                n_live += 1;
            }
        }
        // ao vivo em outra call (quem chega no canal errado via "ninguém transmitindo")
        var elsewhere: [8][proto.channel_name_max]u8 = undefined;
        var elsewhere_len: [8]usize = undefined;
        var n_elsewhere: usize = 0;
        if (cl.chans_supported and cl.calls_known) for (cl.chans[0..cl.n_chans]) |*ch| {
            if (ch.flags & proto.chan_live == 0 or n_elsewhere == elsewhere.len) continue;
            if (std.mem.eql(u8, ch.nameSlice(), cl.call_name[0..cl.call_name_len])) continue;
            elsewhere_len[n_elsewhere] = ch.name_len;
            @memcpy(elsewhere[n_elsewhere][0..ch.name_len], ch.nameSlice());
            n_elsewhere += 1;
        };
        cl.mutex.unlock();
        // pediu "ir pra lá e assistir": a primeira transmissão que aparecer começa sozinha
        if (a.watch_first_live and n_live > 0) {
            a.watch_first_live = false;
            a.watch(live[0].id);
        }
        // opção (desligada por padrão): uma pessoa só ao vivo e o palco vazio:
        // assiste sozinho, uma vez por transmissão (parar de assistir não reabre)
        if (a.cfg.auto_watch and n_live == 1 and a.single_watched != live[0].id) {
            a.single_watched = live[0].id;
            a.watch(live[0].id);
        }

        // tudo numa área que rola: janela baixa não esconde mais nada
        c.igSetCursorScreenPos(o);
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_ItemSpacing, v2(S(8), S(8)));
        _ = c.igBeginChild_Str("emptyscroll", size, 0, 0);
        defer {
            c.igEndChild();
            c.igPopStyleVar(1);
            c.igPopStyleColor(2);
        }
        const d = drawList();
        const wo = c.igGetCursorScreenPos(); // já descontada a rolagem
        // fora de call: o palco é só o convite pra entrar numa
        cl.mutex.lock();
        const out_of_call = cl.chans_supported and cl.calls_known and cl.call_name_len == 0;
        var tb: [proto.channel_name_max]u8 = undefined;
        const tl = cl.chan_name_len;
        @memcpy(tb[0..tl], cl.chan_name[0..tl]);
        cl.mutex.unlock();
        if (out_of_call) {
            const cx0 = wo.x + size.x / 2;
            var yy = wo.y + size.y * 0.3;
            const isz0 = S(76);
            c.ImDrawList_AddCircleFilled(d, v2(cx0, yy + isz0 / 2), isz0 / 2, col.bg_side, 0);
            const ps = textSizeF(font_regular, 30, ic.phone_slash);
            drawTextF(d, font_regular, 30, v2(cx0 - ps.x / 2, yy + (isz0 - ps.y) / 2), col.muted, ic.phone_slash);
            yy += isz0 + S(18);
            const t0 = tr("Você está fora da call");
            const t0s = textSizeF(font_bold, 20, t0);
            drawTextF(d, font_bold, 20, v2(cx0 - t0s.x / 2, yy), col.header, t0);
            yy += t0s.y + S(6);
            const sub0 = tr("Entre na call de um canal pra ouvir, falar e ver as transmissões. O chat continua aqui do lado.");
            const cw0 = @min(S(520), size.x - S(40));
            pushFont(font_regular, 14);
            const sub0s = c.igCalcTextSize(sub0.ptr, sub0.ptr + sub0.len, false, cw0);
            popFont();
            drawTextWrapF(d, font_regular, 14, v2(cx0 - @min(cw0, sub0s.x) / 2, yy), col.muted, sub0, cw0);
            yy += sub0s.y + S(22);
            const bw0 = S(260);
            c.igSetCursorScreenPos(v2(cx0 - bw0 / 2, yy));
            c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(12) * col.round);
            if (primaryButton(fmtZ("{s}   Entrar na call do #{s}###joincall", .{ ic.phone, tb[0..tl] }), v2(bw0, S(42)), col.green, col.green_hover, col.green_active)) a.askChannel(cl, tb[0..tl], .call);
            c.igPopStyleVar(1);
            c.igDummy(v2(1, S(20)));
            return;
        }
        const cw = @min(S(720), size.x - S(40));
        const cx = wo.x + size.x / 2;
        const short = size.y < S(560);
        // no meio quando cabe (altura do quadro anterior); senão do topo, rolando
        const top_pad: f32 = if (short) S(20) else S(28);
        // ao entrar na sala, o bloco sobe um pouco até o lugar
        const rise = fx.enter(fx.idOf("##empty-in"), 0, 1, 9);
        var y = @round(wo.y + (1 - rise) * S(16) + if (n_live == 0) @max(top_pad, (size.y - a.empty_h) / 2) else size.y * 0.22);
        const y_start = y;

        // o husky da telinha, com a moldura de visor
        const isz = if (short) S(56) else S(76);
        if (logo_tex == 0) gl.upload(&logo_tex, logo_rgba, 128, 128, gl.RGBA);
        c.ImDrawList_AddImageRounded(d, texRef(logo_tex), v2(cx - isz / 2, y), v2(cx + isz / 2, y + isz), v2(0, 0), v2(1, 1), col.white, S(14) * col.round, 0);
        viewfinder(d, cx - isz / 2, y, cx + isz / 2, y + isz, withAlpha(col.blurple, 200));
        y += isz + S(20);

        const title = if (n_live > 0) tr("Tem gente ao vivo!") else if (n_elsewhere > 0) tr("Ninguém ao vivo aqui (mas tem em outro canal)") else tr("Ninguém ao vivo ainda");
        const ts = textSizeF(font_bold, 20, title);
        drawTextF(d, font_bold, 20, v2(cx - ts.x / 2, y), col.header, title);
        y += ts.y + S(6);
        const sub = if (n_live > 0) tr("Escolhe quem assistir. Dá pra assistir várias telas ao mesmo tempo.") else tr("Quando alguém compartilhar a tela, ela aparece aqui com o botão Assistir. Enquanto isso:");
        const ss = textSizeF(font_regular, 14, sub);
        if (ss.x <= cw) {
            drawTextF(d, font_regular, 14, v2(cx - ss.x / 2, y), col.muted, sub);
            y += ss.y + S(20);
        } else {
            pushFont(font_regular, 14);
            const wrapped = c.igCalcTextSize(sub.ptr, sub.ptr + sub.len, false, cw);
            popFont();
            drawTextWrapF(d, font_regular, 14, v2(cx - cw / 2, y), col.muted, sub, cw);
            y += wrapped.y + S(20);
        }

        if (n_live > 0) {
            // uma pessoa só: um cartão grande no meio (o botão é o que importa)
            const one = n_live == 1;
            const card_w = if (one) S(320) else S(220);
            const card_h = if (one) S(190) else S(150);
            const gap = S(14);
            const per_row = @max(1, @min(n_live, @as(usize, @intFromFloat((size.x - S(40) + gap) / (card_w + gap)))));
            var bottom = y;
            for (live[0..n_live], 0..) |*m, i| {
                const row = i / per_row;
                const colx = i % per_row;
                const in_row = @min(per_row, n_live - row * per_row);
                const row_w = @as(f32, @floatFromInt(in_row)) * card_w + @as(f32, @floatFromInt(in_row - 1)) * gap;
                const x = cx - row_w / 2 + @as(f32, @floatFromInt(colx)) * (card_w + gap);
                const yy = y + @as(f32, @floatFromInt(row)) * (card_h + gap);
                c.igPushID_Int(@intCast(m.id));
                c.igSetCursorScreenPos(v2(x, yy));
                const clicked = c.igInvisibleButton("card", v2(card_w, card_h), 0);
                const hov = c.igIsItemHovered(0);
                rectFill(d, x, yy, x + card_w, yy + card_h, if (hov) col.selected else col.bg_side, S(12));
                c.ImDrawList_AddRect(d, v2(x, yy), v2(x + card_w, yy + card_h), withAlpha(col.blurple, if (hov) 220 else 90), S(12) * col.round, S(1), 0);
                _ = liveBadge(d, v2(x + S(10), yy + S(10)));
                drawAvatar(d, v2(x + card_w / 2, yy + S(42)), S(26), m.id, m.nameSlice(), true);
                const nts = textSizeF(font_semibold, 15, m.nameSlice());
                drawTextF(d, font_semibold, 15, v2(x + (card_w - nts.x) / 2, yy + S(76)), col.header, m.nameSlice());
                var nb: [64]u8 = undefined;
                const short_name = ellipsizeMiddle(font_semibold, 15, m.nameSlice(), card_w - S(90), &nb);
                const btn = if (one) fmtZ("{s}  Assistir {s}", .{ ic.eye, short_name }) else fmtZ("{s}  Assistir", .{ic.eye});
                const bfs: f32 = if (one) 15 else 13.5;
                const bh = if (one) S(38) else S(30);
                const bts = textSizeF(font_semibold, bfs, btn);
                const bx0 = x + S(16);
                const by0 = yy + card_h - bh - S(14);
                rectFill(d, bx0, by0, x + card_w - S(16), by0 + bh, if (hov) col.blurple_hover else col.blurple, S(8));
                drawTextF(d, font_semibold, bfs, v2(x + (card_w - bts.x) / 2, by0 + (bh - bts.y) / 2), col.white, btn);
                if (clicked) a.watch(m.id);
                c.igPopID();
                bottom = yy + card_h;
            }
            c.igSetCursorScreenPos(v2(wo.x, bottom));
            c.igDummy(v2(1, S(20)));
        } else {
            // gente ao vivo em outro canal: um botão leva pra call de lá e já assiste
            if (n_elsewhere > 0) {
                const ew = S(300);
                for (elsewhere[0..n_elsewhere], 0..) |*nm, i| {
                    const name = nm[0..elsewhere_len[i]];
                    c.igSetCursorScreenPos(v2(cx - ew / 2, y));
                    c.igPushStyleVar_Float(c.ImGuiStyleVar_FrameRounding, S(12) * col.round);
                    if (primaryButton(fmtZ("{s}   Tem gente ao vivo no #{s}: ir e assistir###elsewhere{d}", .{ ic.eye, name, i }), v2(ew, S(40)), col.red, col.red_hover, col.red_hover)) {
                        a.askChannel(cl, name, .both);
                        a.watch_first_live = true;
                    }
                    c.igPopStyleVar(1);
                    y += S(48);
                }
                y += S(10);
            }
            // duas portas grandes: mostrar a sua tela, ou chamar quem vai assistir
            const two = cw >= S(560);
            const card_w = if (two) (cw - S(16)) / 2 else @min(cw, S(400));
            const card_h = if (short) S(132) else S(148);
            const hosting = a.server != null;
            const doors = [2]struct { [:0]const u8, []const u8, u32, [:0]const u8, [:0]const u8, [:0]const u8 }{
                .{ "###shareempty", ic.desktop, col.blurple, tr("Compartilhar a minha tela"), tr("Mostre um jogo, um vídeo ou uma janela. Você escolhe o que antes de começar."), tr("Compartilhar tela") },
                .{ "###inviteempty", ic.user_plus, col.green, tr("Chamar a galera"), tr("Copie o convite e mande pra quem vai assistir. Quem tem o convite entra direto."), tr("Copiar o convite") },
            };
            for (doors, 0..) |door, i| {
                const fi: f32 = @floatFromInt(i);
                const dx = if (two) cx - cw / 2 + fi * (card_w + S(16)) else cx - card_w / 2;
                const dy = if (two) y else y + fi * (card_h + S(12));
                c.igSetCursorScreenPos(v2(dx, dy));
                const hit = c.igInvisibleButton(door[0].ptr, v2(card_w, card_h), 0);
                const hov = c.igIsItemHovered(0);
                const k = fx.smooth(c.igGetItemID(), if (hov) 1 else 0, 14);
                const r = S(16) * col.round;
                fx.shadow(d, dx, dy + S(3), dx + card_w, dy + card_h + S(3), r, S(14), rgba(0x000000, 90));
                if (col.glow > 0.01) fx.glow(d, dx, dy, dx + card_w, dy + card_h, r, S(14), door[2], (0.10 + 0.30 * k) * col.glow);
                fx.gradRect(d, dx, dy, dx + card_w, dy + card_h, mixCol(col.bg_side, door[2], 0.10 + 0.08 * k), col.bg_side, r, .diagonal);
                c.ImDrawList_AddRect(d, v2(dx, dy), v2(dx + card_w, dy + card_h), mixCol(withAlpha(door[2], 90), door[2], k), r, S(1.2), 0);
                c.ImDrawList_AddCircleFilled(d, v2(dx + S(40), dy + S(42)), S(22), withAlpha(door[2], 45), 0);
                const is = textSizeF(font_regular, 19, door[1]);
                drawTextF(d, font_regular, 19, v2(dx + S(40) - is.x / 2, dy + S(42) - is.y / 2), door[2], door[1]);
                drawTextF(d, font_semibold, 16, v2(dx + S(76), dy + S(22)), col.header, door[3]);
                drawTextWrapF(d, font_regular, 13, v2(dx + S(76), dy + S(46)), col.muted, door[4], card_w - S(96));
                // o "botão" de baixo (o cartão inteiro é o botão)
                const bl = fmtZ("{s}  {s}", .{ door[5], ic.arrow_right });
                const bls = textSizeF(font_semibold, 13.5, bl);
                const bxx = dx + S(76);
                const byy = dy + card_h - S(44);
                rectFill(d, bxx, byy, bxx + bls.x + S(26), byy + S(30), mixCol(door[2], col.white, 0.12 * k), S(9));
                drawTextF(d, font_semibold, 13.5, v2(bxx + S(13), byy + (S(30) - bls.y) / 2), theme.textOn(door[2]), bl);
                if (hit) {
                    if (i == 0) a.openShareModal() else {
                        a.copyInvite();
                        // quem hospeda: o cartão de chamar a galera de fora fica logo embaixo
                        if (hosting) a.scroll_to_tips = true;
                    }
                }
            }
            y += (if (two) card_h else card_h * 2 + S(12)) + S(26);
            // como funciona, em três passos (quem hospeda tem o cartão de
            // chamar a galera de fora embaixo, e o espaço é dele)
            const how = [3][:0]const u8{ tr("Alguém convida a galera"), tr("Alguém clica em Compartilhar tela"), tr("Os outros clicam em Assistir") };
            var hw: f32 = 0;
            for (how) |hs| hw += textSizeF(font_regular, 12.5, hs).x + S(30);
            hw += S(28) * 2;
            if (hw <= cw and !hosting) {
                var hx = cx - hw / 2;
                for (how, 0..) |hs, i| {
                    const num = fmtZ("{d}", .{i + 1});
                    c.ImDrawList_AddCircleFilled(d, v2(hx + S(10), y + S(10)), S(10), withAlpha(col.blurple, 60), 0);
                    const ns = textSizeF(font_bold, 11, num);
                    drawTextF(d, font_bold, 11, v2(hx + S(10) - ns.x / 2, y + S(10) - ns.y / 2), col.header, num);
                    drawTextF(d, font_regular, 12.5, v2(hx + S(26), y + S(2)), col.muted, hs);
                    hx += textSizeF(font_regular, 12.5, hs).x + S(30);
                    if (i < 2) {
                        drawTextF(d, font_regular, 10, v2(hx + S(4), y + S(4)), col.faint, ic.arrow_right);
                        hx += S(28);
                    }
                }
                y += S(20);
            }
            y += if (short) S(24) else S(36);
            if (a.server) |s| {
                c.igSetCursorScreenPos(v2(cx - cw / 2, y));
                if (a.scroll_to_tips) {
                    c.igSetScrollHereY(0.1);
                    a.scroll_to_tips = false;
                }
                a.drawHostTips(s, cw);
            }
            // a altura decide onde o bloco começa no próximo quadro: mudou, desenha de novo já
            const eh = c.igGetCursorScreenPos().y - y_start;
            if (@abs(eh - a.empty_h) > 0.5) redrawIn(0);
            a.empty_h = eh;
            c.igDummy(v2(1, S(20)));
        }
    }


    /// Um cartão com fundo atrás do conteúdo (o fundo é desenhado depois de
    /// medir, num canal de baixo). `h_min`: altura mínima (cartões lado a lado
    /// ficam do mesmo tamanho).
    const Card = struct {
        p0: c.ImVec2_c,
        w: f32,
        fn begin(d: *c.ImDrawList, w: f32) Card {
            const p0 = c.igGetCursorScreenPos();
            c.ImDrawList_ChannelsSplit(d, 2);
            c.ImDrawList_ChannelsSetCurrent(d, 1);
            c.igSetCursorScreenPos(v2(p0.x + S(18), p0.y + S(16)));
            c.igBeginGroup();
            return .{ .p0 = p0, .w = w };
        }
        /// Fecha o cartão; devolve a altura que ele precisou.
        fn end(card: Card, d: *c.ImDrawList, h_min: f32, accent: ?u32) f32 {
            c.igEndGroup();
            const mx = c.igGetItemRectMax();
            const h = @max(h_min, mx.y - card.p0.y + S(16));
            c.ImDrawList_ChannelsSetCurrent(d, 0);
            const p = card.p0;
            rectFill(d, p.x, p.y, p.x + card.w, p.y + h, col.bg_side, S(14));
            c.ImDrawList_AddRect(d, p, v2(p.x + card.w, p.y + h), if (accent) |ac| withAlpha(ac, 120) else withAlpha(col.text, 18), S(14) * col.round, S(1), 0);
            c.ImDrawList_ChannelsMerge(d);
            c.igSetCursorScreenPos(v2(p.x, p.y + h));
            c.igDummy(v2(card.w, 0));
            return h;
        }
    };

    /// Ícone redondo + título de um cartão.
    fn cardTitle(d: *c.ImDrawList, glyph: []const u8, tint: u32, title: []const u8) void {
        const p = c.igGetCursorScreenPos();
        const r = S(15);
        c.ImDrawList_AddCircleFilled(d, v2(p.x + r, p.y + r), r, withAlpha(tint, 40), 0);
        const gs = textSizeF(font_regular, 13, glyph);
        drawTextF(d, font_regular, 13, v2(p.x + r - gs.x / 2, p.y + r - gs.y / 2), tint, glyph);
        drawTextF(d, font_bold, 14.5, v2(p.x + r * 2 + S(10), p.y + r - S(9)), col.header, title);
        c.igDummy(v2(r * 2, r * 2 + S(4)));
    }

    fn wrapText(color: u32, size: f32, text: []const u8, w: f32) void {
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, size);
        textColored(color, text);
        popFont();
        c.igPopTextWrapPos();
    }

    /// Caixa com o endereço que está no ar (bolinha verde).
    fn addrBox(d: *c.ImDrawList, addr: []const u8, w: f32) void {
        const p = c.igGetCursorScreenPos();
        const h = S(34);
        rectFill(d, p.x, p.y, p.x + w, p.y + h, col.input, S(8));
        drawTextF(d, font_regular, 11, v2(p.x + S(12), p.y + (h - S(13)) / 2), col.green, ic.circle);
        c.ImDrawList_PushClipRect(d, p, v2(p.x + w - S(8), p.y + h), true);
        drawTextF(d, font_semibold, 14, v2(p.x + S(32), p.y + (h - S(18)) / 2), col.header, addr);
        c.ImDrawList_PopClipRect(d);
        c.igDummy(v2(w, h));
    }

    /// "Chamando a galera de fora": link público e porta no roteador (cartões
    /// lado a lado, ou um embaixo do outro em janela estreita) e o túnel
    /// próprio. Tudo em fluxo: a altura sai do conteúdo.
    fn drawHostTips(a: *App, s: *Server, w: f32) void {
        const d = drawList();
        const x0 = c.igGetCursorScreenPos().x;
        c.igBeginGroup();
        defer c.igEndGroup();
        pushFont(font_bold, 15);
        textColored(col.header, fmtZ("{s}  Chamando a galera de fora", .{ic.link}));
        popFont();
        wrapText(col.muted, 13, tr("Na mesma rede (ou VPN) o convite já funciona. Pra quem está longe, escolhe um caminho; o convite leva todos que estiverem abertos, e tudo vai cifrado."), w);
        c.igDummy(v2(0, S(4)));

        const st: ?tunnel_mod.Status = if (a.tunnel) |t| t.status() else null;
        const bh = S(38);
        if (a.upnp == null and st == null) {
            // o jeito fácil: um botão só (porta no roteador; se não der, o link
            // público sozinho). Escolher o caminho fica no "avançado"
            if (primaryButton(fmtZ("{s}  Chamar a galera de fora###callout", .{ic.user_plus}), v2(@min(w, S(360)), S(42)), col.blurple, col.blurple_hover, col.blurple_active)) {
                a.call_out = true;
                a.startUpnp();
            }
            wrapText(col.faint, 12, tr("Tenta abrir a porta no roteador (menos atraso); se o roteador ou a operadora não deixar, liga o link público sozinho."), w);
            c.igDummy(v2(0, S(2)));
            {
                const adv_t = fmtZ("{s}  Escolher o caminho", .{if (a.host_adv) ic.chev_up else ic.chev_down});
                const ts = textSizeF(font_semibold, 13, adv_t);
                const p = c.igGetCursorScreenPos();
                if (c.igInvisibleButton("##hostadv", v2(ts.x, ts.y + S(8)), 0)) a.host_adv = !a.host_adv;
                drawTextF(d, font_semibold, 13, v2(p.x, p.y + S(4)), if (c.igIsItemHovered(0)) col.text else col.muted, adv_t);
            }
        }
        if (a.upnp == null and st == null and a.host_adv) {
            const side = w >= S(560);
            const cwid = if (side) (w - S(12)) / 2 else w;
            const inner = cwid - S(36);
            const row_y = c.igGetCursorScreenPos().y;
            // link público
            var card = Card.begin(d, cwid);
            cardTitle(d, ic.globe, col.blurple, tr("Link público"));
            wrapText(col.muted, 13, fmtZ("Funciona em qualquer rede, pelo {s}. Um tiquinho mais de atraso.", .{config.getStr(&a.cfg.tunnel_host)}), inner);
            c.igDummy(v2(0, S(2)));
            const extra = @max(0, a.tips_card_h - a.tips_body_h[0]);
            if (side and extra > 0) c.igDummy(v2(0, extra));
            if (primaryButton(fmtZ("{s}  Criar link público###tunnelgo", .{ic.globe}), v2(inner, bh), col.blurple, col.blurple_hover, col.blurple_active)) a.startTunnel();
            const h1 = card.end(d, 0, null);
            a.tips_body_h[0] = h1 - extra;
            // porta no roteador
            if (side) c.igSetCursorScreenPos(v2(x0 + cwid + S(12), row_y)) else c.igDummy(v2(0, S(4)));
            card = Card.begin(d, cwid);
            cardTitle(d, ic.tower, col.green, tr("Porta no roteador"));
            wrapText(col.muted, 13, tr("Conexão direta (UPnP ou NAT-PMP): menos atraso. Nem todo roteador ou operadora deixa."), inner);
            c.igDummy(v2(0, S(2)));
            const extra2 = @max(0, a.tips_card_h - a.tips_body_h[1]);
            if (side and extra2 > 0) c.igDummy(v2(0, extra2));
            if (secondaryButton(fmtZ("{s}  Abrir porta no roteador###upnpgo", .{ic.link}), v2(inner, bh))) a.startUpnp();
            const h2 = card.end(d, 0, null);
            a.tips_body_h[1] = h2 - extra2;
            a.tips_card_h = @max(a.tips_body_h[0], a.tips_body_h[1]);
            if (side) {
                c.igSetCursorScreenPos(v2(x0, row_y + @max(h1, h2)));
                c.igDummy(v2(w, 0));
            }
        } else if (a.upnp != null or st != null) {
            const inner = w - S(36);
            if (a.upnp) |m| {
                const ust = m.status();
                const card = Card.begin(d, w);
                a.drawUpnpState(m, d, inner);
                _ = card.end(d, 0, if (ust.state == .ready) col.green else if (ust.state == .failed) col.red else null);
            } else {
                const tst = st.?;
                const card = Card.begin(d, w);
                switch (tst.state) {
                    .connecting => {
                        spinnerTitle(d, fmtZ("Abrindo o link público no {s}…", .{a.tunnel.?.hostSlice()}));
                        wrapText(col.muted, 13, tr("Leva só alguns segundos."), inner);
                        c.igDummy(v2(0, S(2)));
                        if (secondaryButton(tr("Cancelar##tunel"), v2(S(120), bh))) a.stopTunnel();
                    },
                    .ready => {
                        cardTitle(d, ic.globe, col.green, tr("Link público no ar"));
                        wrapText(col.muted, 13, tr("Manda o convite pra galera:"), inner);
                        var abuf: [300]u8 = undefined;
                        addrBox(d, a.tunnel.?.address(&abuf), inner);
                        const half = (inner - S(10)) / 2;
                        if (primaryButton(fmtZ("{s}  Copiar convite##tunel", .{ic.user_plus}), v2(half, bh), col.blurple, col.blurple_hover, col.blurple_active)) a.copyInvite();
                        c.igSameLine(0, S(10));
                        if (secondaryButton(fmtZ("{s}  Desligar###tunneloff", .{ic.power}), v2(half, bh))) a.stopTunnel();
                    },
                    .failed => {
                        cardTitle(d, ic.warn, col.red, tr("Não deu pra abrir o link público"));
                        var eb: [300]u8 = undefined;
                        wrapText(col.muted, 13, i18n.dynamic(tst.err, &eb), inner);
                        c.igDummy(v2(0, S(2)));
                        if (primaryButton(fmtZ("{s}  Tentar de novo###tunnelretry", .{ic.rotate}), v2(S(180), bh), col.blurple, col.blurple_hover, col.blurple_active)) {
                            a.stopTunnel();
                            a.startTunnel();
                        }
                        c.igSameLine(0, S(10));
                        if (secondaryButton(tr("Fechar##tunel"), v2(S(110), bh))) a.stopTunnel();
                    },
                }
                _ = card.end(d, 0, if (tst.state == .ready) col.green else if (tst.state == .failed) col.red else null);
            }
        }

        // alternativa: túnel próprio (ngrok, bore, ssh)
        c.igDummy(v2(0, S(6)));
        {
            const tun_t = fmtZ("{s}  Prefere seu próprio túnel? (ngrok, bore, ssh)", .{if (a.own_tunnel_open) ic.chev_up else ic.chev_down});
            const ts = textSizeF(font_semibold, 13, tun_t);
            const p = c.igGetCursorScreenPos();
            if (c.igInvisibleButton("##own", v2(ts.x, ts.y + S(8)), 0)) {
                a.own_tunnel_open = !a.own_tunnel_open;
                a.own_scroll = a.own_tunnel_open; // abriu: rola até o cartão aparecer inteiro
            }
            drawTextF(d, font_semibold, 13, v2(p.x, p.y + S(4)), if (c.igIsItemHovered(0)) col.text else col.muted, tun_t);
        }
        if (!a.own_tunnel_open) return;
        const card = Card.begin(d, w);
        const inner = w - S(36);
        const cmds = [_][:0]const u8{
            fmtCmd(0, "ngrok tcp {d}", s.port),
            fmtCmd(1, "bore local {d} --to bore.pub", s.port),
            fmtCmd(2, "ssh -p 443 -R0:localhost:{d} tcp@a.pinggy.io", s.port),
            fmtCmd(3, "ssh -R 0:localhost:{d} serveo.net", s.port),
        };
        for (cmds, 0..) |cmd, i| {
            const p = c.igGetCursorScreenPos();
            const rh = S(30);
            rectFill(d, p.x, p.y, p.x + inner, p.y + rh, col.input, S(8));
            drawTextF(d, font_regular, 13, v2(p.x + S(12), p.y + (rh - S(16)) / 2), col.text, cmd);
            c.igSetCursorScreenPos(v2(p.x + inner - rh, p.y));
            c.igPushID_Int(@intCast(i));
            if (iconButton("##cp", ic.copy, rh, col.muted, col.hover, tr("Copiar"))) c.igSetClipboardText(cmd.ptr);
            c.igPopID();
            c.igSetCursorScreenPos(v2(p.x, p.y + rh + S(6)));
        }
        c.igDummy(v2(0, S(2)));
        wrapText(col.muted, 13, tr("Cola aqui o endereço que o túnel mostrou e copia o convite:"), inner);
        const bw = S(150);
        _ = textField("##pub", "ex.: 0.tcp.sa.ngrok.io:12345", &a.cfg.public_addr, inner - bw - S(10), false);
        c.igSameLine(0, S(10));
        if (primaryButton(fmtZ("{s}  Copiar convite##proprio", .{ic.user_plus}), v2(bw, S(37)), col.blurple, col.blurple_hover, col.blurple_active)) {
            config.save(&a.cfg);
            a.stopTunnel(); // vale o endereço digitado
            a.copyInvite();
        }
        // os outros jeitos (VPN de jogo, abrir porta na mão, CGNAT...): o guia
        c.igDummy(v2(0, S(4)));
        if (c.igSmallButton(fmtZ("{s}  Mais jeitos de conectar (sem conta, VPN, porta na mão)###guia", .{ic.link}))) openGuide();
        _ = card.end(d, 0, null);
        if (a.own_scroll) {
            a.own_scroll = false;
            c.igSetScrollHereY(1.0);
        }
    }

    /// Título com uma bolinha girando (esperando o túnel/roteador).
    fn spinnerTitle(d: *c.ImDrawList, title: []const u8) void {
        const p = c.igGetCursorScreenPos();
        const r = S(15);
        const ctr = v2(p.x + r, p.y + r);
        c.ImDrawList_AddCircleFilled(d, ctr, r, withAlpha(col.blurple, 40), 0);
        const t: f32 = @floatCast(c.igGetTime());
        c.ImDrawList_PathArcTo(d, ctr, r * 0.55, t * 6, t * 6 + 4.2, 16);
        c.ImDrawList_PathStroke(d, col.blurple, S(2.2), 0);
        drawTextF(d, font_bold, 14.5, v2(p.x + r * 2 + S(10), p.y + r - S(9)), col.header, title);
        c.igDummy(v2(r * 2, r * 2 + S(4)));
        redrawIn(0.05);
    }

    var cmd_bufs: [4][80]u8 = undefined;
    fn fmtCmd(i: usize, comptime f: []const u8, port: u16) [:0]const u8 {
        return std.fmt.bufPrintZ(&cmd_bufs[i], f, .{port}) catch "";
    }

    // ------------------------------------------------------------------ chat

    /// Arquivos soltos na janela e o resultado das imagens sendo preparadas.
    fn checkChatImages(a: *App) void {
        if (n_drops > 0) {
            for (0..n_drops) |i| {
                const p = drop_paths[i][0..drop_lens[i]];
                if (a.screen != .room or a.client == null) {
                    a.toast("Entre numa sala pra mandar imagem ou arquivo no chat.", .{}, true);
                    break;
                }
                a.sendPath(a.client.?, p);
            }
            n_drops = 0;
        }
        // imagem pronta: a prévia pergunta antes de mandar (antes ia direto)
        if (chatsend.take()) |r| {
            if (a.img_ready) |old| chatsend.drop(old);
            if (a.screen != .room or a.client == null) {
                chatsend.drop(r);
            } else {
                a.img_ready = r;
                a.img_ready_frames = 0;
                gl.upload(&a.img_ready_tex, r.thumb, @intCast(r.tw), @intCast(r.th), gl.RGBA);
            }
        }
        // Ctrl+V com imagem copiada em qualquer lugar da sala (fora de um campo
        // de texto: o do chat trata o colar dele)
        if (a.screen == .room and a.img_ready == null) if (a.client) |cl| {
            const io = c.igGetIO_Nil();
            if (io.*.KeyCtrl and !io.*.WantTextInput and c.igIsKeyPressed_Bool(c.ImGuiKey_V, false)) {
                if (!chatsend.paste(cl)) a.toast("Nada pra colar: copie uma imagem (print) e aperte Ctrl+V.", .{}, false);
            }
        };
        const f = chatsend.failed.load(.acquire);
        if (f != a.img_failed_seen) {
            a.img_failed_seen = f;
            a.toast("Não mandei a imagem: {s}.", .{chatsend.failureText(@enumFromInt(chatsend.last_error.load(.acquire)))}, true);
        }
        a.img_sent_seen = chatsend.sent.load(.acquire);
    }

    /// Textura da imagem da mensagem (decodifica na primeira vez). null = não deu.
    /// A imagem da mensagem: pronta (tex != 0), decodificando (tex == 0) ou null (com defeito).
    fn chatImageTex(a: *App, line: *const client_mod.ChatLine) ?*ImgTex {
        var free_i: usize = 0;
        var oldest: u64 = std.math.maxInt(u64);
        for (&a.img_cache, 0..) |*e, i| {
            if (e.id == line.id and e.id != 0) {
                e.used = a.frame_no;
                if (e.job) |jb| if (jb.done.load(.acquire)) {
                    if (jb.px.len > 0) gl.upload(&e.tex, jb.px, jb.tw, jb.th, gl.RGBA) else e.failed = true;
                    jb.release();
                    e.job = null;
                };
                return if (e.failed) null else e;
            }
            if (e.used < oldest) {
                oldest = e.used;
                free_i = i;
            }
        }
        const e = &a.img_cache[free_i];
        gl.delete(&e.tex);
        if (e.job) |jb| jb.release(); // a thread termina e solta sozinha
        e.* = .{ .id = line.id, .used = a.frame_no, .w = line.img_w, .h = line.img_h };
        const data = line.img orelse {
            e.failed = true;
            return null;
        };
        const jb = std.heap.c_allocator.create(ImgJob) catch {
            e.failed = true;
            return null;
        };
        jb.* = .{ .data = std.heap.c_allocator.dupe(u8, data) catch {
            std.heap.c_allocator.destroy(jb);
            e.failed = true;
            return null;
        }, .w = line.img_w, .h = line.img_h };
        sync.spawn(ImgJob.run, .{jb}) catch {
            jb.refs.store(1, .monotonic);
            jb.release();
            e.failed = true;
            return null;
        };
        e.job = jb;
        return e;
    }

    /// Textura da imagem aberta em tela cheia (resolução inteira; uma só).
    fn viewerTex(a: *App, id: u32) bool {
        if (a.view_tex != 0 and a.view_tex_id == id) return true;
        gl.delete(&a.view_tex);
        const cl = a.client orelse return false;
        cl.mutex.lock();
        defer cl.mutex.unlock();
        for (cl.chat.items) |*line| {
            if (line.id != id) continue;
            const data = line.img orelse return false;
            const px = chatimg.decode(data, line.img_w, line.img_h) catch return false;
            defer std.heap.c_allocator.free(px);
            gl.upload(&a.view_tex, px, line.img_w, line.img_h, gl.RGBA);
            a.view_tex_id = id;
            return true;
        }
        return false;
    }

    fn clearChatImages(a: *App) void {
        for (&a.img_cache) |*e| {
            gl.delete(&e.tex);
            if (e.job) |jb| jb.release();
            e.* = .{};
        }
        a.img_view = null;
        gl.delete(&a.view_tex);
    }

    /// Reações embaixo da mensagem (as que alguém deu). Clique liga/desliga a sua.
    /// Reações embaixo da mensagem (pílulas): ícone + quantos. Clique liga/desliga a sua.
    fn drawReactionChips(a: *App, cl: *Client, line: *const client_mod.ChatLine, me: u32, left: f32, max_x: f32) void {
        _ = a;
        if (line.n_reacts == 0) return;
        const h = S(24);
        var x = left;
        var y = c.igGetCursorScreenPos().y + S(4);
        const d = drawList();
        for (0..proto.reactions) |e| {
            const rc = line.reactCount(@intCast(e), me);
            if (rc.n == 0) continue;
            // (o número num buffer só dele: o fmtZ é compartilhado e o id do
            // botão logo abaixo apagava o número, que saía como "#")
            var nb: [8]u8 = undefined;
            const label = std.fmt.bufPrintZ(&nb, "{d}", .{rc.n}) catch "?";
            const tw = textSizeF(font_semibold, 12.5, label).x;
            const w = S(36) + tw;
            if (x + w > max_x and x > left) {
                x = left;
                y += h + S(4);
            }
            var ib: [40]u8 = undefined;
            const id = std.fmt.bufPrintZ(&ib, "##chip{d}_{d}", .{ line.id, e }) catch "##chip";
            c.igSetCursorScreenPos(v2(x, y));
            const clicked = c.igInvisibleButton(id.ptr, v2(w, h), 0);
            const hov = c.igIsItemHovered(0);
            rectFill(d, x, y, x + w, y + h, if (rc.mine) withAlpha(col.blurple, 60) else if (hov) col.hover else withAlpha(col.text, 14), h / 2);
            c.ImDrawList_AddRect(d, v2(x, y), v2(x + w, y + h), if (rc.mine) col.blurple else withAlpha(col.text, 26), h / 2 * col.round, S(1), 0);
            drawTextF(d, font_regular, 12.5, v2(x + S(10), y + S(5)), reaction_colors[e], reaction_icons[e]);
            drawTextF(d, font_semibold, 12.5, v2(x + S(28), y + S(4)), col.text, label);
            if (hov) tooltipText(reactionName(e));
            if (clicked) cl.sendReact(line.id, @intCast(e), !rc.mine);
            x += w + S(6);
        }
        c.igSetCursorScreenPos(v2(left, y + h + S(2)));
        c.igDummy(v2(0, 0));
    }

    /// Imagem aberta em tela cheia (clique ou Esc fecha).
    fn drawImageViewer(a: *App, size: c.ImVec2_c) void {
        const id = a.img_view orelse return;
        const e = for (&a.img_cache) |*x| {
            if (x.id == id and x.tex != 0) break x;
        } else {
            a.img_view = null;
            return;
        };
        const d = beginOverlay("##imgview", size, rgba(0x000000, 225));
        defer c.igEnd();
        const ar = @as(f32, @floatFromInt(e.w)) / @as(f32, @floatFromInt(e.h));
        var w = @min(size.x * 0.92, @as(f32, @floatFromInt(e.w)) * 2);
        var h = w / ar;
        if (h > size.y * 0.88) {
            h = size.y * 0.88;
            w = h * ar;
        }
        const x = (size.x - w) / 2;
        const y = (size.y - h) / 2;
        // resolução inteira (se não der, a miniatura esticada)
        const tex = if (a.viewerTex(id)) a.view_tex else e.tex;
        c.ImDrawList_AddImage(d, .{ ._TexData = null, ._TexID = tex }, v2(x, y), v2(x + w, y + h), v2(0, 0), v2(1, 1), 0xFFFFFFFF);
        drawTextF(d, font_regular, 13, v2(x, y + h + S(8)), col.muted, fmtZ("{d} x {d} · clique ou Esc pra fechar", .{ e.w, e.h }));
        c.igSetCursorScreenPos(v2(0, 0));
        if (c.igInvisibleButton("##imgclose", size, 0) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            a.img_view = null;
            gl.delete(&a.view_tex); // 10 MB de textura que ninguém está vendo
        }
    }

    /// Sugestões de @menção pro fim do que está digitado ("@an" → "Ana").
    fn updateMentionSuggestions(a: *App, cl: *Client) void {
        a.n_mention_sugg = 0;
        const text = std.mem.sliceTo(&a.chat_input, 0);
        const at = std.mem.lastIndexOfScalar(u8, text, '@') orelse return;
        if (at > 0 and text[at - 1] != ' ') return;
        const typed = text[at + 1 ..];
        if (std.mem.indexOfScalar(u8, typed, ' ') != null) return;
        cl.mutex.lock();
        defer cl.mutex.unlock();
        for (cl.members.items) |*m| {
            if (m.id == cl.my_id or a.n_mention_sugg == a.mention_sugg.len) continue;
            const name = m.nameSlice();
            if (typed.len > name.len or !std.ascii.eqlIgnoreCase(name[0..typed.len], typed)) continue;
            const n = @min(name.len, 48);
            @memcpy(a.mention_sugg[a.n_mention_sugg][0..n], name[0..n]);
            a.mention_sugg_len[a.n_mention_sugg] = n;
            a.n_mention_sugg += 1;
        }
    }

    /// Imagem dentro da mensagem (clique abre em tela cheia).
    fn drawChatLineImage(a: *App, line: *const client_mod.ChatLine, max_w: f32) void {
        const e = a.chatImageTex(line) orelse {
            pushFont(font_regular, 13);
            textColored(col.faint, fmtZ("{s}  imagem com defeito", .{ic.image}));
            popFont();
            return;
        };
        const iw: f32 = @floatFromInt(e.w);
        const ih: f32 = @floatFromInt(e.h);
        const sc = @min(@min(1.0, max_w / iw), S(240) / ih);
        const w = @max(S(24), iw * sc);
        const h = @max(S(24), ih * sc);
        const p = c.igGetCursorScreenPos();
        c.igSetNextItemAllowOverlap(); // a barra de reações fica por cima
        if (c.igInvisibleButton(fmtZ("##img{d}", .{line.id}).ptr, v2(w, h), 0)) a.img_view = line.id;
        if (c.igIsItemHovered(0)) c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
        if (e.tex == 0) {
            // ainda decodificando: o espaço dela já fica reservado (nada pula quando chega)
            rectFill(drawList(), p.x, p.y, p.x + w, p.y + h, withAlpha(col.text, 18), S(6));
            return;
        }
        c.ImDrawList_AddImageRounded(drawList(), .{ ._TexData = null, ._TexID = e.tex }, p, v2(p.x + w, p.y + h), v2(0, 0), v2(1, 1), 0xFFFFFFFF, S(6) * col.round, 0);
    }

    /// O ícone de um botão de cartão.
    fn embedIcon(i: embed_mod.Icon) []const u8 {
        return switch (i) {
            .play => ic.play,
            .pause => ic.pause,
            .next => ic.forward_step,
            .previous => ic.backward_step,
            .stop => ic.stop,
            .shuffle => ic.shuffle,
            .repeat => ic.repeat,
            .volume_up => ic.volume,
            .volume_down => ic.volume_low,
            .list => ic.list,
            .heart => ic.heart,
            .music => ic.music,
            .radio => ic.radio,
            .search => ic.search,
            .plus => ic.plus,
            .check => ic.check,
            .close => ic.xmark,
            .link => ic.link,
            .join => ic.headphones,
            .trash => ic.trash,
            .star => ic.star,
            .dice => ic.dice,
            else => "",
        };
    }

    /// "3:07", "1:02:45".
    fn fmtDuration(ms: u32, buf: []u8) []const u8 {
        const s = ms / 1000;
        if (s >= 3600) return std.fmt.bufPrint(buf, "{d}:{d:0>2}:{d:0>2}", .{ s / 3600, (s / 60) % 60, s % 60 }) catch "";
        return std.fmt.bufPrint(buf, "{d}:{d:0>2}", .{ s / 60, s % 60 }) catch "";
    }

    /// Cartão de bot (embed): barra de cor, capa, título com link, descrição
    /// em markdown, campos, barra de progresso que anda sozinha e botões que
    /// mandam o clique pro bot. O texto da mensagem fica só pra app antigo.
    /// Desenha um cartão. `line` = a mensagem do chat dele (a imagem e o id dos
    /// botões); null = o painel do bot `panel_bot` (os botões vão pra ele).
    fn drawEmbed(a: *App, cl: *Client, line: ?*const client_mod.ChatLine, e: *const embed_mod.Embed, max_w: f32, panel_bot: u32) void {
        const d = drawList();
        const uid: u32 = if (line) |l| l.id else panel_bot ^ 0x5A00_0000;
        const p0 = c.igGetCursorScreenPos();
        const w = @max(S(220), @min(max_w, S(520)));
        const pad = S(14);
        const accent = if (e.color != 0) rgbRuntime(@intCast(e.color & 0xFFFFFF)) else col.blurple;
        const img_in_card = e.flags & (embed_mod.flag_thumb | embed_mod.flag_big_image) != 0;
        const tex: ?*ImgTex = if (line) |l| (if (l.img != null and img_in_card) a.chatImageTex(l) else null) else null;
        const thumb: f32 = if (e.hasThumb() and tex != null) S(88) else 0;
        const left = p0.x + S(4) + pad; // depois da barra de cor
        const right = p0.x + w - pad;
        const text_right = if (thumb > 0) right - thumb - S(12) else right;
        var y = p0.y + pad - S(2);
        var nb: [256]u8 = undefined;

        if (e.kicker.len > 0) {
            const k = ellipsizeMiddle(font_bold, 10.5, e.kicker, text_right - left, &nb);
            drawTextF(d, font_bold, 10.5, v2(left, y), accent, k);
            y += S(17);
        }
        if (e.title.len > 0) {
            const t = ellipsizeMiddle(font_semibold, 16, e.title, text_right - left, &nb);
            const ts = textSizeF(font_semibold, 16, t);
            var title_col = col.header;
            if (e.url.len > 0) {
                c.igSetCursorScreenPos(v2(left, y));
                c.igSetNextItemAllowOverlap();
                if (c.igInvisibleButton(fmtZ("##et{d}", .{uid}).ptr, v2(@max(1, ts.x), ts.y), 0)) _ = openPath(e.url);
                if (c.igIsItemHovered(0)) {
                    c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
                    title_col = accent;
                    c.ImDrawList_AddLine(d, v2(left, y + ts.y), v2(left + ts.x, y + ts.y), accent, S(1), 0);
                    var ub: [300]u8 = undefined;
                    tooltipText(std.fmt.bufPrintZ(&ub, "{s}", .{e.url[0..@min(e.url.len, 280)]}) catch "");
                }
            }
            drawTextF(d, font_semibold, 16, v2(left, y), title_col, t);
            y += ts.y + S(5);
        }
        if (e.description.len > 0) {
            noteEmoji(e.description);
            c.igSetCursorScreenPos(v2(left, y));
            a.drawRichText(e.description, text_right, uid ^ 0x7E1A_0000);
            y = c.igGetCursorScreenPos().y + S(2);
        }
        // capa no canto (a imagem da mensagem)
        const thumb_top = p0.y + pad;
        if (thumb > 0) if (tex) |t| {
            const iw: f32 = @floatFromInt(t.w);
            const ih: f32 = @floatFromInt(t.h);
            // corta pro quadrado (o centro da imagem)
            const side = @min(iw, ih);
            const uv_x = (iw - side) / 2 / iw;
            const uv_y = (ih - side) / 2 / ih;
            const tx = right - thumb;
            if (t.tex != 0) {
                c.ImDrawList_AddImageRounded(d, .{ ._TexData = null, ._TexID = t.tex }, v2(tx, thumb_top), v2(tx + thumb, thumb_top + thumb), v2(uv_x, uv_y), v2(1 - uv_x, 1 - uv_y), 0xFFFFFFFF, S(8) * col.round, 0);
                c.ImDrawList_AddRect(d, v2(tx, thumb_top), v2(tx + thumb, thumb_top + thumb), withAlpha(accent, 90), S(8) * col.round, S(1), 0);
            } else rectFill(d, tx, thumb_top, tx + thumb, thumb_top + thumb, withAlpha(col.text, 18), S(8));
            y = @max(y, thumb_top + thumb + S(4));
        };
        // campos: os "inline" lado a lado (até 3 por linha), os outros na largura toda
        if (e.n_fields > 0) {
            y += S(6);
            const cols: usize = if (right - left < S(300)) 2 else 3;
            const gap = S(14);
            const col_w = (right - left - gap * @as(f32, @floatFromInt(cols - 1))) / @as(f32, @floatFromInt(cols));
            const lh = textSizeF(font_regular, 13.5, "Ag").y;
            var ci: usize = 0;
            var row_bottom = y;
            for (e.fieldSlice()) |f| {
                if (!f.inline_ or ci == cols) {
                    if (ci > 0) {
                        y = row_bottom + S(8);
                        ci = 0;
                    }
                }
                const fw = if (f.inline_) col_w else right - left;
                const fxx = left + @as(f32, @floatFromInt(ci)) * (col_w + gap);
                drawTextF(d, font_bold, 10.5, v2(fxx, y), col.muted, ellipsizeMiddle(font_bold, 10.5, f.name, fw, &nb));
                noteEmoji(f.value);
                const vb = richInline(d, f.value, fxx, fxx + fw, y + S(16), 13.5, lh);
                row_bottom = @max(row_bottom, vb);
                if (f.inline_) ci += 1 else {
                    y = row_bottom + S(8);
                    ci = 0;
                }
            }
            if (ci > 0) y = row_bottom + S(8);
        }
        // imagem grande, embaixo
        if (!e.hasThumb() and e.flags & embed_mod.flag_big_image != 0) if (tex) |t| {
            y += S(6);
            const iw: f32 = @floatFromInt(t.w);
            const ih: f32 = @floatFromInt(t.h);
            const sc = @min((right - left) / iw, S(300) / ih);
            if (t.tex != 0) c.ImDrawList_AddImageRounded(d, .{ ._TexData = null, ._TexID = t.tex }, v2(left, y), v2(left + iw * sc, y + ih * sc), v2(0, 0), v2(1, 1), 0xFFFFFFFF, S(6) * col.round, 0);
            y += ih * sc + S(4);
        };
        // progresso: anda sozinho a partir de quando chegou (o bot só edita quando muda)
        if (e.hasProgress()) {
            y += S(8);
            const now = sync.nowMs();
            const pos = e.positionMs(now);
            var tb: [24]u8 = undefined;
            var tb2: [24]u8 = undefined;
            const t_left = fmtDuration(pos, &tb);
            const live = e.total_ms == 0;
            const t_right = if (live) tr("AO VIVO") else fmtDuration(e.total_ms, &tb2);
            const mono = monoFont();
            const lw = textSizeF(mono, 11.5, t_left).x;
            const rw = textSizeF(mono, 11.5, t_right).x;
            const by = y + S(7);
            const bx0 = left + lw + S(10);
            const bx1 = right - rw - S(10);
            drawTextF(d, mono, 11.5, v2(left, y), if (e.paused) col.faint else col.text, t_left);
            drawTextF(d, mono, 11.5, v2(right - rw, y), if (live) col.red else col.muted, t_right);
            rectFill(d, bx0, by - S(2), bx1, by + S(2), withAlpha(col.text, 34), S(2));
            const frac: f32 = if (live) 1 else @min(1, @as(f32, @floatFromInt(pos)) / @as(f32, @floatFromInt(@max(1, e.total_ms))));
            const fxb = bx0 + (bx1 - bx0) * frac;
            const fill = if (live) withAlpha(col.red, 160) else if (e.paused) withAlpha(accent, 130) else accent;
            rectFill(d, bx0, by - S(2), fxb, by + S(2), fill, S(2));
            if (!live) {
                c.ImDrawList_AddCircleFilled(d, v2(fxb, by), S(8), withAlpha(accent, 50), 0);
                c.ImDrawList_AddCircleFilled(d, v2(fxb, by), S(5), if (e.paused) col.muted else accent, 0);
            }
            y += S(20);
            // anda sozinha: só pede outro quadro enquanto o cartão aparece e está tocando
            if (!e.paused and !live and pos < e.total_ms) redrawIn(0.5);
        }
        // botões
        if (e.n_buttons > 0) {
            y += S(10);
            const bh = S(32);
            var bx = left;
            for (e.buttonSlice(), 0..) |btn, i| {
                const glyph = embedIcon(btn.icon);
                const gw = if (glyph.len > 0) textSizeF(font_regular, 13, glyph).x else 0;
                const lw = if (btn.label.len > 0) textSizeF(font_semibold, 13, btn.label).x else 0;
                const bw = @max(bh, gw + lw + (if (glyph.len > 0 and btn.label.len > 0) S(8) else 0) + S(26));
                if (bx + bw > right + S(1) and bx > left) {
                    bx = left;
                    y += bh + S(8);
                }
                c.igSetCursorScreenPos(v2(bx, y));
                c.igSetNextItemAllowOverlap();
                const clicked = c.igInvisibleButton(fmtZ("##eb{d}_{d}", .{ uid, i }).ptr, v2(bw, bh), 0);
                const hov = c.igIsItemHovered(0) and !btn.disabled;
                const held = c.igIsItemActive() and !btn.disabled;
                const base = switch (btn.style) {
                    .primary => accent,
                    .danger => col.red,
                    .success => col.green,
                    else => withAlpha(col.text, 26),
                };
                const neutral = btn.style != .primary and btn.style != .danger and btn.style != .success;
                const fillc = if (btn.disabled) withAlpha(base, 70) else if (held) withAlpha(base, if (neutral) 70 else 200) else if (hov) withAlpha(base, if (neutral) 48 else 235) else base;
                rectFill(d, bx, y, bx + bw, y + bh, fillc, bh / 2);
                if (hov and !neutral) c.ImDrawList_AddRect(d, v2(bx - S(1), y - S(1)), v2(bx + bw + S(1), y + bh + S(1)), withAlpha(base, 90), bh / 2, S(2), 0);
                const fg = if (btn.disabled) col.faint else if (neutral) col.text else theme.textOn(base);
                var tx = bx + (bw - gw - lw - (if (glyph.len > 0 and btn.label.len > 0) S(8) else 0)) / 2;
                if (glyph.len > 0) {
                    drawTextF(d, font_regular, 13, v2(tx, y + (bh - S(15)) / 2), fg, glyph);
                    tx += gw + (if (btn.label.len > 0) S(8) else 0);
                }
                if (btn.label.len > 0) drawTextF(d, font_semibold, 13, v2(tx, y + (bh - S(16)) / 2), fg, btn.label);
                if (hov) c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
                if (clicked and !btn.disabled) {
                    if (line) |l| cl.sendEmbedAction(l.id, @intCast(i)) else cl.sendPanelAction(panel_bot, @intCast(i));
                }
                bx += bw + S(8);
            }
            y += bh;
        }
        if (e.footer.len > 0) {
            y += S(10);
            noteEmoji(e.footer);
            drawTextF(d, font_regular, 11.5, v2(left, y), col.faint, ellipsizeMiddle(font_regular, 11.5, e.footer, right - left, &nb));
            y += S(15);
        }
        y += pad - S(2);
        // o fundo, por baixo do que já foi desenhado (canal 0 do chat)
        c.ImDrawList_ChannelsSetCurrent(d, 0);
        rectFill(d, p0.x, p0.y, p0.x + w, y, col.bg_side, S(10));
        c.ImDrawList_AddRect(d, v2(p0.x, p0.y), v2(p0.x + w, y), withAlpha(accent, 55), S(10) * col.round, S(1), 0);
        rectFill(d, p0.x, p0.y, p0.x + S(4), y, accent, S(10));
        rectFill(d, p0.x + S(2), p0.y, p0.x + S(4), y, accent, 0);
        c.ImDrawList_ChannelsSetCurrent(d, 1);
        c.igSetCursorScreenPos(p0);
        c.igDummy(v2(w, y - p0.y));
    }

    fn pickMention(a: *App, i: usize) void {
        const n = a.mention_sugg_len[i];
        @memcpy(a.mention_apply[0..n], a.mention_sugg[i][0..n]);
        a.mention_apply_len = n;
    }

    /// Manda um arquivo escolhido/solto: imagem vai como imagem no chat; o
    /// resto vira anexo (pra onde a caixa aponta: canal ou privada, resposta).
    fn sendPath(a: *App, cl: *Client, path: []const u8) void {
        if (chatsend.looksLikeImage(path)) return chatsend.sendFile(cl, path);
        if (cl.server_features & proto.srv_files == 0) {
            a.toast("Esse servidor não recebe arquivos (é de uma versão mais velha do telinha); dá pra mandar imagem.", .{}, true);
            return;
        }
        filexfer.upload(cl, path, a.dm_to, a.reply_id) catch |e| {
            a.toast("{s}", .{switch (e) {
                error.TooBig => tr("Arquivo grande demais (até 256 MB)."),
                error.Empty => tr("O arquivo está vazio."),
                else => tr("Não consegui abrir o arquivo."),
            }}, true);
            return;
        };
        a.reply_id = 0;
    }

    /// Barra de um arquivo subindo: nome, quanto foi, velocidade e o X.
    fn uploadBar(a: *App, cl: *Client, d: *c.ImDrawList, p: c.ImVec2_c, w: f32, h: f32, t: *filexfer.Transfer, i: usize) void {
        const st = t.state.load(.acquire);
        switch (st) {
            .done => return cl.xfers.forget(t),
            .failed => {
                var eb: [300]u8 = undefined;
                a.toast("Não mandei {s}: {s}", .{ t.nameSlice(), i18n.dynamic(t.errSlice(), &eb) }, true);
                return cl.xfers.forget(t);
            },
            .canceled => return cl.xfers.forget(t),
            else => {},
        }
        const x0 = p.x + S(12);
        const x1 = p.x + w - S(12);
        const prog = t.progress();
        rectFill(d, x0, p.y + S(4), x1, p.y + h, withAlpha(col.green, 22), S(6));
        rectFill(d, x0, p.y + h - S(3), x0 + (x1 - x0) * prog, p.y + h, col.green, S(2));
        var sb: [24]u8 = undefined;
        var rb: [24]u8 = undefined;
        const title = if (st == .waiting) fmtZ("{s}  {s}", .{ ic.paperclip, t.nameSlice() }) else fmtZ("{s}  {s}   {d}% · {s}/s", .{ ic.paperclip, t.nameSlice(), @as(u32, @intFromFloat(prog * 100)), humanSize(t.rate(), &rb) });
        _ = &sb;
        c.ImDrawList_PushClipRect(d, v2(x0, p.y), v2(x1 - S(30), p.y + h), true);
        drawTextF(d, font_semibold, 12.5, v2(x0 + S(10), p.y + S(8)), col.text, title);
        c.ImDrawList_PopClipRect(d);
        const back = c.igGetCursorScreenPos();
        c.igSetCursorScreenPos(v2(x1 - S(26), p.y + S(5)));
        if (iconButton(fmtZ("##upcancel{d}", .{i}), ic.xmark, S(22), col.muted, col.hover, tr("Cancelar"))) t.cancel();
        c.igSetCursorScreenPos(back);
        redrawIn(0.25);
    }

    /// Cartão do arquivo anexado numa mensagem: nome, tamanho e baixar /
    /// baixando / abrir.
    fn drawFileCard(a: *App, cl: *Client, line: *const client_mod.ChatLine, max_w: f32) void {
        const d = drawList();
        const p = c.igGetCursorScreenPos();
        const w = @min(max_w, S(380));
        const h = S(54);
        rectFill(d, p.x, p.y + S(2), p.x + w, p.y + h, col.input, S(8));
        drawTextF(d, font_regular, 20, v2(p.x + S(12), p.y + S(15)), col.blurple, ic.file);
        var sb: [24]u8 = undefined;
        const name = line.fileName();
        noteEmoji(name);
        // nome comprido: corta no meio (a extensão continua aparecendo); inteiro com o mouse em cima
        var nmb: [proto.file_name_max + 8]u8 = undefined;
        const name_end = p.x + w - S(140); // à direita: abrir + o botão
        const shown = ellipsizeMiddle(font_semibold, 13.5, name, name_end - p.x - S(42), &nmb);
        drawTextF(d, font_semibold, 13.5, v2(p.x + S(42), p.y + S(10)), col.text, shown);
        if (shown.len != name.len and c.igIsMouseHoveringRect(v2(p.x, p.y), v2(name_end, p.y + h), true)) tooltipText(fmtZ("{s}", .{name}));
        const dl = cl.xfers.download(line.file_id);
        defer if (dl) |t| t.release();
        const bx = p.x + w - S(88);
        const by = p.y + S(12);
        c.igSetCursorScreenPos(v2(bx, by));
        if (dl) |t| switch (t.state.load(.acquire)) {
            .running, .waiting => {
                const prog = t.progress();
                var rb: [24]u8 = undefined;
                drawTextF(d, font_regular, 12, v2(p.x + S(42), p.y + S(31)), col.muted, fmtZ("{d}% · {s}/s", .{ @as(u32, @intFromFloat(prog * 100)), humanSize(t.rate(), &rb) }));
                rectFill(d, p.x + S(42), p.y + h - S(6), p.x + w - S(100), p.y + h - S(3), withAlpha(col.text, 30), S(2));
                rectFill(d, p.x + S(42), p.y + h - S(6), p.x + S(42) + (w - S(142)) * prog, p.y + h - S(3), col.blurple, S(2));
                if (secondaryButton(fmtZ("{s}##dlx{d}", .{ tr("Cancelar"), line.file_id }), v2(S(80), S(30)))) t.cancel();
                redrawIn(0.25);
            },
            .done => {
                drawTextF(d, font_regular, 12, v2(p.x + S(42), p.y + S(31)), col.green, fmtZ("{s}  {s}", .{ ic.download, humanSize(line.file_size, &sb) }));
                if (canOpen(name)) {
                    c.igSetCursorScreenPos(v2(bx - S(44), by));
                    if (iconButton(fmtZ("##dlopen{d}", .{line.file_id}), ic.file, S(30), col.muted, col.hover, tr("Abrir"))) _ = openPath(t.pathSlice());
                    c.igSetCursorScreenPos(v2(bx, by));
                }
                if (secondaryButton(fmtZ("{s}##dlf{d}", .{ tr("Pasta"), line.file_id }), v2(S(80), S(30)))) {
                    const pth = t.pathSlice();
                    const cut = std.mem.lastIndexOfAny(u8, pth, "/\\") orelse pth.len;
                    _ = openPath(pth[0..cut]);
                }
            },
            .failed, .canceled => {
                var eb: [300]u8 = undefined;
                const why = if (t.state.load(.acquire) == .failed) i18n.dynamic(t.errSlice(), &eb) else tr("cancelado");
                c.ImDrawList_PushClipRect(d, v2(p.x, p.y), v2(bx - S(6), p.y + h), true);
                drawTextF(d, font_regular, 12, v2(p.x + S(42), p.y + S(31)), col.red, why);
                c.ImDrawList_PopClipRect(d);
                if (primaryButton(fmtZ("{s}##dl{d}", .{ tr("De novo"), line.file_id }), v2(S(80), S(30)), col.blurple, col.blurple_hover, col.blurple_active)) {
                    cl.xfers.forget(t);
                    a.startDownload(cl, line);
                }
            },
        } else {
            drawTextF(d, font_regular, 12, v2(p.x + S(42), p.y + S(31)), col.muted, humanSize(line.file_size, &sb));
            if (primaryButton(fmtZ("{s}  {s}##dl{d}", .{ ic.download, tr("Baixar"), line.file_id }), v2(S(80), S(30)), col.blurple, col.blurple_hover, col.blurple_active)) a.startDownload(cl, line);
        }
        c.igSetCursorScreenPos(p);
        c.igDummy(v2(w, h + S(4)));
    }

    fn startDownload(a: *App, cl: *Client, line: *const client_mod.ChatLine) void {
        const t = filexfer.download(cl, line.file_id, line.fileName(), line.file_size) catch {
            a.toast("Não consegui criar o arquivo na pasta de downloads.", .{}, true);
            return;
        };
        t.release();
    }

    /// A caixa de mensagem passa a ir em privado pra essa pessoa.
    fn startDm(a: *App, id: u32, name: []const u8) void {
        a.dm_to = id;
        copyName(&a.dm_name, &a.dm_name_len, name);
    }

    /// Barra em cima da caixa de mensagem (respondendo / privado pra): ícone,
    /// título, um trecho (cortado) e o X. true = clicou no X.
    fn composeBar(a: *App, d: *c.ImDrawList, p: c.ImVec2_c, w: f32, h: f32, icon: []const u8, color: u32, title: []const u8, snip: []const u8, comptime close_id: [:0]const u8) bool {
        _ = a;
        const x0 = p.x + S(12);
        const x1 = p.x + w - S(12);
        rectFill(d, x0, p.y + S(4), x1, p.y + h, withAlpha(color, 30), S(6));
        drawTextF(d, font_regular, 12, v2(x0 + S(10), p.y + S(9)), color, icon);
        drawTextF(d, font_semibold, 12.5, v2(x0 + S(30), p.y + S(8)), col.text, title);
        if (snip.len > 0) {
            const sx = x0 + S(38) + textSizeF(font_semibold, 12.5, title).x;
            c.ImDrawList_PushClipRect(d, v2(sx, p.y), v2(x1 - S(30), p.y + h), true);
            drawTextF(d, font_regular, 12.5, v2(sx, p.y + S(8)), col.muted, snip);
            c.ImDrawList_PopClipRect(d);
        }
        const back = c.igGetCursorScreenPos();
        c.igSetCursorScreenPos(v2(x1 - S(26), p.y + S(5)));
        const close = iconButton(close_id, ic.xmark, S(22), col.muted, col.hover, tr("Cancelar"));
        c.igSetCursorScreenPos(back);
        return close;
    }

    fn drawChat(a: *App, cl: *Client, size: c.ImVec2_c) void {
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        _ = c.igBeginChild_Str("chat", size, 0, c.ImGuiWindowFlags_NoScrollbar);
        const d = drawList();
        const o = c.igGetCursorScreenPos();
        // o título e o tópico ficam no painel (as abas em cima)
        const hh: f32 = 0;
        c.igSetCursorScreenPos(v2(o.x, o.y + hh));

        // a caixa cresce com o texto (Shift+Enter quebra linha), até umas 7 linhas
        const box_w = size.x - S(24) - S(82) - S(16);
        const typed = std.mem.sliceTo(&a.chat_input, 0);
        noteEmoji(typed);
        pushFont(font_regular, 15);
        const typed_h = if (typed.len == 0) 0 else c.igCalcTextSize(typed.ptr, typed.ptr + typed.len, false, box_w).y;
        popFont();
        const box_h = std.math.clamp(typed_h + S(18), S(44), S(160));
        // a caixa aponta pra uma resposta e/ou uma privada: uma barra pra cada
        if (cl.server_features & proto.srv_dm == 0) {
            a.reply_id = 0;
            a.dm_to = 0;
        }
        cl.compose_to.store(a.dm_to, .release);
        cl.compose_reply.store(a.reply_id, .release);
        const bar_h = S(26);
        var ups: [8]*filexfer.Transfer = undefined;
        var n_ups: usize = 0;
        {
            var all: [16]*filexfer.Transfer = undefined;
            const n = cl.xfers.snapshot(&all);
            for (all[0..n]) |t| {
                if (t.kind == .up and n_ups < ups.len) {
                    ups[n_ups] = t;
                    n_ups += 1;
                } else t.release();
            }
        }
        defer for (ups[0..n_ups]) |t| t.release();
        const bars: f32 = @floatFromInt(@as(u32, @intFromBool(a.reply_id != 0)) + @intFromBool(a.dm_to != 0) + @as(u32, @intCast(n_ups)));
        // mensagens
        const input_h = box_h + S(24) + bars * bar_h;
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(14), S(10)));
        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        _ = c.igBeginChild_Str("msgs", v2(size.x, size.y - hh - input_h), c.ImGuiChildFlags_AlwaysUseWindowPadding, 0);
        const at_bottom = c.igGetScrollY() >= c.igGetScrollMaxY() - S(4);

        cl.mutex.lock();
        const count = cl.chat_count;
        const me = cl.my_id;
        // mensagem editada (cartão de bot mudou): mede tudo de novo
        if (cl.chat_edits != a.chat_edits_seen) {
            a.chat_edits_seen = cl.chat_edits;
            a.chat_h.clearRetainingCapacity();
        }
        var my_name_buf: [48]u8 = undefined;
        var my_name: []const u8 = "";
        for (cl.members.items) |*m| {
            if (m.id == me) {
                const n = @min(m.name_len, my_name_buf.len);
                @memcpy(my_name_buf[0..n], m.name[0..n]);
                my_name = my_name_buf[0..n];
            }
        }
        // quem é bot (etiqueta do lado do nome nas mensagens)
        var bots: [32]u32 = undefined;
        var n_bots: usize = 0;
        for ([_][]const Member{ cl.members.items, cl.chan_members.items }) |list| for (list) |*m| {
            if (m.bot and n_bots < bots.len) {
                bots[n_bots] = m.id;
                n_bots += 1;
            }
        };
        var last_from: u32 = 0xffffffff;
        var in_history = false;
        const view_top = c.igGetScrollY();
        const view_h = c.igGetWindowHeight();
        if (a.chat_h.count() > 4000) a.chat_h.clearRetainingCapacity();
        const mdl = drawList();
        // fundo das menções atrás do texto: canal 0; o resto no 1
        c.ImDrawList_ChannelsSplit(mdl, 2);
        c.ImDrawList_ChannelsSetCurrent(mdl, 1);
        const mouse = c.igGetIO_Nil().*.MousePos;
        const msgs_hovered = c.igIsWindowHovered(c.ImGuiHoveredFlags_AllowWhenBlockedByActiveItem);
        var hover_line: ?u32 = null;
        for (cl.chat.items) |*line| {
            const text = line.text;
            noteEmoji(text);
            noteEmoji(line.nameSlice());
            // o histórico (de antes da gente entrar) fica separado do que é novo
            if (line.history and !in_history) {
                in_history = true;
                c.igDummy(v2(0, S(6)));
                pushFont(font_semibold, 11.5);
                textColored(col.faint, tr("MENSAGENS DE ANTES DE VOCÊ ENTRAR"));
                popFont();
            } else if (!line.history and in_history) {
                in_history = false;
                c.igDummy(v2(0, S(8)));
                const sp = c.igGetCursorScreenPos();
                c.ImDrawList_AddLine(drawList(), v2(sp.x, sp.y), v2(sp.x + size.x - S(28), sp.y), withAlpha(col.text, 30), S(1), 0);
                last_from = 0xffffffff;
            }
            // fora da área visível e já medida: só reserva o espaço (500 linhas
            // com quebra de texto custavam ~2 ms por quadro, com o cliente travado)
            const y0 = c.igGetCursorPosY();
            // privada e resposta sempre com o cabeçalho (o aviso e a citação ficam claros)
            const special = line.to != 0 or line.reply_id != 0;
            const with_header = line.from != 0 and (line.from != last_from or special);
            if (a.chat_h.get(line.id)) |ch| if (ch.header == with_header and ch.width == size.x and
                (y0 + ch.h < view_top - view_h or y0 > view_top + 2 * view_h))
            {
                c.igSetCursorPosY(y0 + ch.h);
                last_from = line.from;
                continue;
            };
            if (line.from == 0) {
                defer a.chat_h.put(gpa_ui, line.id, .{ .h = c.igGetCursorPosY() - y0, .header = false, .width = size.x }) catch {};
                c.igDummy(v2(0, S(6)));
                const p = c.igGetCursorScreenPos();
                const dl = drawList();
                drawTextF(dl, font_regular, 12, v2(p.x + S(4), p.y + S(2)), col.green, ic.arrow_right);
                c.igSetCursorScreenPos(v2(p.x + S(24), p.y));
                c.igPushTextWrapPos(size.x - S(18));
                pushFont(font_regular, 13.5);
                var sb: [256]u8 = undefined;
                textColored(col.muted, i18n.server(text, &sb));
                popFont();
                c.igPopTextWrapPos();
                last_from = 0;
                continue;
            }
            defer a.chat_h.put(gpa_ui, line.id, .{ .h = c.igGetCursorPosY() - y0, .header = with_header, .width = size.x }) catch {};
            var top: f32 = 0;
            if (line.from != last_from or special) {
                c.igDummy(v2(0, S(12)));
                const p = c.igGetCursorScreenPos();
                top = p.y;
                const dl = drawList();
                drawAvatar(dl, v2(p.x + S(18), p.y + S(18)), S(18), line.from, line.nameSlice(), false);
                drawTextF(dl, font_semibold, 14.5, v2(p.x + S(48), p.y), avatarColor(line.from), line.nameSlice());
                var ns = textSizeF(font_semibold, 14.5, line.nameSlice());
                if (line.from != 0 and std.mem.indexOfScalar(u32, bots[0..n_bots], line.from) != null)
                    ns.x += botBadge(dl, v2(p.x + S(54) + ns.x, p.y + S(3))) + S(6);
                const time_z = fmtZ("{d:0>2}:{d:0>2}", .{ line.hour, line.minute });
                drawTextF(dl, font_regular, 11.5, v2(p.x + S(54) + ns.x, p.y + S(3)), col.faint, time_z);
                if (line.to != 0) {
                    // privada: pra quem (ou "pra você")
                    const tx = p.x + S(62) + ns.x + textSizeF(font_regular, 11.5, time_z).x;
                    const who = if (line.from == me) fmtZ("{s}  privado pra {s}", .{ ic.lock, line.toName() }) else fmtZ("{s}  privado pra você", .{ic.lock});
                    drawTextF(dl, font_semibold, 11.5, v2(tx, p.y + S(3)), col.blurple, who);
                }
                c.igSetCursorScreenPos(v2(p.x + S(48), p.y + S(20)));
            } else {
                top = c.igGetCursorScreenPos().y;
                c.igSetCursorPosX(c.igGetCursorPosX() + S(48));
            }
            const left = c.igGetCursorScreenPos().x;
            if (line.reply_id != 0) {
                // a citação: barrinha, quem disse e o começo do que disse
                const qp = c.igGetCursorScreenPos();
                const dl = drawList();
                rectFill(dl, qp.x, qp.y + S(2), qp.x + S(3), qp.y + S(18), withAlpha(col.text, 60), 1);
                const qn = line.replyName();
                drawTextF(dl, font_semibold, 12.5, v2(qp.x + S(10), qp.y + S(2)), avatarColor(line.reply_from), qn);
                const qx = qp.x + S(16) + textSizeF(font_semibold, 12.5, qn).x;
                c.ImDrawList_PushClipRect(dl, v2(qx, qp.y), v2(c.igGetWindowPos().x + size.x - S(18), qp.y + S(20)), true);
                drawTextF(dl, font_regular, 12.5, v2(qx, qp.y + S(2)), col.muted, line.replySnip());
                c.ImDrawList_PopClipRect(dl);
                noteEmoji(line.replySnip());
                c.igDummy(v2(1, S(20)));
                c.igSetCursorScreenPos(v2(left, c.igGetCursorScreenPos().y));
            }
            const img_in_card = if (line.embed) |em| em.flags & (embed_mod.flag_thumb | embed_mod.flag_big_image) != 0 else false;
            if (line.embed) |em| {
                c.igDummy(v2(0, S(2)));
                c.igSetCursorScreenPos(v2(left, c.igGetCursorScreenPos().y));
                a.drawEmbed(cl, line, em, size.x - S(48) - S(36), 0);
            } else if (line.file_id != 0) {
                a.drawFileCard(cl, line, size.x - S(48) - S(36));
            } else if (text.len > 0 and markdown.hasMarkup(text)) {
                a.drawRichText(text, c.igGetWindowPos().x + size.x - S(18), line.id);
            } else if (text.len > 0) {
                c.igPushTextWrapPos(size.x - S(18));
                pushFont(font_regular, 14.5);
                textColored(col.text, text);
                popFont();
                c.igPopTextWrapPos();
            }
            if (line.img != null and !img_in_card) {
                if (text.len > 0) c.igSetCursorScreenPos(v2(left, c.igGetCursorScreenPos().y + S(2)));
                a.drawChatLineImage(line, size.x - S(48) - S(36));
            } else if (line.img_expired and line.embed == null) {
                pushFont(font_regular, 13);
                textColored(col.faint, fmtZ("{s}  imagem antiga (não está mais guardada na sala)", .{ic.image}));
                popFont();
            }
            if (line.n_reacts > 0) a.drawReactionChips(cl, line, me, left, c.igGetWindowPos().x + size.x - S(18));
            const bottom = c.igGetCursorScreenPos().y;
            // privada: fundo azulado
            if (line.to != 0) {
                c.ImDrawList_ChannelsSetCurrent(mdl, 0);
                const wx = c.igGetWindowPos().x;
                rectFill(mdl, wx, top - S(2), wx + size.x, bottom + S(2), withAlpha(col.blurple, 22), 0);
                rectFill(mdl, wx, top - S(2), wx + S(3), bottom + S(2), col.blurple, 0);
                c.ImDrawList_ChannelsSetCurrent(mdl, 1);
            }
            // menção a você (ou resposta a uma mensagem sua): fundo amarelado com faixa do lado (como no Discord)
            if (line.from != me and line.to == 0 and (mentions(text, my_name) or line.reply_from == me)) {
                c.ImDrawList_ChannelsSetCurrent(mdl, 0);
                const wx = c.igGetWindowPos().x;
                rectFill(mdl, wx, top - S(2), wx + size.x, bottom + S(2), withAlpha(col.yellow, 26), 0);
                rectFill(mdl, wx, top - S(2), wx + S(3), bottom + S(2), col.yellow, 0);
                c.ImDrawList_ChannelsSetCurrent(mdl, 1);
            }
            // mouse em cima: barra de reações no canto da mensagem
            if (msgs_hovered and mouse.y >= top - S(10) and mouse.y < bottom + S(2)) {
                hover_line = line.id;
                // clique direito: copiar o texto / responder
                if (c.igIsMouseClicked_Bool(1, false) and (text.len > 0 or line.img != null)) {
                    a.msg_menu_id = line.id;
                    a.msg_menu_from = line.from;
                    a.msg_menu_to = line.to;
                    copyName(&a.msg_menu_to_name, &a.msg_menu_to_name_len, line.toName());
                    a.msg_menu_len = @min(text.len, a.msg_menu_text.len);
                    @memcpy(a.msg_menu_text[0..a.msg_menu_len], text[0..a.msg_menu_len]);
                    a.msg_menu_name_len = @min(line.name_len, a.msg_menu_name.len);
                    @memcpy(a.msg_menu_name[0..a.msg_menu_name_len], line.name[0..a.msg_menu_name_len]);
                    _ = c.igOpenPopup_Str("##msgmenu", 0);
                }
            }
            if (a.react_hover == line.id and line.to == 0) { // privada não tem reação
                const bs = S(26);
                const bx0 = c.igGetWindowPos().x + size.x - S(14) - bs * proto.reactions - S(8);
                const by0 = top - S(12);
                const back = c.igGetCursorScreenPos();
                rectFill(mdl, bx0 - S(4), by0 - S(3), bx0 + bs * proto.reactions + S(4), by0 + bs + S(3), col.bg_main, S(6));
                c.ImDrawList_AddRect(mdl, v2(bx0 - S(4), by0 - S(3)), v2(bx0 + bs * proto.reactions + S(4), by0 + bs + S(3)), rgba(0x000000, 90), S(6) * col.round, S(1), 0);
                for (0..proto.reactions) |e| {
                    c.igSetCursorScreenPos(v2(bx0 + bs * @as(f32, @floatFromInt(e)), by0));
                    const mine = line.reactCount(@intCast(e), me).mine;
                    if (iconButton(fmtZ("##r{d}_{d}", .{ line.id, e }), reaction_icons[e], bs, reaction_colors[e], col.hover, reactionName(e))) cl.sendReact(line.id, @intCast(e), !mine);
                }
                c.igSetCursorScreenPos(back);
            }
            // depois de uma privada ou resposta, a próxima mostra o cabeçalho de novo
            last_from = if (special) 0xfffffffe else line.from;
        }
        c.ImDrawList_ChannelsMerge(mdl);
        menuPush();
        if (c.igBeginPopup("##msgmenu", 0)) {
            // quem mandou e o começo da mensagem (uma linha só)
            var snip_buf: [64]u8 = undefined;
            menuHeader(a.msg_menu_name[0..a.msg_menu_name_len], menuSnippet(a.msg_menu_text[0..a.msg_menu_len], &snip_buf), col.faint);
            if (menuItem(fmtZ("{s}  Copiar texto###mcopy", .{ic.copy}), 0)) {
                var z: [4001]u8 = undefined;
                @memcpy(z[0..a.msg_menu_len], a.msg_menu_text[0..a.msg_menu_len]);
                z[a.msg_menu_len] = 0;
                c.igSetClipboardText(@ptrCast(&z));
            }
            const dm_ok = cl.server_features & proto.srv_dm != 0;
            if (dm_ok and menuItem(fmtZ("{s}  Responder###mreply", .{ic.reply}), 0)) {
                // citando: a barra em cima da caixa; resposta numa privada continua privada
                a.reply_id = a.msg_menu_id;
                copyName(&a.reply_name, &a.reply_name_len, a.msg_menu_name[0..a.msg_menu_name_len]);
                var snip = std.mem.trim(u8, a.msg_menu_text[0..a.msg_menu_len], " \t\r\n");
                if (snip.len > a.reply_snip.len) {
                    var n = a.reply_snip.len;
                    while (n > 0 and snip[n] & 0xC0 == 0x80) n -= 1;
                    snip = snip[0..n];
                }
                @memcpy(a.reply_snip[0..snip.len], snip);
                a.reply_snip_len = snip.len;
                for (a.reply_snip[0..snip.len]) |*ch| if (ch.* == '\n') {
                    ch.* = ' ';
                };
                if (a.msg_menu_to != 0) {
                    if (a.msg_menu_from == me)
                        a.startDm(a.msg_menu_to, a.msg_menu_to_name[0..a.msg_menu_to_name_len])
                    else
                        a.startDm(a.msg_menu_from, a.msg_menu_name[0..a.msg_menu_name_len]);
                }
                a.focus_chat = true;
            }
            if (dm_ok and a.msg_menu_from != me and a.msg_menu_from != 0 and a.msg_menu_to == 0 and
                menuItem(fmtZ("{s}  Mensagem privada###mdm", .{ic.lock}), 0))
            {
                a.startDm(a.msg_menu_from, a.msg_menu_name[0..a.msg_menu_name_len]);
                a.focus_chat = true;
            }
            if (!dm_ok and menuItem(fmtZ("{s}  Responder###mreply", .{ic.reply}), 0)) {
                // servidor antigo: "@nome " no começo da caixa (a pessoa é avisada pela menção)
                const cur_len = std.mem.indexOfScalar(u8, &a.chat_input, 0) orelse a.chat_input.len;
                const name = a.msg_menu_name[0..a.msg_menu_name_len];
                if (name.len + 2 + cur_len < a.chat_input.len) {
                    std.mem.copyBackwards(u8, a.chat_input[name.len + 2 .. name.len + 2 + cur_len], a.chat_input[0..cur_len]);
                    a.chat_input[0] = '@';
                    @memcpy(a.chat_input[1 .. 1 + name.len], name);
                    a.chat_input[1 + name.len] = ' ';
                    a.chat_input[name.len + 2 + cur_len] = 0;
                }
                a.focus_chat = true;
            }
            c.igEndPopup();
        }
        menuPop();
        a.react_hover = hover_line;
        cl.mutex.unlock();
        c.igDummy(v2(0, S(8)));
        if (count != a.chat_seen) {
            if (at_bottom or a.chat_seen == 0) c.igSetScrollHereY(1.0);
            a.chat_seen = count;
        }
        a.chat_unread = 0;
        c.igEndChild();
        c.igPopStyleColor(1);
        c.igPopStyleVar(1);

        // caixa de mensagem (com as barras de arquivo subindo, resposta e privada em cima)
        var ip = c.igGetCursorScreenPos();
        for (ups[0..n_ups], 0..) |t, ui| {
            a.uploadBar(cl, d, ip, size.x, bar_h, t, ui);
            ip.y += bar_h;
        }
        if (a.dm_to != 0) {
            if (a.composeBar(d, ip, size.x, bar_h, ic.lock, col.blurple, fmtZ("Privado pra {s}", .{a.dm_name[0..a.dm_name_len]}), "", "##dmclose")) a.dm_to = 0;
            ip.y += bar_h;
        }
        if (a.reply_id != 0) {
            if (a.composeBar(d, ip, size.x, bar_h, ic.arrow_right, col.muted, fmtZ("Respondendo {s}", .{a.reply_name[0..a.reply_name_len]}), a.reply_snip[0..a.reply_snip_len], "##replyclose")) a.reply_id = 0;
            ip.y += bar_h;
        }
        const bx = ip.x + S(12);
        const by = ip.y + S(10);
        const bw = size.x - S(24);
        const bh = box_h;
        rectFill(d, bx, by, bx + bw, by + bh, col.chat_input, S(8));
        c.igSetCursorScreenPos(v2(bx + S(4), by + S(4)));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBgHovered, 0);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBgActive, 0);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(8), S(9)));
        if (a.focus_chat) {
            c.igSetKeyboardFocusHere(0);
            a.focus_chat = false;
        }
        // caixa multilinha: Enter manda (o callback tira a quebra que o Enter
        // pôs, guarda a mensagem e esvazia a caixa no mesmo quadro, sem a caixa
        // perder o foco: nenhuma letra digitada logo depois se perde) e
        // Shift+Enter quebra a linha.
        a.chat_sent_len = 0;
        a.updateMentionSuggestions(cl);
        c.igSetNextItemWidth(bw - S(82));
        var hint_buf: [96]u8 = undefined;
        const hint: [:0]const u8 = blk: {
            if (a.dm_to != 0) break :blk i18n.bufPrintZ(&hint_buf, "Mensagem privada pra {s}", .{a.dm_name[0..a.dm_name_len]}) catch tr("Mensagem ou @nome");
            cl.mutex.lock();
            defer cl.mutex.unlock();
            if (!cl.chans_supported) break :blk tr("Mensagem ou @nome");
            break :blk i18n.bufPrintZ(&hint_buf, "Mensagem em #{s}", .{cl.chan_name[0..cl.chan_name_len]}) catch tr("Mensagem ou @nome");
        };
        c.igPushStyleColor_U32(c.ImGuiCol_ScrollbarBg, 0);
        _ = c.igInputTextEx("##chatin", hint.ptr, &a.chat_input, @intCast(a.chat_input.len), v2(bw - S(82), bh - S(8)), c.ImGuiInputTextFlags_Multiline | c.ImGuiInputTextFlags_WordWrap | c.ImGuiInputTextFlags_CallbackAlways | c.ImGuiInputTextFlags_CallbackCompletion, chatCallback, a);
        c.igPopStyleColor(1);
        const enter = a.chat_sent_len > 0;
        const input_active = c.igIsItemActive();
        c.igPopStyleVar(1);
        c.igPopStyleColor(3);
        // Ctrl+V com imagem copiada: manda a imagem (texto colado segue normal)
        const io = c.igGetIO_Nil();
        if (input_active and io.*.KeyCtrl and c.igIsKeyPressed_Bool(c.ImGuiKey_V, false)) _ = chatsend.paste(cl);
        // sugestões de @menção (Tab completa a primeira; clique escolhe)
        if (a.n_mention_sugg > 0 and (input_active or a.mention_apply_len > 0)) {
            const row = S(30);
            const hgt = row * @as(f32, @floatFromInt(a.n_mention_sugg)) + S(8);
            const sy = by - hgt - S(6);
            rectFill(d, bx, sy, bx + bw, sy + hgt, col.bg_main, S(8));
            c.ImDrawList_AddRect(d, v2(bx, sy), v2(bx + bw, sy + hgt), rgba(0x000000, 90), S(8) * col.round, S(1), 0);
            const back = c.igGetCursorScreenPos();
            for (0..a.n_mention_sugg) |i| {
                const ry = sy + S(4) + row * @as(f32, @floatFromInt(i));
                c.igSetCursorScreenPos(v2(bx + S(4), ry));
                const name = a.mention_sugg[i][0..a.mention_sugg_len[i]];
                if (c.igInvisibleButton(fmtZ("@{s}##mention", .{name}).ptr, v2(bw - S(8), row), 0)) {
                    a.pickMention(i);
                    a.focus_chat = true;
                }
                if (c.igIsItemHovered(0) or i == 0) rectFill(d, bx + S(4), ry, bx + bw - S(4), ry + row, if (c.igIsItemHovered(0)) col.hover else withAlpha(col.text, 10), S(5));
                drawTextF(d, font_semibold, 14, v2(bx + S(14), ry + S(6)), col.text, fmtZ("@{s}", .{name}));
                if (i == 0) drawTextF(d, font_regular, 12, v2(bx + bw - S(60), ry + S(8)), col.faint, tr("Tab"));
            }
            c.igSetCursorScreenPos(back);
        }
        if (chatsend.running.load(.acquire) > 0) {
            drawTextF(d, font_regular, 12, v2(bx + S(6), by - S(18)), col.muted, fmtZ("{s}  preparando a imagem...", .{ic.image}));
        }
        c.igSameLine(0, 0);
        c.igSetCursorScreenPos(v2(bx + bw - S(76), by + bh - S(39)));
        if (iconButton("##attach", ic.paperclip, S(34), col.muted, col.hover, tr("Mandar imagem ou arquivo (escolher; também dá pra arrastar pra janela ou colar imagem com Ctrl+V)"))) {
            // imagem copiada: manda; senão abre a janela do sistema pra escolher o arquivo
            if (!chatsend.paste(cl)) {
                // (nos testes nunca abre: a janela do portal poderia aparecer na tela de verdade)
                if (!qa.enabled() and c.filepick_start(tr("Escolha uma imagem ou arquivo pro chat")) == 0) {
                    a.picking_file = true;
                } else a.toast("Pra mandar: arraste o arquivo pra janela do telinha, ou copie a imagem e aperte Ctrl+V no chat.", .{}, false);
            }
        }
        if (a.picking_file) {
            var pb: [4096]u8 = undefined;
            switch (c.filepick_poll(&pb, pb.len)) {
                0 => redrawIn(0.2),
                1 => {
                    a.picking_file = false;
                    const path = std.mem.sliceTo(&pb, 0);
                    a.sendPath(cl, path);
                },
                else => a.picking_file = false,
            }
        }
        c.igSetCursorScreenPos(v2(bx + bw - S(40), by + bh - S(39)));
        const send_click = iconButton("##send", ic.send, S(34), col.muted, col.hover, tr("Enviar"));
        if (enter or send_click) {
            const raw = if (enter and a.chat_sent_len > 0) a.chat_sent[0..a.chat_sent_len] else std.mem.sliceTo(&a.chat_input, 0);
            const msg = std.mem.trim(u8, raw, " \t");
            if (msg.len > 0 and !a.chatCommand(cl, msg)) {
                cl.sendChat(msg, a.reply_id, a.dm_to);
                a.reply_id = 0; // a resposta é uma vez; a privada continua até fechar
            }
            @memset(&a.chat_input, 0);
            if (send_click) a.focus_chat = true; // o clique no botão tirou o foco
        }

        c.igEndChild();
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
    }

    // ------------------------------------------------------- texto formatado

    /// Mensagem com markdown (ver markdown.zig): blocos de código com botão de
    /// copiar, `código`, **negrito**, *itálico* e links clicáveis, quebrando
    /// linha em `max_x`. Avança o cursor pela altura usada.
    fn drawRichText(a: *App, text: []const u8, max_x: f32, id: u32) void {
        _ = a;
        const d = drawList();
        const p0 = c.igGetCursorScreenPos();
        const fs: f32 = 14.5;
        const lh = textSizeF(font_regular, fs, "Ag").y;
        var y = p0.y;
        var pos: usize = 0;
        var k: u32 = 0;
        var first = true;
        while (markdown.nextBlock(text, &pos)) |blk| : (k += 1) {
            switch (blk) {
                .text => |t| {
                    if (t.len == 0) continue;
                    if (!first) y += S(2);
                    y = richInline(d, t, p0.x, max_x, y, fs, lh);
                },
                .code => |cb| {
                    if (!first) y += S(4);
                    y = codeBlock(d, cb.lang, cb.body, p0.x, max_x, y, id, k);
                },
            }
            first = false;
        }
        c.igSetCursorScreenPos(p0);
        c.igDummy(v2(@max(1, max_x - p0.x), @max(lh, y - p0.y)));
    }

    /// Texto corrido com estilos; devolve o y da linha de baixo.
    fn richInline(d: *c.ImDrawList, text: []const u8, x0: f32, max_x: f32, y_start: f32, fs: f32, lh: f32) f32 {
        var buf: [128]markdown.Span = undefined;
        const n = markdown.spans(text, &buf);
        var x = x0;
        var y = y_start;
        const mono = monoFont();
        const space_w = textSizeF(font_regular, fs, " ").x;
        for (buf[0..n]) |sp| {
            const st = sp.style;
            const font = if (st.code) mono else if (st.bold) font_bold else font_regular;
            const size = if (st.code) fs - 1.5 else fs;
            const color = if (st.link) col.blurple else if (st.bold) col.header else col.text;
            // link: o trecho inteiro é um alvo de clique (desenhado em pedaços)
            var i: usize = 0;
            while (i < sp.text.len) {
                const ch = sp.text[i];
                if (ch == '\n') {
                    x = x0;
                    y += lh;
                    i += 1;
                    continue;
                }
                if (ch == ' ' or ch == '\t') {
                    if (x > x0 or st.code) x += space_w * @as(f32, if (ch == '\t') 4 else 1);
                    i += 1;
                    continue;
                }
                var j = i;
                while (j < sp.text.len and sp.text[j] != ' ' and sp.text[j] != '\n' and sp.text[j] != '\t') : (j += 1) {}
                var word = sp.text[i..j];
                const pad: f32 = if (st.code) S(4) else 0;
                while (word.len > 0) {
                    var w = textSizeF(font, size, word).x + pad * 2;
                    if (x + w > max_x and x > x0) {
                        x = x0;
                        y += lh;
                    }
                    // palavra maior que a linha inteira: corta onde couber
                    var piece = word;
                    if (w > max_x - x0) {
                        var cut: usize = 0;
                        var it = (std.unicode.Utf8View.init(word) catch break).iterator();
                        while (it.nextCodepointSlice()) |cp| {
                            const next = cut + cp.len;
                            if (textSizeF(font, size, word[0..next]).x + pad * 2 > max_x - x) break;
                            cut = next;
                        }
                        if (cut == 0) cut = std.unicode.utf8ByteSequenceLength(word[0]) catch 1;
                        piece = word[0..cut];
                        w = textSizeF(font, size, piece).x + pad * 2;
                    }
                    const ty = y + (lh - S(size) * font_k) / 2;
                    if (st.code) rectFill(d, x, y + S(1), x + w, y + lh - S(1), withAlpha(col.text, 24), S(4));
                    const vtx0 = d.*.VtxBuffer.Size;
                    drawTextF(d, font, size, v2(x + pad, ty), color, piece);
                    if (st.italic) {
                        // sem fonte itálica: inclina o que acabou de ser desenhado
                        const base = y + lh;
                        var vi: c_int = vtx0;
                        while (vi < d.*.VtxBuffer.Size) : (vi += 1) {
                            const v = &d.*.VtxBuffer.Data[@intCast(vi)];
                            v.pos.x += (base - v.pos.y) * 0.2;
                        }
                    }
                    if (st.link) {
                        c.ImDrawList_AddLine(d, v2(x, y + lh - S(2)), v2(x + w, y + lh - S(2)), withAlpha(col.blurple, 140), S(1), 0);
                        if (c.igIsMouseHoveringRect(v2(x, y), v2(x + w, y + lh), true) and c.igIsWindowHovered(0)) {
                            c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
                            tooltipText(fmtZ("{s}", .{sp.text}));
                            if (c.igIsMouseClicked_Bool(0, false)) _ = openPath(sp.text);
                        }
                    }
                    x += w;
                    word = word[piece.len..];
                    if (word.len > 0) {
                        x = x0;
                        y += lh;
                    }
                }
                i = j;
            }
        }
        return y + lh;
    }

    /// Bloco de código: fundo escuro, fonte monoespaçada, linguagem no canto e
    /// botão de copiar. Linha comprida quebra (no chat não dá pra rolar de lado).
    fn codeBlock(d: *c.ImDrawList, lang: []const u8, body_raw: []const u8, x0: f32, max_x: f32, y0: f32, id: u32, k: u32) f32 {
        // tab vira 4 espaços (a fonte não tem largura de tab)
        var tb: [4096]u8 = undefined;
        var n: usize = 0;
        for (body_raw) |ch| {
            if (n + 4 >= tb.len) break;
            if (ch == '\t') {
                @memcpy(tb[n .. n + 4], "    ");
                n += 4;
            } else if (ch != '\r') {
                tb[n] = ch;
                n += 1;
            }
        }
        const body = tb[0..n];
        const mono = monoFont();
        const fs: f32 = 13;
        const pad = S(12);
        const top: f32 = if (lang.len > 0) S(22) else S(10);
        const inner_w = max_x - x0 - pad * 2;
        c.igPushFont(mono, S(fs) * font_k);
        const ts = c.igCalcTextSize(body.ptr, body.ptr + body.len, false, inner_w);
        c.igPopFont();
        const h = top + ts.y + S(10);
        rectFill(d, x0, y0, max_x, y0 + h, withAlpha(col.bg_dark, 230), S(8));
        c.ImDrawList_AddRect(d, v2(x0, y0), v2(max_x, y0 + h), withAlpha(col.text, 22), S(8) * col.round, S(1), 0);
        rectFill(d, x0, y0 + S(6), x0 + S(3), y0 + h - S(6), withAlpha(col.blurple, 160), S(2));
        if (lang.len > 0) drawTextF(d, font_semibold, 11, v2(x0 + pad, y0 + S(5)), col.faint, lang);
        c.ImDrawList_AddText_FontPtr(d, mono, S(fs) * font_k, v2(x0 + pad, y0 + top), col.text, body.ptr, body.ptr + body.len, inner_w, null);
        // copiar
        const bs = S(24);
        const back = c.igGetCursorScreenPos();
        c.igSetCursorScreenPos(v2(max_x - bs - S(4), y0 + S(3)));
        if (iconButton(fmtZ("##cpcode{d}_{d}", .{ id, k }), ic.copy, bs, col.muted, col.hover, tr("Copiar o código"))) {
            var cz: [4097]u8 = undefined;
            const m = @min(body.len, cz.len - 1);
            @memcpy(cz[0..m], body[0..m]);
            cz[m] = 0;
            c.igSetClipboardText(@ptrCast(&cz));
        }
        c.igSetCursorScreenPos(back);
        return y0 + h;
    }

    /// Pede um canal: o chat, a call, ou os dois (o normal: a aba do canal).
    /// Lembra o pedido: se voltar "esse canal tem senha", pergunta e manda de novo.
    fn askChannel(a: *App, cl: *Client, name: []const u8, how: ChanAsk) void {
        a.chan_req_len = @min(name.len, a.chan_req.len);
        @memcpy(a.chan_req[0..a.chan_req_len], name[0..a.chan_req_len]);
        a.chan_req_how = how;
        a.sendChannel(cl, name, "", how);
    }

    fn sendChannel(a: *App, cl: *Client, name: []const u8, pw: []const u8, how: ChanAsk) void {
        switch (how) {
            .chat => cl.joinChannel(name, pw),
            .call => cl.joinCall(name, pw),
            .both => if (cl.channelWithCall()) cl.joinBoth(name, pw) else {
                // servidor antes da 3.11: a call já (as transmissões), o chat
                // depois (ele recusa duas trocas em menos de 800 ms)
                cl.mutex.lock();
                const call_there = cl.call_name_len == name.len and std.mem.eql(u8, cl.call_name[0..cl.call_name_len], name);
                cl.mutex.unlock();
                if (!call_there) cl.joinCall(name, pw);
                a.later_chan_len = @min(name.len, a.later_chan.len);
                @memcpy(a.later_chan[0..a.later_chan_len], name[0..a.later_chan_len]);
                a.later_pw_len = @min(pw.len, a.later_pw.len);
                @memcpy(a.later_pw[0..a.later_pw_len], pw[0..a.later_pw_len]);
                const wait: f64 = if (call_there) 0 else 0.85;
                a.later_at = c.igGetTime() + wait;
                redrawIn(wait + 0.05);
            },
        }
    }

    /// O chat que ficou pra depois (servidor antigo: ver sendChannel).
    fn laterChannel(a: *App, cl: *Client) void {
        if (a.later_chan_len == 0 or c.igGetTime() < a.later_at) return;
        cl.joinChannel(a.later_chan[0..a.later_chan_len], a.later_pw[0..a.later_pw_len]);
        a.later_chan_len = 0;
    }

    /// Fora de call e indo transmitir: entra na call do canal em que está
    /// (transmissão é sempre numa call).
    fn ensureInCall(a: *App) void {
        const cl = a.client orelse return;
        cl.mutex.lock();
        const need = cl.chans_supported and cl.calls_known and cl.call_name_len == 0;
        var nb: [proto.channel_name_max]u8 = undefined;
        const n = cl.chan_name_len;
        @memcpy(nb[0..n], cl.chan_name[0..n]);
        cl.mutex.unlock();
        if (need) cl.joinCall(nb[0..n], "");
    }

    /// Menu do admin num canal (clique direito na lista).
    fn chanMenu(a: *App, cl: *Client) void {
        menuPush();
        defer menuPop();
        if (!c.igBeginPopup("##chanmenu", 0)) return;
        defer c.igEndPopup();
        const name = a.chan_menu[0..a.chan_menu_len];
        const fl = a.chan_menu_flags;
        const w = S(250);
        // servidor antigo (sem OP): "mine" é quem criou
        const ops_known = cl.server_features & proto.srv_chan_op != 0;
        const created = fl & proto.chan_creator != 0 or (!ops_known and fl & proto.chan_mine != 0);
        var hb: [proto.channel_name_max + 1]u8 = undefined;
        const title = std.fmt.bufPrint(&hb, "#{s}", .{name}) catch name;
        menuHeader(title, if (created)
            fmtZ("{s}  Você criou esse canal: é OP nele.", .{ic.crown})
        else if (fl & proto.chan_mine != 0)
            fmtZ("{s}  Você é OP desse canal.", .{ic.crown})
        else
            "", op_blue);
        // pra todo mundo: ir pra lá, só ler o chat, sair da call
        cl.mutex.lock();
        const here = std.mem.eql(u8, name, cl.chan_name[0..cl.chan_name_len]);
        const call_here = cl.calls_known and std.mem.eql(u8, name, cl.call_name[0..cl.call_name_len]);
        const calls_known = cl.calls_known;
        cl.mutex.unlock();
        if (!(here and (call_here or !calls_known)) and menuItem(fmtZ("{s}  Ir pra lá (o chat, a voz e as telas)###cgo", .{ic.arrow_right}), 0)) a.askChannel(cl, name, .both);
        if (calls_known and !here and menuItem(fmtZ("{s}  Só ler o chat (fica na call de agora)###cread", .{ic.comments}), 0)) a.askChannel(cl, name, .chat);
        if (call_here and menuItem(fmtZ("{s}  Sair da call (fica só no chat)###cleave", .{ic.phone_slash}), 0)) cl.joinCall("", "");
        if (!a.chan_menu_admin and fl & proto.chan_mine == 0) return;
        menuSection(if (a.chan_menu_admin) tr("ADMIN") else tr("OP DO CANAL"), op_blue);
        // admin passa por tudo: sem isso, parece que a senha e a trava não funcionam
        if (a.chan_menu_admin) {
            wrapText(col.faint, 12, tr("Você é admin da sala: entra com senha ou trancado e vê os invisíveis. Os outros, não."), w);
            c.igDummy(v2(0, S(2)));
        }
        // fixar é coisa do admin da sala; o resto, quem criou o canal também pode
        if (a.chan_menu_admin and menuItem(if (fl & proto.chan_fixed != 0) fmtZ("{s}  Soltar (some dias depois de esvaziar)###cfix", .{ic.lock_open}) else fmtZ("{s}  Fixar (fica pra sempre, mesmo vazio)###cfix", .{ic.lock}), 0))
            cl.chanAdmin(proto.chan_act_fix, name, if (fl & proto.chan_fixed != 0) "0" else "1", 0);
        if (menuItem(if (fl & proto.chan_hidden != 0) fmtZ("{s}  Mostrar na lista###chide", .{ic.eye}) else fmtZ("{s}  Invisível (só entra quem sabe o nome)###chide", .{ic.eye_slash}), 0))
            cl.chanAdmin(proto.chan_act_hide, name, if (fl & proto.chan_hidden != 0) "0" else "1", 0);
        if (menuItem(if (fl & proto.chan_locked != 0) fmtZ("{s}  Destrancar###clock", .{ic.lock_open}) else fmtZ("{s}  Trancar (só admin e os OPs entram)###clock", .{ic.lock}), 0))
            cl.chanAdmin(proto.chan_act_lock, name, if (fl & proto.chan_locked != 0) "0" else "1", 0);
        if (menuItem(fmtZ("{s}  Senha do canal…###cpw", .{ic.shield}), 0)) a.startChanEdit(.password, name);
        if (menuItem(fmtZ("{s}  Tópico…###ctopic", .{ic.pen}), 0)) a.startChanEdit(.topic, name);
        // apagar: o padrão nunca; fixo, só o admin (foi ele que fixou); OP que
        // não criou, não
        if (a.chan_menu_default or cl.server_features & proto.srv_chan_delete == 0) return;
        if (!a.chan_menu_admin and (fl & proto.chan_fixed != 0 or !created)) return;
        menuSection("", 0);
        if (fl & proto.chan_fixed == 0) {
            c.igIndent(S(8));
            pushFont(font_regular, 12);
            textColored(col.faint, tr("Vazio, ele some sozinho em 3 dias."));
            popFont();
            c.igUnindent(S(8));
        }
        c.igPushStyleColor_U32(c.ImGuiCol_Text, col.red);
        defer c.igPopStyleColor(1);
        if (!a.chan_menu_delete) {
            if (menuItem(fmtZ("{s}  Apagar o canal…###cdel", .{ic.trash}), c.ImGuiSelectableFlags_NoAutoClosePopups))
                a.chan_menu_delete = true;
        } else if (menuItem(fmtZ("{s}  Apagar #{s} de vez (o chat some)###cdel", .{ ic.trash, name }), 0)) {
            cl.chanAdmin(proto.chan_act_delete, name, "", 0);
            a.chan_menu_delete = false;
        }
    }

    fn startChanEdit(a: *App, what: @TypeOf(a.chan_edit), name: []const u8) void {
        a.chan_edit = what;
        a.chan_edit_len = @min(name.len, a.chan_edit_for.len);
        @memcpy(a.chan_edit_for[0..a.chan_edit_len], name[0..a.chan_edit_len]);
        @memset(&a.chan_edit_buf, 0);
        a.focus_chan_edit = true;
    }

    /// O admin tirou o meu pincel? (a bandeira vem na lista de membros)
    fn myNoDraw(a: *App, cl: *Client) bool {
        _ = a;
        cl.mutex.lock();
        defer cl.mutex.unlock();
        for (cl.members.items) |*m| if (m.id == cl.my_id) return m.noDraw();
        return false;
    }

    /// Comandos do chat (como no IRC): /join canal (ou /j, /canal, /entrar)
    /// e /canais. true = era comando (não vai pro chat).
    fn chatCommand(a: *App, cl: *Client, msg: []const u8) bool {
        if (msg.len < 2 or msg[0] != '/') return false;
        var it = std.mem.tokenizeScalar(u8, msg[1..], ' ');
        const cmd = it.next() orelse return false;
        const arg = std.mem.trim(u8, it.rest(), " ");
        const is = struct {
            fn any(c0: []const u8, names: []const []const u8) bool {
                for (names) |n| if (std.ascii.eqlIgnoreCase(c0, n)) return true;
                return false;
            }
        }.any;
        cl.mutex.lock();
        const supported = cl.chans_supported;
        cl.mutex.unlock();
        if (is(cmd, &.{ "join", "j", "canal", "channel", "entrar" })) {
            if (!supported) {
                a.toast("Esse servidor não tem canais (é de uma versão mais velha do telinha).", .{}, true);
            } else if (arg.len == 0) {
                a.toast("Use /join nome-do-canal (cria o canal se ele não existir).", .{}, false);
            } else a.askChannel(cl, arg, .both);
            return true;
        }
        if (is(cmd, &.{ "msg", "m", "w", "privado", "pm", "dm" })) {
            // /msg nome texto (o nome pode ter espaço: vale o maior nome de alguém da sala que bate)
            if (cl.server_features & proto.srv_dm == 0) {
                a.toast("Esse servidor não tem mensagem privada (é de uma versão mais velha do telinha).", .{}, true);
                return true;
            }
            // sem ligar pra maiúscula nem acento: "/msg musica !join" acha o "Música"
            var best_id: u32 = 0;
            var best_len: usize = 0; // tamanho do nome (o maior que bate ganha)
            var best_used: usize = 0; // quanto do texto o nome ocupou
            var best_name: [48]u8 = undefined;
            cl.mutex.lock();
            for (cl.members.items) |*m| {
                const n = m.nameSlice();
                if (m.id == cl.my_id or n.len <= best_len) continue;
                const used = fold.prefix(arg, n) orelse continue;
                if (arg.len > used and arg[used] != ' ') continue;
                best_id = m.id;
                best_len = n.len;
                best_used = used;
                @memcpy(best_name[0..n.len], n);
            }
            cl.mutex.unlock();
            if (best_id == 0) {
                a.toast("Use /msg nome mensagem (o nome de alguém da sala).", .{}, false);
                return true;
            }
            const body = std.mem.trim(u8, arg[best_used..], " ");
            if (body.len == 0) {
                // só o nome: a caixa passa a ir em privado pra essa pessoa
                a.startDm(best_id, best_name[0..best_len]);
            } else cl.sendChat(body, 0, best_id);
            return true;
        }
        if (is(cmd, &.{ "arquivo", "file", "enviar" })) {
            if (arg.len == 0) {
                a.toast("Use /arquivo caminho-do-arquivo (ou arraste o arquivo pra janela).", .{}, false);
            } else a.sendPath(cl, arg);
            return true;
        }
        if (is(cmd, &.{ "call", "voz", "voice" })) {
            if (!supported) {
                a.toast("Esse servidor não tem canais (é de uma versão mais velha do telinha).", .{}, true);
            } else if (arg.len == 0) {
                cl.joinCall("", ""); // sem nome: sai da call
            } else a.askChannel(cl, arg, .call);
            return true;
        }
        if (is(cmd, &.{ "canais", "channels", "list" })) {
            if (!supported) {
                a.toast("Esse servidor não tem canais (é de uma versão mais velha do telinha).", .{}, true);
                return true;
            }
            var buf: [600]u8 = undefined;
            var w: std.Io.Writer = .fixed(&buf);
            cl.mutex.lock();
            for (cl.chans[0..cl.n_chans], 0..) |*ch, i| w.print("{s}#{s} ({d})", .{ if (i > 0) ", " else "", ch.nameSlice(), ch.people }) catch break;
            cl.mutex.unlock();
            a.toast("Canais: {s}", .{w.buffered()}, false);
            return true;
        }
        return false; // outro "/..." vai pro chat normal
    }

    /// Mudou de canal: o que era assistido no canal velho sai da tela (o
    /// servidor já parou de mandar), o chat recomeçou.
    fn onChannelChanged(a: *App, cl: *Client) void {
        var streams: [32]u32 = undefined;
        var n: usize = 0;
        for (a.views.items) |v| {
            if (n == streams.len) break;
            streams[n] = v.stream;
            n += 1;
        }
        for (streams[0..n]) |st| a.unwatch(st);
        a.n_auto_watched = 0;
        a.chat_h.clearRetainingCapacity();
        a.n_known = 0; // gente nova na lista: sem som de "entrou" pra cada um
        a.known_ready = false;
        cl.mutex.lock();
        var nb: [proto.channel_name_max]u8 = undefined;
        const l = cl.chan_name_len;
        @memcpy(nb[0..l], cl.chan_name[0..l]);
        cl.mutex.unlock();
        debuglog.line("canal: #{s}", .{nb[0..l]});
        a.toast("Você está no #{s}", .{nb[0..l]}, false);
    }

    /// Na hora do Enter (ainda dentro do InputText): guarda a mensagem e
    /// esvazia a caixa sem tirar o foco dela.
    fn chatCallback(data: [*c]c.ImGuiInputTextCallbackData) callconv(.c) c_int {
        const a: *App = @ptrCast(@alignCast(data.*.UserData));
        // Tab: completa a @menção com a primeira sugestão
        if (data.*.EventFlag == c.ImGuiInputTextFlags_CallbackCompletion) {
            if (a.n_mention_sugg > 0) a.pickMention(0);
        }
        // troca o "@an" do fim pelo nome escolhido
        if (a.mention_apply_len > 0) {
            const text = data.*.Buf[0..@intCast(data.*.BufTextLen)];
            if (std.mem.lastIndexOfScalar(u8, text, '@')) |at| {
                c.ImGuiInputTextCallbackData_DeleteChars(data, @intCast(at), @intCast(text.len - at));
                const ins = fmtZ("@{s} ", .{a.mention_apply[0..a.mention_apply_len]});
                c.ImGuiInputTextCallbackData_InsertChars(data, @intCast(at), ins.ptr, null);
                data.*.CursorPos = data.*.BufTextLen;
                data.*.SelectionStart = data.*.BufTextLen;
                data.*.SelectionEnd = data.*.BufTextLen;
            }
            a.mention_apply_len = 0;
        }
        const io = c.igGetIO_Nil();
        if ((c.igIsKeyPressed_Bool(c.ImGuiKey_Enter, false) or c.igIsKeyPressed_Bool(c.ImGuiKey_KeypadEnter, false)) and !io.*.KeyShift) {
            // a quebra de linha que o Enter acabou de pôr não faz parte da mensagem
            const cur: usize = @intCast(data.*.CursorPos);
            // (Ctrl+Enter não põe quebra; o ImGui solta a caixa: pega o foco de volta)
            if (io.*.KeyCtrl) {
                a.focus_chat = true;
            } else if (cur > 0 and data.*.Buf[cur - 1] == '\n') c.ImGuiInputTextCallbackData_DeleteChars(data, @intCast(cur - 1), 1);
            const n: usize = @intCast(@min(data.*.BufTextLen, a.chat_sent.len));
            @memcpy(a.chat_sent[0..n], data.*.Buf[0..n]);
            a.chat_sent_len = n;
            c.ImGuiInputTextCallbackData_DeleteChars(data, 0, data.*.BufTextLen);
        }
        return 0;
    }

    /// Conta mensagens não lidas quando o chat está escondido.
    pub fn updateUnread(a: *App) void {
        const cl = a.client orelse return;
        if (a.chat_visible and a.screen == .room) return;
        cl.mutex.lock();
        const count = cl.chat_count;
        cl.mutex.unlock();
        if (count > a.chat_seen) {
            a.chat_unread += @intCast(count - a.chat_seen);
            a.chat_seen = count;
        }
    }

    // ---------------------------------------------------------- modal de tela

    /// Windows: as fontes em miniaturas ao vivo (uma por vez, a cada ~120 ms:
    /// com 10 janelas cada uma renova a cada ~1 s), clique escolhe.
    fn drawSourceGrid(a: *App, w: f32) void {
        a.thumbs_live = true;
        const now = c.igGetTime();
        if (now >= a.thumb_next_at and a.n_sources > 0) {
            a.thumb_next_at = now + 0.12;
            const i = a.thumb_rr % a.n_sources;
            a.thumb_rr += 1;
            var tw: c_int = 0;
            var th: c_int = 0;
            const t = &a.thumbs[i];
            if (c.cap_thumb(a.sources[i].id, &thumb_px, thumb_max_w, thumb_max_h, &tw, &th) != 0) {
                gl.upload(&t.tex, thumb_px[0..@intCast(tw * th * 4)], @intCast(tw), @intCast(th), gl.RGBA);
                t.w = @intCast(tw);
                t.h = @intCast(th);
            }
        }
        redrawIn(0.12);
        // uma fileira só, rolando pro lado (o modal não cresce e o "Ao vivo" continua à vista)
        const gap = S(8);
        const cw = S(138);
        const ch_img = cw * 9 / 16;
        const ch = ch_img + S(26);
        const scroll_h = if (@as(f32, @floatFromInt(a.n_sources)) * (cw + gap) > w) S(12) else 0;
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        _ = c.igBeginChild_Str("##srcgrid", v2(w, ch + scroll_h + S(2)), 0, c.ImGuiWindowFlags_HorizontalScrollbar);
        defer {
            c.igEndChild();
            c.igPopStyleColor(1);
        }
        const d = drawList();
        var src_buf: [300]u8 = undefined;
        for (a.sources[0..a.n_sources], 0..) |*src, i| {
            if (i > 0) c.igSameLine(0, gap);
            const p = c.igGetCursorScreenPos();
            const name = sourceName(src, &src_buf);
            // o nome no rótulo (escondido): os testes acham o cartão por ele
            const clicked = c.igInvisibleButton(fmtZ("{s}##srccard{d}", .{ name, i }).ptr, v2(cw, ch), 0);
            const hov = c.igIsItemHovered(0);
            if (clicked) a.source_idx = @intCast(i);
            const sel = a.source_idx == @as(i32, @intCast(i));
            rectFill(d, p.x, p.y, p.x + cw, p.y + ch, if (sel) withAlpha(col.blurple, 50) else if (hov) col.hover else col.input, S(8));
            if (sel) c.ImDrawList_AddRect(d, p, v2(p.x + cw, p.y + ch), col.blurple, S(8) * col.round, S(2), 0);
            // a miniatura, inteira, centrada na área 16:9
            const t = &a.thumbs[i];
            const ax = p.x + S(6);
            const ay = p.y + S(6);
            const aw = cw - S(12);
            const ah = ch_img - S(6);
            if (t.tex != 0 and t.w > 0) {
                const k = @min(aw / @as(f32, @floatFromInt(t.w)), ah / @as(f32, @floatFromInt(t.h)));
                const iw = @as(f32, @floatFromInt(t.w)) * k;
                const ih = @as(f32, @floatFromInt(t.h)) * k;
                c.ImDrawList_AddImageRounded(d, texRef(t.tex), v2(ax + (aw - iw) / 2, ay + (ah - ih) / 2), v2(ax + (aw + iw) / 2, ay + (ah + ih) / 2), v2(0, 0), v2(1, 1), 0xFFFFFFFF, S(4), 0);
            } else {
                const glyph = if (src.id >= 1000) ic.window_restore else ic.desktop;
                const gs = textSizeF(font_regular, 22, glyph);
                drawTextF(d, font_regular, 22, v2(ax + (aw - gs.x) / 2, ay + (ah - gs.y) / 2), col.faint, glyph);
            }
            var nb: [300]u8 = undefined;
            const shown = ellipsizeMiddle(font_semibold, 11.5, name, cw - S(12), &nb);
            drawTextF(d, font_semibold, 11.5, v2(p.x + S(6), p.y + ch_img + S(4)), if (sel) col.header else col.text, shown);
            if (hov and shown.len != name.len) tooltipText(name);
        }
    }

    fn freeThumbs(a: *App) void {
        for (&a.thumbs) |*t| if (t.tex != 0) {
            gl.delete(&t.tex);
            t.* = .{};
        };
        a.thumbs_live = false;
        a.thumb_rr = 0;
    }

    fn drawShareModal(a: *App) void {
        _ = c.igOpenPopup_Str(tr("Compartilhar tela###compartilhar"), 0);
        const vp = c.igGetMainViewport();
        // aparece subindo e acendendo (uma vez, ao abrir)
        const appear = fx.enter(fx.idOf("##share-appear"), 0, 1, 13);
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2 + (1 - appear) * S(18)), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(S(496), 0), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(24), S(22)));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(12) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_Alpha, @max(0.05, appear));
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, withAlpha(col.black, @intFromFloat(170 * appear)));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(3);
        }
        if (!c.igBeginPopupModal(tr("Compartilhar tela###compartilhar"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_AlwaysAutoResize)) return;
        defer c.igEndPopup();
        const w = S(432);

        pushFont(font_bold, 20);
        textColored(col.header, tr("Compartilhar tela"));
        popFont();
        pushFont(font_regular, 13.5);
        textColored(col.muted, tr("Todo mundo na sala vai poder assistir."));
        popFont();
        c.igDummy(v2(0, S(14)));
        // as opções rolam; os botões ficam sempre à vista embaixo (janela baixa
        // escondia o "Ao vivo" lá no fim)
        const opts_max = @max(S(160), vp.*.Size.y - S(24) - S(44) - S(70) - S(78));
        c.igPushStyleColor_U32(c.ImGuiCol_ChildBg, 0);
        _ = c.igBeginChild_Str("##shareopts", v2(w + S(16), @min(a.share_opts_h, opts_max)), 0, 0);

        fieldLabel("O QUE MOSTRAR");
        c.igSetNextItemWidth(w);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(9)));
        var src_buf: [300]u8 = undefined;
        const preview: [:0]const u8 = if (a.n_sources > 0) sourceName(&a.sources[@intCast(a.source_idx)], &src_buf) else tr("Tela");
        if (sync.is_windows and a.n_sources > 1) {
            a.drawSourceGrid(w);
        } else if (beginCombo("##src", preview, 0)) {
            for (a.sources[0..a.n_sources], 0..) |*s, i| {
                c.igPushID_Int(@intCast(i));
                if (c.igSelectable_Bool(fmtZ("{s}###src", .{sourceName(s, &src_buf)}).ptr, a.source_idx == @as(i32, @intCast(i)), 0, v2(0, 0))) a.source_idx = @intCast(i);
                c.igPopID();
            }
            c.igEndCombo();
        }
        c.igPopStyleVar(1);
        c.igPopStyleColor(1);
        // LoL (e quem mais troca de janela no meio): a captura segue sozinha;
        // a dica do modo de janela evita o jogo sumir com dois monitores
        if (a.n_sources > 0 and a.source_idx >= 0 and a.source_idx < @as(i32, @intCast(a.n_sources))) {
            const app = std.mem.sliceTo(&a.sources[@intCast(a.source_idx)].app, 0);
            if (std.ascii.startsWithIgnoreCase(app, "league") or std.ascii.startsWithIgnoreCase(app, "valorant") or std.ascii.startsWithIgnoreCase(app, "riotclient")) {
                c.igDummy(v2(0, S(6)));
                const p = c.igGetCursorScreenPos();
                const d = drawList();
                const tip = tr("Jogo da Riot: a transmissão segue sozinha do cliente pra partida e volta no fim, sem parar. Com dois monitores, deixe o jogo em \"Sem bordas\" (Borderless): em \"Tela cheia\" ele some quando você clica no outro monitor.");
                pushFont(font_regular, 12.5);
                const ts = c.igCalcTextSize(tip.ptr, null, false, w - S(44));
                popFont();
                const bh = ts.y + S(18);
                rectFill(d, p.x, p.y, p.x + w, p.y + bh, withAlpha(col.blurple, 26), S(8) * col.round);
                c.ImDrawList_AddRect(d, p, v2(p.x + w, p.y + bh), withAlpha(col.blurple, 90), S(8) * col.round, S(1), 0);
                drawTextF(d, font_regular, 13, v2(p.x + S(10), p.y + S(9)), col.blurple, ic.info);
                drawTextWrapF(d, font_regular, 12.5, v2(p.x + S(32), p.y + S(9)), col.text, tip, w - S(44));
                c.igDummy(v2(w, bh));
            }
        }
        if (a.sharer == null) {
            c.igDummy(v2(0, S(4)));
            c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
            _ = toggle(tr("Só um pedaço da tela (você arrasta um retângulo assim que começar)###croppick"), &a.crop_pick);
            c.igPopStyleColor(1);
        }
        c.igDummy(v2(0, S(9)));

        a.drawAudioChoice(w);
        c.igDummy(v2(0, S(9)));

        fieldLabel("TIPO DE CONTEÚDO");
        _ = segmented("mode", &.{ "Tela e texto", "Jogo e vídeo" }, &a.cfg.mode, w);
        c.igDummy(v2(0, S(9)));

        // o resto fica dobrado numa linha que resume o que vale (eram 7
        // decisões de uma vez pra quem só queria mostrar a tela)
        {
            const res_names = [_][]const u8{ tr("original"), "1080p", "720p", "480p" };
            const qn = if (a.cfg.quality < 40) tr("economia") else if (a.cfg.quality < 65) tr("equilibrada") else if (a.cfg.quality < 85) tr("alta") else tr("máxima");
            var fb: [16]u8 = undefined;
            const fps_txt: []const u8 = if (a.cfg.fps == 0) tr("q/s automático") else std.fmt.bufPrint(&fb, "{d} q/s", .{a.cfg.fps}) catch "";
            const summary = fmtZ("{s}  {s} · {s} · {s} {s}{s}{s}", .{
                if (a.share_adv) ic.chev_up else ic.chev_down,      res_names[@intCast(std.math.clamp(a.cfg.resolution, 0, 3))], fps_txt, tr("qualidade"), qn,
                if (a.cfg.cursor) tr(" · cursor") else "",          if (a.cfg.hardware) tr(" · placa de vídeo") else "",
            });
            const p0 = c.igGetCursorScreenPos();
            const sh = S(34);
            if (c.igInvisibleButton("##shareadvbtn", v2(w, sh), 0)) a.share_adv = !a.share_adv;
            const hov = c.igIsItemHovered(0);
            if (hov) tooltipText(if (a.share_adv) tr("Esconder as opções avançadas") else tr("Resolução, quadros por segundo, qualidade, cursor e placa de vídeo"));
            const dl = drawList();
            rectFill(dl, p0.x, p0.y, p0.x + w, p0.y + sh, if (hov) col.hover else col.input, S(8));
            drawTextF(dl, font_bold, 11, v2(p0.x + S(12), p0.y + S(10)), col.muted, tr("AVANÇADO"));
            const label = summary;
            const lw = textSizeF(font_regular, 12.5, label).x;
            c.ImDrawList_PushClipRect(dl, v2(p0.x + S(90), p0.y), v2(p0.x + w - S(10), p0.y + sh), true);
            drawTextF(dl, font_regular, 12.5, v2(@max(p0.x + S(90), p0.x + w - S(12) - lw), p0.y + S(9)), col.text, label);
            c.ImDrawList_PopClipRect(dl);
            c.igDummy(v2(0, S(9)));
        }
        if (a.share_adv) {

        fieldLabel("RESOLUÇÃO");
        _ = segmented("res", &.{ "Original", "1080p", "720p", "480p" }, &a.cfg.resolution, w);
        c.igDummy(v2(0, S(9)));

        fieldLabel("QUADROS POR SEGUNDO");
        var fps_preset: i32 = switch (a.cfg.fps) {
            0 => 0,
            15 => 1,
            30 => 2,
            60 => 3,
            else => -1,
        };
        if (segmented("fps", &.{ "Auto", "15", "30", "60" }, &fps_preset, w)) a.cfg.fps = switch (fps_preset) {
            0 => 0,
            1 => 15,
            2 => 30,
            else => 60,
        };
        c.igDummy(v2(0, S(4)));
        if (a.cfg.fps == 0) {
            pushFont(font_regular, 12.5);
            textColored(col.faint, tr("60 com a placa de vídeo, 30 sem (o PC fraco agradece)."));
            popFont();
        } else sliderStyled("##fps", &a.cfg.fps, 1, 60, "%d fps", w);
        c.igDummy(v2(0, S(9)));

        fieldLabel("QUALIDADE");
        const qname = if (a.cfg.quality < 40) tr("economia") else if (a.cfg.quality < 65) tr("equilibrada") else if (a.cfg.quality < 85) tr("alta") else tr("máxima");
        // estimativa de banda pra resolução escolhida (tela 1080p se "Original")
        const est_h: u32 = switch (a.cfg.resolution) {
            1 => 1080,
            2 => 720,
            3 => 480,
            else => 1080,
        };
        const est = sharer_mod.targetBitrate(est_h * 16 / 9, est_h, if (a.cfg.fps == 0) 30 else @intCast(std.math.clamp(a.cfg.fps, 1, 60)), @intCast(std.math.clamp(a.cfg.quality, 20, 100)));
        const mbit10 = (est + 50_000) / 100_000; // décimos de Mbit/s
        sliderStyled("##q", &a.cfg.quality, 20, 100, fmtZ("%d — {s} · até {d},{d} Mbit/s", .{ qname, mbit10 / 10, mbit10 % 10 }), w);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12);
        textColored(col.faint, tr("A taxa cai sozinha se a internet de alguém não aguentar, e volta a subir quando melhora."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(10)));

        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        c.igPushStyleColor_U32(c.ImGuiCol_CheckMark, col.white);
        _ = toggle(tr("Mostrar o cursor do mouse###cursor"), &a.cfg.cursor);
        _ = toggle(tr("Usar a placa de vídeo, se tiver###hardware"), &a.cfg.hardware);
        if (c.igIsItemHovered(0)) tooltipText(tr("NVIDIA; no Windows também AMD e Intel. Sem placa que sirva, vai pela CPU."));

        c.igPopStyleColor(2);
        } // avançado

        if (!sync.is_windows and a.n_sources > 0 and std.mem.startsWith(u8, std.mem.sliceTo(&a.sources[0].name, 0), "Escolher")) {
            c.igDummy(v2(0, S(8)));
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            pushFont(font_regular, 12.5);
            textColored(col.muted, tr("No Wayland o sistema abre um seletor pra escolher a tela ou janela. Na próxima vez ele lembra a escolha."));
            popFont();
            c.igPopTextWrapPos();
        }

        a.share_opts_h = c.igGetCursorPosY() + S(2); // altura de tudo (o próximo quadro usa)
        c.igEndChild();
        c.igPopStyleColor(1);
        c.igDummy(v2(0, S(14)));
        const bw = (w - S(10)) / 2;
        if (secondaryButton(tr("Cancelar###cancelshare"), v2(bw, S(42))) or c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            a.share_modal = false;
            c.igCloseCurrentPopup();
        }
        c.igSameLine(0, S(10));
        if (a.sharer != null) {
            const hb = (bw - S(10)) / 2;
            if (primaryButton(tr("Parar###parar"), v2(hb, S(42)), col.red, col.red_hover, col.red_hover)) {
                a.share_modal = false;
                c.igCloseCurrentPopup();
                a.stopSharing();
            }
            c.igSameLine(0, S(10));
            if (primaryButton(tr("Aplicar###aplicar"), v2(hb, S(42)), col.blurple, col.blurple_hover, col.blurple_active)) {
                a.share_modal = false;
                c.igCloseCurrentPopup();
                a.startSharing();
            }
        } else {
            const go = fmtZ("{s}   Começar a transmitir###golive", .{ic.circle});
            if (primaryButton(go, v2(bw, S(42)), col.blurple, col.blurple_hover, col.blurple_active)) {
                a.share_modal = false;
                c.igCloseCurrentPopup();
                a.startSharing();
                a.crop_on_start = a.crop_pick;
            }
        }
    }

    // ------------------------------------------------------- configurações

    fn drawSettingsModal(a: *App) void {
        _ = c.igOpenPopup_Str(tr("Configurações###configuracoes"), 0);
        const vp = c.igGetMainViewport();
        const mw = @min(S(800), vp.*.Size.x - S(24));
        const mh = @min(S(600), vp.*.Size.y - S(24));
        // aparece subindo e acendendo (uma vez, ao abrir)
        const appear = fx.enter(fx.idOf("##cfg-appear"), 0, 1, 13);
        c.igSetNextWindowPos(v2(vp.*.Pos.x + vp.*.Size.x / 2, vp.*.Pos.y + vp.*.Size.y / 2 + (1 - appear) * S(18)), c.ImGuiCond_Always, v2(0.5, 0.5));
        c.igSetNextWindowSize(v2(mw, mh), c.ImGuiCond_Always);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
        c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowRounding, S(12) * col.round);
        c.igPushStyleVar_Float(c.ImGuiStyleVar_Alpha, @max(0.05, appear));
        c.igPushStyleColor_U32(c.ImGuiCol_PopupBg, col.bg_main);
        c.igPushStyleColor_U32(c.ImGuiCol_ModalWindowDimBg, withAlpha(col.black, @intFromFloat(175 * appear)));
        defer {
            c.igPopStyleColor(2);
            c.igPopStyleVar(3);
        }
        if (!c.igBeginPopupModal(tr("Configurações###configuracoes"), null, c.ImGuiWindowFlags_NoTitleBar | c.ImGuiWindowFlags_NoResize | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoScrollbar | c.ImGuiWindowFlags_NoScrollWithMouse)) return;
        defer c.igEndPopup();

        // barra lateral: as páginas
        const nav_w = S(210);
        const wp = c.igGetWindowPos();
        const d = c.igGetWindowDrawList();
        const mr = S(12) * col.round;
        c.ImDrawList_AddRectFilled(d, wp, v2(wp.x + nav_w, wp.y + mh), col.bg_side, mr, c.ImDrawFlags_RoundTopLeft | c.ImDrawFlags_RoundBottomLeft);
        rectFill(d, wp.x + nav_w - S(1), wp.y, wp.x + nav_w, wp.y + mh, col.border, 0);
        c.ImDrawList_AddRect(d, wp, v2(wp.x + mw, wp.y + mh), col.border, mr, col.border_w, 0);
        fx.edgeLine(d, wp.x + mr, wp.x + mw - mr, wp.y, S(1.5), col.blurple, col.accent2);
        c.igSetCursorPos(v2(S(20), S(22)));
        pushFont(font_heading, 18);
        textColored(col.header, tr("Configurações"));
        popFont();
        var nav_y = S(64);
        const nav_top = nav_y;
        const pages = [_]struct { page: SettingsPage, icon: []const u8, name: [:0]const u8 }{
            .{ .page = .geral, .icon = ic.gear, .name = tr("Geral") },
            .{ .page = .aparencia, .icon = ic.palette, .name = tr("Aparência") },
            .{ .page = .voz, .icon = ic.mic, .name = tr("Voz") },
            .{ .page = .atalhos, .icon = ic.keyboard, .name = tr("Atalhos") },
            .{ .page = .camera, .icon = ic.video, .name = tr("Câmera") },
            .{ .page = .desempenho, .icon = ic.gauge, .name = tr("Desempenho") },
            .{ .page = .depuracao, .icon = ic.bug, .name = tr("Depuração") },
            .{ .page = .sobre, .icon = ic.info, .name = tr("Sobre") },
        };
        // a pílula da página escolhida desliza até ela
        {
            const ih = S(38);
            const sel_i: f32 = @floatFromInt(@intFromEnum(a.settings_page));
            const at = fx.smooth(fx.idOf("##cfg-pill"), sel_i, 18);
            const py = wp.y + nav_top + at * (ih + S(4));
            const px = wp.x + S(10);
            const pr = S(9) * col.round;
            if (col.glow > 0.01) fx.glow(d, px, py, px + nav_w - S(20), py + ih, pr, S(8), col.blurple, 0.22 * col.glow);
            fx.gradRect(d, px, py, px + nav_w - S(20), py + ih, mixCol(col.selected, col.blurple, 0.35), col.selected, pr, .horizontal);
            rectFill(d, px, py + S(9), px + S(3), py + ih - S(9), col.blurple, S(2));
        }
        for (pages) |pg| {
            c.igSetCursorPos(v2(S(10), nav_y));
            const p = c.igGetCursorScreenPos();
            const iw = nav_w - S(20);
            const ih = S(38);
            nav_y += ih + S(4);
            c.igPushID_Str(@tagName(pg.page).ptr);
            const clicked = c.igInvisibleButton(fmtZ("##cfg-{s}", .{@tagName(pg.page)}).ptr, v2(iw, ih), 0);
            const hk = fx.smooth(c.igGetItemID(), if (c.igIsItemHovered(0)) 1 else 0, 16);
            c.igPopID();
            const sel = a.settings_page == pg.page;
            if (!sel and hk > 0.01) rectFill(d, p.x, p.y, p.x + iw, p.y + ih, fa(col.hover, hk), S(9) * col.round);
            const tcol = if (sel) col.header else mixCol(col.muted, col.text, hk);
            drawTextF(d, font_regular, 14, v2(p.x + S(14), p.y + S(11)), if (sel) col.blurple else tcol, pg.icon);
            drawTextF(d, font_semibold, 14, v2(p.x + S(42), p.y + S(10)), tcol, pg.name);
            if (clicked and a.settings_page != pg.page) {
                a.settings_page = pg.page;
                // trocou de página: nenhuma captura de tecla fica pendurada
                a.ptt_capture = false;
                a.key_capture = null;
            }
        }
        // Fechar no pé da barra
        c.igSetCursorPos(v2(S(10), mh - S(56)));
        var close = primaryButton(tr("Fechar###fecharconfig"), v2(nav_w - S(20), S(40)), col.blurple, col.blurple_hover, col.blurple_active);
        // esperando uma tecla (apertar pra falar, atalho de clipe): o Esc só cancela isso
        const capturing = a.ptt_capture or a.key_capture != null;
        close = close or (!capturing and c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false));

        // a página escolhida (rola sozinha)
        c.igSetCursorPos(v2(nav_w, 0));
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(S(28), S(24)));
        if (c.igBeginChild_Str("##cfgpage", v2(mw - nav_w, mh), c.ImGuiChildFlags_AlwaysUseWindowPadding, 0)) {
            const w = mw - nav_w - S(56);
            const title = for (pages) |pg| {
                if (pg.page == a.settings_page) break pg.name;
            } else "";
            pushFont(font_heading, 21);
            textColored(col.header, title);
            popFont();
            c.igDummy(v2(0, S(12)));
            switch (a.settings_page) {
                .geral => a.settingsGeneral(w),
                .aparencia => a.settingsAppearance(w),
                .voz => a.settingsVoice(w),
                .atalhos => a.settingsShortcuts(w),
                .camera => a.settingsCamera(w),
                .desempenho => a.settingsPerformance(w),
                .depuracao => a.drawDebug(w),
                .sobre => a.settingsAbout(w),
            }
            c.igDummy(v2(0, S(16)));
        }
        c.igEndChild();
        c.igPopStyleVar(1);

        if (close) {
            config.save(&a.cfg);
            a.settings_modal = false;
            a.ptt_capture = false;
            a.key_capture = null;
            fx.reset(fx.idOf("##cfg-appear")); // da próxima vez aparece animando de novo
            c.igCloseCurrentPopup();
        }
    }

    fn settingsGeneral(a: *App, w: f32) void {
        fieldLabel("SEU NOME (vale na próxima vez que entrar numa sala)");
        _ = textField("##sname", "como a galera vai te ver", a.cfg.name[0 .. a.cfg.name.len - 1], w, false);
        c.igDummy(v2(0, S(10)));
        fieldLabel("IDIOMA");
        a.drawLanguage(@min(w, S(260)));
        c.igDummy(v2(0, S(12)));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        _ = toggle(tr("Mostrar estatísticas sempre (não só com o mouse em cima)###stats"), &a.cfg.stats_always);
        _ = toggle(tr("Notificações com o telinha em segundo plano (chat, ao vivo, quem entrou)###notif"), &a.cfg.notifications);
        _ = toggle(tr("Assistir sozinho quando só uma pessoa estiver ao vivo###autowatch"), &a.cfg.auto_watch);
        if (sync.is_windows and toggle(tr("Abrir links telinha:// no telinha###urlhandler"), &a.cfg.url_handler)) {
            if (a.cfg.url_handler) _ = urlproto.urlproto_register() else urlproto.urlproto_unregister();
        }
        if (build_options.repo.len > 0 or update.getState() != .idle) {
            if (toggle(tr("Avisar quando sair versão nova (pergunta ao GitHub ao abrir)###updates"), &a.cfg.check_updates) and a.cfg.check_updates)
                update.checkAsync(build_options.repo, version_string, i18n.english());
            const ust = update.getState();
            c.igSameLine(0, S(8));
            if (ust == .newer or ust == .downloading or ust == .installed or ust == .install_failed) {
                if (c.igSmallButton(tr("Ver a nova##upd"))) {
                    a.update_modal = true;
                    a.settings_modal = false;
                    c.igCloseCurrentPopup();
                }
            } else if (ust == .checking) {
                c.igTextDisabled("%s", tr("Procurando...").ptr);
            } else {
                if (c.igSmallButton(tr("Procurar agora##upd")))
                    update.checkAsync(build_options.repo, version_string, i18n.english());
            }
            if (a.cfg.check_updates) _ = toggle(tr("Instalar as versões novas sozinho (confere a assinatura antes)###updauto"), &a.cfg.update_auto);
        }
        if (toggle(tr("Clipes: guardar o finalzinho do que você assiste (pra salvar um clipe na hora)###clips"), &a.cfg.clips)) a.applyClips();
        // do lado se couber, senão embaixo
        const folder_w = textSizeF(font_regular, 15, tr("Abrir a pasta###clipsdir")).x + S(16);
        if (c.igGetContentRegionAvail().x - (c.igGetItemRectMax().x - c.igGetCursorScreenPos().x) > folder_w + S(8)) c.igSameLine(0, S(8));
        if (c.igSmallButton(tr("Abrir a pasta###clipsdir"))) a.openClipsFolder();
        c.igPopStyleColor(1);
        if (a.cfg.clips) {
            c.igDummy(v2(0, S(6)));
            fieldLabel("DURAÇÃO DO CLIPE");
            const secs = [_]i32{ 15, 30, 60, 120, 180 };
            var si: i32 = -1;
            for (secs, 0..) |x, i| {
                if (x == a.cfg.clip_secs) si = @intCast(i);
            }
            if (segmented("clipsecs", &.{ "15 s", "30 s", "1 min", "2 min", "3 min" }, &si, w)) {
                a.cfg.clip_secs = secs[@intCast(si)];
                clip.keep_secs.store(@intCast(a.cfg.clip_secs), .release);
                config.save(&a.cfg);
            }
            // ou qualquer duração (5 s a 10 min)
            c.igDummy(v2(0, S(4)));
            textColored(col.muted, tr("Outra duração (segundos):"));
            c.igSameLine(0, S(8));
            c.igSetNextItemWidth(S(110));
            var custom: c_int = a.cfg.clip_secs;
            if (c.igInputInt("##clipsecs_custom", &custom, 5, 30, 0)) {
                a.cfg.clip_secs = std.math.clamp(custom, 5, 600);
                clip.keep_secs.store(@intCast(a.cfg.clip_secs), .release);
                config.save(&a.cfg);
            }
            pushFont(font_regular, 12);
            textColored(col.faint, fmtZ("Usa até ~{d} MB de memória por transmissão assistida (depende da qualidade).", .{@divTrunc(a.cfg.clip_secs * 3, 4) + 4}));
            textColored(col.faint, tr("O atalho pra salvar clipe fica na página Atalhos."));
            popFont();
        }
    }

    fn settingsAppearance(a: *App, w: f32) void {
        fieldLabel("TEMA");
        c.igDummy(v2(0, S(4)));
        a.drawThemes(w);
        c.igDummy(v2(0, S(10)));
        // temas são arquivos .kdl: abrir a pasta, recarregar, criar o seu
        const bw = (w - S(16)) / 3;
        if (secondaryButton(fmtZ("{s}  Pasta dos temas###themedir", .{ic.folder}), v2(bw, S(36)))) a.openThemesDir();
        c.igSameLine(0, S(8));
        if (secondaryButton(fmtZ("{s}  Recarregar###themereload", .{ic.rotate}), v2(bw, S(36)))) {
            loadThemes();
            a.applyTheme();
            a.toast("Temas recarregados: {d} na lista.", .{theme.list.len}, false);
        }
        c.igSameLine(0, S(8));
        if (secondaryButton(fmtZ("{s}  Criar o meu a partir deste###themecopy", .{ic.pen}), v2(bw, S(36)))) a.copyThemeToFile();
        if (theme.n_load_errors > 0) {
            c.igDummy(v2(0, S(4)));
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            for (theme.load_errors[0..theme.n_load_errors]) |e| {
                pushFont(font_regular, 12.5);
                if (e.line > 0)
                    textColored(col.yellow, fmtZ("{s} {s}.kdl, linha {d}: {s}", .{ ic.warn, e.file, e.line, e.msg }))
                else
                    textColored(col.yellow, fmtZ("{s} {s}.kdl: {s}", .{ ic.warn, e.file, e.msg }));
                popFont();
            }
            c.igPopTextWrapPos();
        }
        c.igDummy(v2(0, S(16)));

        // leitura: a fonte (por cima da do tema) e o tamanho da letra
        fieldLabel("FONTE DO TEXTO");
        c.igDummy(v2(0, S(2)));
        var fi: i32 = if (theme.Font.fromName(config.getStr(&a.cfg.font_ui))) |f| @as(i32, @intFromEnum(f)) + 1 else 0;
        if (segmented("fontui", &.{ "A do tema", "Inter", "Atkinson", "Fira Code" }, &fi, w)) {
            config.setStr(&a.cfg.font_ui, if (fi == 0) "" else @as(theme.Font, @enumFromInt(fi - 1)).id());
            a.applyTheme();
            config.save(&a.cfg);
        }
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("A Atkinson Hyperlegible foi feita pra baixa visão: as letras parecidas (I, l, 1, O, 0) não se confundem."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(12)));
        fieldLabel("TAMANHO DA LETRA");
        c.igDummy(v2(0, S(2)));
        const sizes = [_]i32{ 90, 100, 112, 125, 140 };
        var si: i32 = 1;
        for (sizes, 0..) |z, k| {
            if (z == a.cfg.font_scale) si = @intCast(k);
        }
        if (segmented("fontscale", &.{ "Menor", "Normal", "Grande", "Maior", "Enorme" }, &si, w)) {
            a.cfg.font_scale = sizes[@intCast(si)];
            a.applyTheme();
            config.save(&a.cfg);
        }
        c.igDummy(v2(0, S(12)));
        fieldLabel("TAMANHO DA INTERFACE");
        c.igDummy(v2(0, S(2)));
        const zooms = [_]i32{ 80, 90, 100, 115, 130, 150 };
        var zi: i32 = 2;
        for (zooms, 0..) |z, k| {
            if (z == a.cfg.ui_zoom) zi = @intCast(k);
        }
        if (segmented("zoom", &.{ "80%", "90%", "100%", "115%", "130%", "150%" }, &zi, w)) {
            a.cfg.ui_zoom = zooms[@intCast(zi)];
            a.zoom_dirty = true;
            config.save(&a.cfg);
        }
        c.igDummy(v2(0, S(14)));
        if (toggle(tr("Reduzir movimento: nada desliza nem aparece aos poucos (acessibilidade)###reducemotion"), &a.cfg.reduce_motion)) {
            a.applyTheme();
            config.save(&a.cfg);
        }
        if (toggle(tr("Efeito CRT (linhas de tela antiga; o vídeo fica de fora)###crt"), &a.cfg.crt)) config.save(&a.cfg);
        if (toggle(tr("Clima da sala: o fundo muda de tom com a energia da sala (quieta, conversa, festa)###mood"), &a.cfg.mood)) config.save(&a.cfg);
        if (toggle(tr("Animações na tela inicial (param sozinhas com o telinha fora de foco)###anim"), &a.cfg.animations)) config.save(&a.cfg);
        if (toggle(tr("Mostrar os desenhos dos outros por cima das transmissões###showdraw"), &a.cfg.show_drawings)) config.save(&a.cfg);

        // a sala: onde fica o painel e a barra de controles
        c.igDummy(v2(0, S(16)));
        fieldLabel("LAYOUT DA SALA");
        c.igDummy(v2(0, S(2)));
        if (toggle(tr("Painel (chat e pessoas) do lado esquerdo do palco###cfg_swap"), &a.cfg.swap_sides)) config.save(&a.cfg);
        if (toggle(tr("Barra de controles recolhida (flutua por cima do vídeo)###cfg_mini"), &a.cfg.dock_mini)) config.save(&a.cfg);
        c.igDummy(v2(0, S(6)));
        fieldLabel("BARRA DE CONTROLES");
        var dside: i32 = a.cfg.dock_side;
        if (segmented("dockside", &.{ "Embaixo", "Na esquerda", "Na direita" }, &dside, w)) {
            a.cfg.dock_side = @intCast(dside);
            config.save(&a.cfg);
        }
        c.igDummy(v2(0, S(10)));
        if (secondaryButton(fmtZ("{s}  Fazer o tour da sala de novo###cfg_tour", .{ic.hand_pointer}), v2(@min(w, S(300)), S(36)))) {
            // na sala, começa agora; fora dela, na próxima sala
            a.cfg.tour_done = false;
            config.save(&a.cfg);
            if (a.screen == .room) {
                a.settings_modal = false;
                a.tour_on = true;
                a.tour_fresh = true;
                a.tour_step = 0;
            } else a.tour_offered = false;
        }
    }

    /// Tema da pasta temas/ em uso: confere se o arquivo mudou (salvou no
    /// editor) e aplica na hora. Tema embutido: nada a conferir.
    fn watchThemeFile(a: *App) void {
        if (theme.list.len == 0 or cur_theme >= theme.list.len) return;
        const t = &theme.list[cur_theme];
        if (t.path.len == 0) return;
        // olha o arquivo a cada 2 s só com a Aparência aberta, e uma vez quando
        // a janela volta ao foco (voltou do editor): parado, nada redesenha
        const focused = c.glfwGetWindowAttrib(a.window, c.GLFW_FOCUSED) != 0;
        const gained = focused and !a.theme_focused;
        a.theme_focused = focused;
        const polling = a.settings_modal and a.settings_page == .aparencia;
        const id_h = std.hash.Wyhash.hash(1, t.id);
        const fresh = id_h != a.theme_id_hash; // outro tema: só anota o conteúdo
        const now = c.igGetTime();
        if (!gained and !fresh) {
            if (!polling) return;
            if (now < a.theme_check_at) {
                redrawIn(a.theme_check_at - now);
                return;
            }
        }
        a.theme_check_at = now + 2;
        if (polling) redrawIn(2);
        a.theme_id_hash = id_h;
        if (fresh) a.theme_hash = 0;
        var ar = std.heap.ArenaAllocator.init(std.heap.c_allocator);
        defer ar.deinit();
        var pb: [800]u8 = undefined;
        const path = std.fmt.bufPrintZ(&pb, "{s}", .{t.path}) catch return;
        const data = theme.readSmallFile(ar.allocator(), path, 256 * 1024) orelse return;
        const h = std.hash.Wyhash.hash(0, data);
        if (a.theme_hash != 0 and h != a.theme_hash) {
            loadThemes();
            a.applyTheme();
            if (theme.n_load_errors > 0) {
                const e = theme.load_errors[0];
                a.toast("{s}.kdl: {s} (linha {d})", .{ e.file, e.msg, e.line }, true);
            }
        }
        a.theme_hash = h;
    }

    fn openThemesDir(a: *App) void {
        var db: [700]u8 = undefined;
        const dir = themesDir(&db);
        if (dir.len == 0) return;
        var zb: [710]u8 = undefined;
        const dz = std.fmt.bufPrintZ(&zb, "{s}", .{dir}) catch return;
        theme.makeDir(dz);
        if (!openPath(dir)) a.toast("Pasta dos temas: {s}", .{dir}, false);
    }

    /// O tema de agora vira um arquivo .kdl na pasta temas/ (todas as cores
    /// escritas): é só mudar e salvar, o telinha atualiza sozinho.
    fn copyThemeToFile(a: *App) void {
        if (theme.list.len == 0) return;
        const t = &theme.list[cur_theme];
        var db: [700]u8 = undefined;
        const dir = themesDir(&db);
        if (dir.len == 0) return;
        var zb: [710]u8 = undefined;
        theme.makeDir(std.fmt.bufPrintZ(&zb, "{s}", .{dir}) catch return);
        // nome livre: meu-<tema>, meu-<tema>-2...
        var ib: [64]u8 = undefined;
        var pb: [800]u8 = undefined;
        var n: u32 = 1;
        var id: []const u8 = "";
        var path: [:0]const u8 = "";
        while (n < 100) : (n += 1) {
            id = (if (n == 1) std.fmt.bufPrint(&ib, "meu-{s}", .{t.id}) else std.fmt.bufPrint(&ib, "meu-{s}-{d}", .{ t.id, n })) catch return;
            path = std.fmt.bufPrintZ(&pb, "{s}{s}{s}.kdl", .{ dir, if (sync.is_windows) "\\" else "/", id }) catch return;
            var probe = std.heap.ArenaAllocator.init(std.heap.c_allocator);
            defer probe.deinit();
            if (theme.readSmallFile(probe.allocator(), path, 1 << 20) == null) break;
        }
        var ar = std.heap.ArenaAllocator.init(std.heap.c_allocator);
        defer ar.deinit();
        const data = theme.toKdl(ar.allocator(), t, id) catch return;
        if (!theme.writeFile(path, data)) {
            a.toast("Não consegui escrever {s}", .{path}, true);
            return;
        }
        loadThemes();
        config.setStr(&a.cfg.theme, id);
        a.cfg.theme_picked = true;
        config.save(&a.cfg);
        a.applyTheme();
        a.toast("Tema copiado pra {s}.kdl: abra no editor, mude e salve (atualiza sozinho).", .{id}, false);
        _ = openPath(dir);
    }

    /// Linhas de tela antiga por cima da interface (menos nas transmissões).
    fn drawCrt(a: *App, size: c.ImVec2_c) void {
        if (!a.cfg.crt or a.cfg.eco) return;
        const d = c.igGetForegroundDrawList_ViewportPtr(c.igGetMainViewport());
        const dark = theme.luminance(col.bg_main) < 0.2;
        const line = withAlpha(col.black, if (dark) 46 else 18);
        const step = @max(2.0, S(3));
        var y: f32 = 0;
        while (y < size.y) : (y += step) {
            // pula os pedaços em cima das transmissões
            var x: f32 = 0;
            while (x < size.x) {
                var end = size.x;
                var skip_to: ?f32 = null;
                for (a.tile_rects[0..a.n_tile_rects]) |r| {
                    if (y < r.y0 or y >= r.y1 or r.x1 <= x) continue;
                    if (r.x0 <= x) {
                        skip_to = @max(skip_to orelse 0, r.x1);
                    } else end = @min(end, r.x0);
                }
                if (skip_to) |s| {
                    x = s;
                    continue;
                }
                c.ImDrawList_AddLine(d, v2(x, y), v2(end, y), line, 1, 0);
                x = end;
            }
        }
    }

    /// Passa a tecla escolhida pro microfone (no formato que o sistema lê de fora).
    fn applyPtt(a: *App) void {
        ptt.enabled.store(a.cfg.voice_ptt, .release);
        if (a.cfg.ptt_mouse >= 0) {
            ptt.configure(0, a.cfg.ptt_mouse);
            return;
        }
        var sc = a.cfg.ptt_scancode;
        if (sc == 0 and a.cfg.ptt_key > 0) sc = c.glfwGetKeyScancode(a.cfg.ptt_key);
        // Linux: o GLFW no Wayland dá o código do evdev; o X11 soma 8
        const key = if (!sync.is_windows and c.glfwGetPlatform() == c.GLFW_PLATFORM_WAYLAND) sc + 8 else sc;
        ptt.configure(key, -1);
    }

    /// Modificadores apertados agora, vistos pela janela (Ctrl/Shift/Alt, qualquer lado).
    fn uiMods(a: *App) u8 {
        var m: u8 = 0;
        if (c.glfwGetKey(a.window, c.GLFW_KEY_LEFT_CONTROL) == c.GLFW_PRESS or c.glfwGetKey(a.window, c.GLFW_KEY_RIGHT_CONTROL) == c.GLFW_PRESS) m |= config.mod_ctrl;
        if (c.glfwGetKey(a.window, c.GLFW_KEY_LEFT_SHIFT) == c.GLFW_PRESS or c.glfwGetKey(a.window, c.GLFW_KEY_RIGHT_SHIFT) == c.GLFW_PRESS) m |= config.mod_shift;
        if (c.glfwGetKey(a.window, c.GLFW_KEY_LEFT_ALT) == c.GLFW_PRESS or c.glfwGetKey(a.window, c.GLFW_KEY_RIGHT_ALT) == c.GLFW_PRESS) m |= config.mod_alt;
        return m;
    }

    fn isModKey(k: c_int) bool {
        return ownMod(k) != 0;
    }

    /// O modificador que a tecla é (Ctrl esq. = Ctrl...; 0 = tecla comum).
    fn ownMod(k: c_int) u8 {
        if (k == c.GLFW_KEY_LEFT_CONTROL or k == c.GLFW_KEY_RIGHT_CONTROL) return config.mod_ctrl;
        if (k == c.GLFW_KEY_LEFT_SHIFT or k == c.GLFW_KEY_RIGHT_SHIFT) return config.mod_shift;
        if (k == c.GLFW_KEY_LEFT_ALT or k == c.GLFW_KEY_RIGHT_ALT) return config.mod_alt;
        return 0;
    }

    /// Atalhos globais: a thread (de fora) ou a própria janela (com foco; o
    /// Wayland só deixa assim). Desligados, só o de ligar/desligar vale.
    fn pollHotkeys(a: *App) void {
        const focused = c.glfwGetWindowAttrib(a.window, c.GLFW_FOCUSED) != 0;
        const typing = c.igGetIO_Nil().*.WantTextInput;
        const mods = a.uiMods();
        inline for (@typeInfo(config.HotkeyId).@"enum".fields) |f| {
            const id: config.HotkeyId = @enumFromInt(f.value);
            const hk = a.cfg.hk[f.value];
            const allowed = a.cfg.hotkeys_on or id == .toggle;
            // digitando no chat, uma letra sozinha é texto, não atalho (a thread
            // de fora não sabe disso: o que ela viu é descartado aqui)
            const plain_typing = focused and typing and hk.mods == 0 and hk.mouse < 0;
            if (hotkey.take(f.value) and allowed and !plain_typing) a.runHotkey(id);
            // com foco: a janela vê a tecla (de fora e de dentro ao mesmo tempo é
            // o mesmo aperto; cada ação ignora repetição por 1 s onde importa)
            const bound = hk.key > 0 or hk.mouse >= 0;
            const own: u8 = if (hk.mouse < 0) ownMod(hk.key) else 0;
            const down = bound and focused and a.key_capture == null and !plain_typing and (mods & ~own) == hk.mods and
                (if (hk.mouse >= 0) c.glfwGetMouseButton(a.window, hk.mouse) == c.GLFW_PRESS else c.glfwGetKey(a.window, hk.key) == c.GLFW_PRESS);
            if (down and !a.hk_prev[f.value] and allowed) a.runHotkey(id);
            a.hk_prev[f.value] = down;
        }
    }

    /// O que cada atalho faz.
    /// O atalho `id` está ligado e é exatamente Ctrl + `key`?
    fn hotkeyIsCtrl(a: *const App, id: config.HotkeyId, key: c_int) bool {
        const hk = a.cfg.hk[@intFromEnum(id)];
        return a.cfg.hotkeys_on and hk.mouse < 0 and hk.key == key and hk.mods == config.mod_ctrl;
    }

    fn runHotkey(a: *App, id: config.HotkeyId) void {
        const now = c.igGetTime();
        switch (id) {
            .clip => a.clipHotkey(),
            .mic => {
                if (now - a.hk_last[0] < 0.15) return;
                a.hk_last[0] = now;
                if (a.screen == .room) a.toggleMic("atalho");
            },
            .deaf => {
                if (now - a.hk_last[1] < 0.15) return;
                a.hk_last[1] = now;
                if (a.screen == .room) a.toggleDeaf("atalho");
            },
            .share => {
                if (now - a.hk_last[2] < 1.0) return;
                a.hk_last[2] = now;
                if (a.screen != .room) return;
                if (a.sharer != null) a.stopSharing() else a.startSharing();
            },
            .print => {
                if (now - a.hk_last[3] < 1.0) return;
                a.hk_last[3] = now;
                a.printHotkey();
            },
            .toggle => {
                if (now - a.hk_last[4] < 0.15) return;
                a.hk_last[4] = now;
                a.cfg.hotkeys_on = !a.cfg.hotkeys_on;
                hotkey.setEnabled(a.cfg.hotkeys_on);
                config.save(&a.cfg);
                if (a.cfg.hotkeys_on) a.toast("Atalhos ligados.", .{}, false) else a.toast("Atalhos desligados (só o de ligar de novo continua valendo).", .{}, false);
            },
        }
    }

    /// Print pelo atalho: a transmissão em destaque (ou a primeira assistida).
    fn printHotkey(a: *App) void {
        var target: ?*View = null;
        for (a.views.items) |v| {
            if (a.focused != null and a.focused.? == v.stream) {
                target = v;
                break;
            }
            if (target == null) target = v;
        }
        const v = target orelse {
            a.toast("Nada pra printar: assista alguém.", .{}, true);
            return;
        };
        var nb: [64]u8 = undefined;
        a.savePrint(v, a.viewerName(v, &nb));
    }

    /// Nome de quem transmite essa view (vazio se já saiu).
    fn viewerName(a: *App, v: *View, nb: *[64]u8) []const u8 {
        var name: []const u8 = "";
        if (a.client) |cl| {
            cl.mutex.lock();
            for (cl.members.items) |*m| if (m.id == v.member()) {
                const n = @min(m.name_len, nb.len);
                @memcpy(nb[0..n], m.nameSlice()[0..n]);
                name = nb[0..n];
            };
            cl.mutex.unlock();
        }
        return name;
    }

    /// Com o telinha em foco, a interface também vê a tecla (o Wayland só deixa assim).
    fn pollPttKey(a: *App) void {
        if (!a.cfg.voice_ptt or a.ptt_capture) {
            ptt.ui_down.store(false, .release);
            return;
        }
        const focused = c.glfwGetWindowAttrib(a.window, c.GLFW_FOCUSED) != 0;
        const down = focused and if (a.cfg.ptt_mouse >= 0)
            c.glfwGetMouseButton(a.window, a.cfg.ptt_mouse) == c.GLFW_PRESS
        else
            a.cfg.ptt_key > 0 and c.glfwGetKey(a.window, a.cfg.ptt_key) == c.GLFW_PRESS;
        ptt.ui_down.store(down, .release);
    }

    /// Nome da tecla pra mostrar ("V", "F5", "Mouse 4").
    fn pttKeyName(a: *App, buf: []u8) []const u8 {
        return keyName(a.cfg.ptt_key, a.cfg.ptt_scancode, a.cfg.ptt_mouse, buf);
    }

    /// Com os modificadores na frente ("Ctrl+Shift+K").
    fn hotkeyName(hk: config.Hotkey, buf: []u8) []const u8 {
        if (hk.key <= 0 and hk.mouse < 0) return tr("nenhum");
        var kb: [32]u8 = undefined;
        const base = keyName(hk.key, hk.scancode, hk.mouse, &kb);
        return std.fmt.bufPrint(buf, "{s}{s}{s}{s}", .{
            if (hk.mods & config.mod_ctrl != 0) "Ctrl+" else "",
            if (hk.mods & config.mod_shift != 0) "Shift+" else "",
            if (hk.mods & config.mod_alt != 0) "Alt+" else "",
            base,
        }) catch "?";
    }

    fn keyName(k: i32, scancode: i32, mouse: i32, buf: []u8) []const u8 {
        if (mouse >= 0) return std.fmt.bufPrint(buf, "Mouse {d}", .{mouse + 1}) catch "?";
        if (k <= 0) return tr("nenhum");
        if (c.glfwGetKeyName(k, scancode)) |n| {
            const name = std.mem.span(n);
            if (name.len == 1) return std.fmt.bufPrint(buf, "{c}", .{std.ascii.toUpper(name[0])}) catch "?";
            return std.fmt.bufPrint(buf, "{s}", .{name}) catch "?";
        }
        if (k >= c.GLFW_KEY_F1 and k <= c.GLFW_KEY_F25) return std.fmt.bufPrint(buf, "F{d}", .{k - c.GLFW_KEY_F1 + 1}) catch "?";
        const special = [_]struct { k: c_int, n: []const u8 }{
            .{ .k = c.GLFW_KEY_SPACE, .n = tr("Espaço") },
            .{ .k = c.GLFW_KEY_LEFT_CONTROL, .n = tr("Ctrl esq.") },
            .{ .k = c.GLFW_KEY_RIGHT_CONTROL, .n = tr("Ctrl dir.") },
            .{ .k = c.GLFW_KEY_LEFT_ALT, .n = "Alt" },
            .{ .k = c.GLFW_KEY_RIGHT_ALT, .n = "AltGr" },
            .{ .k = c.GLFW_KEY_LEFT_SHIFT, .n = tr("Shift esq.") },
            .{ .k = c.GLFW_KEY_RIGHT_SHIFT, .n = tr("Shift dir.") },
            .{ .k = c.GLFW_KEY_CAPS_LOCK, .n = "Caps Lock" },
            .{ .k = c.GLFW_KEY_TAB, .n = "Tab" },
            .{ .k = c.GLFW_KEY_INSERT, .n = "Insert" },
            .{ .k = c.GLFW_KEY_HOME, .n = "Home" },
            .{ .k = c.GLFW_KEY_END, .n = "End" },
            .{ .k = c.GLFW_KEY_PAGE_UP, .n = "Page Up" },
            .{ .k = c.GLFW_KEY_PAGE_DOWN, .n = "Page Down" },
            .{ .k = c.GLFW_KEY_PAUSE, .n = "Pause" },
            .{ .k = c.GLFW_KEY_SCROLL_LOCK, .n = "Scroll Lock" },
        };
        for (special) |sp| if (sp.k == k) return sp.n;
        return i18n.bufPrint(buf, "tecla {d}", .{k}) catch "?";
    }

    /// Esperando a tecla nova: a primeira apertada (ou botão do meio/lateral do mouse).
    /// Uma tecla configurável (apertar pra falar, atalho de clipe).
    /// `mods` = null: sem modificadores (apertar pra falar: a tecla sozinha).
    const KeyRef = struct { key: *i32, scancode: *i32, mouse: *i32, mods: ?*u8 = null };

    /// Esperando a tecla nova: a primeira apertada (ou botão do meio/lateral do
    /// mouse), com os modificadores que estiverem segurados (Ctrl+Shift+K);
    /// um modificador apertado e solto sozinho vira o atalho ele mesmo.
    /// true = pegou; false = Esc (cancelou); null = ainda esperando.
    fn captureKey(a: *App, r: KeyRef) ?bool {
        if (c.igIsKeyPressed_Bool(c.ImGuiKey_Escape, false)) {
            a.capture_mod_seen = 0;
            return false;
        }
        var k: c_int = c.GLFW_KEY_SPACE;
        var mod_down: c_int = 0;
        while (k <= c.GLFW_KEY_LAST) : (k += 1) {
            if (k == c.GLFW_KEY_ESCAPE) continue;
            if (c.glfwGetKey(a.window, k) != c.GLFW_PRESS) continue;
            if (r.mods != null and isModKey(k)) {
                mod_down = k;
                continue;
            }
            r.key.* = k;
            r.scancode.* = c.glfwGetKeyScancode(k);
            r.mouse.* = -1;
            if (r.mods) |m| m.* = a.uiMods();
            a.capture_mod_seen = 0;
            return true;
        }
        for ([_]c_int{ 2, 3, 4 }) |btn| {
            if (c.glfwGetMouseButton(a.window, btn) == c.GLFW_PRESS) {
                r.key.* = 0;
                r.mouse.* = btn;
                if (r.mods) |m| m.* = a.uiMods();
                a.capture_mod_seen = 0;
                return true;
            }
        }
        if (mod_down != 0) {
            a.capture_mod_seen = mod_down;
        } else if (a.capture_mod_seen != 0) {
            // soltou o modificador sem outra tecla: ele é o atalho
            r.key.* = a.capture_mod_seen;
            r.scancode.* = c.glfwGetKeyScancode(a.capture_mod_seen);
            r.mouse.* = -1;
            if (r.mods) |m| m.* = 0;
            a.capture_mod_seen = 0;
            return true;
        }
        redrawIn(0.05);
        return null;
    }

    fn capturePttKey(a: *App) void {
        const got = a.captureKey(.{ .key = &a.cfg.ptt_key, .scancode = &a.cfg.ptt_scancode, .mouse = &a.cfg.ptt_mouse }) orelse return;
        a.ptt_capture = false;
        if (got) {
            a.applyPtt();
            config.save(&a.cfg);
        }
    }

    fn captureHotkey(a: *App, id: config.HotkeyId) void {
        const hk = &a.cfg.hk[@intFromEnum(id)];
        const got = a.captureKey(.{ .key = &hk.key, .scancode = &hk.scancode, .mouse = &hk.mouse, .mods = &hk.mods }) orelse return;
        a.key_capture = null;
        if (got) {
            a.applyHotkeys();
            config.save(&a.cfg);
        }
    }

    /// Tecla no formato que o sistema lê de fora (scancode no Windows, keycode do X11).
    fn globalKey(key: i32, scancode: i32) i32 {
        var sc = scancode;
        if (sc == 0 and key > 0) sc = c.glfwGetKeyScancode(key);
        // Linux: o GLFW no Wayland dá o código do evdev; o X11 soma 8
        return if (!sync.is_windows and c.glfwGetPlatform() == c.GLFW_PLATFORM_WAYLAND) sc + 8 else sc;
    }

    /// Passa todos os atalhos pra thread que lê de fora.
    fn applyHotkeys(a: *App) void {
        hotkey.setEnabled(a.cfg.hotkeys_on);
        for (a.cfg.hk, 0..) |hk, i| {
            if (hk.mouse >= 0) {
                hotkey.configure(i, 0, hk.mouse, hk.mods, 0);
            } else if (hk.key > 0) {
                hotkey.configure(i, globalKey(hk.key, hk.scancode), -1, hk.mods, ownMod(hk.key));
            } else hotkey.configure(i, 0, -1, 0, 0);
        }
    }

    /// Página de atalhos: liga/desliga geral e uma tecla (ou combinação) por ação.
    fn settingsShortcuts(a: *App, w: f32) void {
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Atalhos ligados###hkon"), &a.cfg.hotkeys_on)) {
            hotkey.setEnabled(a.cfg.hotkeys_on);
            config.save(&a.cfg);
        }
        c.igPopStyleColor(1);
        pushFont(font_regular, 12.5);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        if (!sync.is_windows and c.glfwGetPlatform() == c.GLFW_PLATFORM_WAYLAND)
            textColored(col.yellow, tr("No Wayland os atalhos só valem com o telinha em foco (o sistema não deixa ler o teclado de outro programa)."))
        else
            textColored(col.faint, tr("Valem com o jogo em foco. Clique na tecla e aperte a nova (pode ser combinação, tipo Ctrl+Shift+K, ou o botão do meio/laterais do mouse); Esc cancela."));
        c.igPopTextWrapPos();
        popFont();
        c.igDummy(v2(0, S(8)));
        const rows = [_]struct { id: config.HotkeyId, name: [:0]const u8, tag: [:0]const u8 }{
            .{ .id = .clip, .name = tr("Salvar clipe"), .tag = "clipkey" },
            .{ .id = .mic, .name = tr("Microfone liga/desliga"), .tag = "mickey" },
            .{ .id = .deaf, .name = tr("Surdo liga/desliga (não ouve ninguém)"), .tag = "deafkey" },
            .{ .id = .share, .name = tr("Transmitir a tela / parar"), .tag = "sharekey" },
            .{ .id = .print, .name = tr("Print da transmissão"), .tag = "printkey" },
            .{ .id = .toggle, .name = tr("Ligar/desligar todos os atalhos (vale sempre)"), .tag = "togglekey" },
        };
        const bw = @min(S(260), (w - S(8)) * 0.45);
        for (rows) |row| {
            const idx = @intFromEnum(row.id);
            if (a.key_capture == row.id) a.captureHotkey(row.id);
            pushFont(font_bold, 11.5);
            textColored(col.muted, row.name);
            popFont();
            var kb: [48]u8 = undefined;
            const capturing = a.key_capture == row.id;
            const label = if (capturing) fmtZ("{s}###{s}", .{ tr("Aperte a tecla ou combinação..."), row.tag }) else fmtZ("{s}  {s}###{s}", .{ tr("Tecla:"), hotkeyName(a.cfg.hk[idx], &kb), row.tag });
            if (secondaryButton(label, v2(bw, S(34)))) {
                a.key_capture = row.id;
                a.capture_mod_seen = 0;
            }
            c.igSameLine(0, S(8));
            if (secondaryButton(fmtZ("{s}###{s}off", .{ tr("Sem atalho"), row.tag }), v2(S(110), S(34)))) {
                a.cfg.hk[idx] = .{};
                if (a.key_capture == row.id) a.key_capture = null;
                a.applyHotkeys();
                config.save(&a.cfg);
            }
            c.igDummy(v2(0, S(4)));
        }
    }

    /// Atalho de clipe: a transmissão em destaque (ou a primeira assistida, ou a minha).
    fn clipHotkey(a: *App) void {
        const now = c.igGetTime();
        if (now - a.clip_key_last < 1.0) return; // o mesmo aperto visto de dois jeitos
        a.clip_key_last = now;
        var target: ?*View = null;
        for (a.views.items) |v| {
            if (v.clip == null) continue;
            if (a.focused != null and a.focused.? == v.stream) {
                target = v;
                break;
            }
            if (target == null) target = v;
        }
        if (target) |v| {
            var nb: [64]u8 = undefined;
            var name: []const u8 = "";
            if (a.client) |cl| {
                cl.mutex.lock();
                for (cl.members.items) |*m| if (m.id == v.member()) {
                    const n = @min(m.name_len, nb.len);
                    @memcpy(nb[0..n], m.nameSlice()[0..n]);
                    name = nb[0..n];
                };
                cl.mutex.unlock();
            }
            a.saveClip(v.clip.?, name);
        } else if (a.sharer) |sh| {
            if (sh.clip) |cb| a.saveClip(cb, tr("minha_tela"));
        } else a.toast("Nada pra clipar: assista alguém (ou transmita) com os clipes ligados.", .{}, true);
    }

    fn settingsVoice(a: *App, w: f32) void {
        fieldLabel("MODO");
        var mode: i32 = if (a.cfg.voice_ptt) 1 else 0;
        if (segmented("voicemode", &.{ "Detecção de voz", "Apertar pra falar" }, &mode, w)) {
            a.cfg.voice_ptt = mode == 1;
            a.applyPtt();
            config.save(&a.cfg);
        }
        if (a.cfg.voice_ptt) {
            c.igDummy(v2(0, S(6)));
            if (a.ptt_capture) a.capturePttKey();
            var kb: [32]u8 = undefined;
            const label = if (a.ptt_capture) fmtZ("{s}###pttkey", .{tr("Aperte a tecla (ou um botão lateral do mouse)...")}) else fmtZ("{s}  {s}###pttkey", .{ tr("Tecla:"), a.pttKeyName(&kb) });
            if (secondaryButton(label, v2(w, S(36)))) a.ptt_capture = true;
            pushFont(font_regular, 12.5);
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            if (!sync.is_windows and c.glfwGetPlatform() == c.GLFW_PLATFORM_WAYLAND)
                textColored(col.yellow, tr("No Wayland a tecla só vale com o telinha em foco (o sistema não deixa ler o teclado de outro programa)."))
            else if (!sync.is_windows and a.cfg.ptt_mouse >= 3)
                textColored(col.yellow, tr("Botão lateral do mouse no Linux só vale com o telinha em foco (o X não informa ele pra outros programas)."))
            else
                textColored(col.faint, tr("Vale com qualquer programa em foco (no jogo também). Clique no botão pra trocar a tecla."));
            c.igPopTextWrapPos();
            popFont();
        }
        c.igDummy(v2(0, S(12)));
        fieldLabel("MICROFONE");
        {
            const cur = config.getStr(&a.cfg.mic_device);
            const preview = if (cur.len == 0) tr("Padrão do sistema") else cur;
            c.igSetNextItemWidth(w);
            c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
            c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(8)));
            var changed = false;
            if (beginCombo("##mic", fmtZ("{s}", .{preview}).ptr, 0)) {
                if (c.igSelectable_Bool(tr("Padrão do sistema###micdefault"), cur.len == 0, 0, v2(0, 0))) {
                    config.setStr(&a.cfg.mic_device, "");
                    changed = true;
                }
                for (a.mic_names[0..a.n_mic_names], 0..) |*nm, i| {
                    const name = std.mem.sliceTo(nm, 0);
                    c.igPushID_Int(@intCast(i));
                    if (c.igSelectable_Bool(fmtZ("{s}", .{name}).ptr, std.mem.eql(u8, name, cur), 0, v2(0, 0))) {
                        config.setStr(&a.cfg.mic_device, name);
                        changed = true;
                    }
                    c.igPopID();
                }
                c.igEndCombo();
            }
            c.igPopStyleVar(1);
            c.igPopStyleColor(1);
            if (changed and a.mic != null) {
                a.stopMic();
                a.applyVoice("trocou o microfone");
            }
        }
        c.igDummy(v2(0, S(8)));
        fieldLabel("SENSIBILIDADE (quanto maior, mais fácil o microfone abrir)");
        const sens_before = a.cfg.voice_sensitivity;
        sliderStyled("##sens", &a.cfg.voice_sensitivity, 0, 100, "%d", w);
        if (sens_before != a.cfg.voice_sensitivity) if (a.mic) |m| m.setSensitivity(micSensitivity(&a.cfg));
        // volume do microfone: automático (voz baixa sobe) e manual
        c.igDummy(v2(0, S(8)));
        fieldLabel("VOLUME DO MICROFONE");
        const agc_before = a.cfg.mic_agc;
        const gain_before = a.cfg.mic_gain;
        _ = toggle(tr("Ganho automático: sua voz baixa sobe pra todo mundo ouvir###micagc"), &a.cfg.mic_agc);
        sliderStyled("##micgain", &a.cfg.mic_gain, 25, 300, "%d%%", w);
        if (agc_before != a.cfg.mic_agc or gain_before != a.cfg.mic_gain) if (a.mic) |m| m.setGain(a.cfg.mic_agc, @as(f32, @floatFromInt(a.cfg.mic_gain)) / 100);
        if (a.mic) |m| {
            // medidor: a barra fica verde quando o portão abre (sua voz está indo)
            const d = c.igGetWindowDrawList();
            const mp = c.igGetCursorScreenPos();
            const lvl = std.math.clamp(m.level() * 1.6, 0, 1);
            rectFill(d, mp.x, mp.y + S(4), mp.x + w, mp.y + S(10), col.input, S(3));
            rectFill(d, mp.x, mp.y + S(4), mp.x + w * lvl, mp.y + S(10), if (m.speaking.load(.monotonic)) col.green else col.faint, S(3));
            c.igDummy(v2(w, S(14)));
            // a barra só andava quando o mouse mexia (2 q/s): parecia que o mic
            // não pegava. Só com esta página aberta e o microfone ligado.
            redrawIn(1.0 / 30.0);
        } else {
            pushFont(font_regular, 12);
            textColored(col.faint, tr("Liga o microfone pra ver o medidor."));
            popFont();
        }
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        var reopen = toggle(tr("Supressão de ruído (tira ventilador, teclado, chiado)###noise"), &a.cfg.noise_suppression);
        reopen = toggle(tr("Cancelamento de eco (pra quem usa caixa de som em vez de fone)###echo"), &a.cfg.echo_cancellation) or reopen;
        _ = toggle(tr("Entrar na sala com o microfone ligado###micjoin"), &a.cfg.mic_on_join);
        _ = toggle(tr("Sons de aviso (alguém entrou/saiu, ao vivo, microfone)###sounds"), &a.cfg.sounds);
        c.igPopStyleColor(1);
        if (reopen and a.mic != null) {
            a.stopMic();
            a.applyVoice("configurações da voz");
        }
    }

    fn settingsCamera(a: *App, w: f32) void {
        {
            var changed = false;
            const cur = config.getStr(&a.cfg.camera_device);
            var preview: []const u8 = if (a.n_cams == 0) tr("Nenhuma câmera encontrada") else tr("A primeira que achar");
            for (a.cams[0..a.n_cams]) |*cd| {
                if (cur.len > 0 and std.mem.eql(u8, std.mem.sliceTo(&cd.id, 0), cur)) preview = std.mem.sliceTo(&cd.name, 0);
            }
            c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
            c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(8)));
            c.igSetNextItemWidth(w * 0.68);
            if (beginCombo("##camdev", fmtZ("{s}", .{preview}).ptr, 0)) {
                if (c.igSelectable_Bool(tr("A primeira que achar###camfirst"), cur.len == 0, 0, v2(0, 0))) {
                    config.setStr(&a.cfg.camera_device, "");
                    changed = true;
                }
                for (a.cams[0..a.n_cams], 0..) |*cd, i| {
                    const id = std.mem.sliceTo(&cd.id, 0);
                    c.igPushID_Int(@intCast(i));
                    if (c.igSelectable_Bool(fmtZ("{s}", .{std.mem.sliceTo(&cd.name, 0)}).ptr, std.mem.eql(u8, id, cur), 0, v2(0, 0))) {
                        config.setStr(&a.cfg.camera_device, id);
                        changed = true;
                    }
                    c.igPopID();
                }
                c.igEndCombo();
            }
            c.igSameLine(0, S(8));
            const res_names = [_][:0]const u8{ "480p", "720p", "1080p" };
            c.igSetNextItemWidth(w * 0.32 - S(8));
            if (beginCombo("##camres", res_names[@intCast(std.math.clamp(a.cfg.camera_res, 0, 2))].ptr, 0)) {
                for (res_names, 0..) |rn, i| {
                    if (c.igSelectable_Bool(rn.ptr, a.cfg.camera_res == i, 0, v2(0, 0))) {
                        a.cfg.camera_res = @intCast(i);
                        changed = true;
                    }
                }
                c.igEndCombo();
            }
            c.igPopStyleVar(1);
            c.igPopStyleColor(1);
            // câmera ligada: troca na hora, sem derrubar quem assiste
            if (changed) if (a.camera) |cam| cam.update(a.cameraSettings());
        }
    }

    fn settingsPerformance(a: *App, w: f32) void {
        // um interruptor só pra PC fraco (por cima das outras escolhas, que ficam guardadas)
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Modo econômico (PC fraco): interface a 30 q/s, sem animações nem efeitos###eco"), &a.cfg.eco)) {
            frame_cap_fps = uiCap(&a.cfg);
            a.applyTheme(); // as animações dos botões e painéis também param
            config.save(&a.cfg);
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Menos trabalho pra placa e pro processador enquanto você joga. O vídeo das transmissões continua no fps delas."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(12)));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Qualidade automática: baixa a resolução sozinho se o PC não der conta do fps###autoq"), &a.cfg.auto_quality)) {
            config.save(&a.cfg);
            if (a.sharer) |s| s.update(a.shareSettings());
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Quando a transmissão não consegue manter o fps escolhido, desce um degrau (1080p → 900p → 720p...) e volta sozinha quando sobrar folga."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(8)));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Cursor fora do vídeo: mexer o mouse com a tela parada não gera quadro nenhum###curapart"), &a.cfg.cursor_apart)) {
            config.save(&a.cfg);
            if (a.sharer) |s| s.update(a.shareSettings());
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Quem assiste desenha a seta. Só vale se todo mundo que assiste estiver nesta versão; o cursor não aparece nos clipes e gravações de quem assiste (gravando a própria tela, ele volta pro vídeo)."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(8)));
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Mandar no tamanho em que aparece pra quem assiste###viewsize"), &a.cfg.view_size)) {
            config.save(&a.cfg);
            if (a.sharer) |s| s.update(a.shareSettings());
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Se todo mundo está te vendo num quadradinho da grade, não precisa mandar 1080p: menos placa, menos rede pra todos. Volta na hora quando alguém amplia. Os seus clipes da própria tela saem no tamanho mandado."));
        popFont();
        c.igDummy(v2(0, S(18)));

        fieldLabel("LIMITE DE QUADROS DA INTERFACE");
        const caps = [_]i32{ 30, 60, 0 };
        var ci: i32 = 1;
        for (caps, 0..) |x, i| {
            if (x == a.cfg.ui_fps_cap) ci = @intCast(i);
        }
        if (segmented("fpscap", &.{ "30 q/s", "60 q/s", "O do monitor" }, &ci, w)) {
            a.cfg.ui_fps_cap = caps[@intCast(ci)];
            frame_cap_fps = uiCap(&a.cfg);
            config.save(&a.cfg);
        }
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("A interface só redesenha quando algo muda; isso limita quando muda muito (mouse mexendo, vídeo). Menos quadros = menos placa de vídeo."));
        popFont();
        c.igDummy(v2(0, S(18)));

        fieldLabel("ENCODER DA PLACA DE VÍDEO (vale na próxima transmissão)");
        var he: i32 = a.cfg.hw_effort;
        if (segmented("hweffort", &.{ "Leve", "Equilibrado", "Qualidade" }, &he, w)) {
            a.cfg.hw_effort = he;
            codec.setHwEffort(@intCast(he));
            config.save(&a.cfg);
        }
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Leve: menos trabalho na placa (bom pra jogar e transmitir junto), um pouco menos nítido. Qualidade: mais nítido, mais placa."));
        popFont();
        c.igDummy(v2(0, S(10)));
        if (toggle(tr("AV1 (experimental, NVIDIA RTX 40 em diante)###av1"), &a.cfg.av1)) {
            codec.av1_enabled.store(a.cfg.av1, .release);
            config.save(&a.cfg);
        }
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Mais nítido com a mesma banda. Só entra quando todo mundo que assiste decodifica AV1 (senão fica no HEVC/H.264); vale na próxima transmissão."));
        popFont();
        c.igDummy(v2(0, S(18)));

        fieldLabel("TESTAR MEU PC");
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Uns segundos medindo quanto esse computador aguenta pra transmitir e pra assistir, e a configuração sugerida."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(4)));
        const st = pctest.getState();
        const busy = st == .running or a.sharer != null;
        if (busy) c.igBeginDisabled(true);
        if (primaryButton(fmtZ("{s}  Testar meu PC###pctest", .{ic.gauge}), v2(S(200), S(38)), col.blurple, col.blurple_hover, col.blurple_active)) {
            if (pctest.start()) {
                a.pctest_logged = false;
                debuglog.line("teste do PC começou", .{});
            }
        }
        if (busy) c.igEndDisabled();
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        defer c.igPopTextWrapPos();
        if (a.sharer != null and st != .running) {
            pushFont(font_regular, 12.5);
            textColored(col.muted, tr("Pare de transmitir pra testar (o teste usa o processador todo por uns segundos)."));
            popFont();
        }
        c.igDummy(v2(0, S(6)));
        switch (st) {
            .idle => {},
            .running => {
                textColored(col.muted, fmtZ("Testando... {d}%", .{pctest.getProgress()}));
                redrawIn(0.2);
            },
            .failed => textColored(col.red, tr("O teste não conseguiu rodar.")),
            .done => {
                const r = pctest.getResult();
                const sug = pctest.suggest(&r);
                if (!a.pctest_logged) {
                    a.pctest_logged = true;
                    debuglog.line("teste do PC: CPU 1080p {d:.1} ms, 720p {d:.1} ms, conversão {d:.1} ms | placa {s} {d:.1} ms | decode CPU {d:.1} ms, {s} {d:.1} ms | sugestão {d}p {d} q/s placa={} (assistir até {d} q/s)", .{ r.sw1080_ms, r.sw720_ms, r.conv_ms, r.hwName(), r.hw1080_ms, r.dec_sw_ms, r.decHwName(), r.dec_hw_ms, sug.height, sug.fps, sug.hardware, sug.watch_fps });
                }
                pushFont(font_regular, 13);
                textColored(col.text, fmtZ("Transmitir na CPU (openh264): 1080p {d:.1} ms por quadro · 720p {d:.1} ms", .{ r.sw1080_ms, r.sw720_ms }));
                if (r.hw1080_ms > 0)
                    textColored(col.text, fmtZ("Transmitir na placa ({s}): 1080p {d:.1} ms por quadro", .{ r.hwName(), r.hw1080_ms }))
                else
                    textColored(col.text, tr("Transmitir na placa: esse PC não tem encoder de vídeo que o telinha use."));
                if (r.dec_hw_ms > 0)
                    textColored(col.text, fmtZ("Assistir 1080p: CPU {d:.1} ms por quadro · placa ({s}) {d:.1} ms", .{ r.dec_sw_ms, r.decHwName(), r.dec_hw_ms }))
                else
                    textColored(col.text, fmtZ("Assistir 1080p: CPU {d:.1} ms por quadro", .{r.dec_sw_ms}));
                popFont();
                c.igDummy(v2(0, S(6)));
                pushFont(font_semibold, 14);
                textColored(col.green, fmtZ("Sugestão: transmitir em {d}p a {d} q/s ({s})", .{ sug.height, sug.fps, if (sug.hardware) tr("na placa de vídeo") else tr("na CPU") }));
                popFont();
                pushFont(font_regular, 13);
                textColored(col.muted, fmtZ("Pra assistir, esse PC decodifica uns {d} q/s em 1080p.", .{sug.watch_fps}));
                popFont();
                c.igDummy(v2(0, S(4)));
                if (secondaryButton(tr("Usar a sugestão###pcuse"), v2(S(200), S(34)))) {
                    a.cfg.resolution = switch (sug.height) {
                        1080 => 1,
                        720 => 2,
                        else => 3,
                    };
                    a.cfg.fps = @intCast(sug.fps);
                    a.cfg.hardware = sug.hardware;
                    config.save(&a.cfg);
                    a.toast("Pronto: a próxima transmissão sai em {d}p a {d} q/s.", .{ sug.height, sug.fps }, false);
                }
            },
        }
    }

    fn settingsAbout(a: *App, w: f32) void {
        _ = a;
        const p = c.igGetCursorScreenPos();
        if (logo_tex == 0) gl.upload(&logo_tex, logo_rgba, 128, 128, gl.RGBA);
        c.ImDrawList_AddImage(c.igGetWindowDrawList(), texRef(logo_tex), p, v2(p.x + S(72), p.y + S(72)), v2(0, 0), v2(1, 1), col.white);
        drawTextF(c.igGetWindowDrawList(), font_bold, 22, v2(p.x + S(88), p.y + S(12)), col.header, fmtZ("telinha {s}", .{version_string}));
        drawTextF(c.igGetWindowDrawList(), font_regular, 13, v2(p.x + S(89), p.y + S(42)), col.muted, tr("compartilha a tela com a galera"));
        c.igDummy(v2(w, S(86)));
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 13);
        textColored(col.faint, fmtZ("protocolo v{d} · vídeo H.264 (NVENC/NVDEC, Media Foundation ou openh264) · voz Opus + RNNoise + SpeexDSP · criptografia X25519 + ChaCha20-Poly1305", .{proto.version}));
        c.igDummy(v2(0, S(8)));
        textColored(col.faint, tr("Atalhos: Ctrl+M microfone · Ctrl+D surdo · F11 tela cheia · duplo clique = modo cinema · Esc sai"));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(14)));
        fieldLabel("HISTÓRICO DE VERSÕES");
        drawChangelog(ownChangelog(), w, "hist", true);
    }

    /// Log de depuração: grava tudo num arquivo e manda (gofile.io ou webhook).
    /// "Por qual caminho o vídeo está passando" (placa ou CPU, e por quê):
    /// o que perguntar primeiro quando alguém diz que trava. Texto puro, só
    /// enquanto a página está aberta.
    fn videoPathText(a: *App, buf: []u8) []const u8 {
        var w: std.Io.Writer = .fixed(buf);
        const gs = struct {
            extern fn glGetString(name: c_uint) callconv(.c) ?[*:0]const u8;
        };
        const r = gs.glGetString(0x1F01);
        w.print("Desenho: {s} (cor das transmissões convertida {s})\n", .{ if (r) |x| std.mem.span(x) else "?", if (yuv_renderer != null) "na placa" else "na CPU" }) catch {};
        var eb: [256]u8 = undefined;
        w.print("Encoder da placa: {s}\n", .{sharer_mod.hwEncoderSummary(&eb)}) catch {};
        for ([_]?*Sharer{ a.sharer, a.camera }) |maybe| {
            const s = maybe orelse continue;
            w.print("{s}: captura {s}, encoder {s}, {d}x{d} a {d} q/s\n", .{ if (s.kind == proto.kind_camera) "Câmera" else "Transmitindo", s.backendSlice(), s.encoder_name, s.w, s.h, s.target_fps.load(.monotonic) }) catch {};
        }
        for (a.views.items) |v| {
            const why = std.mem.sliceTo(&v.decoder_why, 0);
            w.print("Assistindo {x}: {s} pelo {s}{s}{s}{s}\n", .{ v.stream, v.codec.name(), v.decoder_name, if (why.len > 0) " (na placa não: " else "", why, if (why.len > 0) ")" else "" }) catch {};
        }
        if (a.views.items.len > 0) w.print("Do decoder direto pra textura (NVIDIA): {s}\n", .{if (client_mod.gpu_interop.load(.acquire)) "sim" else "não"}) catch {};
        return w.buffered();
    }

    fn drawDebug(a: *App, w: f32) void {
        {
            fieldLabel("COMO O VÍDEO ESTÁ PASSANDO");
            var vb: [2048]u8 = undefined;
            const txt = a.videoPathText(&vb);
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            pushFont(font_regular, 12.5);
            var it = std.mem.splitScalar(u8, std.mem.trimEnd(u8, txt, "\n"), '\n');
            while (it.next()) |line| textColored(col.muted, fmtZ("{s}", .{line}));
            popFont();
            c.igPopTextWrapPos();
            if (secondaryButton(fmtZ("{s}  Copiar###vpathcopy", .{ic.copy}), v2(S(140), S(30)))) {
                var zb: [2049]u8 = undefined;
                const n = @min(txt.len, zb.len - 1);
                @memcpy(zb[0..n], txt[0..n]);
                zb[n] = 0;
                c.igSetClipboardText(@ptrCast(&zb));
                a.toast("Copiado.", .{}, false);
            }
            redrawIn(1.0); // muda quando a transmissão começa ou cai pro software
            c.igDummy(v2(0, S(8)));
        }
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        var on = debuglog.on();
        if (toggle(tr("Gravar log de depuração (desempenho, rede, vídeo, erros: tudo)###debuglog"), &on)) {
            if (on) {
                debuglog.start();
                if (debuglog.on()) a.logSystem() else a.toast("Não consegui criar o arquivo do log.", .{}, true);
            } else debuglog.stop();
            a.cfg.debug_log = debuglog.on();
            config.save(&a.cfg);
            a.debug_size_at = -10;
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        textColored(col.faint, tr("Liga, usa normalmente até o problema acontecer (fps caindo, travadas...) e manda o log. Ele tem nomes, endereços e as configurações, mas nenhuma senha."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(4)));
        // sala com --coletar-logs: o dono pode pegar o log sem pedir (desligável)
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        if (toggle(tr("Mandar meu log quando a sala pedir (salas que coletam logs)###sharelogs"), &a.cfg.share_logs)) {
            config.save(&a.cfg);
            if (!a.cfg.share_logs) a.stopAutoLog();
        }
        c.igPopStyleColor(1);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 12.5);
        const collecting = if (a.client) |cl| cl.isConnected() and cl.server_features & proto.srv_logs != 0 and a.server == null else false;
        const required = if (a.client) |cl| collecting and cl.server_features & proto.srv_logs_required != 0 else false;
        if (required)
            textColored(col.yellow, tr("Esta sala exige o log: ele fica gravando enquanto você está nela, e o dono pode pegar mesmo com isso desmarcado."))
        else if (collecting)
            textColored(if (a.cfg.share_logs) col.yellow else col.muted, if (a.cfg.share_logs) tr("Esta sala coleta logs: enquanto você está nela o log fica gravando, e o dono pode pegar.") else tr("Esta sala coleta logs, mas o seu não vai."))
        else
            textColored(col.faint, tr("Servidor dedicado com --coletar-logs: o app avisa ao entrar, grava o log enquanto você está lá e o dono pode pegar sem precisar te pedir."));
        popFont();
        c.igPopTextWrapPos();
        c.igDummy(v2(0, S(4)));

        const now = c.igGetTime();
        if (now - a.debug_size_at > 1.0) {
            a.debug_size = debuglog.fileSize();
            a.debug_size_at = now;
        }
        if (debuglog.on()) redrawIn(1.0); // tamanho subindo
        var pb: [600]u8 = undefined;
        const p = debuglog.path(&pb) orelse "?";
        pushFont(font_regular, 12.5);
        // só o nome (o caminho inteiro não cabe; fica na dica)
        if (a.debug_size == 0)
            textColored(col.muted, fmtZ("{s} (vazio)", .{debuglog.file_name}))
        else
            textColored(col.muted, fmtZ("{s} ({d:.1} MB)", .{ debuglog.file_name, @as(f64, @floatFromInt(a.debug_size)) / (1024 * 1024) }));
        popFont();
        if (c.igIsItemHovered(0)) tooltipText(p);
        c.igDummy(v2(0, S(2)));
        const bw = (w - S(8)) / 2;
        if (secondaryButton(fmtZ("{s}  Abrir pasta###dbgdir", .{ic.folder}), v2(bw, S(34)))) {
            var db: [512]u8 = undefined;
            if (config.dirPath(&db)) |dir| _ = openPath(dir);
        }
        c.igSameLine(0, S(8));
        if (secondaryButton(tr("Apagar log###dbgclear"), v2(bw, S(34)))) {
            debuglog.clear();
            if (debuglog.on()) a.logSystem();
            a.debug_size_at = -10;
        }
        c.igDummy(v2(0, S(8)));

        fieldLabel("MANDAR O LOG");
        c.igDummy(v2(0, S(2)));
        var via = a.cfg.debug_send;
        if (segmented("dbgvia", &.{ "gofile.io (gera um link)", "Webhook (Discord etc.)", "Pro dono da sala" }, &via, w)) {
            a.cfg.debug_send = via;
            config.save(&a.cfg);
        }
        const method: debuglog.Method = switch (a.cfg.debug_send) {
            1 => .webhook,
            2 => .room,
            else => .gofile,
        };
        const in_room = if (a.client) |cl| cl.isConnected() else false;
        if (method == .room) {
            c.igDummy(v2(0, S(4)));
            pushFont(font_regular, 12.5);
            c.igPushTextWrapPos(c.igGetCursorPosX() + w);
            if (!in_room)
                textColored(col.yellow, tr("Entre numa sala pra mandar o log pro dono dela (quem tem a coroa)."))
            else if (a.server != null)
                textColored(col.muted, tr("Você é o dono desta sala: quem mandar o log por aqui, ele chega no seu PC (pasta logs-recebidos)."))
            else
                textColored(col.muted, tr("O log vai pela própria sala, direto pra quem tem a coroa. Servidor dedicado com --logs também guarda uma cópia."));
            c.igPopTextWrapPos();
            popFont();
        }
        c.igDummy(v2(0, S(4)));
        if (method == .webhook) {
            // escondido: a URL é a chave do canal (e a tela pode estar sendo transmitida)
            if (textField("##dbghook", "https://discord.com/api/webhooks/...", a.cfg.debug_webhook[0 .. a.cfg.debug_webhook.len - 1], w, true)) config.save(&a.cfg);
            if (c.igIsItemDeactivatedAfterEdit()) config.save(&a.cfg);
            c.igDummy(v2(0, S(4)));
        }
        const st = debuglog.sendState();
        const hook = config.getStr(&a.cfg.debug_webhook);
        const can = a.debug_size > 0 and st != .sending and switch (method) {
            .gofile => true,
            .webhook => debuglog.validUrl(hook),
            .room => in_room and a.server == null,
        };
        if (!can) c.igBeginDisabled(true);
        if (primaryButton(fmtZ("{s}  Enviar log###dbgsend", .{ic.send}), v2(w, S(38)), col.blurple, col.blurple_hover, col.blurple_active)) {
            a.debug_sent_via = method;
            debuglog.send(method, hook, config.getStr(&a.cfg.name)) catch |e| switch (e) {
                error.BadUrl => a.toast("Link do webhook inválido (tem que começar com https://).", .{}, true),
                error.Busy => {},
                error.OutOfMemory => a.toast("Sem memória.", .{}, true),
            };
        }
        if (!can) c.igEndDisabled();
        if (method == .webhook and hook.len > 0 and !debuglog.validUrl(hook)) {
            pushFont(font_regular, 12.5);
            textColored(col.red, tr("Link do webhook inválido (tem que começar com https://)."));
            popFont();
        }

        var rb: [512]u8 = undefined;
        const res = debuglog.sendResult(&rb);
        c.igPushTextWrapPos(c.igGetCursorPosX() + w);
        pushFont(font_regular, 13);
        switch (st) {
            .idle => {},
            .sending => {
                textColored(col.muted, tr("Enviando o log..."));
                redrawIn(0.25);
            },
            .failed => {
                var eb: [300]u8 = undefined;
                textColored(col.red, fmtZ("Não consegui enviar: {s}", .{i18n.dynamic(res, &eb)}));
            },
            .done => if (a.debug_sent_via == .webhook) {
                textColored(col.green, tr("Log enviado pro webhook."));
            } else if (a.debug_sent_via == .room) {
                const saved_only = std.mem.eql(u8, res, room_log_saved);
                textColored(col.green, if (saved_only) tr("O servidor da sala guardou o log (ninguém com a coroa estava na sala agora).") else tr("Log entregue pro dono da sala."));
            } else {
                textColored(col.green, tr("Pronto! Manda esse link pra quem vai olhar o log:"));
                var lz: [520]u8 = undefined;
                const link = std.fmt.bufPrintZ(&lz, "{s}", .{res}) catch "";
                pushFont(font_semibold, 13.5);
                textColored(col.header, link);
                popFont();
                if (secondaryButton(fmtZ("{s}  Copiar link###dbgcopy", .{ic.copy}), v2(bw, S(32)))) {
                    c.igSetClipboardText(link.ptr);
                    a.toast("Link copiado.", .{}, false);
                }
                c.igSameLine(0, S(8));
                if (secondaryButton(fmtZ("{s}  Abrir###dbgopen", .{ic.link}), v2(bw, S(32)))) _ = openPath(link);
            },
        }
        popFont();
        c.igPopTextWrapPos();

        // relatório de travamento (o app oferece mandar ao abrir; aqui dá pra mandar depois)
        c.igDummy(v2(0, S(16)));
        fieldLabel("RELATÓRIO DE TRAVAMENTO");
        pushFont(font_regular, 13);
        if (crash.pending()) {
            textColored(col.text, tr("Tem um relatório do último travamento, ainda não mandado."));
            popFont();
            c.igDummy(v2(0, S(2)));
            if (secondaryButton(fmtZ("{s}  Mandar o relatório###crashsend", .{ic.send}), v2(S(220), S(34)))) a.sendCrashReport();
        } else {
            textColored(col.muted, tr("Nenhum travamento registrado."));
            popFont();
        }
    }
    /// Tema: um cartãozinho com as cores de cada um (troca na hora).
    fn drawThemes(a: *App, w: f32) void {
        const id = config.getStr(&a.cfg.theme);
        const custom_on = std.mem.eql(u8, id, theme.custom_id);
        const n = theme.list.len;
        const cur: usize = if (custom_on) n else theme.find(id);
        const per_row: usize = if (w > S(640)) 3 else 2;
        const gap = S(10);
        const cw = (w - gap * @as(f32, @floatFromInt(per_row - 1))) / @as(f32, @floatFromInt(per_row));
        const ch = S(104);
        const custom_base = theme.decodeBase(config.getStr(&a.cfg.custom_theme));
        var i: usize = 0;
        while (i <= n) : (i += 1) {
            if (i % per_row != 0) c.igSameLine(0, gap);
            const t: ?*const theme.Theme = if (i < n) &theme.list[i] else null;
            var lb: [72]u8 = undefined;
            const label = std.fmt.bufPrintZ(&lb, "##tema-{s}", .{if (t) |x| x.id else theme.custom_id}) catch "##tema";
            const pal = if (t) |x| x.pal else theme.derive(custom_base);
            const name = if (t) |x| x.displayName(i18n.english()) else tr("Personalizado");
            var fb: [64]u8 = undefined;
            const fonts_t: []const u8 = if (t) |x|
                (if (x.font_heading != x.font_ui) std.fmt.bufPrint(&fb, "{s} + {s}", .{ x.font_ui.label(), x.font_heading.label() }) catch "" else x.font_ui.label())
            else
                tr("as suas cores");
            const user = if (t) |x| x.path.len > 0 else false;
            if (themeCard(label, pal, name, fonts_t, user, cw, ch, i == cur) and i != cur) {
                const new_id = if (t) |x| x.id else theme.custom_id;
                config.setStr(&a.cfg.theme, new_id);
                a.cfg.theme_picked = true;
                a.theme_dirty = true; // aplica no começo do próximo quadro (fora das janelas abertas)
                config.save(&a.cfg);
            }
            if (c.igIsItemHovered(0)) if (t) |x| {
                const desc = x.displayDescription(i18n.english());
                if (desc.len > 0) tooltipText(fmtZ("{s}{s}{s}", .{ desc, if (user) "\n" else "", if (user) x.path else "" }));
            };
        }
        if (custom_on) a.drawCustomTheme(w);
    }

    /// Miniatura do tema nas cores, cantos e brilho dele: a barra de cima com a
    /// borda neon, o painel, uma "telinha" com moldura e os botões. true = clicou.
    fn themeCard(label: [:0]const u8, pal: theme.Palette, name: []const u8, fonts_t: []const u8, user: bool, cw: f32, ch: f32, selected: bool) bool {
        const d = drawList();
        const p = c.igGetCursorScreenPos();
        const clicked = c.igInvisibleButton(label.ptr, v2(cw, ch), 0);
        const hov = c.igIsItemHovered(0);
        const k = fx.smooth(c.igGetItemID(), if (hov) 1 else 0, 14);
        const sk = fx.smooth(fx.idMix(c.igGetItemID(), 3), if (selected) 1 else 0, 12);
        const r = S(8) * pal.round;
        const lift = S(2) * k;
        const y0 = p.y - lift;
        if (sk > 0.01 and pal.glow > 0.01) fx.glow(d, p.x, y0, p.x + cw, y0 + ch, r, S(10), pal.blurple, 0.35 * sk * @max(pal.glow, 0.4));
        fx.shadow(d, p.x, y0, p.x + cw, y0 + ch, r, S(8), withAlpha(col.black, @intFromFloat(60 + 60 * k)));
        // fundo (degradê do tema) e painel da esquerda
        c.ImDrawList_PushClipRect(d, v2(p.x, y0), v2(p.x + cw, y0 + ch), true);
        fx.gradRect(d, p.x, y0, p.x + cw, y0 + ch, pal.home_grad[0], pal.home_grad[1], r, .diagonal);
        rectFill(d, p.x, y0, p.x + S(22), y0 + ch, pal.bg_side, 0);
        // barra de cima com a borda neon
        rectFill(d, p.x + S(22), y0, p.x + cw, y0 + S(16), pal.bg_dark, 0);
        fx.edgeLine(d, p.x + S(22), p.x + cw, y0 + S(16), S(1.5), pal.blurple, pal.accent2);
        // a "telinha": moldura, brilho e botões
        const sx0 = p.x + S(32);
        const sy0 = y0 + S(24);
        const sx1 = p.x + cw - S(12);
        const sy1 = y0 + ch - S(32);
        rectFill(d, sx0, sy0, sx1, sy1, pal.bg_main, S(4) * pal.round);
        c.ImDrawList_AddRect(d, v2(sx0, sy0), v2(sx1, sy1), withAlpha(pal.blurple, 140), S(4) * pal.round, S(1), 0);
        fx.gradRect(d, sx0 + S(8), sy1 - S(12), sx0 + S(54), sy1 - S(5), pal.blurple, pal.accent2, S(3) * pal.round, .horizontal);
        rectFill(d, sx0 + S(58), sy1 - S(12), sx0 + S(72), sy1 - S(5), pal.green, S(3) * pal.round);
        rectFill(d, sx0 + S(76), sy1 - S(12), sx0 + S(90), sy1 - S(5), pal.live, S(3) * pal.round);
        c.ImDrawList_PopClipRect(d);
        // nome, fontes e "seu"
        drawTextF(d, font_semibold, 13.5, v2(p.x + S(32), y0 + ch - S(27)), pal.header, name);
        drawTextF(d, font_regular, 11, v2(p.x + S(32), y0 + ch - S(13) - S(1)), pal.muted, fonts_t);
        if (user) {
            const tb = tr("SEU");
            const ts = textSizeF(font_bold, 9.5, tb);
            const bx = p.x + cw - ts.x - S(18);
            rectFill(d, bx, y0 + S(3), bx + ts.x + S(10), y0 + S(13), pal.blurple, S(3));
            drawTextF(d, font_bold, 9.5, v2(bx + S(5), y0 + S(3)), theme.textOn(pal.blurple), tb);
        }
        const border = mixCol(mixCol(withAlpha(col.text, 30), col.muted, k), col.blurple, sk);
        c.ImDrawList_AddRect(d, v2(p.x, y0), v2(p.x + cw, y0 + ch), border, r, S(1) + S(1) * sk, 0);
        if (selected) {
            const cx = p.x + cw - S(13);
            const cy = y0 + ch - S(15);
            c.ImDrawList_AddCircleFilled(d, v2(cx, cy), S(8), col.blurple, 0);
            const ts = textSizeF(font_regular, 10, ic.check);
            drawTextF(d, font_regular, 10, v2(cx - ts.x / 2, cy - ts.y / 2), theme.textOn(col.blurple), ic.check);
        }
        return clicked;
    }

    /// Salva daqui a pouco (mudança contínua, tipo arrastar uma cor: uma escrita só no fim).
    fn saveSoon(a: *App) void {
        a.save_at = c.igGetTime() + 0.8;
        redrawIn(0.85);
    }

    /// O arquivo CSS do tema mudou: as cores novas vão pro tema personalizado.
    fn takeCssFile(a: *App) bool {
        const b = cssfile.take() orelse return false;
        var eb: [96]u8 = undefined;
        config.setStr(&a.cfg.custom_theme, theme.encodeBase(b, &eb));
        config.save(&a.cfg);
        return std.mem.eql(u8, config.getStr(&a.cfg.theme), theme.custom_id);
    }

    fn applyTheme(a: *App) void {
        fx.reduce_motion = a.cfg.reduce_motion or a.cfg.eco;
        setTheme(config.getStr(&a.cfg.theme), config.getStr(&a.cfg.custom_theme), config.getStr(&a.cfg.font_ui), a.cfg.font_scale);
    }

    /// Tema personalizado: as cores base (o resto sai delas), colar um CSS
    /// (as variáveis do :root) ou copiar o tema como CSS.
    fn drawCustomTheme(a: *App, w: f32) void {
        var b = theme.decodeBase(config.getStr(&a.cfg.custom_theme));
        var changed = false;
        c.igDummy(v2(0, S(8)));
        const fields = [_]struct { v: *u24, name: [:0]const u8, id: [:0]const u8 }{
            .{ .v = &b.bg, .name = tr("Fundo"), .id = "##cbg" },
            .{ .v = &b.side, .name = tr("Painéis"), .id = "##cside" },
            .{ .v = &b.accent, .name = tr("Destaque"), .id = "##caccent" },
            .{ .v = &b.accent2, .name = tr("Destaque (mouse em cima)"), .id = "##caccent2" },
            .{ .v = &b.text, .name = tr("Texto"), .id = "##ctext" },
            .{ .v = &b.ok, .name = tr("Verde"), .id = "##cok" },
            .{ .v = &b.danger, .name = tr("Vermelho"), .id = "##cdanger" },
        };
        const colw = (w - S(12)) / 2;
        for (fields, 0..) |fld, i| {
            if (i % 2 == 1) c.igSameLine(0, S(12));
            var rgbf = [3]f32{
                @as(f32, @floatFromInt((fld.v.* >> 16) & 0xff)) / 255,
                @as(f32, @floatFromInt((fld.v.* >> 8) & 0xff)) / 255,
                @as(f32, @floatFromInt(fld.v.* & 0xff)) / 255,
            };
            c.igBeginGroup();
            if (c.igColorEdit3(fld.id.ptr, &rgbf, c.ImGuiColorEditFlags_NoInputs | c.ImGuiColorEditFlags_NoLabel)) {
                var out: u24 = 0;
                for (rgbf) |x| out = (out << 8) | @as(u24, @intFromFloat(std.math.clamp(@round(x * 255), 0, 255)));
                fld.v.* = out;
                changed = true;
            }
            c.igSameLine(0, S(8));
            textColored(col.text, fld.name);
            c.igEndGroup();
            if (i % 2 == 0) {
                // a outra coluna começa na metade
                c.igSameLine(colw, 0);
                c.igDummy(v2(0, 0));
            }
        }
        c.igNewLine();
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        changed = toggle(tr("Cantos retos###csquare"), &b.square) or changed;
        c.igSameLine(0, S(16));
        changed = toggle(tr("Fonte monoespaçada (Fira Code)###cmono"), &b.mono) or changed;
        c.igPopStyleColor(1);
        c.igDummy(v2(0, S(6)));
        const bw = (w - S(8)) / 2;
        if (secondaryButton(fmtZ("{s}  Colar CSS###csspaste", .{ic.copy}), v2(bw, S(34)))) {
            const cb_text: [*c]const u8 = c.igGetClipboardText();
            const text = if (cb_text != null) std.mem.span(cb_text) else "";
            if (theme.parseCss(text)) |nb| {
                b = nb;
                changed = true;
                a.toast("Tema montado a partir do CSS.", .{}, false);
            } else a.toast("Não achei as cores no CSS copiado (precisa das variáveis do :root, tipo --bg: #050505).", .{}, true);
        }
        c.igSameLine(0, S(8));
        if (secondaryButton(fmtZ("{s}  Copiar como CSS###csscopy", .{ic.copy}), v2(bw, S(34)))) {
            var cb: [512:0]u8 = undefined;
            const css = theme.toCss(b, cb[0..511]);
            cb[css.len] = 0;
            c.igSetClipboardText(&cb);
            a.toast("Tema copiado como CSS.", .{}, false);
        }
        if (changed) {
            var eb: [96]u8 = undefined;
            config.setStr(&a.cfg.custom_theme, theme.encodeBase(b, &eb));
            a.theme_dirty = true;
            a.saveSoon(); // arrastando a cor muda a cada quadro: salva quando parar
        }

        // arquivo CSS: as cores vêm dele e acompanham quando ele é salvo
        c.igDummy(v2(0, S(10)));
        fieldLabel("ARQUIVO CSS (atualiza sozinho quando você salva o arquivo)");
        const pw = w - S(110) - S(8);
        const enter = textField("##csspath", "/caminho/do/tema.css", a.cfg.custom_css[0 .. a.cfg.custom_css.len - 1], pw, false);
        c.igSameLine(0, S(8));
        const watching = cssfile.getStatus() != .off;
        const use = secondaryButton(if (watching) tr("Parar###cssfile") else tr("Usar###cssfile"), v2(S(110), S(36)));
        if (use and watching) {
            cssfile.watch("");
            config.setStr(&a.cfg.custom_css, "");
            config.save(&a.cfg);
        } else if (enter or use) {
            const p = std.mem.trim(u8, config.getStr(&a.cfg.custom_css), " \"'");
            var pb2: [512]u8 = undefined;
            @memcpy(pb2[0..p.len], p);
            config.setStr(&a.cfg.custom_css, pb2[0..p.len]);
            config.save(&a.cfg);
            cssfile.watch(pb2[0..p.len]);
            if (a.takeCssFile()) a.theme_dirty = true;
        }
        pushFont(font_regular, 12.5);
        switch (cssfile.getStatus()) {
            .off => textColored(col.faint, tr("Cole o caminho de um .css com variáveis no :root (--bg, --accent...).")),
            .ok => textColored(col.green, tr("Usando o arquivo: salvou, mudou aqui.")),
            .missing => textColored(col.red, tr("Não achei o arquivo.")),
            .no_colors => textColored(col.red, tr("O arquivo não tem as cores (variáveis do :root, tipo --bg: #050505).")),
        }
        popFont();
    }

    /// Idioma da interface (troca na hora).
    fn drawLanguage(a: *App, w: f32) void {
        const cur = config.getStr(&a.cfg.language);
        const sel: usize = if (std.mem.eql(u8, cur, "pt")) 1 else if (std.mem.eql(u8, cur, "en")) 2 else 0;
        // Português e English sempre na própria língua
        const labels = [_][:0]const u8{ tr("Automático###lang0"), "Português###lang1", "English###lang2" };
        const values = [_][]const u8{ "auto", "pt", "en" };
        c.igSetNextItemWidth(w);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(4)));
        defer {
            c.igPopStyleVar(1);
            c.igPopStyleColor(1);
        }
        const open = beginCombo("##lang", fmtZ("{s}  {s}", .{ ic.globe, labels[sel] }).ptr, 0);
        if (c.igIsItemHovered(0)) tooltipText(tr("Idioma / Language"));
        if (!open) return;
        defer c.igEndCombo();
        for (labels, values, 0..) |lb, v, i| {
            if (!c.igSelectable_Bool(lb.ptr, sel == i, 0, v2(0, 0))) continue;
            config.setStr(&a.cfg.language, v);
            i18n.set(i18n.resolve(v));
            config.save(&a.cfg);
        }
    }

    /// igBeginCombo com rótulo pro modo de testes (o ImGui não registra o do combo).
    fn beginCombo(id: [:0]const u8, preview: [*c]const u8, flags: c_int) bool {
        const iid = c.igGetID_Str(id.ptr);
        const open = c.igBeginCombo(id.ptr, preview, flags);
        if (qa.enabled()) c.qa_label(iid, id.ptr);
        return open;
    }

    fn sliderStyled(id: [:0]const u8, v: *i32, min: i32, max: i32, f: [:0]const u8, w: f32) void {
        c.igSetNextItemWidth(w);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBg, col.input);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBgHovered, col.hover);
        c.igPushStyleColor_U32(c.ImGuiCol_FrameBgActive, col.hover);
        c.igPushStyleColor_U32(c.ImGuiCol_SliderGrab, col.blurple);
        c.igPushStyleColor_U32(c.ImGuiCol_SliderGrabActive, col.blurple_hover);
        c.igPushStyleVar_Vec2(c.ImGuiStyleVar_FramePadding, v2(S(10), S(7)));
        // AlwaysClamp: Ctrl+clique deixa digitar qualquer número
        _ = c.igSliderInt(id.ptr, v, min, max, f.ptr, c.ImGuiSliderFlags_AlwaysClamp);
        c.igPopStyleVar(1);
        c.igPopStyleColor(5);
    }

    // ------------------------------------------------------- modo de testes

    /// Estado pro modo de testes (TELINHA_QA, ver qa.zig): o que um teste
    /// precisa conferir depois de clicar num botão.
    pub fn qaState(a: *App, w: *std.Io.Writer) !void {
        const s = qa.str;
        try w.print("{{\"screen\":{f},\"home_error\":{f},\"frames\":{d}", .{ s(@tagName(a.screen)), s(a.home_error[0..a.home_error_len]), frame_count });
        // o tema em uso (a cor de destaque em RRGGBB), a fonte do texto e os erros dos arquivos
        const acc = col.blurple;
        try w.print(",\"theme_accent\":\"{x:0>2}{x:0>2}{x:0>2}\",\"theme_name\":{f},\"theme_font\":{f},\"theme_errors\":[", .{
            acc & 0xFF, (acc >> 8) & 0xFF, (acc >> 16) & 0xFF,
            s(if (theme.list.len > cur_theme) theme.list[cur_theme].name else ""), s(cur_ui_font.id()),
        });
        for (theme.load_errors[0..theme.n_load_errors], 0..) |e, i| {
            var eb: [200]u8 = undefined;
            try w.print("{s}{f}", .{ if (i > 0) "," else "", s(std.fmt.bufPrint(&eb, "{s}.kdl:{d}: {s}", .{ e.file, e.line, e.msg }) catch "") });
        }
        try w.writeAll("]");
        try w.print(",\"update_hint\":{}", .{a.update_hint});
        try w.print(",\"tour_on\":{},\"tour_step\":{d},\"help_open\":{},\"side_visible\":{},\"chat_visible\":{},\"n_recent\":{d}", .{ a.tour_on, a.tour_step, a.help_open, a.side_visible, a.chat_visible, a.n_recent });
        try w.print(",\"mic\":{},\"deaf\":{},\"share_modal\":{},\"settings_modal\":{},\"theater\":{},\"fullscreen\":{},\"controls_hidden\":{}", .{ a.mic != null, a.deaf, a.share_modal, a.settings_modal, a.theater, a.fullscreen, a.controls_hidden });
        if (a.focused) |f| try w.print(",\"focused\":{d}", .{f}) else try w.writeAll(",\"focused\":null");
        try w.print(",\"hide_strip\":{},\"dock_side\":{d},\"dock_mini\":{},\"panel_open\":{}", .{ a.cfg.hide_strip, a.cfg.dock_side, a.cfg.dock_mini, a.panel_shown + 2 >= a.frame_no });
        try w.print(",\"share_logs\":{},\"collect_seen\":{},\"collect_auto_log\":{},\"debug_on\":{}", .{ a.cfg.share_logs, a.collect_seen, a.collect_auto_log, debuglog.on() });
        if (a.diag_stream) |f| try w.print(",\"diag\":{d}", .{f}) else try w.writeAll(",\"diag\":null");
        try w.print(",\"reconnect\":{{\"attempt\":{d},\"waiting\":{}}}", .{ a.reconnect.attempt, a.reconnect.waiting });
        try w.print(",\"home_tab\":{d},\"show_advanced\":{},\"own_tunnel_open\":{},\"chat_visible\":{},\"side_visible\":{},\"chat_unread\":{d}", .{
            a.home_tab, a.show_advanced, a.own_tunnel_open, a.chat_visible, a.side_visible, a.chat_unread,
        });
        const cf = &a.cfg;
        try w.print(",\"cfg\":{{\"name\":{f},\"join_addr\":{f},\"join_pass\":{f},\"room_name\":{f},\"host_pass\":{f},\"port\":{f},\"public_addr\":{f},\"join_fp\":{f}", .{
            s(config.getStr(&cf.name)),      s(config.getStr(&cf.join_addr)),    s(config.getStr(&cf.join_pass)),   s(config.getStr(&cf.room_name)),
            s(config.getStr(&cf.host_pass)), s(std.mem.sliceTo(&a.port_buf, 0)), s(config.getStr(&cf.public_addr)), s(config.getStr(&cf.join_fp)),
        });
        try w.print(",\"fps\":{d},\"quality\":{d},\"mode\":{d},\"resolution\":{d},\"cursor\":{},\"audio\":{},\"hardware\":{},\"stats_always\":{},\"show_chat\":{},\"chat_h\":{d},\"panel_w\":{d}", .{
            cf.fps, cf.quality, cf.mode, cf.resolution, cf.cursor, cf.audio, cf.hardware, cf.stats_always, cf.show_chat, cf.chat_h, cf.panel_w,
        });
        try w.print(",\"noise_suppression\":{},\"echo_cancellation\":{},\"voice_sensitivity\":{d},\"mic_on_join\":{},\"sounds\":{},\"mic_device\":{f},\"notifications\":{},\"clips\":{},\"camera_res\":{d},\"camera_device\":{f},\"cameras\":{d},\"audio_app\":{f},\"audio_exclude\":{f},\"audio_apps\":{d},\"language\":{f},\"debug_log\":{},\"debug_send\":{d},\"debug_webhook\":{f},\"theme\":{f},\"custom_theme\":{f},\"custom_css\":{f},\"css_status\":{f},\"auto_quality\":{},\"resolution_idx\":{d},\"ui_zoom\":{d},\"crt\":{},\"voice_ptt\":{},\"ptt_key\":{d},\"ptt_mouse\":{d},\"clip_key\":{d}", .{
            cf.noise_suppression, cf.echo_cancellation, cf.voice_sensitivity, cf.mic_on_join, cf.sounds, s(config.getStr(&cf.mic_device)), cf.notifications, cf.clips, cf.camera_res, s(config.getStr(&cf.camera_device)), a.n_cams, s(config.getStr(&cf.audio_app)), s(config.getStr(&cf.audio_exclude)), a.n_audio_apps, s(config.getStr(&cf.language)), cf.debug_log, cf.debug_send, s(config.getStr(&cf.debug_webhook)), s(config.getStr(&cf.theme)), s(config.getStr(&cf.custom_theme)), s(config.getStr(&cf.custom_css)), s(@tagName(cssfile.getStatus())), cf.auto_quality, cf.resolution, cf.ui_zoom, cf.crt, cf.voice_ptt, cf.ptt_key, cf.ptt_mouse, cf.hk[@intFromEnum(config.HotkeyId.clip)].key,
        });
        try w.print(",\"font_ui\":{f},\"font_scale\":{d},\"reduce_motion\":{}", .{ s(config.getStr(&cf.font_ui)), cf.font_scale, cf.reduce_motion });
        try w.print(",\"panel_page\":{d},\"swap_sides\":{},\"tour_done\":{},\"theme_picked\":{},\"dock_side\":{d},\"dock_mini\":{}", .{ cf.panel_page, cf.swap_sides, cf.tour_done, cf.theme_picked, cf.dock_side, cf.dock_mini });
        try w.print(",\"hotkeys_on\":{},\"hk_mic\":{d},\"hk_mic_mods\":{d},\"hk_deaf\":{d},\"hk_toggle\":{d},\"clip_secs\":{d}}}", .{
            cf.hotkeys_on, cf.hk[@intFromEnum(config.HotkeyId.mic)].key, cf.hk[@intFromEnum(config.HotkeyId.mic)].mods, cf.hk[@intFromEnum(config.HotkeyId.deaf)].key, cf.hk[@intFromEnum(config.HotkeyId.toggle)].key, cf.clip_secs,
        });
        try w.print(",\"lang\":{f}", .{s(@tagName(i18n.get()))});
        const cb_text: [*c]const u8 = c.glfwGetClipboardString(a.window);
        try w.print(",\"clipboard\":{f},\"chat_input\":{f}", .{ s(if (cb_text != null) std.mem.span(cb_text) else ""), s(std.mem.sliceTo(&a.chat_input, 0)) });
        try w.print(",\"reply_to\":{d},\"dm_to\":{d}", .{ a.reply_id, a.dm_to });
        if (a.client) |xcl| {
            try w.writeAll(",\"transfers\":[");
            var all: [16]*filexfer.Transfer = undefined;
            const n = xcl.xfers.snapshot(&all);
            for (all[0..n], 0..) |t, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"kind\":{f},\"name\":{f},\"state\":{f},\"file_id\":{d},\"done\":{d},\"size\":{d},\"path\":{f},\"err\":{f}}}", .{ s(@tagName(t.kind)), s(t.nameSlice()), s(@tagName(t.state.load(.acquire))), t.file_id.load(.acquire), t.done_bytes.load(.acquire), t.size, s(t.pathSlice()), s(t.errSlice()) });
                t.release();
            }
            try w.writeAll("]");
        }
        try w.print(",\"notifications_sent\":{d},\"away\":{},\"iconified\":{},\"preview_uploads\":{d}", .{ a.notifications_sent, a.away(), a.iconified, a.preview_uploads });
        try w.writeAll(",\"sources\":[");
        for (a.sources[0..a.n_sources], 0..) |*src, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{{\"id\":{d},\"name\":{f}}}", .{ src.id, s(std.mem.sliceTo(&src.name, 0)) });
        }
        try w.print("],\"source_idx\":{d}", .{a.source_idx});
        try w.writeAll(",\"pips\":[");
        var first_pip = true;
        for (a.pips) |maybe| if (maybe) |pp| {
            var px: c_int = 0;
            var py: c_int = 0;
            var pw: c_int = 0;
            var ph: c_int = 0;
            c.glfwGetWindowPos(pp.win, &px, &py);
            c.glfwGetWindowSize(pp.win, &pw, &ph);
            if (!first_pip) try w.writeByte(',');
            first_pip = false;
            try w.print("{{\"stream\":{d},\"x\":{d},\"y\":{d},\"w\":{d},\"h\":{d}}}", .{ pp.stream, px, py, pw, ph });
        };
        try w.writeAll("]");
        var ub: [32]u8 = undefined;
        try w.print(",\"opened\":{f},\"update\":{f},\"update_latest\":{f}", .{ s(qa_opened[0..qa_opened_len]), s(@tagName(update.getState())), s(update.latest(&ub)) });
        const un = update.notes();
        try w.print(",\"gpu_yuv\":{}", .{yuv_renderer != null});
        try w.print(",\"pid\":{d},\"update_modal\":{},\"update_can\":{},\"update_why\":{f},\"update_err\":{f},\"update_notes\":{f},\"whatsnew\":{}", .{
            qaPid(), a.update_modal, update.canInstall(), s(update.whyNot()), s(update.installError()), s(un[0..@min(un.len, 600)]), a.whatsnew,
        });
        try w.print(",\"speaking\":{}", .{if (a.mic) |m| m.speaking.load(.monotonic) else false});
        try w.print(",\"crop\":[{d:.3},{d:.3},{d:.3},{d:.3}],\"strokes\":[", .{ a.crop[0], a.crop[1], a.crop[2], a.crop[3] });
        if (a.client) |cl| {
            cl.mutex.lock();
            for (cl.strokes.items, 0..) |st, i| try w.print("{s}{{\"from\":{d},\"stream\":{d},\"n\":{d},\"color\":{d},\"size\":{d}}}", .{ if (i > 0) "," else "", st.from, st.stream, st.n, st.style >> proto.draw_color_shift, (st.style >> proto.draw_size_shift) & 3 });
            cl.mutex.unlock();
        }
        try w.print("],\"strokes_drawn\":{d},\"show_drawings\":{},\"draw_color\":{d},\"draw_size\":{d},\"drawing\":{}", .{ a.strokes_drawn, a.cfg.show_drawings, a.cfg.draw_color, a.cfg.draw_size, a.draw_tile != null });
        try w.print(",\"pctest\":{f},\"crash_pending\":{},\"crash_prompt\":{},\"img_confirm\":{}", .{ s(@tagName(pctest.getState())), crash.pending(), a.crash_prompt, a.img_ready != null });
        var dlb: [512]u8 = undefined;
        try w.print(",\"debug_on\":{},\"debug_size\":{d},\"debug_send\":{f},\"debug_result\":{f}", .{ debuglog.on(), debuglog.fileSize(), s(@tagName(debuglog.sendState())), s(debuglog.sendResult(&dlb)) });
        try w.print(",\"last_saved\":{f},\"clip_jobs\":{d}", .{ s(a.last_saved[0..a.last_saved_len]), blk: {
            var n: usize = 0;
            for (a.clip_jobs) |j| n += @intFromBool(j != null);
            break :blk n;
        } });
        try w.print(",\"hosting\":{},\"leave_confirm\":{},\"admin_muted\":{},\"pointer_tile\":{d}", .{ a.server != null, a.leave_confirm, a.admin_muted, if (a.pointer_tile) |pt| @as(i64, pt) else -1 });
        if (a.camera) |cam| {
            cam.mutex.lock();
            defer cam.mutex.unlock();
            try w.print(",\"camera\":{{\"state\":{f},\"w\":{d},\"h\":{d},\"fps\":{d:.1},\"err\":{f},\"encoder\":{f}}}", .{ s(@tagName(cam.state)), cam.w, cam.h, cam.fps, s(cam.errSlice()), s(cam.encoder_name) });
        } else try w.writeAll(",\"camera\":null");
        if (a.server) |srv| try w.print(",\"server_members\":{d}", .{srv.memberCount()});
        // link público e porta no roteador
        if (a.tunnel) |t| {
            var buf: [300]u8 = undefined;
            const st = t.status();
            try w.print(",\"tunnel\":{{\"state\":{f},\"addr\":{f},\"err\":{f}}}", .{ s(@tagName(st.state)), s(t.address(&buf)), s(st.err) });
        } else try w.writeAll(",\"tunnel\":null");
        if (a.upnp) |m| {
            var buf: [64]u8 = undefined;
            const st = m.status();
            try w.print(",\"upnp\":{{\"state\":{f},\"addr\":{f},\"err\":{f}}}", .{ s(@tagName(st.state)), s(m.address(&buf)), s(st.err) });
        } else try w.writeAll(",\"upnp\":null");
        // transmissão própria
        if (a.sharer) |sh| {
            sh.mutex.lock();
            defer sh.mutex.unlock();
            const audio_on = sh.audio_on;
            const aerr: [160]u8 = sh.audio_err;
            try w.print(",\"sharer\":{{\"state\":{f},\"w\":{d},\"h\":{d},\"fps\":{d:.1},\"backend\":{f},\"encoder\":{f},\"audio\":{},\"audio_err\":{f},\"auto_cap\":{d},\"auto_fps30\":{},\"auto_reverted\":{},\"frames\":{d},\"cursor_msgs\":{d},\"target_fps\":{d},\"kbps\":{d}}}", .{ s(@tagName(sh.state)), sh.w, sh.h, sh.fps, s(sh.backendSlice()), s(sh.encoder_name), audio_on, s(std.mem.sliceTo(&aerr, 0)), sh.auto_cap.load(.acquire), sh.auto_fps30.load(.acquire), sh.auto_reverted.load(.acquire), sh.frames_sent.load(.monotonic), sh.cursor_msgs.load(.monotonic), sh.target_fps.load(.monotonic), sh.bitrate_kbps });
        } else try w.writeAll(",\"sharer\":null");
        // avisos na tela
        try w.writeAll(",\"toasts\":[");
        for (a.toasts[0..a.n_toasts], 0..) |*t, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{f}", .{s(t.text[0..t.len])});
        }
        try w.writeAll("]");
        // onde estão os quadros das transmissões
        try w.writeAll(",\"tiles\":[");
        for (a.tile_rects[0..a.n_tile_rects], 0..) |r, i| {
            if (i > 0) try w.writeByte(',');
            const zm = a.zoomFor(r.stream);
            try w.print("{{\"stream\":{d},\"x0\":{d:.0},\"y0\":{d:.0},\"x1\":{d:.0},\"y1\":{d:.0},\"zoom\":{d:.2},\"follow\":{}}}", .{ r.stream, r.x0, r.y0, r.x1, r.y1, zm.z, zm.follow });
        }
        try w.writeAll("]");
        try w.writeAll(",\"live_rows\":[");
        for (a.live_rects[0..a.n_live_rects], 0..) |r, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{{\"stream\":{d},\"x0\":{d:.0},\"y0\":{d:.0},\"x1\":{d:.0},\"y1\":{d:.0}}}", .{ r.stream, r.x0, r.y0, r.x1, r.y1 });
        }
        try w.writeAll("]");
        try w.writeAll(",\"member_rows\":[");
        for (a.member_rects[0..a.n_member_rects], 0..) |r, i| {
            if (i > 0) try w.writeByte(',');
            try w.print("{{\"id\":{d},\"x0\":{d:.0},\"y0\":{d:.0},\"x1\":{d:.0},\"y1\":{d:.0}}}", .{ r.id, r.x0, r.y0, r.x1, r.y1 });
        }
        try w.writeAll("]");
        // transmissões assistidas
        try w.writeAll(",\"views\":[");
        for (a.views.items, 0..) |v, i| {
            if (i > 0) try w.writeByte(',');
            const has_audio = v.audio_registered;
            const rs: clip.Buffer.RecState = if (v.clip) |cb| cb.recState() else .{ .active = false, .waiting = false, .ms = 0, .failed = false };
            try w.print("{{\"stream\":{d},\"fps\":{d:.1},\"w\":{d},\"h\":{d},\"shown\":{},\"audio\":{},\"volume\":{d:.2},\"muted\":{},\"clip_secs\":{d:.1},\"recording\":{},\"rec_ms\":{d},\"decoder\":{f},\"codec\":{f},\"latency\":{d:.0},\"cursor_apart\":{},\"cursor_x\":{d},\"cursor_y\":{d},\"view_sent_h\":{d},\"relieved\":{d},\"flushes\":{d}}}", .{
                v.stream,                      v.fps,                       v.tex_w,                     v.tex_h,       v.tex != 0, has_audio, v.audio_ring.getVolume(), v.audio_ring.isMuted(), if (v.clip) |cb| cb.seconds() else -1, rs.active, rs.ms, s(v.decoder_name), s(v.codec.name()), v.latency_ms,
                v.cursor_apart.load(.acquire), v.cursor_x.load(.monotonic), v.cursor_y.load(.monotonic), v.view_sent_h,
                v.backlog_relieved.load(.monotonic), v.backlog_flushes.load(.monotonic),
            });
        }
        try w.writeAll("]");
        // conexão com a sala
        if (a.client) |cl| {
            cl.mutex.lock();
            defer cl.mutex.unlock();
            try w.print(",\"status\":{f},\"error\":{f},\"final\":{},\"deny\":{d},\"my_id\":{d},\"admin\":{},\"route\":{d},\"locked\":{},\"room\":{f},\"ping\":{d}", .{
                s(@tagName(cl.status)), s(cl.err[0..cl.err_len]), cl.final, cl.deny_code, cl.my_id, cl.is_admin, cl.route, cl.room_locked, s(cl.room_name[0..cl.room_name_len]), cl.ping_ms,
            });
            if (cl.udp.load(.acquire)) |l| {
                const st = l.ep.stats;
                try w.print(",\"udp\":{{\"active\":{},\"rtt\":{d},\"sent\":{d},\"resent\":{d},\"nacks\":{d},\"lost\":{d}}}", .{ l.isActive(), l.ep.rttMs(), st.sent_pkts, st.resent_pkts, st.nacks_sent, st.lost_msgs });
            } else try w.writeAll(",\"udp\":null");
            try w.writeAll(",\"members\":[");
            for (cl.members.items, 0..) |*m, i| {
                if (i > 0) try w.writeByte(',');
                const vv = cl.voice_volumes.get(m.id) orelse 1.0;
                // tocando voz agora (o mutex já está travado: sem o cl.speaking)
                var spk = false;
                for (cl.voice_peers.items) |p| if (p.id == m.id) {
                    spk = p.speaking(sync.nowUs());
                };
                try w.print("{{\"id\":{d},\"name\":{f},\"speaking\":{},\"flags\":{d},\"streaming\":{},\"camera\":{},\"admin\":{},\"owner\":{},\"bot\":{},\"muted\":{},\"route\":{d},\"audio\":{},\"w\":{d},\"h\":{d},\"voice_volume\":{d:.2},\"watching\":[", .{
                    m.id, s(m.nameSlice()), spk, m.flags, m.streaming, m.camera(), m.admin, m.owner, m.bot, m.muted(), m.route, m.audio, m.w, m.h, vv,
                });
                for (m.watching[0..m.n_watching], 0..) |id, k| {
                    if (k > 0) try w.writeByte(',');
                    try w.print("{d}", .{id});
                }
                try w.writeAll("]}");
            }
            try w.writeAll("],\"panels\":[");
            for (cl.panels[0..cl.n_panels], 0..) |pn, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"bot\":{d},\"title\":{f},\"description\":{f},\"buttons\":{d}}}", .{ pn.bot, s(pn.embed.title), s(pn.embed.description), pn.embed.n_buttons });
            }
            try w.writeAll("],\"pointers\":[");
            for (cl.pointers.items, 0..) |pt, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"from\":{d},\"stream\":{d},\"x\":{d},\"y\":{d},\"flags\":{d},\"ping\":{}}}", .{ pt.from, pt.stream, pt.x, pt.y, pt.flags, pt.ping_us != 0 });
            }
            try w.writeAll("]");
            try w.print(",\"img_view\":{?d},\"img_sending\":{d},\"img_sent\":{d},\"react_hover\":{?d},\"mention_sugg\":[", .{ a.img_view, chatsend.running.load(.acquire), chatsend.sent.load(.acquire), a.react_hover });
            for (0..a.n_mention_sugg) |i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{f}", .{s(a.mention_sugg[i][0..a.mention_sugg_len[i]])});
            }
            try w.writeAll("],\"chat\":[");
            const first = cl.chat.items.len -| 30;
            for (cl.chat.items[first..], 0..) |*l, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"id\":{d},\"from\":{d},\"name\":{f},\"text\":{f},\"history\":{}", .{ l.id, l.from, s(l.nameSlice()), s(l.text), l.history });
                try w.print(",\"reply_id\":{d},\"reply_from\":{d},\"reply_name\":{f},\"reply_snip\":{f},\"to\":{d},\"to_name\":{f},\"file_id\":{d},\"file_name\":{f},\"file_size\":{d}", .{ l.reply_id, l.reply_from, s(l.replyName()), s(l.replySnip()), l.to, s(l.toName()), l.file_id, s(l.fileName()), l.file_size });
                const ready = for (a.img_cache) |e| {
                    if (e.id == l.id and e.tex != 0) break true;
                } else false;
                if (l.embed) |em| {
                    try w.print(",\"embed\":{{\"title\":{f},\"kicker\":{f},\"buttons\":{d},\"fields\":{d},\"progress\":{},\"paused\":{},\"position_ms\":{d}}}", .{ s(em.title), s(em.kicker), em.n_buttons, em.n_fields, em.hasProgress(), em.paused, em.positionMs(sync.nowMs()) });
                } else try w.writeAll(",\"embed\":null");
                try w.print(",\"img\":{},\"img_w\":{d},\"img_h\":{d},\"img_bytes\":{d},\"img_ready\":{},\"img_expired\":{},\"reacts\":[", .{ l.img != null, l.img_w, l.img_h, if (l.img) |im| im.len else 0, ready, l.img_expired });
                for (0..proto.reactions) |e| {
                    if (e > 0) try w.writeByte(',');
                    try w.print("{d}", .{l.reactCount(@intCast(e), cl.my_id).n});
                }
                try w.writeAll("]}");
            }
            try w.writeAll("]");
            // canais e estatísticas do servidor
            try w.print(",\"id_state\":{f},\"server_fp\":{f}", .{ s(@tagName(cl.id_state)), s(if (cl.id_state == .verified or cl.id_state == .mismatch) &cl.server_fp else "") });
            try w.print(",\"channels_supported\":{},\"channel\":{f},\"call\":{f},\"calls_known\":{},\"chan_pw_for\":{f},\"chan_members\":[", .{ cl.chans_supported, s(cl.chan_name[0..cl.chan_name_len]), s(cl.call_name[0..cl.call_name_len]), cl.calls_known, s(a.chan_pw_for[0..a.chan_pw_len]) });
            for (cl.chan_members.items, 0..) |*m, i| try w.print("{s}{d}", .{ if (i > 0) "," else "", m.id });
            // quem é OP do meu canal de texto (a coroa azul)
            try w.writeAll("],\"chan_ops\":[");
            var n_ops: usize = 0;
            for (cl.chan_members.items) |*m| if (m.kind & proto.member_kind_op_chan != 0) {
                try w.print("{s}{d}", .{ if (n_ops > 0) "," else "", m.id });
                n_ops += 1;
            };
            try w.writeAll("],\"room_bots\":[");
            for (cl.room_bots.items, 0..) |*m, i| try w.print("{s}{{\"id\":{d},\"name\":{f}}}", .{ if (i > 0) "," else "", m.id, s(m.nameSlice()) });
            try w.writeAll("],\"channels\":[");
            for (cl.chans[0..cl.n_chans], 0..) |*ch, i| {
                if (i > 0) try w.writeByte(',');
                try w.print("{{\"name\":{f},\"people\":{d},\"in_call\":{d},\"live\":{},\"fixed\":{},\"locked\":{},\"password\":{},\"hidden\":{},\"mine\":{},\"creator\":{},\"topic\":{f}}}", .{ s(ch.nameSlice()), ch.people, ch.in_call, ch.flags & proto.chan_live != 0, ch.flags & proto.chan_fixed != 0, ch.flags & proto.chan_locked != 0, ch.flags & proto.chan_password != 0, ch.flags & proto.chan_hidden != 0, ch.flags & proto.chan_mine != 0, ch.flags & proto.chan_creator != 0, s(ch.topicSlice()) });
            }
            const sst = &cl.stats;
            try w.print("],\"channel_gen\":{d},\"stats_open\":{},\"stats_gen\":{d},\"stats\":{{\"conns\":{d},\"channels\":{d},\"cpu\":{d},\"rss_kb\":{d},\"out_bps\":{d},\"in_bps\":{d},\"people\":{d},\"hosted\":{}}}", .{
                cl.channel_gen.load(.acquire), a.stats_open, cl.stats_gen, sst.conns, sst.channels, sst.cpu_permille, sst.rss_kb, sst.out_bps, sst.in_bps, sst.n_people, sst.hosted(),
            });
        } else try w.writeAll(",\"status\":null");
        try w.writeAll("}\n");
    }

    // ---------------------------------------------------------------- toasts

    fn drawToasts(a: *App, size: c.ImVec2_c) void {
        const now = c.igGetTime();
        var i: usize = 0;
        while (i < a.n_toasts) {
            // "fulano começou a transmitir · clique pra assistir" de quem já
            // estou assistindo: não serve pra nada (e cobria os controles do vídeo)
            if (a.toasts[i].stream != 0 and a.findView(a.toasts[i].stream) != null) a.toasts[i].until = @min(a.toasts[i].until, now);
            if (a.toasts[i].until < now) {
                std.mem.copyForwards(Toast, a.toasts[i .. a.n_toasts - 1], a.toasts[i + 1 .. a.n_toasts]);
                a.n_toasts -= 1;
            } else i += 1;
        }
        if (a.n_toasts == 0) return;
        const d = c.igGetForegroundDrawList_ViewportPtr(c.igGetMainViewport());
        // na sala, acima da cápsula de controles (não por cima dela)
        var y = size.y - S(24) - (if (a.screen == .room and !a.theater) S(84) else 0);
        var k = a.n_toasts;
        while (k > 0) {
            k -= 1;
            const t = &a.toasts[k];
            const s = t.text[0..t.len];
            const ts = textSizeF(font_semibold, 14, s);
            const w = @min(ts.x + S(66), size.x - S(40));
            const h = ts.y + S(24);
            y -= h;
            // na sala, no canto de baixo à esquerda do palco (como no Meet): no
            // meio, o aviso caía em cima do volume e do mudo da transmissão
            const x = if (a.screen == .room and !a.theater) a.stage_x0 + S(24) else (size.x - w) / 2;
            // entra subindo e acendendo; some apagando nos últimos 0,35 s
            const tid = fx.idMix(fx.idOf(s), @as(u32, @intFromFloat(@mod(t.until * 16, 1e6))));
            const appear = fx.enter(tid, 0, 1, 12);
            const out_k: f32 = @floatCast(std.math.clamp((t.until - now) / 0.35, 0, 1));
            if (out_k < 1) redrawIn(1.0 / 60.0);
            const kk = appear * out_k;
            // aviso de "começou a transmitir": é um botão (clicar assiste)
            // (numa janelinha própria por cima: dentro da janela principal o
            // palco embaixo ficava com o mouse e o clique não chegava)
            var hov = false;
            if (t.stream != 0) {
                c.igSetNextWindowPos(v2(x, y), 0, v2(0, 0));
                c.igSetNextWindowSize(v2(w, h), 0);
                c.igPushStyleVar_Vec2(c.ImGuiStyleVar_WindowPadding, v2(0, 0));
                c.igPushStyleVar_Float(c.ImGuiStyleVar_WindowBorderSize, 0);
                const wf = c.ImGuiWindowFlags_NoDecoration | c.ImGuiWindowFlags_NoMove | c.ImGuiWindowFlags_NoSavedSettings | c.ImGuiWindowFlags_NoFocusOnAppearing | c.ImGuiWindowFlags_NoNav | c.ImGuiWindowFlags_NoBackground;
                if (c.igBegin(fmtZ("##toastwin{d}", .{k}), null, wf)) {
                    if (c.igInvisibleButton(fmtZ("{s}###toastwatch", .{s}), v2(w, h), 0)) {
                        a.watch(t.stream);
                        t.until = 0; // some no próximo quadro
                        redrawIn(0);
                    }
                    hov = c.igIsItemHovered(0);
                    if (hov) c.igSetMouseCursor(c.ImGuiMouseCursor_Hand);
                }
                c.igEnd();
                c.igPopStyleVar(2);
            }
            const yy = y + (1 - appear) * S(16);
            const r = S(11) * @max(col.round, 0.4);
            const accent = if (t.err) col.red else if (t.stream != 0) col.blurple else col.green;
            fx.shadow(d, x, yy + S(3), x + w, yy + h + S(3), r, S(14), withAlpha(col.black, @intFromFloat(130 * kk)));
            if (col.glow > 0.01) fx.glow(d, x, yy, x + w, yy + h, r, S(9), accent, 0.22 * kk * col.glow);
            fx.gradRect(d, x, yy, x + w, yy + h, fa(mixCol(col.bg_float, accent, if (hov) 0.22 else 0.10), kk), fa(col.bg_float, kk), r, .horizontal);
            c.ImDrawList_AddRect(d, v2(x, yy), v2(x + w, yy + h), fa(withAlpha(accent, 120), kk), r, col.border_w, 0);
            const glyph = if (t.err) ic.warn else if (t.stream != 0) ic.play else ic.check;
            const cx = x + S(22);
            const cy = yy + h / 2;
            c.ImDrawList_AddCircleFilled(d, v2(cx, cy), S(11), fa(withAlpha(accent, 50), kk), 0);
            const gsz = textSizeF(font_regular, 11, glyph);
            drawTextF(d, font_regular, 11, v2(cx - gsz.x / 2, cy - gsz.y / 2), fa(accent, kk), glyph);
            drawTextF(d, font_semibold, 14, v2(x + S(42), yy + (h - ts.y) / 2), fa(col.text, kk), s);
            y -= S(10);
        }
        // redesenha quando o primeiro aviso vencer (não há animação)
        var first = a.toasts[0].until;
        for (a.toasts[0..a.n_toasts]) |t| first = @min(first, t.until);
        redrawIn(@max(0.01, first - now) + 0.01);
    }
};

// ---------------------------------------------------------------------------

extern fn glfwGetWin32Window(window: *c.GLFWwindow) ?*anyopaque;
extern "shell32" fn ShellExecuteW(hwnd: ?*anyopaque, op: [*:0]const u16, file: [*:0]const u16, params: ?[*:0]const u16, dir: ?[*:0]const u16, show: c_int) callconv(.winapi) ?*anyopaque;
extern "c" fn posix_spawnp(pid: *c_int, file: [*:0]const u8, fa: ?*const anyopaque, attr: ?*const anyopaque, argv: [*:null]const ?[*:0]const u8, envp: [*:null]const ?[*:0]const u8) c_int;
extern "c" var environ: [*:null]const ?[*:0]const u8;

/// Abre uma pasta/arquivo no programa padrão (xdg-open / Explorer).
/// Página da release nova (a que veio do GitHub; senão a última do repositório).
/// O guia de conexão (docs/CONNECTING) no GitHub, no idioma da interface.
fn openGuide() void {
    const repo = if (build_options.repo.len > 0) build_options.repo else "RshaCuDeVidro/telinha";
    var b: [200]u8 = undefined;
    const url = std.fmt.bufPrint(&b, "https://github.com/{s}/blob/main/docs/{s}", .{ repo, if (i18n.english()) "CONNECTING.md" else "CONNECTING.pt.md" }) catch return;
    _ = openPath(url);
}

/// Modo de testes: o tour da primeira vez ficaria por cima de todo teste
/// (TELINHA_QA_TOUR=1 liga ele).
fn noTourInQa() bool {
    return std.c.getenv("TELINHA_QA") != null and std.c.getenv("TELINHA_QA_TOUR") == null;
}

fn qaPid() u32 {
    if (sync.is_windows) return GetCurrentProcessId();
    return @intCast(std.c.getpid());
}
extern "kernel32" fn GetCurrentProcessId() callconv(.winapi) u32;

fn openReleases() void {
    var b: [256]u8 = undefined;
    const page = update.page(&b);
    const url = if (page.len > 0) page else if (build_options.repo.len > 0)
        std.fmt.bufPrint(&b, "https://github.com/{s}/releases/latest", .{build_options.repo}) catch return
    else
        return;
    _ = openPath(url);
}

/// O que o modo de testes "abriu" (nada é aberto de verdade nos testes).
var qa_opened: [256]u8 = undefined;
var qa_opened_len: usize = 0;

fn openPath(path: []const u8) bool {
    if (qa.enabled()) {
        qa_opened_len = @min(path.len, qa_opened.len);
        @memcpy(qa_opened[0..qa_opened_len], path[0..qa_opened_len]);
        return true;
    }
    if (sync.is_windows) {
        var w: [1024:0]u16 = undefined;
        const n = std.unicode.utf8ToUtf16Le(&w, path) catch return false;
        if (n >= w.len) return false;
        w[n] = 0;
        const r = ShellExecuteW(null, std.unicode.utf8ToUtf16LeStringLiteral("open"), &w, null, null, 1);
        return @intFromPtr(r) > 32;
    }
    var z: [1024:0]u8 = undefined;
    const pz = std.fmt.bufPrintZ(&z, "{s}", .{path}) catch return false;
    var pid: c_int = 0;
    const argv = [_:null]?[*:0]const u8{ "xdg-open", pz.ptr };
    return posix_spawnp(&pid, "xdg-open", null, null, &argv, environ) == 0;
}

/// HWND da janela no Windows (pra piscar na barra de tarefas); null no Linux.
fn nativeWindow(w: *c.GLFWwindow) ?*anyopaque {
    return if (sync.is_windows) glfwGetWin32Window(w) else null;
}

/// Tempo de trabalho de cada quadro da interface (o laço principal soma; o
/// log de depuração tira a média a cada amostra).
pub var frame_work_us: u64 = 0;
pub var frame_count: u64 = 0;
pub var frame_work_max_us: u64 = 0;
pub var frame_swap_us: u64 = 0; // esperando o vsync no glfwSwapBuffers (fora do trabalho)
pub var frame_swap_max_us: u64 = 0;
pub var frame_fast_count: u64 = 0; // quadros só de vídeo (sem refazer a interface)
pub var frame_build_us: u64 = 0; // montando a interface (NewFrame até Render), só nos quadros completos

/// Limite de quadros por segundo da interface (0 = o do monitor).
pub var frame_cap_fps: u64 = 60;

/// Mistura duas cores RGBA (t = 0 → a, 1 → b).
fn lerpColor(a: u32, b: u32, t: f32) u32 {
    var out: u32 = 0;
    inline for (0..4) |i| {
        const sh: u5 = @intCast(i * 8);
        const x: f32 = @floatFromInt((a >> sh) & 0xff);
        const y: f32 = @floatFromInt((b >> sh) & 0xff);
        out |= @as(u32, @intFromFloat(@round(x + (y - x) * t))) << sh;
    }
    return out;
}

/// Miniatura de uma fonte (modal de compartilhar, Windows).
const thumb_max_w = 320;
const thumb_max_h = 180;
var thumb_px: [thumb_max_w * thumb_max_h * 4]u8 = undefined;
const Thumb = struct { tex: u32 = 0, w: u32 = 0, h: u32 = 0 };

/// Limite de quadros da interface valendo (o modo econômico segura em 30).
fn uiCap(cfg: *const config.Config) u64 {
    const want: u64 = @intCast(@max(0, cfg.ui_fps_cap));
    return if (cfg.eco) (if (want == 0) 30 else @min(want, 30)) else want;
}

/// Quando a interface precisa se redesenhar sozinha (animação, contagem,
/// aviso sumindo), em segundos de igGetTime. O loop principal dorme até lá
/// (ou até um evento) em vez de redesenhar todo quadro. Só a thread da UI mexe.
pub var redraw_at: f64 = std.math.inf(f64);

/// O site do projeto (a página de convite fica nele): do repositório do build
/// ("dono/nome" → https://dono.github.io/nome/), ou TELINHA_SITE (testes, site
/// próprio). null = sem site (o convite vai como telinha://).
fn inviteSite(buf: []u8) ?[]const u8 {
    if (std.c.getenv("TELINHA_SITE")) |e| {
        const s = std.mem.span(e);
        return if (s.len > 0 and s.len < buf.len) std.fmt.bufPrint(buf, "{s}", .{s}) catch null else null;
    }
    const repo = build_options.repo;
    const sl = std.mem.indexOfScalar(u8, repo, '/') orelse return null;
    if (sl == 0 or sl + 1 >= repo.len) return null;
    var w: std.Io.Writer = .fixed(buf);
    w.writeAll("https://") catch return null;
    for (repo[0..sl]) |ch| w.writeByte(std.ascii.toLower(ch)) catch return null;
    w.print(".github.io/{s}/", .{repo[sl + 1 ..]}) catch return null;
    return w.buffered();
}

/// Pede um redesenho daqui a `secs` (o mais cedo dos pedidos vale).
pub fn redrawIn(secs: f64) void {
    redraw_at = @min(redraw_at, c.igGetTime() + secs);
}

/// Acorda o loop principal (chamado de qualquer thread).
pub fn wakeUi() void {
    ui_wake_pending.store(true, .release);
    c.glfwPostEmptyEvent();
}

/// Acorda o loop por um quadro de vídeo novo: se nada mais mudou, o laço só
/// sobe a textura e reapresenta o desenho anterior (ver main.zig).
pub fn wakeVideo() void {
    video_wake_pending.store(true, .release);
    c.glfwPostEmptyEvent();
}

pub var ui_wake_pending: std.atomic.Value(bool) = .init(true);
pub var video_wake_pending: std.atomic.Value(bool) = .init(false);
/// Eventos da janela (mouse, teclado, foco, tamanho) desde o último quadro
/// completo: com algum, a interface é refeita.
pub var input_events: std.atomic.Value(u32) = .init(0);

pub fn noteInput() void {
    _ = input_events.fetchAdd(1, .monotonic);
}

/// Tema base do ImGui (tamanhos; uma vez, na escala da tela) e as cores do tema.
pub fn applyStyle() void {
    const style = c.igGetStyle();
    // do zero: o ScaleAllSizes multiplica o que já está lá (zoom mudando)
    const def = c.ImGuiStyle_ImGuiStyle();
    style.* = def.*;
    c.ImGuiStyle_destroy(def);
    c.igStyleColorsDark(style);
    style.*.WindowRounding = 0;
    style.*.ChildRounding = 0;
    style.*.ScrollbarSize = 8;
    style.*.FrameBorderSize = 0;
    style.*.WindowBorderSize = 0;
    style.*.PopupBorderSize = 0;
    style.*.ItemSpacing = v2(8, 6);
    style.*.GrabMinSize = 14;
    ImGuiStyle_ScaleAllSizes(style, scale);
    style.*.FontSizeBase = 15 * scale * font_k;
    // círculos e cantos: 0,3 px de erro (o padrão do ImGui). A 0,12 cada canto
    // grande de painel, cartão e sombra ia com o dobro de pontos, e o quadro
    // levava milhares de vértices a mais sem diferença que dê pra ver
    style.*.CircleTessellationMaxError = 0.3;
    applyThemeStyle();
}

/// Troca o tema (pelo id do config.ini; desconhecido = o primeiro). As fontes
/// são as do tema, ou `font_override` ("inter", "atkinson", "fira"; vazio = a
/// do tema) pra quem lê melhor com outra; `font_scale` em % do tamanho do tema.
pub fn setTheme(id: []const u8, custom: []const u8, font_override: []const u8, font_scale: i32) void {
    var ui_font: theme.Font = .inter;
    var head_font: theme.Font = .inter;
    var mono_font: theme.Font = .fira;
    var size: f32 = 15;
    if (std.mem.eql(u8, id, theme.custom_id)) {
        const b = theme.decodeBase(custom);
        col = theme.derive(b);
        if (b.mono) {
            ui_font = .fira;
            head_font = .fira;
        }
    } else if (theme.list.len > 0) {
        cur_theme = theme.find(id);
        const t = &theme.list[cur_theme];
        col = t.pal;
        ui_font = t.font_ui;
        head_font = t.font_heading;
        mono_font = t.font_mono;
        size = t.font_size;
    } else col = theme.fallback;
    if (theme.Font.fromName(font_override)) |f| {
        // quem escolheu uma fonte pra ler: vale pro texto e pros títulos
        if (head_font == ui_font) head_font = f;
        ui_font = f;
    }
    const pct: f32 = @floatFromInt(std.math.clamp(font_scale, 85, 140));
    cur_ui_font = ui_font;
    useFonts(fontSet(ui_font), fontK(ui_font) * size / 15 * pct / 100);
    font_heading = fontSet(head_font).bold;
    // a do código só entra no atlas quando aparece código (monoFont)
    cur_mono_font = mono_font;
    fx.flat = col.flat;
    applyThemeStyle();
}

/// Cores e cantos do ImGui a partir de `col`.
fn applyThemeStyle() void {
    const style = c.igGetStyle();

    style.*.FrameRounding = S(5) * col.round;
    style.*.PopupRounding = S(8) * col.round;
    style.*.GrabRounding = S(4) * col.round;
    style.*.ScrollbarRounding = S(8) * col.round;
    const colors: *[c.ImGuiCol_COUNT]c.ImVec4_c = @ptrCast(&style.*.Colors);
    const f = struct {
        fn v(color: u32, a: f32) c.ImVec4_c {
            var r = c.igColorConvertU32ToFloat4(color);
            r.w = a;
            return r;
        }
    }.v;
    colors[c.ImGuiCol_Text] = f(col.text, 1);
    colors[c.ImGuiCol_TextDisabled] = f(col.muted, 1);
    colors[c.ImGuiCol_WindowBg] = f(col.bg_main, 1);
    colors[c.ImGuiCol_ChildBg] = f(col.bg_main, 0);
    colors[c.ImGuiCol_PopupBg] = f(col.bg_float, 1);
    colors[c.ImGuiCol_FrameBg] = f(col.input, 1);
    colors[c.ImGuiCol_FrameBgHovered] = f(col.bg_user, 1);
    colors[c.ImGuiCol_FrameBgActive] = f(col.bg_user, 1);
    colors[c.ImGuiCol_Button] = f(col.button, 1);
    colors[c.ImGuiCol_ButtonHovered] = f(col.button_hover, 1);
    colors[c.ImGuiCol_ButtonActive] = f(col.button_active, 1);
    colors[c.ImGuiCol_Header] = f(col.selected, 1);
    colors[c.ImGuiCol_HeaderHovered] = f(col.hover, 1);
    colors[c.ImGuiCol_HeaderActive] = f(col.selected, 1);
    colors[c.ImGuiCol_ScrollbarBg] = f(col.bg_side, 0);
    colors[c.ImGuiCol_ScrollbarGrab] = f(col.scroll, 1);
    colors[c.ImGuiCol_ScrollbarGrabHovered] = f(col.scroll_hover, 1);
    colors[c.ImGuiCol_ScrollbarGrabActive] = f(col.scroll_hover, 1);
    colors[c.ImGuiCol_CheckMark] = f(col.check, 1);
    colors[c.ImGuiCol_CheckboxSelectedBg] = f(col.input, 1);
    colors[c.ImGuiCol_SliderGrab] = f(col.blurple, 1);
    colors[c.ImGuiCol_SliderGrabActive] = f(col.blurple_hover, 1);
    colors[c.ImGuiCol_TextSelectedBg] = f(col.blurple, 0.45);
    colors[c.ImGuiCol_Border] = f(col.black, 0);
    colors[c.ImGuiCol_NavCursor] = f(col.blurple, 1);
}

const ImGuiStyle_ScaleAllSizes = c.ImGuiStyle_ScaleAllSizes;
