import SwiftUI
import SpriteKit

private enum CityPage: String, Identifiable { case heroes, mail, events, tasks, arena, guild, recruit, bag, campaign, account; var id: String { rawValue } }
@MainActor struct OriginalCityView: View {
    @EnvironmentObject var store: GameStore
    @State private var scene: CityScene?
    @State private var page: CityPage?
    var body: some View {
        ZStack(alignment: .top) {
            Color.black
            if let scene { SpriteView(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
            if let world = store.world {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("\(store.roleName) · Cấp \(world.level)").font(.headline)
                        Spacer()
                        Menu {
                            Button("Tướng") { page = .heroes }; Button("Chiêu mộ") { page = .recruit }
                            Button("Đấu trường") { page = .arena }; Button("Bang hội") { page = .guild }
                            Button("Ải") { page = .campaign }; Button("Thư") { page = .mail }
                            Button("Sự kiện") { page = .events }; Button("Nhiệm vụ") { page = .tasks }
                            Button("Túi đồ") { page = .bag }; Button("Tài khoản") { page = .account }
                        } label: { Image(systemName: "line.3.horizontal") }.accessibilityLabel("Chức năng")
                    }
                    HStack { Text("Bạc \(world.silver)"); Spacer(); Text("Vàng \(world.gems)"); Spacer(); Text("Thể lực \(world.stamina)") }.font(.caption)
                }.padding(10).background(.ultraThinMaterial)
            }
        }.navigationBarHidden(true)
            .task {
                guard scene == nil, let content = store.content else { return }
                let created = CityScene(content: content)
                created.action = { callback in
                    switch callback.trimmingCharacters(in: .whitespaces) {
                    case "mailClick": page = .mail
                    case "renwuClick": page = .tasks
                    case "huodongClick", "jiangliClick", "guoqingClick": page = .events
                    case "leitaiClick", "LeiTaiBtnHandler", "paihangClick": page = .arena
                    case "BuluoClick", "buluoClick", "HorseBtnHandler": page = .guild
                    case "mingjiangClick", "TavernBtnHandler", "RecruitBtnHandler": page = .recruit
                    case "HeroLevelUpBtnHandler", "TrainBtnHandler": page = .heroes
                    case "jingongClick", "FightBtnHandler": page = .campaign
                    case "jishiClick", "gemstoneBagSelector": page = .bag
                    case "shezhiBtnHandler", "ZhugongBtnHandler": page = .account
                    default: store.notice = "Chức năng này chưa được hỗ trợ trên client iOS."
                    }
                }
                scene = created; created.values(name: store.roleName, world: store.world)
            }
            .onReceive(store.$world) { scene?.values(name: store.roleName, world: $0) }
            .sheet(item: $page) { selected in
                NavigationView {
                    Group {
                        switch selected {
                        case .heroes: HeroList()
                        case .mail: MailList()
                        case .events: EventView()
                        case .tasks: AchievementView()
                        case .arena: ArenaView()
                        case .guild: GuildView()
                        case .recruit: RecruitView()
                        case .bag: InventoryView()
                        case .campaign: CampaignList()
                        case .account: AccountView()
                        }
                    }.toolbar { ToolbarItem(placement: .cancellationAction) { Button("Đóng") { page = nil } } }
                }.environmentObject(store)
            }
    }
}

@MainActor final class CityScene: OriginalScene {
    private let panorama = SKNode()
    private var layers: [(SKNode, CGFloat)] = []
    private var previous: CGFloat?
    private var offset: CGFloat = 0
    private var loaded = false
    private var savedName = ""
    private var savedWorld: GameWorld?
    override func didMove(to view: SKView) {
        guard !loaded else { return }; loaded = true
        _ = load("UI/MainMenu.ccb")
        let crop = SKCropNode(); let mask = SKSpriteNode(color: .white, size: CGSize(width: 480, height: 545)); mask.anchorPoint = .zero; mask.position = CGPoint(x: 0, y: 53); crop.maskNode = mask
        crop.zPosition = 0.001; addChild(crop); crop.addChild(panorama); panorama.position.y = 53
        // Original city parallax groups in the order declared by Main.8089.
        for (file, factor) in [(7, 0.005), (6, 0.023), (8, 0.015), (5, 0.07), (2, 1.0), (4, 0.25), (3, 0.4), (0, 1.0), (9, 1.0), (1, 1.0)] {
            let layer = SKNode(); layer.zPosition = CGFloat(layers.count) / 100; panorama.addChild(layer); layers.append((layer, CGFloat(factor))); addGroup("MainMoveNode/Move\(file).8089", into: layer)
            if file == 0 { _ = load("UI/MainMenubuildingCCB.ccb", into: layer) }
        }
        values(name: savedName, world: savedWorld)
    }
    private func addGroup(_ file: String, into parent: SKNode) {
        guard let data = try? Data(contentsOf: sprites.content.root.appendingPathComponent("assets/" + file)), let text = String(data: data, encoding: .isoLatin1), let regex = try? NSRegularExpression(pattern: "<begin=Sprite>([\\s\\S]*?)<end>") else { return }
        let source = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            let block = source.substring(with: match.range(at: 1)); var values: [String: String] = [:]
            for line in block.split(whereSeparator: \.isNewline) {
                let clean = line.split(separator: ";", maxSplits: 1).first ?? ""
                let pair = clean.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2 { values[pair[0]] = pair[1] }
            }
            guard let path = values["path"], let image = sprites.content.image(path) else { continue }
            let node = SKSpriteNode(texture: SKTexture(image: image)); node.anchorPoint = .zero
            node.position = CGPoint(x: Double(values["src_x"] ?? "0") ?? 0, y: Double(values["src_y"] ?? "0") ?? 0)
            node.xScale = CGFloat(Double(values["scale_x"] ?? "1") ?? 1); node.yScale = CGFloat(Double(values["scale_y"] ?? "1") ?? 1); parent.addChild(node)
        }
    }
    func values(name: String, world: GameWorld?) {
        savedName = name; savedWorld = world
        updateLabels(["lblName": name, "lblGold": String(world?.silver ?? 0), "lblYuanbao": String(world?.gems ?? 0), "lblLevel": String(world?.level ?? 1), "lblTili": String(world?.stamina ?? 0)])
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesBegan(touches, with: event); previous = touches.first?.location(in: self).x }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let p = touches.first?.location(in: self), p.y > 53, p.y < 598, let previous else { return }
        offset = min(0, max(-2820, offset + p.x - previous)); self.previous = p.x
        for (node, factor) in layers { node.position.x = offset * factor }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { super.touchesEnded(touches, with: event); previous = nil }
}
