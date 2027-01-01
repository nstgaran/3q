import Foundation
import UIKit
import CryptoKit

struct HeroDefinition: Codable, Identifiable {
    let id: Int; let name: String; let quality: Int; let job: Int; let head: String; let body: String
    let avatarType: Int; let avatar: Int; let animation: String; let skill: Int; let pvpSkill: Int
}
struct GateDefinition: Codable, Identifiable { let id: Int; let title: String; let cost: Int }
struct CampaignDefinition: Codable, Identifiable { let id: Int; let title: String; let gates: [GateDefinition] }
struct ItemDefinition: Codable, Identifiable { let id: Int; let name: String; let info: String; let icon: String; let type: Int; let quality: Int }
struct EquipmentDefinition: Codable, Identifiable { let id: Int; let slot: Int; let property: Int; let value: Int; let tier: Int }
struct AchievementDefinition: Codable, Identifiable { let id: Int; let title: String; let info: String; let required: Int }
struct UpgradeDefinition: Codable { let quality: Int; let level: Int; let cost: Int; let rate: Double }
struct ShopDefinition: Codable, Identifiable {
    let id: Int; let item: Int; let count: Int; let currency: Int; let price: Int
    func cost(discount: Int) -> Int { max(1, price * discount / 100) }
    var currencyName: String { [0: "vàng", 1: "bạc", 2: "tiền bang"][currency] ?? "" }
}
struct GameCatalog: Codable {
    let contentVersion: String; let sourceAPK: String; let heroes: [HeroDefinition]; let campaigns: [CampaignDefinition]
    let itemNames: [String: String]; let skillNames: [String: String]
    let items: [ItemDefinition]; let equipment: [EquipmentDefinition]; let shopItems: [ShopDefinition]; let shopRefreshCosts: [String: Int]
    let achievements: [AchievementDefinition]
    let upgrades: [UpgradeDefinition]
}
struct ContentManifest: Codable {
    struct Entry: Codable { let path: String; let bytes: Int; let sha256: String }
    let contentVersion: String; let sourceAPK: String; let catalogSHA256: String; let files: [Entry]
}
final class GameContent {
    let root: URL; let catalog: GameCatalog; let schema: BaseSchema
    private let images = NSCache<NSString, UIImage>()
    init(bundle: Bundle = .main) throws {
        guard let root = bundle.url(forResource: "GameContent", withExtension: nil) else { throw WireError.invalid("Thiếu bộ tài nguyên game.") }
        self.root = root
        let requiredResources = [
            "scenes/GameEnter.ccbi.json",
            "scenes/MainMenu.ccbi.json",
            "scenes/MainMenubuildingCCB.ccbi.json",
            "textures/index.json",
            "assets/MainMoveNode/Move0.8089",
            "assets/LoginBack/Main.8089",
            "assets/LoginBack/Move8.8089"
        ]
        for resource in requiredResources {
            guard FileManager.default.fileExists(atPath: root.appendingPathComponent(resource).path) else {
                throw WireError.invalid("Thiếu tài nguyên giao diện: \(resource)")
            }
        }
        let localized = try JSONDecoder().decode([ContentManifest.Entry].self, from: Data(contentsOf: root.appendingPathComponent("localized/manifest.json")))
        for entry in localized {
            guard !entry.path.hasPrefix("/"), !entry.path.split(separator: "/").contains(".."),
                  let data = try? Data(contentsOf: root.appendingPathComponent("localized/" + entry.path)),
                  data.count == entry.bytes, Self.hash(data) == entry.sha256 else {
                throw WireError.invalid("Tài nguyên Việt không khớp: \(entry.path)")
            }
        }
        let manifest = try JSONDecoder().decode(ContentManifest.self, from: Data(contentsOf: root.appendingPathComponent("manifest.json")))
        let catalogData = try Data(contentsOf: root.appendingPathComponent("catalog.json"))
        guard manifest.contentVersion == "1.1.10", manifest.sourceAPK == "2e26ed22639df2a7311a466d1bf65d050fa9a6cefb7cc8c6c89e4ae816289825", Self.hash(catalogData) == manifest.catalogSHA256 else { throw WireError.invalid("Bộ tài nguyên không khớp phiên bản.") }
        let decodedCatalog = try JSONDecoder().decode(GameCatalog.self, from: catalogData)
        guard decodedCatalog.contentVersion == manifest.contentVersion, decodedCatalog.sourceAPK == manifest.sourceAPK, decodedCatalog.heroes.count == 253 else { throw WireError.invalid("Danh mục tướng không đầy đủ.") }
        let schemaData = try Data(contentsOf: root.appendingPathComponent("base-schema.json"))
        guard let expectedSchema = manifest.files.first(where: { $0.path == "base-schema.json" }), Self.hash(schemaData) == expectedSchema.sha256 else { throw WireError.invalid("Cấu trúc dữ liệu không khớp bộ tài nguyên.") }
        let decodedSchema = try JSONDecoder().decode(BaseSchema.self, from: schemaData)
        catalog = decodedCatalog; schema = decodedSchema
        images.totalCostLimit = 96 * 1024 * 1024
    }
    private static func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
    func image(_ relative: String) -> UIImage? {
        guard !relative.isEmpty, !relative.hasPrefix("/"), !relative.split(separator: "/").contains("..") else { return nil }
        if let cached = images.object(forKey: relative as NSString) { return cached }
        let localized = root.appendingPathComponent("localized/" + relative + (relative.hasSuffix(".pvr.ccz") ? ".png" : ""))
        let file = FileManager.default.fileExists(atPath: localized.path) ? localized : relative.hasSuffix(".pvr.ccz") ? root.appendingPathComponent("textures").appendingPathComponent(relative + ".png") : root.appendingPathComponent("assets").appendingPathComponent(relative)
        guard let image = UIImage(contentsOfFile: file.path) else { return nil }
        images.setObject(image, forKey: relative as NSString, cost: Int(image.size.width * image.size.height * 4)); return image
    }
    func hero(_ id: Int) -> HeroDefinition? { catalog.heroes.first { $0.id == id } }
    func itemName(_ id: Int) -> String { catalog.itemNames[String(id)] ?? "Vật phẩm \(id)" }
    func item(_ id: Int) -> ItemDefinition? { catalog.items.first { $0.id == id } }
    func equipment(_ id: Int) -> EquipmentDefinition? { catalog.equipment.first { $0.id == id } }
    func upgrade(_ item: OwnedItem) -> UpgradeDefinition? {
        guard let definition = self.item(item.config), let equip = equipment(item.config) else { return nil }
        return catalog.upgrades.first { $0.quality == definition.quality * 100 + equip.tier && $0.level == item.level && $0.rate > 0 }
    }
    func shopItem(_ id: Int) -> ShopDefinition? { catalog.shopItems.first { $0.id == id } }
    func upgradeCost(_ item: OwnedItem) -> Int? {
        upgrade(item)?.cost
    }
}
