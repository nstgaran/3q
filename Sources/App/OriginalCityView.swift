import SwiftUI
import SpriteKit
import UIKit

@MainActor struct OriginalEntryView: View {
    @EnvironmentObject var store: GameStore
    @State private var scene: EntryScene?
    @State private var showingAccount = ProcessInfo.processInfo.arguments.contains("--show-account")
    @State private var showingServers = false

    var body: some View {
        ZStack {
            Color.black
            if showingAccount {
                AccountView(close: { showingAccount = false })
            } else if let scene {
                SpriteView(scene: scene)
                    .aspectRatio(CGFloat(480) / 800, contentMode: .fit)
            }
        }
        .navigationBarHidden(true)
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = EntryScene(content: content)
            created.action = { callback in
                if callback == "SelectAreaClick" { showingServers = true }
                else if callback == "AccountClick" || callback == "EnterClick" { showingAccount = true }
            }
            scene = created
        }
        .fullScreenCover(isPresented: $showingServers) {
            OriginalServerView().environmentObject(store)
        }
    }
}

@MainActor final class EntryScene: OriginalScene {
    private var loaded = false

    override func didMove(to view: SKView) {
        guard !loaded else { return }
        loaded = true
        addEntryBackground()
        _ = load("UI/GameEnter.ccb")
        bindings["yidengru"]?.removeAllActions()
        bindings["yidengru"]?.isHidden = false
        bindings["Login"]?.isHidden = true
        bindings["Enter"]?.isHidden = false
        bindings["bwnsg_LOGO"]?.isHidden = true
        bindings["nodeIosWx"]?.isHidden = true
        bindings["xuanzehaoyou"]?.isHidden = true
        enumerateChildNodes(withName: "//*") { node, _ in
            if node.userData?["callback"] as? String == "LogoutButton" { node.isHidden = true }
        }
        updateLabels(["Account": "Tài khoản", "SelectArea": "S2 · Bùm Chíu"])
        // Leave space for the original atlas's separate "Chọn" badge at x=330.
        (bindings["SelectArea"]?.childNode(withName: "text") as? SKLabelNode)?.fontSize = 18
    }
    override func didFinishUpdate() { if loaded { reportUISmokeReady("entry") } }
}

@MainActor private struct OriginalServerView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    @State private var scene: OriginalScene?
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene { SpriteView(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
        }.task {
            guard scene == nil, let content = store.content else { return }
            let created = OriginalScene(content: content); created.addEntryBackground()
            let panel = created.load("UI/GameEnterCCB.ccb")
            for binding in ["miShow", "miRecentUp", "miRecentDown", "spRightSide"] { created.bindings[binding]?.isHidden = true }
            if let viewport = created.bindings["svNew"]?.childNode(withName: "ccbContent") {
                _ = created.load("UI/GameEnterAreaCCB.ccb", into: viewport)
                created.updateLabels(["lblServerName": "S2 · Bùm Chíu"])
                (created.bindings["lblServerName"]?.childNode(withName: "text") as? SKLabelNode)?.fontSize = 16
                created.bindings["Full"]?.isHidden = true
            }
            // One configured server, not a fabricated list of server entries.
            created.action = { _ in dismiss() }
            if let panel { created.addCloseButton(into: panel, at: CGPoint(x: 420, y: 660)) }
            scene = created
        }
    }
}

private enum OriginalAccountMode: Equatable { case login, register, createRole, session }
private struct OriginalAccountField {
    let id: String
    let placeholder: String
    let rect: CGRect
    let secure: Bool
    let value: Binding<String>
}

