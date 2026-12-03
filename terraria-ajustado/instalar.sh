#!/bin/bash
# Instalador do "Terraria Ajustado" (versão com interface) para macOS.
#
# Cria o app ~/Applications/Terraria Ajustado.app, com uma janela onde você:
#   - escolhe a resolução da tela para jogar (menor = jogo maior);
#   - testa a resolução antes de jogar;
#   - abre o Terraria pela Steam;
#   - volta a tela ao normal (automaticamente ao fechar o jogo ou no botão).
#
# Uso (no Terminal), sempre pega a versão mais recente:
#   curl -fsSL https://raw.githubusercontent.com/fedantasc/testes/main/terraria-ajustado/instalar.sh | bash
#
# Depois da primeira vez, é só dar dois cliques em
# "Atualizar Terraria Ajustado.command" na Mesa.
set -euo pipefail

if [[ "$(uname)" != "Darwin" ]]; then
  echo "Este instalador é só para Mac."
  exit 1
fi

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Falta instalar as Ferramentas de Linha de Comando da Apple (é grátis)."
  echo "Uma janela vai abrir agora: clique em 'Instalar' e, quando terminar,"
  echo "rode este instalador de novo."
  xcode-select --install 2>/dev/null || true
  exit 1
fi

APP="$HOME/Applications/Terraria Ajustado.app"
TERRARIA_APP="$HOME/Library/Application Support/Steam/steamapps/common/Terraria/Terraria.app"
ARQ="$(uname -m)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

cat > "$TMP/main.swift" <<'SWIFT'
import SwiftUI
import AppKit
import CoreGraphics

let caminhoTerraria = NSHomeDirectory() + "/Library/Application Support/Steam/steamapps/common/Terraria/Terraria.app"
let caminhoConfig = NSHomeDirectory() + "/Library/Application Support/Terraria/config.json"

// MARK: - Modo de tela

struct Modo: Identifiable, Hashable {
    let id: String
    let largura: Int
    let altura: Int
    let pixelL: Int
    let pixelA: Int
    let hz: Double
    let modo: CGDisplayMode
    var nitida = false

    var retina: Bool { pixelL > largura }
    var titulo: String { "\(largura) × \(altura)" }
    var detalhe: String {
        if retina { return "Retina (\(pixelL) × \(pixelA) pixels) – jogo fica pequeno" }
        if nitida { return "Metade exata da tela – jogo maior e sem borrar" }
        return "Sem Retina – jogo maior, mas pode borrar um pouco"
    }

    static func == (a: Modo, b: Modo) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    static func idDe(_ m: CGDisplayMode) -> String {
        "\(m.width)x\(m.height)-\(m.pixelWidth)x\(m.pixelHeight)"
    }
}

// MARK: - Lógica

final class Controle: ObservableObject {
    @Published var modos: [Modo] = []
    @Published var selecionado: String = ""
    @Published var recomendado: String = ""
    @Published var atual: String = ""
    @Published var status: String = "Escolha uma resolução e clique em Testar ou Jogar."
    @Published var aplicado = false
    @Published var terrariaAberto = false
    @Published var mostrarRetina = false
    @Published var restaurarAoFechar = true
    @Published var ajustarConfigJogo = true

    let tela = CGMainDisplayID()
    private var timer: Timer?
    private var viuTerraria = false
    private var fechadoSeguidas = 0

    var modosVisiveis: [Modo] {
        let semRetina = modos.filter { !$0.retina }
        if mostrarRetina || semRetina.isEmpty { return modos }
        return semRetina
    }

