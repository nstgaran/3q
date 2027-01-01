import SwiftUI
import SpriteKit

private struct HeroPage: Identifiable {
    enum Kind { case train, equipment, formation }
    let kind: Kind
    var id: String { String(describing: kind) }
}
private struct GameDecision {
    let title: String
    let message: String
    let accept: () -> Void
}

@MainActor struct OriginalHeroView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    var uid: UInt64? = nil
    var definition: HeroDefinition? = nil
    @State private var scene: HeroDetailScene?
    @State private var page: HeroPage?
    private var item: OwnedItem? { store.world?.items.first { $0.id == uid } }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene { OriginalSceneCanvas(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
        }.navigationBarHidden(true)
        .modifier(OriginalFeatureFeedback())
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = HeroDetailScene(content: content)
            created.action = { callback in
                switch callback {
                case "guanbi", "close": dismiss()
                case "cgenghuan": if item != nil { page = HeroPage(kind: .formation) }
                case "czhuansheng": if item != nil { page = HeroPage(kind: .train) }
                case "cshengxing": if item != nil { page = HeroPage(kind: .equipment) }
                default: break
                }
            }
            scene = created; update(store.world)
        }
        .onReceive(store.$world) { update($0) }
        .fullScreenCover(item: $page) { page in
            if let uid { HeroActionPicker(heroID: uid, kind: page.kind).environmentObject(store) }
        }
    }
    private func update(_ world: GameWorld?) {
        let owned = world?.items.first { $0.id == uid }
        let hero = owned.flatMap { store.content?.hero($0.config) } ?? definition
        scene?.show(hero: hero, item: owned)
    }
}

@MainActor private final class HeroDetailScene: OriginalScene {
    private var ready = false
    override func didFinishUpdate() { if ready { reportUISmokeReady("hero") } }
    func show(hero: HeroDefinition?, item: OwnedItem?) {
        ready = false
        removeAllChildren(); bindings.removeAll()
        _ = load("UI/FightHeroDetail.ccb")
        hide(["Node_yuanjun", "ljuexing", "lbreakthrough", "HeroFlying1"])
        updateLabels([" lgenghuan": "Ra trận", "lzhuansheng": "Luyện", "lshengxing": "Trang bị"])
        enumerateChildNodes(withName: "//*") { node, _ in
            if let name = node.name, let text = [" lgenghuan": "Ra trận", "lzhuansheng": "Luyện", "lshengxing": "Trang bị"][name] {
                (node.childNode(withName: "text") as? SKLabelNode)?.text = text
            }
        }
        guard let hero else {
            hide(["Node_moren"]); addCaption("Tướng không còn trong túi.", at: CGPoint(x: 240, y: 420)); return
        }
        bindings["Node_moren"]?.isHidden = item == nil
        guard let viewport = bindings["wjxiangqing"]?.childNode(withName: "ccbContent") else { return }
        let header = load("UI/FightHeroDetail1.ccb", into: viewport); header?.position.y = 255
        hide(["HeroProIcon", "heroexp2", "canjuexingbutton", "cantransformbutton", "canbreakbutton", "HeroFlyingOk", "canHeroFlying", "qianli", "NodeBtnEffect"] + (1...5).map { "xx\($0)" })
        for index in 1...5 { bindings["xx\(index)"]?.isHidden = index > (item?.star ?? 0) }
        updateLabels(["heroname": hero.name, "heropro": [0: "Cung thủ", 1: "Pháp sư", 2: "Quân sư", 3: "Pháo thủ"][hero.job] ?? "Tướng",
                      "herolevel": item.map { String($0.level) } ?? "—", "heroexp1": item.map { "\($0.exp) KN" } ?? "—",
                      "herozhanli": "—", "heroattack": "—", "herohp": "—", "herospeed": "—", "herodefand": "—", "herozizhi": "—"])
        setImage("herobighead", path: hero.body, box: CGSize(width: 200, height: 205))
        if let item { addCaption("★ \(item.star)", at: CGPoint(x: 319, y: 410), size: 18) }
        let skills = load("UI/FightHeroDetail3.ccb", into: viewport); skills?.position.y = 25
        updateLabels(["pvpskillname": sprites.content.catalog.skillNames[String(hero.pvpSkill)] ?? "Chưa có kỹ năng",
                      "pveskillname": sprites.content.catalog.skillNames[String(hero.skill)] ?? "Chưa có kỹ năng",
                      "pvpskilldetail": "Kỹ năng đấu trường", "pveskilldetail": "Kỹ năng vượt ải"])
        ready = true
        // ITEM carries progression, not the combat calculator's complete attributes.
        // Never present the CCBI editor's 99/999 sample stats as player data.
    }
}