/// UIKit only supplies keyboard/editing; the panel, buttons and field skins are APK art.
@MainActor struct OriginalAccountView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    var close: (() -> Void)? = nil
    @State private var registering = false
    @State private var username = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var roleName = ""
    @State private var scene: OriginalAccountScene?
    private var mode: OriginalAccountMode {
        store.authenticated ? (store.roleID == 0 ? .createRole : .session) : registering ? .register : .login
    }
    private var fields: [OriginalAccountField] {
        switch mode {
        case .login, .register:
            var result = [OriginalAccountField(id: "username", placeholder: "Tài khoản", rect: CGRect(x: 94, y: 430, width: 292, height: 42), secure: false, value: $username),
                          OriginalAccountField(id: "password", placeholder: "Mật khẩu", rect: CGRect(x: 94, y: 362, width: 292, height: 42), secure: true, value: $password)]
            if registering { result.append(OriginalAccountField(id: "confirmation", placeholder: "Nhập lại mật khẩu", rect: CGRect(x: 94, y: 294, width: 292, height: 42), secure: true, value: $confirmation)) }
            return result
        case .createRole:
            return [OriginalAccountField(id: "role", placeholder: "Tên nhân vật", rect: CGRect(x: 94, y: 410, width: 292, height: 42), secure: false, value: $roleName)]
        case .session: return []
        }
    }
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene {
                OriginalAccountHost(scene: scene, fields: fields, busy: store.busy, submit: submit)
                    .aspectRatio(CGFloat(480) / 800, contentMode: .fit)
            }
        }
        .navigationBarHidden(true)
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = OriginalAccountScene(content: content)
            created.action = { callback in
                switch callback {
                case "submit": submit()
                case "toggle": registering.toggle(); password = ""; confirmation = ""
                case "close": closeView()
                case "logout": store.logout(); password = ""; confirmation = ""
                default: break
                }
            }
            scene = created; render()
        }
        .onChange(of: mode) { _ in render() }
    }
    private func render() { scene?.configure(mode: mode, fields: fields, roleName: store.roleName) }
    private func closeView() { if let close { close() } else { dismiss() } }
    private func submit() {
        guard !store.busy else { return }
        let account = username.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .login, .register:
            guard !account.isEmpty, !password.isEmpty else { store.error = "Nhập tài khoản và mật khẩu."; return }
            if registering, password != confirmation { store.error = "Mật khẩu nhập lại chưa khớp."; return }
            let secret = password, register = registering
            store.perform {
                try await store.login(username: account, password: secret, register: register)
                password = ""; confirmation = ""
                if store.world != nil { closeView() }
            }
        case .createRole:
            let name = roleName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { store.error = "Nhập tên nhân vật."; return }
            store.perform { try await store.createRole(name: name); if store.world != nil { closeView() } }
        case .session:
            store.perform { try await store.refresh(); closeView() }
        }
    }
}

@MainActor private final class OriginalAccountScene: OriginalScene {
    override func didFinishUpdate() { if children.count > 1 { reportUISmokeReady("account") } }
    func configure(mode: OriginalAccountMode, fields: [OriginalAccountField], roleName: String) {
        removeAllChildren(); bindings.removeAll(); addEntryBackground()
        let dimmer = SKSpriteNode(color: UIColor.black.withAlphaComponent(0.7), size: size)
        dimmer.anchorPoint = .zero; dimmer.zPosition = 0; addChild(dimmer)
        if let texture = sprites.texture(sheet: "UI/Login_otherbg.plist", frame: "DL_BG") {
            let panel = SKSpriteNode(texture: texture); panel.position = CGPoint(x: 240, y: 400); panel.zPosition = 1; addChild(panel)
        }
        let title = mode == .login ? "Đăng nhập" : mode == .register ? "Đăng ký" : mode == .createRole ? "Tạo nhân vật" : "Tài khoản"
        addText(title, at: CGPoint(x: 240, y: 624), size: 28)
        for field in fields {
            if let image = sprites.content.image("UI/Login/tmp/orange_edit.png") {
                let skin = SKSpriteNode(texture: SKTexture(image: image))
                skin.centerRect = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
                skin.size = CGSize(width: field.rect.width + 24, height: field.rect.height + 12)
                skin.position = CGPoint(x: field.rect.midX, y: field.rect.midY); skin.zPosition = 2; addChild(skin)
            }
        }
        if mode == .session {
            addText(roleName, at: CGPoint(x: 240, y: 470), size: 24)
            addText("S2 · Tam Quốc Bùm Chíu", at: CGPoint(x: 240, y: 420), size: 20)
            addButton("Đồng bộ", callback: "submit", at: CGPoint(x: 240, y: 350))
            addButton("Đăng xuất", callback: "logout", at: CGPoint(x: 240, y: 282))
        } else {
            addButton(mode == .createRole ? "Vào thành" : title, callback: "submit", at: CGPoint(x: 240, y: mode == .register ? 212 : 282))
            if mode != .createRole { addButton(mode == .login ? "Đăng ký" : "Đăng nhập", callback: "toggle", at: CGPoint(x: 240, y: mode == .register ? 144 : 214)) }
        }
        addCloseButton(into: self, at: CGPoint(x: 414, y: 650))
    }
    private func addText(_ text: String, at point: CGPoint, size: CGFloat) {
        let label = SKLabelNode(fontNamed: sprites.fontName("fonts/FZCuYuan-M03.ttf"))
        label.text = text; label.fontSize = size; label.fontColor = UIColor(red: 1, green: 0.97, blue: 0.68, alpha: 1)
        label.position = point; label.verticalAlignmentMode = .center; label.zPosition = 3; addChild(label)
    }
    private func addButton(_ title: String, callback: String, at point: CGPoint) {
        guard let texture = sprites.texture(sheet: "UI/tongyong_Button.plist", frame: "TYAN_1A") else { return }
        let button = SKSpriteNode(texture: texture); button.position = point; button.zPosition = 3
        button.centerRect = CGRect(x: 0.35, y: 0.35, width: 0.3, height: 0.3)
        button.size = CGSize(width: 180, height: 52)
        button.userData = ["callback": callback]; button.name = callback; addChild(button); bindings[callback] = button
        let label = SKLabelNode(fontNamed: sprites.fontName("fonts/FZCuYuan-M03.ttf"))
        label.text = title; label.fontSize = 20; label.verticalAlignmentMode = .center; label.zPosition = 1; button.addChild(label)
    }
}

