import Foundation
import SwiftUI

@MainActor final class GameStore: ObservableObject {
    @Published var content: GameContent?
    @Published var world: GameWorld?
    @Published var roleName = ""
    @Published var roleID = 0
    @Published var authenticated = false
    @Published var busy = false
    @Published var nativeFeedbackOwners = 0
    @Published var error: String?
    @Published var notice: String?
    @Published var loginEvent: LoginEvent?
    @Published var monthlyEvent: MonthlyEvent?
    @Published var guild: GuildState?
    @Published var guilds: [GuildSummary] = []
    @Published var applications: Set<UInt64> = []
    @Published var members: [GuildMember] = []
    @Published var shop: GuildShop?
    @Published var arena: ArenaState?
    @Published var battle: BattleReplay?
    @Published var battleTeam: [OwnedItem] = []
    private let network = GameConnection()
    private let api = URL(string: "https://103.77.215.89/v110/")!
    private var token: String?
    init() {
        do { content = try GameContent() } catch { self.error = error.localizedDescription }
        network.onFrame = { [weak self] frame in try self?.receive(frame) }
        network.onDisconnect = { [weak self] error in self?.logout(); self?.error = error.localizedDescription }
        network.onRuleError = { [weak self] message in self?.error = message }
    }
    func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard uiSmokeScreen == nil else { error = "Chế độ kiểm tra giao diện không gửi lệnh chơi game."; return }
        guard !busy else { return }; busy = true; error = nil; notice = nil
        Task { defer { busy = false }; do { try await action() } catch { self.error = error.localizedDescription } }
    }
    var uiSmokeScreen: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("--ui-smoke") else { return nil }
        if arguments.contains("--show-hero") { return "hero" }
        if arguments.contains("--show-item") { return "item" }
        for screen in ["training", "equipment-list", "formation"] where arguments.contains("--show-" + screen) { return screen }
        return nil
    }
    func prepareUISmokeWorld() {
        guard uiSmokeScreen != nil, world == nil, let content else { return }
        do {
            let file = Bundle.main.bundleURL.appendingPathComponent("ui-smoke-world.bin")
            world = try GameWorld.read(Data(contentsOf: file), schema: content.schema)
        } catch { self.error = "Không nạp được dữ liệu kiểm tra giao diện." }
    }
    private struct Auth: Decodable { let userId: Int; let token: String }
    private struct APIError: Decodable { let error: String }
    func login(username: String, password: String, register: Bool = false) async throws {
        guard content != nil else { throw WireError.invalid("Chưa nạp được tài nguyên.") }
        var request = URLRequest(url: api.appendingPathComponent(register ? "auth/register" : "auth/login")); request.httpMethod = "POST"; request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(["username": username, "password": password])
        let (body, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw WireError.invalid((try? JSONDecoder().decode(APIError.self, from: body).error) ?? "Không đăng nhập được.") }
        let auth = try JSONDecoder().decode(Auth.self, from: body)
        do {
            try await network.connect(host: "103.77.215.89", port: 8102)
            let device = UserDefaults.standard.string(forKey: "device") ?? UUID().uuidString; UserDefaults.standard.set(device, forKey: "device")
            var w = WireWriter(); w.string(String(auth.userId)); w.string(auth.token); w.string("3qbc-local"); w.string(""); w.string(auth.token); w.int(1); w.string(""); w.int(2); w.string(device)
            var login = WireReader(try await network.request(opcode: 2000006, payload: w.data))
            guard try login.bool() else { throw WireError.invalid("Phiên đăng nhập bị từ chối.") }
            _ = try login.string(); _ = try login.int(); _ = try login.byte(); try login.end()
            token = auth.token; authenticated = true
            var list = WireReader(try await network.request(opcode: 2000002)); roleID = try list.int(); roleName = try list.string()
            _ = try list.bool(); _ = try list.int(); _ = try list.int(); _ = try list.string(); _ = try list.int(); try list.end()
            if roleID > 0 { try await enterWorld() }
        } catch { logout(); throw error }
    }
    func createRole(name: String) async throws {
        var w = WireWriter(); w.string(name); w.bool(false); w.int(1)
        var r = WireReader(try await network.request(opcode: 2000003, payload: w.data))
        guard try r.int() == 0 else { throw WireError.invalid("Tên nhân vật không hợp lệ hoặc đã được sử dụng.") }
        roleID = try r.int(); roleName = try r.string(); _ = try r.bool(); _ = try r.int(); try r.end(); try await enterWorld()
    }
    private func enterWorld() async throws {
        var w = WireWriter(); w.int(roleID); var r = WireReader(try await network.request(opcode: 2000004, payload: w.data))
        guard try r.bool() else { throw WireError.invalid("Không chọn được nhân vật.") }; _ = try r.int(); try r.end(); try await refresh()
    }
    func refresh() async throws {
        var w = WireWriter(); for _ in 0..<7 { w.string("") }; w.bool(false)
        _ = try await network.request(opcode: 5000000, payload: w.data, reply: 5000001)
    }
    func loadArena() async throws { _ = try await network.request(opcode: 5000014) }
    func fight(_ enemy: ArenaEnemy) async throws {
        guard let arena, arena.remaining > 0, let world else { throw WireError.invalid("Đã hết lượt đấu hoặc chưa đăng nhập.") }
        let team = world.items.filter { $0.position > 0 && content?.hero($0.config) != nil }.sorted { $0.position < $1.position }.prefix(5)
        guard !team.isEmpty else { throw WireError.invalid("Cần xếp tướng vào đội hình.") }
        battle = nil; battleTeam = Array(team)
        var w = WireWriter(); w.int(enemy.id)
        let payload = try await network.request(opcode: 5000015, payload: w.data)
        battle = try BattleReplay.read(payload)
        try await refresh()
    }
    func claim(_ mail: GameMail) async throws {
        var w = WireWriter(); w.long(mail.id); var r = WireReader(try await network.request(opcode: 5000072, payload: w.data))
        guard try r.byte() == 0 else { throw WireError.invalid("Chưa nhận được thư.") }; _ = try r.bool(); try r.end(); try await refresh()
    }
    func useHero(_ item: OwnedItem, position: Int) async throws {
        guard availableSlots(for: item).contains(position) else { throw WireError.invalid("Vị trí đội hình chưa mở.") }
        var w = WireWriter(); w.long(item.id); w.byte(UInt8(position)); _ = try await network.request(opcode: 5000008, payload: w.data, reply: 5000004)
        try await refresh()
    }
    func availableSlots(for item: OwnedItem) -> [Int] {
        guard let world else { return [] }
        let active = world.items.filter { $0.position > 0 && content?.hero($0.config) != nil }.count
        return Array(1...max(1, min(8, max(2, world.level), active + (item.position > 0 ? 0 : 1))))
    }
    func recruit(type: Int, paid: Bool) async throws {
        guard (1...3).contains(type) else { throw WireError.invalid("Loại chiêu mộ không hợp lệ.") }
        var w = WireWriter(); w.bool(paid); w.byte(UInt8(type)); var r = WireReader(try await network.request(opcode: 5000046, payload: w.data))
        let hero = try r.int(); for _ in 0..<3 { _ = try r.int() }
        if hero > 0 { _ = try r.byte(); _ = try r.bool(); for _ in 0..<5 { _ = try r.int() } }; try r.end()
        try await refresh(); notice = hero > 0 ? "Đã chiêu mộ \(content?.hero(hero)?.name ?? content?.itemName(hero) ?? String(hero))." : "Chưa chiêu mộ được tướng."
    }
    func train(_ item: OwnedItem, tokenID: Int) async throws {
        guard [800, 801, 802].contains(tokenID) else { throw WireError.invalid("Đạo cụ luyện tướng không hợp lệ.") }
        guard let current = world?.items.first(where: { $0.id == item.id }), content?.hero(current.config) != nil,
              world?.items.contains(where: { $0.config == tokenID && $0.count > 0 }) == true else {
            throw WireError.invalid("Không còn tướng hoặc đạo cụ để luyện.")
        }
        var w = WireWriter(); w.long(item.id); w.int(tokenID); w.int(1); w.int(0)
        _ = try await network.request(opcode: 5000059, payload: w.data, reply: 5000004); try await refresh(); notice = "Đã luyện tướng."
    }
    func equip(_ equipment: OwnedItem, hero: OwnedItem) async throws {
        guard let current = world?.items.first(where: { $0.id == equipment.id }), content?.equipment(current.config) != nil,
              let owner = world?.items.first(where: { $0.id == hero.id }), content?.hero(owner.config) != nil,
              current.owner == 0 else { throw WireError.invalid("Trang bị hoặc tướng đã thay đổi. Hãy chọn lại.") }
        var w = WireWriter(); w.long(hero.id); w.long(equipment.id); _ = try await network.request(opcode: 5000007, payload: w.data, reply: 5000004); try await refresh()
    }
    func unequip(_ item: OwnedItem) async throws {
        guard let current = world?.items.first(where: { $0.id == item.id }), current.owner > 0,
              content?.equipment(current.config) != nil else { throw WireError.invalid("Trang bị này chưa được mặc.") }
        var w = WireWriter(); w.long(item.id); _ = try await network.request(opcode: 5000065, payload: w.data, reply: 5000004); try await refresh()
    }
    func strengthen(_ item: OwnedItem) async throws {
        guard let current = world?.items.first(where: { $0.id == item.id }), let cost = content?.upgradeCost(current),
              (world?.silver ?? 0) >= cost else { throw WireError.invalid("Không đủ bạc hoặc chưa thể cường hóa.") }
        var w = WireWriter(); w.long(item.id); var r = WireReader(try await network.request(opcode: 5000023, payload: w.data)); _ = try r.long(); let status = try r.byte()
        if status == 0 { _ = try r.int() }; try r.end(); try await refresh()
        notice = [0: "Cường hóa thành công.", 1: "Cường hóa chưa thành công.", 2: "Không đủ bạc.", 3: "Đã đạt giới hạn trang bị.", 4: "Cần tăng cấp chủ công." ][status] ?? "Không thể cường hóa."
    }
    func loadEvents() async throws {
        loginEvent = try LoginEvent.read(await network.request(opcode: 8000111))
        monthlyEvent = try MonthlyEvent.read(await network.request(opcode: 8000075))
    }
    func claimLogin(_ id: Int) async throws {
        var w = WireWriter(); w.int(id); let reply = try LoginEvent.readClaim(await network.request(opcode: 8000112, payload: w.data))
        try await refresh(); try await loadEvents()
        guard reply.status == 0 else { throw WireError.invalid("Mốc quà chưa mở hoặc đã nhận hôm nay.") }; notice = "Đã nhận quà đăng nhập."
    }
    func signToday() async throws {
        guard let day = monthlyEvent?.calendar.day else { throw WireError.invalid("Chưa tải lịch điểm danh.") }
        try await claimSign(day, daily: true)
    }
    func claimSignBox(_ index: Int) async throws { try await claimSign(index, daily: false) }
    private func claimSign(_ id: Int, daily: Bool) async throws {
        var w = WireWriter(); w.int(id); let reply = try MonthlyEvent.readClaim(await network.request(opcode: daily ? 8000078 : 8000077, payload: w.data), daily: daily)
        try await refresh(); try await loadEvents()
        guard reply.status == 0 else { throw WireError.invalid("Chưa đủ điều kiện hoặc đã nhận phần thưởng.") }; notice = "Đã nhận thưởng điểm danh."
    }
    func loadGuild() async throws {
        _ = try await network.request(opcode: 10000000)
        if (guild?.guild.id ?? 0) > 0 { members = try GuildMember.list(await network.request(opcode: 10000002)); shop = try GuildShop.read(await network.request(opcode: 10000026)) }
        else { members = []; shop = nil; let list = try GuildState.readList(await network.request(opcode: 10000001)); guilds = list.guilds; applications = list.applications }
    }
    private func guildAction(_ opcode: Int, payload: Data) async throws {
        var r = WireReader(try await network.request(opcode: opcode, payload: payload)); let status = try r.int(); try r.end()
        try await refresh(); try await loadGuild(); guard status == 0 else { throw WireError.invalid("Chưa đủ điều kiện thực hiện thao tác bang hội.") }
    }
    func createGuild(name: String, flag: String) async throws {
        var w = WireWriter(); w.string(name); w.string(flag); try await guildAction(10000003, payload: w.data)
    }
    func joinGuild(_ id: UInt64) async throws {
        var w = WireWriter(); w.long(id); try await guildAction(10000004, payload: w.data); notice = (guild?.guild.id ?? 0) > 0 ? "Đã gia nhập bang hội." : "Đã gửi đơn gia nhập."
    }
    func buy(_ offer: ShopOffer) async throws {
        var w = WireWriter(); w.int(offer.id); var r = WireReader(try await network.request(opcode: 10000028, payload: w.data)); let id = try r.int(), success = try r.bool(); try r.end()
        try await refresh(); try await loadGuild(); guard success, id == offer.id else { throw WireError.invalid("Không đủ tiền hoặc món hàng đã được mua.") }; notice = "Đã mua vật phẩm."
    }
    func refreshShop() async throws {
        var r = WireReader(try await network.request(opcode: 10000027)); let status = try r.int(); _ = try GuildShop.read(r.take(r.data.count - r.offset))
        try await refresh(); try await loadGuild(); guard status == 0 else { throw WireError.invalid("Không thể làm mới cửa hàng.") }
    }
    func claimAchievement(_ id: Int) async throws {
        guard (0...65535).contains(id) else { throw WireError.invalid("Nhiệm vụ không hợp lệ.") }
        var w = WireWriter(); w.short(id); var r = WireReader(try await network.request(opcode: 5000045, payload: w.data)); let claimed = try r.short(), success = try r.bool(); try r.end()
        try await refresh(); guard claimed == id, success else { throw WireError.invalid("Chưa thể nhận thưởng nhiệm vụ.") }; notice = "Đã nhận thưởng nhiệm vụ."
    }
    private func receive(_ frame: WireFrame) throws {
        guard let content else { return }
        var r = WireReader(frame.payload)
        switch frame.opcode {
        case 5000001: world = try GameWorld.read(frame.payload, schema: content.schema)
        case 5000002:
            let item = try OwnedItem.read(&r); try r.end(); world?.items.removeAll { $0.id == item.id }; world?.items.append(item)
        case 5000003:
            let n = try r.count(); var ids: Set<UInt64> = []; for _ in 0..<n { ids.insert(try r.long()) }; try r.end(); world?.items.removeAll { ids.contains($0.id) }
        case 5000004:
            let n = try r.count(); var items: [OwnedItem] = []; for _ in 0..<n { items.append(try OwnedItem.read(&r)) }; _ = try r.bool(); try r.end()
            // Update vectors need not be full snapshots; retain items not mentioned.
            for item in items { world?.items.removeAll { $0.id == item.id }; world?.items.append(item) }
        case 5000021: let id = try r.byte(), value = try r.int(); try r.end(); world?.applyValue(id: id, value: value)
        case 5000070: let mail = try GameMail.read(&r); try r.end(); world?.mail.removeAll { $0.id == mail.id }; world?.mail.append(mail)
        case 10000000: guild = try GuildState.read(frame.payload)
        case 10000026: shop = try GuildShop.read(frame.payload)
        case 5000014:
            arena = try ArenaState.read(frame.payload)
            // A list without a fight reply is the Android server's explicit arena rejection.
            // A successful fight reply has already completed the pending request before this frame.
            network.rejectPending(opcode: 5000015, message: "Không bắt đầu được trận. Bộ tính chiến đấu chưa sẵn sàng hoặc lượt đấu đã thay đổi.")
        default: break
        }
    }
    func logout() { network.close(); token = nil; world = nil; roleName = ""; roleID = 0; authenticated = false; loginEvent = nil; monthlyEvent = nil; guild = nil; guilds = []; applications = []; members = []; shop = nil; arena = nil; battle = nil; battleTeam = [] }
}