@MainActor private struct HeroActionPicker: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let heroID: UInt64
    let kind: HeroPage.Kind
    @State private var decision: GameDecision?
    @State private var selectedItem: OwnedItem?
    private var hero: OwnedItem? { store.world?.items.first { $0.id == heroID } }
    private var title: String {
        switch kind { case .train: return "Chọn đạo cụ luyện"; case .equipment: return "Trang bị của tướng"; case .formation: return "Chọn vị trí ra trận" }
    }
    private var rows: [OriginalCollectionRow] {
        guard let hero, let content = store.content else { return [] }
        switch kind {
        case .train:
            return [800, 801, 802].map { config in
                let count = store.world?.items.filter { $0.config == config }.reduce(0) { $0 + $1.count } ?? 0
                return OriginalCollectionRow(id: String(config), template: "BagStuff", height: 160,
                    labels: ["StuffName": content.itemName(config), "StuffNum": "×\(count)", "desc": content.item(config)?.info ?? ""],
                    images: ["Icon": content.item(config)?.icon ?? ""], hidden: ["sale", "saleTXT"], selectable: count > 0)
            }
        case .equipment:
            return (store.world?.items ?? []).filter { content.equipment($0.config) != nil && ($0.owner == 0 || $0.owner == heroID) }
                .sorted { ($0.owner == heroID ? 0 : 1, $0.config, $0.id) < ($1.owner == heroID ? 0 : 1, $1.config, $1.id) }
                .map { item in
                    OriginalCollectionRow(id: String(item.id), template: "BagWeapon", height: 160,
                        labels: ["WeaponName": content.itemName(item.config), "WeaponLevel": "Cấp \(item.level)", "WeaponValue": "",
                                 "WeaponHeroTips": "", "WeaponHero": item.owner == heroID ? "Đang mặc" : "Trong túi", "Price": "", "PriceText": "",
                                 "WeaponValueType": "", "pinjie": "Bậc", "pinjieValue": String(content.equipment(item.config)?.tier ?? 0), "zbLabel": "Xem"],
                        images: ["Icon": content.item(item.config)?.icon ?? ""],
                        hidden: ["StongButton", "sxBtn", "miPromote", "qhLabel", "sxLabel", "lblPromote", "zhuangbei", "spPromotion", "xingxing"])
                }
        case .formation:
            return store.availableSlots(for: hero).map { slot in
                let occupant = store.world?.items.first { $0.position == slot && content.hero($0.config) != nil }
                let name = occupant.flatMap { content.hero($0.config)?.name } ?? "Vị trí trống"
                return OriginalCollectionRow(id: String(slot), template: "BagStuff", height: 160,
                    labels: ["StuffName": "Vị trí \(slot)", "StuffNum": "", "desc": occupant?.id == heroID ? "Tướng đang ở vị trí này" : name],
                    images: ["Icon": occupant.flatMap { content.hero($0.config)?.head } ?? ""],
                    hidden: ["sale", "saleTXT"] + (occupant == nil ? ["Icon"] : []), selectable: occupant?.id != heroID)
            }
        }
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let content = store.content {
                OriginalCollectionHost(content: content, kind: .bag, rows: rows, silver: store.world?.silver ?? 0,
                    gems: store.world?.gems ?? 0, labels: [:], action: activate, selectionTitle: title)
                    .aspectRatio(CGFloat(480) / 800, contentMode: .fit)
                if rows.isEmpty { Text("Không có vật phẩm phù hợp.").foregroundColor(.yellow) }
            }
            if let decision { OriginalDecisionPanel(decision: decision, cancel: { self.decision = nil }) }
        }
        .fullScreenCover(item: $selectedItem) { item in OriginalItemView(uid: item.id, heroID: heroID).environmentObject(store) }
        .modifier(OriginalFeatureFeedback())
    }
    private func activate(_ callback: String) {
        if ["close", "ReturnClick", "MainPage"].contains(callback) { dismiss(); return }
        guard !store.busy, callback.hasPrefix("row:"), let value = UInt64(callback.dropFirst(4)), let hero else { return }
        switch kind {
        case .equipment:
            selectedItem = store.world?.items.first { $0.id == value }
        case .train:
            guard let token = Int(exactly: value), [800,801,802].contains(token),
                  store.world?.items.contains(where: { $0.config == token && $0.count > 0 }) == true else { return }
            decision = GameDecision(title: "Luyện tướng", message: "Dùng 1 \(store.content?.itemName(token) ?? "đạo cụ") cho \(store.content?.hero(hero.config)?.name ?? "tướng")?") {
                decision = nil; store.perform { try await store.train(hero, tokenID: token) }
            }
        case .formation:
            guard let slot = Int(exactly: value), store.availableSlots(for: hero).contains(slot), hero.position != slot else { return }
            let occupant = store.world?.items.first { $0.position == slot && store.content?.hero($0.config) != nil }
            let extra = occupant.flatMap { store.content?.hero($0.config)?.name }.map { " Thay vị trí của \($0)." } ?? ""
            decision = GameDecision(title: "Xếp đội hình", message: "Cho tướng vào vị trí \(slot)?" + extra) {
                decision = nil; store.perform { try await store.useHero(hero, position: slot); dismiss() }
            }
        }
    }
}