@MainActor private struct OriginalAccountHost: UIViewRepresentable {
    let scene: OriginalAccountScene
    let fields: [OriginalAccountField]
    let busy: Bool
    let submit: () -> Void
    func makeUIView(context: Context) -> OriginalAccountSKView {
        let view = OriginalAccountSKView(); view.presentScene(scene); return view
    }
    func updateUIView(_ view: OriginalAccountSKView, context: Context) {
        view.setFields(fields, busy: busy, submit: submit)
    }
    static func dismantleUIView(_ view: OriginalAccountSKView, coordinator: ()) { view.endEditing(true) }
}

@MainActor private final class OriginalAccountSKView: SKView, UITextFieldDelegate {
    private var inputs: [String: UITextField] = [:]
    private var definitions: [OriginalAccountField] = []
    private var submit: (() -> Void)?
    func setFields(_ fields: [OriginalAccountField], busy: Bool, submit: @escaping () -> Void) {
        self.submit = submit; definitions = fields
        for key in Array(inputs.keys) where !fields.contains(where: { $0.id == key }) { inputs.removeValue(forKey: key)?.removeFromSuperview() }
        for (index, definition) in fields.enumerated() {
            let field: UITextField
            if let existing = inputs[definition.id] { field = existing }
            else {
                field = UITextField(); field.accessibilityIdentifier = definition.id; field.delegate = self
                field.borderStyle = .none; field.backgroundColor = .clear; field.textColor = .white
                field.autocapitalizationType = .none; field.autocorrectionType = .no; field.spellCheckingType = .no
                field.isSecureTextEntry = definition.secure; field.textContentType = definition.secure ? .password : definition.id == "username" ? .username : .nickname
                field.addTarget(self, action: #selector(changed(_:)), for: .editingChanged)
                inputs[definition.id] = field; addSubview(field)
            }
            if field.text != definition.value.wrappedValue { field.text = definition.value.wrappedValue }
            field.attributedPlaceholder = NSAttributedString(string: definition.placeholder, attributes: [.foregroundColor: UIColor(white: 1, alpha: 0.7)])
            field.isEnabled = !busy; field.returnKeyType = index + 1 < fields.count ? .next : .go
        }
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let scene, bounds.width > 0, bounds.height > 0 else { return }
        let ratio = min(bounds.width / scene.size.width, bounds.height / scene.size.height)
        for definition in definitions {
            guard let field = inputs[definition.id] else { continue }
            let topLeft = scene.convertPoint(toView: CGPoint(x: definition.rect.minX, y: definition.rect.maxY))
            let bottomRight = scene.convertPoint(toView: CGPoint(x: definition.rect.maxX, y: definition.rect.minY))
            field.frame = CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
            let name = (scene as? OriginalScene)?.sprites.fontName("fonts/FZCuYuan-M03.ttf") ?? "ArialMT"
            field.font = UIFont(name: name, size: 22 * ratio) ?? .systemFont(ofSize: 22 * ratio)
        }
    }
    @objc private func changed(_ field: UITextField) {
        guard let definition = definitions.first(where: { inputs[$0.id] === field }) else { return }
        definition.value.wrappedValue = field.text ?? ""
    }
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        if let index = definitions.firstIndex(where: { inputs[$0.id] === textField }), index + 1 < definitions.count {
            inputs[definitions[index + 1].id]?.becomeFirstResponder()
        } else { endEditing(true); submit?() }
        return false
    }
}

private enum CityPage: String, Identifiable { case heroes, mail, events, loginRewards, tasks, arena, guild, recruit, bag, campaign, account; var id: String { rawValue } }

