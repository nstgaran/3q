import SwiftUI
import SpriteKit

@MainActor struct ArenaView: View {
    @EnvironmentObject var store: GameStore
    @State private var selected: ArenaEnemy?
    var body: some View {
        List {
            if let arena = store.arena {
                Section { Text("Hạng \(arena.rank) · Còn \(arena.remaining)/5 lượt hôm nay") }
                ForEach(arena.enemies) { enemy in
                    Section {
                        Text(enemy.name).font(.headline); Text("Cấp \(enemy.level) · Hạng \(enemy.rank) · Lực chiến \(enemy.power)")
                        HStack { ForEach(Array(enemy.heroes.enumerated()), id: \.offset) { _, hero in if let definition = store.content?.hero(hero.config) { HeroArt(path: definition.head, size: 48) } } }
                        Button("Khiêu chiến") { selected = enemy }.disabled(arena.remaining <= 0)
                    }
                }
                if arena.enemies.isEmpty { Text("Chưa có đối thủ trong máy chủ.") }
            } else { Text("Đang tải đấu trường…") }
        }.navigationTitle("Đấu trường")
            .task { if store.authenticated, !store.busy { store.perform { try await store.loadArena() } } }
            .toolbar { Button("Làm mới") { store.perform { try await store.loadArena() } } }
            .confirmationDialog("Khiêu chiến \(selected?.name ?? "")? Sử dụng 1 lượt đấu khi server tính trận thành công.", isPresented: Binding(get: { selected != nil }, set: { if !$0 { selected = nil } }), titleVisibility: .visible) {
                if let enemy = selected { Button("Khiêu chiến") { selected = nil; store.perform { try await store.fight(enemy) } } }
            }
            .fullScreenCover(item: $store.battle) { replay in BattleView(replay: replay).environmentObject(store) }
    }
}
@MainActor struct BattleView: View {
    @EnvironmentObject var store: GameStore
    @Environment(\.dismiss) private var dismiss
    let replay: BattleReplay
    @State private var scene: BattleScene?
    @State private var finished = false
    @State private var paused = false
    @State private var fast = false
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scene { SpriteView(scene: scene, isPaused: paused).aspectRatio(CGFloat(480) / 800, contentMode: .fit) }
            VStack {
                HStack {
                    Button(paused ? "Tiếp tục" : "Tạm dừng") { paused.toggle() }
                    Spacer()
                    Button(fast ? "Tốc độ ×2" : "Tốc độ ×1") { fast.toggle(); scene?.speed = fast ? 2 : 1 }
                }.padding().background(.ultraThinMaterial)
                Spacer()
                if finished {
                    VStack(spacing: 12) {
                        Text(replay.won ? "Chiến thắng" : "Thất bại").font(.largeTitle.bold()).foregroundColor(.yellow)
                        ForEach(Array(replay.rewards.enumerated()), id: \.offset) { _, reward in Text("\(reward.type == 2 ? "Bạc" : store.content?.itemName(reward.item) ?? String(reward.item)): +\(reward.count)") }
                        Button("Trở về đấu trường") { dismiss() }.buttonStyle(.borderedProminent)
                    }.padding(24).background(.regularMaterial).cornerRadius(20)
                    Spacer()
                }
            }.foregroundColor(.white)
        }.task {
            guard scene == nil, let content = store.content else { return }
            let created = BattleScene(content: content, replay: replay, team: store.battleTeam, player: store.roleName)
            created.didFinish = { finished = true }; scene = created
        }
    }
}