@MainActor struct OriginalItemView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let uid: UInt64
    var heroID: UInt64? = nil
    @State private var scene: ItemDetailScene?
    @State private var decision: GameDecision?
    private var item: OwnedItem? { store.world?.items.first { $0.id == uid } }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene { OriginalSceneCanvas(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
            if let decision { OriginalDecisionPanel(decision: decision, cancel: { self.decision = nil }) }
        }.navigationBarHidden(true)
        .modifier(OriginalFeatureFeedback())
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = ItemDetailScene(content: content); created.action = activate; scene = created; update(store.world)
        }
        .onReceive(store.$world) { update($0) }
    }
    private func update(_ world: GameWorld?) {
        scene?.show(item: world?.items.first { $0.id == uid }, heroID: heroID, world: world)
    }
    private func activate(_ callback: String) {
        if ["closeHandler", "closeBtnClick", "OKClick", "close"].contains(callback) { dismiss(); return }
        guard !store.busy, let item else { return }
        switch callback {
        case "qianghuaHandler":
            guard let cost = store.content?.upgradeCost(item), (store.world?.silver ?? 0) >= cost else { store.error = "Không đủ bạc hoặc đã đạt giới hạn cường hóa."; return }
            decision = GameDecision(title: "Cường hóa", message: "Dùng \(cost) bạc để cường hóa? Có thể thất bại và vẫn mất bạc.") {
                decision = nil; store.perform { try await store.strengthen(item) }
            }
        case "xiexiaHandler":
            guard item.owner > 0 else { return }
            decision = GameDecision(title: "Tháo trang bị", message: "Đưa \(store.content?.itemName(item.config) ?? "trang bị") về túi?") {
                decision = nil; store.perform { try await store.unequip(item) }
            }
        case "genghuanHandler":
            guard let heroID, let hero = store.world?.items.first(where: { $0.id == heroID }), item.owner == 0 else { return }
            decision = GameDecision(title: "Mặc trang bị", message: "Mặc \(store.content?.itemName(item.config) ?? "trang bị") cho \(store.content?.hero(hero.config)?.name ?? "tướng")?") {
                decision = nil; store.perform { try await store.equip(item, hero: hero) }
            }
        default: break
        }
    }
}