enum OriginalCollectionKind: Equatable {
    case heroes, mail, bag, tasks, arena, signIn, loginRewards

    var layout: (scene: String, viewport: String) {
        switch self {
        case .heroes: return ("BagHeroLayer", "ItemList")
        case .mail: return ("RewardLayer", "ScrollView")
        case .bag: return ("BagLayer", "BagItem")
        case .tasks: return ("TaskLayer", "scrollview")
        case .arena: return ("PvpLayer", "pvpList")
        case .signIn: return ("Activity_month", "scrollview")
        case .loginRewards: return ("Activity_ContinuousLoginLayer", "GiftView")
        }
    }
}

@MainActor struct OriginalRecruitView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    @State private var scene: OriginalScene?
    @State private var confirmingGold = false

    var body: some View {
        ZStack {
            Color.black
            if let scene { SpriteView(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
        }
        .navigationBarHidden(true)
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = OriginalScene(content: content)
            _ = created.load("UI/RecruitLayerWithAnimation.ccb")
            _ = created.load("UI/MenuButton.ccb")
            created.bindings["youqingdianNum"]?.isHidden = true
            created.action = { callback in
                switch callback {
                case "lvKaBtnClick": store.perform { try await store.recruit(type: 1, paid: false) }
                case "lankaBtnClick": store.perform { try await store.recruit(type: 2, paid: false) }
                case "zikaBtnClick":
                    let freeAt = (store.world?.recruit.lastPurple ?? 0) + 172800
                    if Int(Date().timeIntervalSince1970) >= freeAt {
                        store.perform { try await store.recruit(type: 3, paid: false) }
                    } else {
                        confirmingGold = true
                    }
                case "MainPage", "ReturnClick": dismiss()
                default: break
                }
            }
            scene = created
            update(world: store.world)
        }
        .onReceive(store.$world) { update(world: $0) }
        .confirmationDialog("Dùng 288 vàng để chiêu mộ?", isPresented: $confirmingGold, titleVisibility: .visible) {
            Button("Chiêu mộ · 288 vàng") { store.perform { try await store.recruit(type: 3, paid: true) } }
        }
    }

    private func update(world: GameWorld?) {
        guard let world else { return }
        let wine = world.items.filter { $0.config == 10 }.reduce(0) { $0 + $1.count }
        let remaining = max(0, world.recruit.lastPurple + 172800 - Int(Date().timeIntervalSince1970))
        scene?.updateLabels(["lvKaNum": String(wine), "ziFree": remaining == 0 ? "Miễn phí" : "288 vàng",
                             "time1": remaining == 0 ? "" : "\(remaining / 3600) giờ \(remaining % 3600 / 60) phút"])
    }
}

struct OriginalCollectionRow: Equatable {
    let id: String
    let template: String
    let height: CGFloat
    let labels: [String: String]
    var images: [String: String] = [:]
    var hidden: [String] = []
    var disabled: [String] = []
    var selectable = true
}