    init() {
        carregar()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            self?.verificar()
        }
    }

    func carregar() {
        guard let original = CGDisplayCopyDisplayMode(tela) else {
            status = "Não consegui ler a resolução da tela."
            return
        }
        atual = Modo.idDe(original)

        let opcoes = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        let todos = (CGDisplayCopyAllDisplayModes(tela, opcoes) as? [CGDisplayMode]) ?? []
        var porId = [String: Modo]()
        for m in todos where m.isUsableForDesktopGUI() {
            let id = Modo.idDe(m)
            if let ja = porId[id], ja.hz >= m.refreshRate { continue }
            porId[id] = Modo(id: id, largura: m.width, altura: m.height,
                             pixelL: m.pixelWidth, pixelA: m.pixelHeight,
                             hz: m.refreshRate, modo: m)
        }
        // Resolução real (nativa) do painel = maior número de pixels entre os modos.
        let nativoL = porId.values.map { $0.pixelL }.max() ?? original.pixelWidth
        let nativoA = porId.values.map { $0.pixelA }.max() ?? original.pixelHeight
        for (id, m) in porId where !m.retina {
            var n = m
            n.nitida = abs(m.largura * 2 - nativoL) <= 2 && abs(m.altura * 2 - nativoA) <= 2
            porId[id] = n
        }
        modos = porId.values.sorted { ($0.largura, $0.pixelL) < ($1.largura, $1.pixelL) }

        // Recomendada: sem Retina, mesma proporção da tela e o mais perto possível
        // da METADE exata da resolução real (cada pixel do jogo vira 2x2, sem borrar).
        let proporcao = Double(nativoL) / Double(nativoA)
        let alvo = nativoL / 2
        func dif(_ m: Modo) -> Double { abs(Double(m.largura) / Double(m.altura) - proporcao) }
        let semRetina = modos.filter { !$0.retina }
        if let nitida = semRetina.first(where: { $0.nitida }) {
            recomendado = nitida.id
        } else if let melhor = semRetina.map(dif).min() {
            let mesmaProp = semRetina.filter { dif($0) <= melhor + 0.02 }
            recomendado = mesmaProp.min { abs($0.largura - alvo) < abs($1.largura - alvo) }?.id ?? ""
        } else {
            mostrarRetina = true
            recomendado = modos.first?.id ?? ""
        }

        let salvo = UserDefaults.standard.string(forKey: "modoEscolhido2") ?? ""
        selecionado = modos.contains { $0.id == salvo } ? salvo : recomendado
    }

    func aplicar() -> Bool {
        guard let m = modos.first(where: { $0.id == selecionado }) else {
            status = "Escolha uma resolução na lista."
            return false
        }
        var cfgRef: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfgRef) == .success, let cfg = cfgRef else {
            status = "Não consegui começar a mudar a resolução."
            return false
        }
        CGConfigureDisplayWithDisplayMode(cfg, tela, m.modo, nil)
        let r = CGCompleteDisplayConfiguration(cfg, .forAppOnly)
        guard r == .success else {
            status = "O macOS não deixou mudar a resolução (erro \(r.rawValue))."
            return false
        }
        aplicado = true
        UserDefaults.standard.set(m.id, forKey: "modoEscolhido2")
        atualizarAtual()
        status = "Tela em \(m.titulo). Deixe esta janela aberta enquanto joga (pode minimizar)."
        if ajustarConfigJogo { ajustarConfig(m) }
        return true
    }

    func restaurar() {
        CGRestorePermanentDisplayConfiguration()
        aplicado = false
        atualizarAtual()
        status = "Resolução da tela voltou ao normal."
    }

    func jogar() {
        if !aplicado && !aplicar() { return }
        if detectarTerraria() {
            status = "O Terraria já está aberto. Feche e abra de novo para pegar a nova resolução."
            return
        }
        guard let url = URL(string: "steam://rungameid/105600") else { return }
        NSWorkspace.shared.open(url)
        status = "Abrindo o Terraria pela Steam..."
    }

    private func atualizarAtual() {
        if let m = CGDisplayCopyDisplayMode(tela) { atual = Modo.idDe(m) }
    }

    private func verificar() {
        let aberto = detectarTerraria()
        if aberto != terrariaAberto { terrariaAberto = aberto }
        if aberto {
            if !viuTerraria { status = "Terraria aberto. Bom jogo!" }
            viuTerraria = true
            fechadoSeguidas = 0
        } else if viuTerraria {
            fechadoSeguidas += 1
            if fechadoSeguidas >= 2 {
                viuTerraria = false
                if restaurarAoFechar && aplicado {
                    restaurar()
                    status = "Terraria fechado. Resolução da tela voltou ao normal."
                } else {
                    status = "Terraria fechado."
                }
            }
        }
    }

    func detectarTerraria() -> Bool {
        let meuPid = ProcessInfo.processInfo.processIdentifier
        let porApp = NSWorkspace.shared.runningApplications.contains { app in
            if app.processIdentifier == meuPid { return false }
            let caminho = (app.bundleURL?.path ?? "") + " " + (app.executableURL?.path ?? "")
            return caminho.contains("Terraria.app") || app.localizedName == "Terraria"
        }
        if porApp { return true }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", "Terraria.app/Contents/MacOS"]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    /// Coloca a mesma resolução nas configurações do próprio Terraria (só com o jogo fechado).
    private func ajustarConfig(_ m: Modo) {
        if detectarTerraria() { return }
        guard let dados = FileManager.default.contents(atPath: caminhoConfig),
              var json = (try? JSONSerialization.jsonObject(with: dados)) as? [String: Any] else { return }
        let backup = caminhoConfig + ".antes-do-ajustado"
        if !FileManager.default.fileExists(atPath: backup) {
            try? dados.write(to: URL(fileURLWithPath: backup))
        }
        var mudou = false
        if json["DisplayWidth"] != nil { json["DisplayWidth"] = m.largura; mudou = true }
        if json["DisplayHeight"] != nil { json["DisplayHeight"] = m.altura; mudou = true }
        guard mudou,
              let novo = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]) else { return }
        try? novo.write(to: URL(fileURLWithPath: caminhoConfig))
    }
}

// MARK: - Interface

struct Janela: View {
    @ObservedObject var c: Controle

    var icone: NSImage? {
        FileManager.default.fileExists(atPath: caminhoTerraria)
            ? NSWorkspace.shared.icon(forFile: caminhoTerraria) : nil
    }