@MainActor private final class ItemDetailScene: OriginalScene {
    private var ready = false
    override func didFinishUpdate() { if ready { reportUISmokeReady("item") } }
    func show(item: OwnedItem?, heroID: UInt64?, world: GameWorld?) {
        ready = false
        removeAllChildren(); bindings.removeAll()
        guard let item else { addCaption("Vật phẩm không còn trong túi.", at: CGPoint(x: 240, y: 400)); addCloseButton(into: self, at: CGPoint(x: 438, y: 650)); return }
        let content = sprites.content, definition = content.item(item.config)
        guard let equipment = content.equipment(item.config) else {
            _ = load("UI/RewardItemInfoCCB.ccb")
            updateLabels(["ItemName": content.itemName(item.config), "ItemInfo": definition?.info ?? "", "lblCount": "×\(item.count)", "OKTTF": "Đóng"])
            setImage("ItemIcon", path: definition?.icon ?? "", box: CGSize(width: 95, height: 95)); ready = true; return
        }
        _ = load("UI/WeaponInfo.ccb")
        addCaption("Trang bị", at: CGPoint(x: 240, y: 615), size: 22)
        hide(["shengxing"])
        enumerateChildNodes(withName: "//*") { node, _ in
            if let label = node as? SKLabelNode {
                if label.text == "装备详情" { label.text = "Chi tiết trang bị"; label.fontSize = 22 }
                else if ["更换", "卸下", "升星", "强化"].contains(label.text ?? "") { label.text = "" }
            }
        }
        let controls = bindings
        if let viewport = bindings["list"]?.childNode(withName: "ccbContent") {
            let header = load("UI/WeaponInfoDetail1.ccb", into: viewport); header?.position.y = 125
            hide(["miPromote", "miPlatina", "duanzao", "miOrange", "miRed", "close", "spPromotion", "lqianghua", "duanzaoTXT", "lblOrange", "lblRed"] + (1...5).map { "star\($0)b" })
            for index in 1...5 { bindings["star\(index)b"]?.isHidden = index > item.star }
            updateLabels(["equipName": content.itemName(item.config), "equipLv": String(item.level), "equipAttrName": "Gốc",
                          "equipAttrValue": String(equipment.value), "Name_perStrength": "Phí", "Value_perStrength": content.upgradeCost(item).map(String.init) ?? "—",
                          "pinjieName": "Bậc", "pinjieValue": String(equipment.tier)])
            setImage("equipBigIcon", path: definition?.icon ?? "", box: CGSize(width: 130, height: 130))
            _ = load("UI/WeaponInfoDetail2.ccb", into: viewport)
            let owner = world?.items.first { $0.id == item.owner }.flatMap { content.hero($0.config)?.name }
            let cost = content.upgradeCost(item)
            let price = cost.map { "Cường hóa: \($0) bạc · \(Int(content.upgrade(item)?.rate ?? 0))%" } ?? "Chưa thể cường hóa"
            updateLabels(["words": (definition?.info ?? "") + "\n" + (owner.map { "Đang mặc: \($0)" } ?? "Trong túi") + "\n" + price])
        }
        bindings = controls
        setControlTitle("qianghua", "Cường hóa"); setControlTitle("xiexia", "Tháo"); setControlTitle("genghuan", "Mặc")
        hide(["lqianghua"])
        bindings["xiexia"]?.isHidden = item.owner == 0
        bindings["genghuan"]?.isHidden = heroID == nil || item.owner != 0
        let cost = content.upgradeCost(item)
        bindings["qianghua"]?.alpha = cost != nil && (world?.silver ?? 0) >= (cost ?? 0) ? 1 : 0.4
        ready = true
    }
}