@MainActor struct OriginalCollectionView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let kind: OriginalCollectionKind
    @State private var selectedMail: GameMail?
    @State private var selectedHero: OwnedItem?
    @State private var selectedItem: OwnedItem?
    @State private var selectedEnemy: ArenaEnemy?

    private var rows: [OriginalCollectionRow] {
        switch kind {
        case .mail:
            return (store.world?.mail ?? []).map {
                OriginalCollectionRow(id: String($0.id), template: "EmailCCB", height: 94,
                                      labels: ["biaoti": $0.title, "fajianren": $0.sender, "shijian": ""],
                                      hidden: ["ReadTip"])
            }
        case .heroes:
            return (store.world?.items ?? []).compactMap { item in
                guard let hero = store.content?.hero(item.config) else { return nil }
                return OriginalCollectionRow(id: String(item.id), template: "BagHero", height: 160,
                                             labels: ["HeroName": hero.name, "HeroSrongLevel": "Cấp \(item.level)",
                                                      "shangzhen": item.position > 0 ? "Đang ra trận" : "Ra trận",
                                                      "HeroAbility": "★ \(item.star)", "HeroPro": ""],
                                             images: ["HeroHead": hero.head],
                                             hidden: ["canZS", "cantZS", "canJS", "cantJS", "canTP", "cantTP", "HeroFlyingOk", "HeroFlyingAlready"])
            }
        case .bag:
            return (store.world?.items ?? []).filter { store.content?.hero($0.config) == nil }.map { item in
                let definition = store.content?.item(item.config)
                return OriginalCollectionRow(id: String(item.id), template: "BagStuff", height: 160,
                                             labels: ["StuffName": definition?.name ?? "Vật phẩm \(item.config)",
                                                      "StuffNum": "× \(item.count)", "desc": definition?.info ?? ""],
                                             images: ["Icon": definition?.icon ?? ""], hidden: ["sale", "saleTXT"])
            }
        case .tasks:
            return (store.world?.achievements ?? []).filter { !$0.taken }.compactMap { progress in
                guard let definition = store.content?.catalog.achievements.first(where: { $0.id == progress.id }) else { return nil }
                return OriginalCollectionRow(id: String(progress.id), template: "RewardCCB", height: 94,
                                             labels: ["GiftTitle": definition.title, "GiftInfo": definition.info,
                                                      "FinishCount": "\(progress.count) / \(definition.required)",
                                                      "TakeButtonTTF": "Nhận", "GiftTips": ""],
                                             hidden: ["chongzhinode", "chongzhibtnnode", "TakeButtonTTFyiling", "giftnode", "IconButton"],
                                             disabled: progress.count < definition.required ? ["TakeButton"] : [])
            }
        case .arena:
            return (store.arena?.enemies ?? []).map { enemy in
                var images: [String: String] = [:]
                for (index, hero) in enemy.heroes.prefix(2).enumerated() {
                    images["heroheadimage\(index + 1)"] = store.content?.hero(hero.config)?.head ?? ""
                }
                return OriginalCollectionRow(id: String(enemy.id), template: "PvpEnemyInfoCCB1", height: 160,
                                             labels: ["name": enemy.name, "rank": String(enemy.rank),
                                                      "level": "Cấp \(enemy.level)", "HeroAbility": String(enemy.power), "itemNum": ""],
                                             images: images)
            }
        case .signIn:
            guard let event = store.monthlyEvent else { return [] }
            return event.rewards.map { day in
                let signed = event.calendar.days.indices.contains(day.day - 1) && event.calendar.days[day.day - 1] != 0
                let reward = day.rewards.first
                let iconID = reward?.type == 6 ? 20 : reward?.type == 2 ? 16 : reward?.item ?? 0
                return OriginalCollectionRow(id: String(day.day), template: "Activity_MonthCCB", height: 120,
                                             labels: ["day": String(day.day), "num": reward.map { String($0.count) } ?? ""],
                                             images: ["item": store.content?.item(iconID)?.icon ?? ""],
                                             hidden: ["buqian", "yiguoqi", "vip"] + (signed ? ["kelingquBG"] : ["yilingqu"]),
                                             disabled: signed || day.day != event.calendar.day ? ["item"] : [])
            }
        case .loginRewards:
            guard let event = store.loginEvent else { return [] }
            return event.milestones.map { milestone in
                let taken = event.claims.contains(milestone.id)
                var labels = ["lblDay": "Ngày \(milestone.day)", "lblGet": "Nhận", "lblAlreadyGet": "Đã nhận"]
                var images: [String: String] = [:]
                var hidden = taken ? ["miGet"] : ["spAlready", "lblAlreadyGet"]
                for index in 0..<4 {
                    let slot = "gift7-\(index)"
                    guard milestone.rewards.indices.contains(index) else { hidden.append(slot); continue }
                    let reward = milestone.rewards[index]
                    let id = reward.type == 6 ? 20 : reward.type == 2 ? 16 : reward.item
                    labels[slot + "/ItemName"] = store.content?.itemName(id) ?? "Vật phẩm \(id)"
                    labels[slot + "/num"] = "×\(reward.count)"
                    images[slot + "/itemIcon"] = store.content?.item(id)?.icon ?? ""
                    hidden.append(slot + "/AlreadyTip")
                }
                return OriginalCollectionRow(id: String(milestone.id), template: "Activity_ContinuousLoginCCB", height: 119,
                                             labels: labels, images: images, hidden: hidden,
                                             disabled: event.claimedToday || event.nextID != milestone.id ? ["miGet"] : [])
            }
        }
    }

    var body: some View {
        Group {
            if let content = store.content {
                OriginalCollectionHost(content: content, kind: kind, rows: rows,
                                       silver: store.world?.silver ?? 0, gems: store.world?.gems ?? 0,
                                       labels: ["ArenaLevel": String(store.arena?.rank ?? 0), "JJCNum": String(store.arena?.remaining ?? 0),
                                                "Day": String(store.monthlyEvent?.calendar.signedCount ?? 0)],
                                       action: activate)
            }
        }
        .navigationBarHidden(true)
        .sheet(item: $selectedMail) { mail in
            OriginalMailView(mail: mail).environmentObject(store)
        }
        .fullScreenCover(item: $selectedHero) { hero in
            OriginalHeroView(uid: hero.id).environmentObject(store)
        }
        .fullScreenCover(item: $selectedItem) { item in
            OriginalItemView(uid: item.id).environmentObject(store)
        }
        .task {
            if kind == .arena, store.authenticated, !store.busy {
                store.perform { try await store.loadArena() }
            } else if (kind == .signIn || kind == .loginRewards), store.authenticated, !store.busy {
                store.perform { try await store.loadEvents() }
            }
        }
        .confirmationDialog("Khiêu chiến \(selectedEnemy?.name ?? "")? Sử dụng 1 lượt đấu khi server tính trận thành công.",
                            isPresented: Binding(get: { selectedEnemy != nil }, set: { if !$0 { selectedEnemy = nil } }),
                            titleVisibility: .visible) {
            if let enemy = selectedEnemy {
                Button("Khiêu chiến") {
                    selectedEnemy = nil
                    store.perform { try await store.fight(enemy) }
                }
            }
        }
        .fullScreenCover(item: $store.battle) { replay in
            BattleView(replay: replay).environmentObject(store)
        }
    }

    private func activate(_ callback: String) {
        if callback.hasPrefix("row:") {
            let id = String(callback.dropFirst(4))
            switch kind {
            case .mail: selectedMail = store.world?.mail.first { String($0.id) == id }
            case .heroes:
                selectedHero = store.world?.items.first { String($0.id) == id }
            case .bag: selectedItem = store.world?.items.first { String($0.id) == id }
            case .tasks:
                if let value = Int(id) { store.perform { try await store.claimAchievement(value); try await store.refresh() } }
            case .arena:
                guard (store.arena?.remaining ?? 0) > 0 else {
                    store.notice = "Đã hết lượt đấu hôm nay."
                    return
                }
                selectedEnemy = store.arena?.enemies.first { String($0.id) == id }
            case .signIn:
                guard let day = Int(id), day == store.monthlyEvent?.calendar.day,
                      store.monthlyEvent?.calendar.signedToday == false else { return }
                store.perform { try await store.signToday() }
            case .loginRewards:
                guard let milestone = Int(id), store.loginEvent?.nextID == milestone,
                      store.loginEvent?.claimedToday == false else { return }
                store.perform { try await store.claimLogin(milestone) }
            }
        } else if kind == .signIn, let box = ["Day_7Click": 1, "Day_14Click": 2, "Day_21Click": 3, "Day_28Click": 4][callback] {
            store.perform { try await store.claimSignBox(box) }
        } else if ["close", "back", "backClick", "ReturnClick", "MainPage", "BackButton", "BackBtnHandler", "backBtnHandler"].contains(callback) {
            dismiss()
        }
    }
}