    func etiqueta(_ texto: String, _ cor: Color) -> some View {
        Text(texto)
            .font(.caption2).bold()
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(Capsule().fill(cor.opacity(0.2)))
            .foregroundColor(cor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                if let img = icone {
                    Image(nsImage: img).resizable().frame(width: 56, height: 56)
                } else {
                    Image(systemName: "gamecontroller.fill").font(.system(size: 40))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Terraria Ajustado").font(.title2).bold()
                    Text("Deixa o jogo maior na tela do Mac").foregroundColor(.secondary)
                }
            }

            GroupBox(label: Text("Resolução para jogar")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Quanto menor a resolução, maior fica o jogo.")
                        .font(.callout).foregroundColor(.secondary)
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(c.modosVisiveis) { m in
                                Button(action: { c.selecionado = m.id }) {
                                    HStack {
                                        Image(systemName: c.selecionado == m.id
                                              ? "largecircle.fill.circle" : "circle")
                                            .foregroundColor(.accentColor)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(m.titulo).font(.headline)
                                            Text(m.detalhe).font(.caption).foregroundColor(.secondary)
                                        }
                                        Spacer()
                                        if m.nitida { etiqueta("Nítida", .purple) }
                                        if m.id == c.recomendado { etiqueta("Recomendada", .green) }
                                        if m.id == c.atual { etiqueta("Em uso", .blue) }
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8)
                                        .fill(c.selecionado == m.id ? Color.accentColor.opacity(0.15) : Color.clear))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(minHeight: 220)
                    Toggle("Mostrar também resoluções Retina", isOn: $c.mostrarRetina)
                }
                .padding(4)
            }

            GroupBox(label: Text("Opções")) {
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("Voltar a tela ao normal quando fechar o jogo", isOn: $c.restaurarAoFechar)
                    Toggle("Colocar a mesma resolução dentro do Terraria", isOn: $c.ajustarConfigJogo)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            HStack {
                Button("Testar resolução") { _ = c.aplicar() }
                Button("Voltar ao normal") { c.restaurar() }.disabled(!c.aplicado)
                Spacer()
                Button(action: { c.jogar() }) {
                    Label("Jogar Terraria", systemImage: "play.fill").padding(.horizontal, 8)
                }
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
            }

            HStack(spacing: 8) {
                Circle().fill(c.terrariaAberto ? Color.green : Color.gray).frame(width: 10, height: 10)
                Text(c.terrariaAberto ? "Terraria aberto" : "Terraria fechado").font(.caption).bold()
                Text("·").foregroundColor(.secondary)
                Text(c.status).font(.caption).foregroundColor(.secondary).lineLimit(2)
            }
        }
        .padding(18)
    }
}

final class Delegado: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        CGRestorePermanentDisplayConfiguration()
    }
}

@main
struct TerrariaAjustadoApp: App {
    @NSApplicationDelegateAdaptor(Delegado.self) var delegado
    @StateObject private var controle = Controle()

    var body: some Scene {
        WindowGroup("Terraria Ajustado") {
            Janela(c: controle).frame(minWidth: 480, minHeight: 600)
        }
    }
}
SWIFT

echo "Compilando (pode levar um minuto)..."
# Fecha o app se estiver aberto, para trocar pela versão nova.
pkill -x TerrariaAjustado 2>/dev/null || true
sleep 1
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -parse-as-library -target "${ARQ}-apple-macos13.0" \
  "$TMP/main.swift" -o "$APP/Contents/MacOS/TerrariaAjustado"

ICONE_LINHA=""
if [[ -d "$TERRARIA_APP/Contents/Resources" ]]; then
  ICNS="$(find "$TERRARIA_APP/Contents/Resources" -maxdepth 1 -name '*.icns' | head -n 1 || true)"
  if [[ -n "$ICNS" ]]; then
    cp "$ICNS" "$APP/Contents/Resources/AppIcon.icns"
    ICONE_LINHA="<key>CFBundleIconFile</key><string>AppIcon</string>"
  fi
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Terraria Ajustado</string>
  <key>CFBundleDisplayName</key><string>Terraria Ajustado</string>
  <key>CFBundleIdentifier</key><string>local.terraria-ajustado</string>
  <key>CFBundleExecutable</key><string>TerrariaAjustado</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>2.1</string>
  <key>CFBundleShortVersionString</key><string>2.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  ${ICONE_LINHA}
</dict>
</plist>
PLIST

codesign --force -s - "$APP" >/dev/null 2>&1 || true

# Atalho de dois cliques na Mesa que sempre baixa e instala a versão mais recente.
ATALHO="$HOME/Desktop/Atualizar Terraria Ajustado.command"
cat > "$ATALHO" <<'ATALHO_FIM'
#!/bin/bash
echo "Baixando a versão mais recente do Terraria Ajustado..."
echo
curl -fsSL "https://raw.githubusercontent.com/fedantasc/testes/main/terraria-ajustado/instalar.sh?v=$(date +%s)" | bash
echo
echo "Pode fechar esta janela."
ATALHO_FIM
chmod +x "$ATALHO"

echo
echo "Pronto! App criado em: $APP"
echo "Atalho de atualização criado na Mesa: Atualizar Terraria Ajustado.command"
echo "Abrindo o app..."
open "$APP"