// Presents the server's native ordered timeline. It never calculates rewards or sends a win.
@MainActor final class BattleScene: OriginalScene {
    private let replay: BattleReplay
    private let team: [OwnedItem]
    private let player: String
    private var leftIndex = 0, rightIndex = 0, turn = 0
    private var left = SKSpriteNode(), right = SKSpriteNode()
    private var rightHP = 0
    private var enemyHP: [Int] = []
    private let hpLabel = SKLabelNode(fontNamed: "Arial-BoldMT")
    private var started = false
    var didFinish: (() -> Void)?
    init(content: GameContent, replay: BattleReplay, team: [OwnedItem], player: String) {
        self.replay = replay; self.team = team; self.player = player; super.init(content: content)
    }
    required init?(coder: NSCoder) { fatalError("Use the replay initializer") }
    override func didMove(to view: SKView) {
        guard !started else { return }; started = true
        _ = load("UI/PvpBattle.ccb")
        // These are runtime containers populated by the original Android scene as well.
        for key in ["ccbLeftHeroList", "ccbRightHeroList", "ccbBloodRIght", "ccbBloodLeft", "spHeroIconR", "spHeroIconL", "NodeBeastCrazy", "PetSkillL", "PetSkillR", "bossDamageNode"] { bindings[key]?.isHidden = true }
        updateLabels(["lblPlayerLeft": player, "lblPlayerRight": "Đối thủ", "lblLeftHero": "", "lblRightHero": "", "lblSkillLeft": "", "lblSkillRight": "", "lblHorseLeft": "", "lblHorseRight": ""])
        hpLabel.position = CGPoint(x: 240, y: 580); hpLabel.fontSize = 18; hpLabel.zPosition = 500; addChild(hpLabel)
        enemyHP = replay.enemies.map(\.hp); showFighters(); run(.sequence([.wait(forDuration: 0.8), .run { [weak self] in self?.nextTurn() }]))
    }
    private func fighter(_ config: Int, at point: CGPoint, mirrored: Bool) -> SKSpriteNode {
        let definition = sprites.content.hero(config)
        let node = SKSpriteNode(); node.position = point; node.zPosition = 400
        if let definition, let idle = sprites.animation(definition, containing: "idle") {
            node.texture = idle.0.first; node.size = idle.0[0].size(); node.setScale(0.7)
            node.run(.repeatForever(.animate(with: idle.0, timePerFrame: idle.1)), withKey: "idle")
        } else if let definition, let image = sprites.content.image(definition.body) {
            node.texture = SKTexture(image: image); node.size = CGSize(width: image.size.width * 0.6, height: image.size.height * 0.6)
        }
        if mirrored { node.xScale = -abs(node.xScale) }; addChild(node); return node
    }
    private func idle(_ node: SKSpriteNode, config: Int) {
        guard node.parent != nil, let definition = sprites.content.hero(config), let clip = sprites.animation(definition, containing: "idle") else { return }
        node.run(.repeatForever(.animate(with: clip.0, timePerFrame: clip.1)), withKey: "idle")
    }
    private func showFighters() {
        left.removeFromParent(); right.removeFromParent()
        guard leftIndex < team.count, rightIndex < replay.enemies.count else { return }
        let l = team[leftIndex], r = replay.enemies[rightIndex]
        left = fighter(l.config, at: CGPoint(x: 135, y: 290), mirrored: false)
        right = fighter(r.config, at: CGPoint(x: 345, y: 290), mirrored: true)
        rightHP = enemyHP[rightIndex]; hpLabel.text = "\(rightHP)/\(r.maxHP)"
        updateLabels(["lblLeftHero": sprites.content.hero(l.config)?.name ?? "", "lblRightHero": sprites.content.hero(r.config)?.name ?? "", "lblHeroLvL": "Cấp \(l.level)", "lblHeroLvR": "Cấp \(r.level)"])
    }
    private func nextTurn() {
        guard turn < replay.turns.count, leftIndex < team.count, rightIndex < replay.enemies.count else { didFinish?(); return }
        let event = replay.turns[turn]; turn += 1
        let attacker = event.leftAttacks ? left : right, defender = event.leftAttacks ? right : left
        let config = event.leftAttacks ? team[leftIndex].config : replay.enemies[rightIndex].config
        let home = attacker.position
        attacker.removeAction(forKey: "idle")
        var duration = 0.55
        if let definition = sprites.content.hero(config), let attack = sprites.animation(definition, containing: event.animationName) {
            duration = max(0.3, Double(attack.0.count) * attack.1)
            attacker.run(.sequence([.animate(with: attack.0, timePerFrame: attack.1), .run { [weak self, weak attacker] in if let attacker { self?.idle(attacker, config: config) } }]))
        }
        attacker.run(.sequence([.moveBy(x: event.leftAttacks ? 55 : -55, y: 0, duration: 0.15), .wait(forDuration: duration * 0.45), .move(to: home, duration: 0.15)]))
        run(.sequence([.wait(forDuration: duration * 0.45), .run { [weak self, weak defender] in
            guard let self, let defender else { return }
            let damage = SKLabelNode(fontNamed: "Arial-BoldMT"); damage.text = event.damage > 0 ? "−\(event.damage)" : "Né"; damage.fontSize = 28; damage.fontColor = .yellow; damage.position = CGPoint(x: defender.position.x, y: 390); damage.zPosition = 600; self.addChild(damage)
            damage.run(.sequence([.group([.moveBy(x: 0, y: 45, duration: 0.7), .fadeOut(withDuration: 0.7)]), .removeFromParent()]))
            defender.run(.sequence([.colorize(with: .red, colorBlendFactor: 0.8, duration: 0.08), .colorize(withColorBlendFactor: 0, duration: 0.2)]))
            if event.leftAttacks { self.rightHP = event.defenderDies ? 0 : max(0, self.rightHP - event.damage); self.enemyHP[self.rightIndex] = self.rightHP; self.hpLabel.text = "\(self.rightHP)/\(self.replay.enemies[self.rightIndex].maxHP)" }
        }, .wait(forDuration: duration * 0.55 + 0.15), .run { [weak self] in
            guard let self else { return }
            if event.defenderDies {
                let fallen = event.leftAttacks ? self.right : self.left
                let id = event.leftAttacks ? self.replay.enemies[self.rightIndex].config : self.team[self.leftIndex].config
                fallen.removeAllActions()
                let clip = self.sprites.content.hero(id).flatMap { self.sprites.animation($0, containing: "dead") }
                let death = clip.map { SKAction.animate(with: $0.0, timePerFrame: $0.1) } ?? .fadeOut(withDuration: 0.3)
                fallen.run(.sequence([death, .run { [weak self] in
                    guard let self else { return }; if event.leftAttacks { self.rightIndex += 1 } else { self.leftIndex += 1 }; self.showFighters(); self.nextTurn()
                }]))
            } else { self.nextTurn() }
        }]))
    }
}