@MainActor struct OriginalCollectionHost: UIViewRepresentable {
    let content: GameContent
    let kind: OriginalCollectionKind
    let rows: [OriginalCollectionRow]
    let silver: Int
    let gems: Int
    let labels: [String: String]
    let action: (String) -> Void
    var selectionTitle: String? = nil

    func makeUIView(context: Context) -> SKView {
        let view = SKView()
        view.presentScene(OriginalCollectionScene(content: content, kind: kind))
        return view
    }

    func updateUIView(_ view: SKView, context: Context) {
        guard let scene = view.scene as? OriginalCollectionScene else { return }
        scene.action = action
        scene.setSelectionTitle(selectionTitle)
        scene.populate(rows: rows, silver: silver, gems: gems)
        scene.updateLabels(labels)
    }
}

@MainActor final class OriginalCollectionScene: OriginalScene {
    private let kind: OriginalCollectionKind
    private let list = SKNode()
    private var viewportHeight: CGFloat = 0
    private var totalHeight: CGFloat = 0
    private var previousY: CGFloat?
    private var previousRows: [OriginalCollectionRow]?
    private var pendingRows: [OriginalCollectionRow] = []
    private var pendingSilver = 0
    private var pendingGems = 0
    private var menu: SKNode?
    private var pendingSelectionTitle: String?

    init(content: GameContent, kind: OriginalCollectionKind) {
        self.kind = kind
        super.init(content: content)
    }

    required init?(coder: NSCoder) { fatalError("Use content initializer") }

    override func didFinishUpdate() {
        guard pendingSelectionTitle != nil, viewportHeight > 0, previousRows != nil else { return }
        for screen in ["training", "equipment-list", "formation"] where ProcessInfo.processInfo.arguments.contains("--show-" + screen) {
            reportUISmokeReady(screen)
        }
    }