@MainActor private struct OriginalFeatureFeedback: ViewModifier {
    @EnvironmentObject var store: GameStore
    @State private var active = false
    func body(content: Content) -> some View {
        ZStack {
            content.allowsHitTesting(!store.busy)
            if store.busy { ProgressView().padding(20).background(.regularMaterial).cornerRadius(12) }
            if active, !store.busy, let message = store.error ?? store.notice {
                OriginalDecisionPanel(decision: GameDecision(title: "Thông báo", message: message, accept: clear), cancel: clear).id(message)
            }
        }.onAppear {
            if !active { active = true; store.nativeFeedbackOwners += 1 }
        }.onDisappear {
            if active { active = false; store.nativeFeedbackOwners = max(0, store.nativeFeedbackOwners - 1) }
        }
    }
    private func clear() { store.error = nil; store.notice = nil }
}

@MainActor private struct OriginalDecisionPanel: View {
    @EnvironmentObject var store: GameStore
    let decision: GameDecision
    let cancel: () -> Void
    @State private var scene: OriginalScene?
    var body: some View {
        ZStack {
            Color.black.opacity(0.65).ignoresSafeArea()
            if let scene { OriginalSceneCanvas(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
        }.task {
            guard scene == nil, let content = store.content else { return }
            let created = OriginalScene(content: content)
            created.backgroundColor = .clear
            _ = created.load("UI/RewardItemInfoCCB.ccb")
            created.hide(["ItemIcon", "lblCount"])
            created.updateLabels(["ItemName": decision.title, "ItemInfo": decision.message, "OKTTF": "Đồng ý"])
            created.action = { callback in if callback == "OKClick" { decision.accept() } else { cancel() } }
            scene = created
        }
    }
}

@MainActor struct OriginalSceneCanvas: UIViewRepresentable {
    let scene: OriginalScene
    func makeUIView(context: Context) -> SKView {
        let view = SKView(); view.allowsTransparency = true; view.backgroundColor = .clear; view.presentScene(scene); return view
    }
    func updateUIView(_ view: SKView, context: Context) { if view.scene !== scene { view.presentScene(scene) } }
}

/// Routed only by the explicit, offline UI-smoke launch arguments.
@MainActor struct OriginalHeroPickerPreview: View {
    let screen: String
    var body: some View {
        HeroActionPicker(heroID: 9007199254740993,
                         kind: screen == "training" ? .train : screen == "formation" ? .formation : .equipment)
    }
}

@MainActor extension OriginalScene {
    func hide(_ names: [String]) { for name in names { bindings[name]?.isHidden = true } }
    func setImage(_ name: String, path: String, box: CGSize) {
        guard let root = bindings[name], let image = sprites.content.image(path) else { return }
        let sprite: SKSpriteNode
        if let old = root.childNode(withName: "art") as? SKSpriteNode { sprite = old }
        else { sprite = SKSpriteNode(); sprite.name = "art"; root.addChild(sprite) }
        sprite.texture = SKTexture(image: image)
        let ratio = min(box.width / image.size.width, box.height / image.size.height)
        sprite.size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
    }
    func addCaption(_ text: String, at point: CGPoint, size: CGFloat = 22) {
        let label = SKLabelNode(fontNamed: sprites.fontName("fonts/FZCuYuan-M03.ttf"))
        label.text = text; label.fontSize = size; label.fontColor = .yellow; label.position = point; label.zPosition = 30
        label.preferredMaxLayoutWidth = 420; label.numberOfLines = 0; addChild(label)
    }
    func setControlTitle(_ binding: String, _ text: String) {
        guard let control = bindings[binding], let art = control.childNode(withName: "art") as? SKSpriteNode else { return }
        art.centerRect = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3); art.size = CGSize(width: 94, height: 45)
        let label = SKLabelNode(fontNamed: sprites.fontName("fonts/FZCuYuan-M03.ttf"))
        label.text = text; label.fontSize = 15; label.verticalAlignmentMode = .center; label.zPosition = 1; control.addChild(label)
    }
}