    override func didMove(to view: SKView) {
        guard children.isEmpty else { return }
        _ = load("UI/\(kind.layout.scene).ccb")
        menu = load("UI/MenuButton.ccb")
        bindings["nodeNoMail"]?.isHidden = true
        guard let viewport = bindings[kind.layout.viewport],
              let origin = viewport.childNode(withName: "ccbContent"),
              let widthNumber = viewport.userData?["contentWidth"] as? NSNumber,
              let heightNumber = viewport.userData?["contentHeight"] as? NSNumber else { return }
        let width = CGFloat(widthNumber.doubleValue)
        let height = CGFloat(heightNumber.doubleValue)
        viewportHeight = height
        let crop = SKCropNode()
        let mask = SKSpriteNode(color: .white, size: CGSize(width: width, height: height))
        mask.anchorPoint = .zero
        crop.maskNode = mask
        origin.removeAllChildren()
        origin.addChild(crop)
        crop.addChild(list)
        populate(rows: pendingRows, silver: pendingSilver, gems: pendingGems)
        setSelectionTitle(pendingSelectionTitle)
    }

    func setSelectionTitle(_ title: String?) {
        pendingSelectionTitle = title
        guard viewportHeight > 0, let title else { return }
        menu?.isHidden = true
        for name in ["BagStuffBtn", "BagStoneBtn", "BagWeaponBtn", "BagPieceBtn", "PageDown", "PageUp", "TipPieceItem", "TipBagItem", "TipWeaponItem"] { bindings[name]?.isHidden = true }
        updateLabels(["HeroAbility": ""])
        if let label = childNode(withName: "selectionTitle") as? SKLabelNode { label.text = title; return }
        let label = SKLabelNode(fontNamed: sprites.fontName("fonts/FZCuYuan-M03.ttf"))
        label.name = "selectionTitle"; label.text = title; label.fontSize = 22; label.position = CGPoint(x: 240, y: 690); label.zPosition = 30
        addChild(label); addCloseButton(into: self, at: CGPoint(x: 442, y: 695))
    }

    func populate(rows: [OriginalCollectionRow], silver: Int, gems: Int) {
        pendingRows = rows
        pendingSilver = silver
        pendingGems = gems
        updateLabels(["lblGold": String(silver), "lblYuanbao": String(gems)])
        guard previousRows != rows, viewportHeight > 0 else { return }
        previousRows = rows
        let oldOffset = list.position.y
        list.removeAllChildren()
        totalHeight = 0
        let screenBindings = bindings
        let columns = kind == .signIn ? 4 : 1
        for (index, row) in rows.enumerated() {
            bindings = [:]
            guard let cell = load("UI/\(row.template).ccb", into: list) else { continue }
            cell.position = CGPoint(x: CGFloat(index % columns) * 110,
                                    y: viewportHeight - CGFloat(index / columns + 1) * row.height)
            totalHeight = CGFloat(index / columns + 1) * row.height
            updateLabels(row.labels)
            for name in row.labels.keys where !name.contains("/") { bindings[name]?.zPosition = 20 }
            cell.enumerateChildNodes(withName: "//*") { node, _ in
                if let label = node as? SKLabelNode, label.text == "详情" {
                    label.text = self.pendingSelectionTitle == nil ? "Xem" : "Chọn"
                }
            }
            for (name, text) in row.labels where name.contains("/") {
                (rowBinding(name)?.childNode(withName: "text") as? SKLabelNode)?.text = text
            }
            for name in row.hidden { rowBinding(name)?.isHidden = true }
            for (name, path) in row.images {
                if let image = sprites.content.image(path), let art = rowBinding(name)?.childNode(withName: "art") as? SKSpriteNode {
                    art.texture = SKTexture(image: image)
                    let factor = min(art.size.width / image.size.width, art.size.height / image.size.height)
                    art.size = CGSize(width: image.size.width * factor, height: image.size.height * factor)
                }
            }
            rebind(cell, callback: row.selectable ? "row:" + row.id : "disabled")
            cell.alpha = row.selectable ? 1 : 0.5
            for name in row.disabled {
                bindings[name]?.alpha = 0.4
                bindings[name]?.userData?["callback"] = "disabled"
            }
        }
        bindings = screenBindings
        if pendingSelectionTitle != nil { updateLabels(["Page": "\(rows.count) mục"]) }
        list.position.y = min(max(0, totalHeight - viewportHeight), oldOffset)
    }

    private func rebind(_ node: SKNode, callback: String) {
        if node.userData?["callback"] != nil { node.userData?["callback"] = callback }
        for child in node.children { rebind(child, callback: callback) }
    }

    private func rowBinding(_ name: String) -> SKNode? {
        let parts = name.split(separator: "/", maxSplits: 1).map(String.init)
        guard let root = bindings[parts[0]] else { return nil }
        return parts.count == 1 ? root : root.childNode(withName: "//" + parts[1])
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        previousY = touches.first?.location(in: self).y
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let currentY = touches.first?.location(in: self).y, let previousY else { return }
        list.position.y = min(max(0, totalHeight - viewportHeight), max(0, list.position.y + currentY - previousY))
        self.previousY = currentY
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        previousY = nil
    }
}

@MainActor struct OriginalMailView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let mail: GameMail
    @State private var scene: OriginalScene?

    var body: some View {
        ZStack {
            Color.black
            if let scene { SpriteView(scene: scene).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
        }
        .task {
            guard scene == nil, let content = store.content else { return }
            let created = OriginalScene(content: content)
            _ = created.load("UI/EmailOpenLayer.ccb")
            created.updateLabels(["biaoti": mail.title, "fajianren": mail.sender, "lblDate": "", "lblTake": "Nhận", "lblConfirm": "Đóng"])
            if let viewport = created.bindings["scrollview"]?.childNode(withName: "ccbContent") {
                let body = SKLabelNode(fontNamed: "ArialMT")
                body.text = mail.body
                body.fontSize = 18
                body.fontColor = .brown
                body.preferredMaxLayoutWidth = 350
                body.numberOfLines = 0
                body.horizontalAlignmentMode = .left
                body.verticalAlignmentMode = .top
                body.position = CGPoint(x: 0, y: 145)
                viewport.addChild(body)
            }
            if let viewport = created.bindings["svItem"]?.childNode(withName: "ccbContent") {
                for (index, attachment) in mail.attachments.enumerated() {
                    let path = attachment.type == 1 ? content.item(20)?.icon : attachment.type == 2 ? content.item(16)?.icon : content.item(attachment.item)?.icon
                    guard let path, let image = content.image(path) else { continue }
                    let icon = SKSpriteNode(texture: SKTexture(image: image))
                    icon.size = CGSize(width: 64, height: 64)
                    icon.position = CGPoint(x: 38 + CGFloat(index % 5) * 70, y: 65)
                    let count = SKLabelNode(fontNamed: "Arial-BoldMT")
                    count.text = "×\(attachment.count)"
                    count.fontSize = 15
                    count.position.y = -45
                    icon.addChild(count)
                    viewport.addChild(icon)
                }
            }
            created.action = { callback in
                if ["lingqu", "lingquclick", "lingquClick", "Take", "takeClick"].contains(callback), !mail.attachments.isEmpty {
                    store.perform { try await store.claim(mail); dismiss() }
                } else if callback.lowercased().contains("close") || callback.lowercased().contains("back") || mail.attachments.isEmpty {
                    dismiss()
                }
            }
            scene = created
        }
    }
}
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
                    case "huodongClick", "guoqingClick": page = .events
                    case "jiangliClick": page = .loginRewards
                    case "leitaiClick", "LeiTaiBtnHandler", "paihangClick", "StartPvp": page = .arena
                    case "BuluoClick", "buluoClick", "menuCallbackBuluo", "HorseBtnHandler": page = .guild
                    case "mingjiangClick", "TavernBtnHandler", "RecruitBtnHandler": page = .recruit
                    case "HeroLevelUpBtnHandler", "TrainBtnHandler", "SelectHero": page = .heroes
                    case "jingongClick", "FightBtnHandler", "StartPve": page = .campaign
                    case "jishiClick", "gemstoneBagSelector", "SelectBag", "SelectMall": page = .bag
                    case "shezhiBtnHandler", "ZhugongBtnHandler": page = .account
                    case "MainPage": page = nil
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
                        case .heroes: OriginalCollectionView(kind: .heroes)
                        case .mail: OriginalCollectionView(kind: .mail)
                        case .events: OriginalCollectionView(kind: .signIn)
                        case .loginRewards: OriginalCollectionView(kind: .loginRewards)
                        case .tasks: OriginalCollectionView(kind: .tasks)
                        case .arena: OriginalCollectionView(kind: .arena)
                        case .guild: GuildView()
                        case .recruit: OriginalRecruitView()
                        case .bag: OriginalCollectionView(kind: .bag)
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
        _ = load("UI/MenuButton.ccb")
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
