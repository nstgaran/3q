import Foundation
import SpriteKit
import UIKit
import CoreText

private enum CCBValue: Decodable {
    case number(Double), string(String), array([CCBValue])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else { self = .array(try c.decode([CCBValue].self)) }
    }
    var number: CGFloat {
        switch self {
        case let .number(value): return CGFloat(value)
        case let .array(values): return values.first?.number ?? 0
        case .string: return 0
        }
    }
    var string: String { if case let .string(s) = self { return s }; return "" }
    var values: [CCBValue] { if case let .array(a) = self { return a }; return [] }
}
private struct CCBProperty: Decodable { let name: String; let type: Int; let value: CCBValue }
private struct CCBFrame: Decodable { let time: Double; let easing: Int; let option: Double; let value: CCBValue }
private struct CCBTrack: Decodable { let name: String; let type: Int; let frames: [CCBFrame] }
private struct CCBAnimation: Decodable { let id: Int; let properties: [CCBTrack] }
private struct CCBNode: Decodable {
    let cls: String; let binding: String; let props: [CCBProperty]; let animations: [CCBAnimation]; let children: [CCBNode]
    func value(_ name: String) -> CCBValue? { props.last { $0.name == name }?.value }
    func numbers(_ name: String, _ fallback: [CGFloat]) -> [CGFloat] {
        guard let property = value(name) else { return fallback }
        if case let .array(values) = property { return values.map(\.number) }
        if name == "scale", case let .number(value) = property { return [CGFloat(value), CGFloat(value), 0] }
        return fallback
    }
    func number(_ name: String, _ fallback: CGFloat) -> CGFloat { value(name)?.number ?? fallback }
}
private struct CCBDocument: Decodable {
    struct Sequence: Decodable { let duration: Double; let name: String; let id: Int; let chain: Int }
    let version: Int; let sequences: [Sequence]; let auto: Int; let root: CCBNode
}

// Reads original TexturePacker format 2/3 frames, including rotation and trimmed offsets.
@MainActor final class OriginalSprites {
    let content: GameContent
    private var sheets: [String: [String: Any]] = [:]
    private let cache = NSCache<NSString, UIImage>()
    private var registeredFonts: [String: String] = [:]
    init(_ content: GameContent) { self.content = content; cache.totalCostLimit = 48 * 1024 * 1024 }
    func fontName(_ path: String) -> String {
        if let name = registeredFonts[path] { return name }
        guard !path.hasPrefix("/"), !path.split(separator: "/").contains(".."),
              let provider = CGDataProvider(url: content.root.appendingPathComponent("assets/" + path) as CFURL),
              let font = CGFont(provider), let name = font.postScriptName as String? else { return "ArialMT" }
        CTFontManagerRegisterGraphicsFont(font, nil)
        registeredFonts[path] = name
        return name
    }
    func plist(_ name: String) -> [String: Any]? {
        guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else { return nil }
        if let stored = sheets[name] { return stored }
        let localized = content.root.appendingPathComponent("localized/" + name)
        let url = FileManager.default.fileExists(atPath: localized.path) ? localized : content.root.appendingPathComponent("assets/" + name)
        guard let data = try? Data(contentsOf: url),
              let result = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        sheets[name] = result; return result
    }
    private func numbers(_ input: Any?) -> [CGFloat] {
        guard let s = input as? String else { return [] }
        return s.split { !("-+.0123456789".contains($0)) }.compactMap { Double($0).map { CGFloat($0) } }
    }
    func image(sheet: String, frame: String) -> UIImage? {
        if sheet.isEmpty { return content.image(frame) }
        let key = (sheet + "|" + frame) as NSString
        if let found = cache.object(forKey: key) { return found }
        guard let doc = plist(sheet), let frames = doc["frames"] as? [String: [String: Any]], let info = frames[frame] else { return nil }
        let metadata = doc["metadata"] as? [String: Any] ?? [:]
        let textureName = metadata["textureFileName"] as? String ?? metadata["realTextureFileName"] as? String ?? (sheet as NSString).lastPathComponent.replacingOccurrences(of: ".plist", with: ".png")
        let texturePath = ((sheet as NSString).deletingLastPathComponent as NSString).appendingPathComponent(textureName)
        guard let texture = content.image(texturePath)?.cgImage else { return nil }
        var rect = numbers(info["textureRect"] ?? info["frame"])
        let rotated = info["textureRotated"] as? Bool ?? info["rotated"] as? Bool ?? false
        guard rect.count == 4 else { return nil }
        let spriteSize = numbers(info["spriteSize"])
        if spriteSize.count == 2 { rect[2] = rotated ? spriteSize[1] : spriteSize[0]; rect[3] = rotated ? spriteSize[0] : spriteSize[1] }
        else if rotated { rect.swapAt(2, 3) }
        guard rect[0] >= 0, rect[1] >= 0, rect[2] > 0, rect[3] > 0, rect[0] + rect[2] <= CGFloat(texture.width), rect[1] + rect[3] <= CGFloat(texture.height), let cropped = texture.cropping(to: CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3])) else { return nil }
        let trimmed = UIImage(cgImage: cropped, scale: 1, orientation: rotated ? .left : .up)
        let trimmedSize = CGSize(width: rotated ? cropped.height : cropped.width, height: rotated ? cropped.width : cropped.height)
        let source = numbers(info["spriteSourceSize"] ?? info["sourceSize"])
        let offset = numbers(info["spriteOffset"] ?? info["offset"])
        let size = source.count == 2 ? CGSize(width: source[0], height: source[1]) : trimmedSize
        guard size.width > 0, size.height > 0, size.width <= 4096, size.height <= 4096 else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            trimmed.draw(in: CGRect(origin: CGPoint(x: (size.width - trimmedSize.width) / 2 + (offset.first ?? 0), y: (size.height - trimmedSize.height) / 2 - (offset.count == 2 ? offset[1] : 0)), size: trimmedSize))
        }
        cache.setObject(image, forKey: key, cost: Int(size.width * size.height * 4)); return image
    }
    func texture(sheet: String, frame: String) -> SKTexture? { image(sheet: sheet, frame: frame).map { SKTexture(image: $0) } }
    func animation(_ definition: HeroDefinition, containing action: String) -> ([SKTexture], TimeInterval)? {
        guard !definition.animation.isEmpty, let doc = plist(definition.animation), let animations = doc["animations"] as? [String: [String: Any]],
              let key = animations.keys.sorted().first(where: { $0.hasSuffix("_" + action) }), let animation = animations[key], let frames = animation["frames"] as? [[String: Any]] else { return nil }
        let dir = (definition.animation as NSString).deletingLastPathComponent
        let atlasFiles = (try? FileManager.default.contentsOfDirectory(atPath: content.root.appendingPathComponent("assets/" + dir).path)) ?? []
        let atlases = atlasFiles.filter { $0.hasSuffix(".plist") && $0 != (definition.animation as NSString).lastPathComponent }.map { (dir as NSString).appendingPathComponent($0) }
        var textures: [SKTexture] = []
        for frame in frames {
            guard let name = frame["spriteframe"] as? String else { return nil }
            var found: SKTexture?
            for atlas in atlases { if let t = texture(sheet: atlas, frame: name) { found = t; break } }
            guard let found else { return nil }; textures.append(found)
        }
        guard !textures.isEmpty else { return nil }
        return (textures, (animation["delayPerUnit"] as? Double) ?? 0.1)
    }
}

@MainActor class OriginalScene: SKScene {
    let sprites: OriginalSprites
    var action: ((String) -> Void)?
    var bindings: [String: SKNode] = [:]
    private var pressed: SKNode?
    private var smokeReported = false
    private var start = CGPoint.zero
    init(content: GameContent, size: CGSize = CGSize(width: 480, height: 800)) {
        sprites = OriginalSprites(content); super.init(size: size); scaleMode = .aspectFit; backgroundColor = .black
    }
    required init?(coder: NSCoder) { fatalError("Use the content initializer") }
    func reportUISmokeReady(_ screen: String) {
        guard !smokeReported, ProcessInfo.processInfo.arguments.contains("--ui-smoke") else { return }
        let arguments = ProcessInfo.processInfo.arguments
        let expected = arguments.contains("--show-hero") ? "hero" : arguments.contains("--show-item") ? "item" : arguments.contains("--show-account") ? "account" : "entry"
        guard screen == expected, let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: ["screen": screen, "nodes": children.count])
            try data.write(to: directory.appendingPathComponent("ui-\(screen)-ready.json"), options: .atomic)
            smokeReported = true
        } catch { print("UI readiness report failed") }
    }
    @discardableResult func load(_ file: String, into parent: SKNode? = nil) -> SKNode? {
        load(file, into: parent ?? self, container: size, stack: [])
    }
    private func load(_ file: String, into parent: SKNode, container: CGSize, stack: Set<String>) -> SKNode? {
        let relative = file.hasSuffix(".ccbi") ? file : file.replacingOccurrences(of: ".ccb", with: ".ccbi")
        guard stack.count < 12, !stack.contains(relative), !relative.split(separator: "/").contains("..") else { return nil }
        let name = (relative as NSString).lastPathComponent
        guard let data = try? Data(contentsOf: sprites.content.root.appendingPathComponent("scenes/" + name + ".json")), let doc = try? JSONDecoder().decode(CCBDocument.self, from: data), doc.version == 5 else { return nil }
        var next = stack; next.insert(relative)
        let node = build(doc.root, container: container, document: doc, stack: next); parent.addChild(node); return node
    }
    private func size(_ values: [CGFloat], parent: CGSize) -> CGSize {
        guard values.count >= 2 else { return parent }; let type = values.count > 2 ? Int(values[2]) : 0
        switch type {
        case 1: return CGSize(width: parent.width * values[0] / 100, height: parent.height * values[1] / 100)
        case 2: return CGSize(width: parent.width - values[0], height: parent.height - values[1])
        case 3: return CGSize(width: parent.width * values[0] / 100, height: values[1])
        case 4: return CGSize(width: values[0], height: parent.height * values[1] / 100)
        default: return CGSize(width: values[0], height: values[1])
        }
    }
    private func point(_ values: [CGFloat], parent: CGSize) -> CGPoint {
        guard values.count >= 2 else { return .zero }; let x = values[0], y = values[1], type = values.count > 2 ? Int(values[2]) : 0
        switch type { case 1: return CGPoint(x: x, y: parent.height - y); case 2: return CGPoint(x: parent.width - x, y: parent.height - y); case 3: return CGPoint(x: parent.width - x, y: y); case 4: return CGPoint(x: parent.width * x / 100, y: parent.height * y / 100); default: return CGPoint(x: x, y: y) }
    }
    private func build(_ spec: CCBNode, container: CGSize, document: CCBDocument, stack: Set<String>) -> SKNode {
        let node = SKNode()
        let frame = spec.value("displayFrame")?.values ?? spec.value("normalSpriteFrame")?.values ?? spec.value("spriteFrame")?.values
        let texture: SKTexture? = frame.flatMap { $0.count == 2 ? sprites.texture(sheet: $0[0].string, frame: $0[1].string) : nil }
        var localSize = size(spec.numbers("preferedSize", spec.numbers("contentSize", [0, 0, 0])), parent: container)
        // Cocos sprites/menu items acquire their contentSize from the sprite frame.
        // Their children use that size, even when CCBI doesn't serialize it.
        if localSize == .zero, let texture { localSize = texture.size() }
        node.userData = ["contentWidth": localSize.width, "contentHeight": localSize.height]
        node.position = point(spec.numbers("position", [0, 0, 0]), parent: container)
        let scale = spec.numbers("scale", [1, 1, 0]); node.xScale = scale[0]; node.yScale = scale[1]
        node.zRotation = -spec.number("rotation", 0) * .pi / 180; node.alpha = spec.number("opacity", 255) / 255; node.isHidden = spec.number("visible", 1) == 0
        if !spec.binding.isEmpty { node.name = spec.binding; bindings[spec.binding] = node }
        let origin = SKNode(); origin.name = "ccbContent"; node.addChild(origin)
        let anchor = spec.numbers("anchorPoint", [0.5, 0.5])
        if spec.number("ignoreAnchorPointForPosition", 0) == 0 { origin.position = CGPoint(x: -localSize.width * anchor[0], y: -localSize.height * anchor[1]) }
        if let texture {
            let art = SKSpriteNode(texture: texture); art.anchorPoint = CGPoint(x: anchor[0], y: anchor[1]); art.name = "art"
            if spec.cls == "CCScale9Sprite", localSize.width > 0, localSize.height > 0 {
                let textureSize = texture.size()
                let left = spec.number("insetLeft", 0)
                let right = spec.number("insetRight", 0)
                let top = spec.number("insetTop", 0)
                let bottom = spec.number("insetBottom", 0)
                if textureSize.width > left + right, textureSize.height > top + bottom {
                    art.centerRect = CGRect(x: left / textureSize.width, y: bottom / textureSize.height,
                                            width: (textureSize.width - left - right) / textureSize.width,
                                            height: (textureSize.height - top - bottom) / textureSize.height)
                }
                art.size = localSize
            }
            let rgb = spec.numbers("color", [255, 255, 255])
            if rgb.count == 3, rgb != [255, 255, 255] {
                art.shader = SKShader(source: "void main() { gl_FragColor = texture2D(u_texture, v_tex_coord) * vec4(tint, 1.0); }", uniforms: [SKUniform(name: "tint", vectorFloat3: SIMD3<Float>(Float(rgb[0] / 255), Float(rgb[1] / 255), Float(rgb[2] / 255)))])
            }
            let flip = spec.numbers("flip", [0, 0]); art.xScale = flip[0] == 0 ? 1 : -1; art.yScale = flip[1] == 0 ? 1 : -1
            node.addChild(art)
        }
        if spec.cls == "CCLayerColor", localSize.width > 0, localSize.height > 0 {
            let rgb = spec.numbers("color", [0, 0, 0])
            if rgb.count == 3 {
                let fill = SKSpriteNode(color: UIColor(red: rgb[0] / 255, green: rgb[1] / 255, blue: rgb[2] / 255, alpha: 1), size: localSize)
                fill.anchorPoint = .zero; origin.addChild(fill)
            }
        }
        if spec.cls.contains("Label") {
            let fontPath = spec.value("fontName")?.string ?? ""
            let label = SKLabelNode(fontNamed: sprites.fontName(fontPath)); label.text = spec.value("string")?.string ?? spec.value("title")?.string ?? ""
            label.fontSize = spec.number("fontSize", 20)
            let rgb = spec.numbers("color", [255, 255, 255]); if rgb.count == 3 { label.fontColor = UIColor(red: rgb[0] / 255, green: rgb[1] / 255, blue: rgb[2] / 255, alpha: 1) }
            let dimensions = size(spec.numbers("dimensions", [0, 0, 0]), parent: container)
            if dimensions.width > 0 {
                let alignment = Int(spec.number("horizontalAlignment", 1))
                label.horizontalAlignmentMode = alignment == 0 ? .left : alignment == 2 ? .right : .center
                label.preferredMaxLayoutWidth = dimensions.width; label.numberOfLines = 0
                label.position.x = -anchor[0] * dimensions.width + (alignment == 0 ? 0 : alignment == 2 ? dimensions.width : dimensions.width / 2)
            } else {
                // Alignment applies *inside* a label's bounds. An autosized label
                // anchored at 0.5 is centered, even if horizontalAlignment is left.
                label.horizontalAlignmentMode = anchor[0] == 0 ? .left : anchor[0] == 1 ? .right : .center
            }
            if dimensions.height > 0 {
                let alignment = Int(spec.number("verticalAlignment", 1))
                label.verticalAlignmentMode = alignment == 0 ? .top : alignment == 2 ? .bottom : .center
                label.position.y = -anchor[1] * dimensions.height + (alignment == 0 ? dimensions.height : alignment == 2 ? 0 : dimensions.height / 2)
            } else {
                label.verticalAlignmentMode = anchor[1] == 0 ? .bottom : anchor[1] == 1 ? .top : .center
            }
            label.name = "text"; node.addChild(label)
        }
        if let callback = spec.value("block")?.values.first?.string ?? spec.value("ccControl")?.values.first?.string, !callback.isEmpty { node.userData?["callback"] = callback }
        if let file = spec.value("ccbFile")?.string, !file.isEmpty { _ = load(file, into: origin, container: localSize, stack: stack) }
        for (i, child) in spec.children.enumerated() { let rendered = build(child, container: localSize, document: document, stack: stack); rendered.zPosition = CGFloat(i) / 100; origin.addChild(rendered) }
        if let animated = spec.animations.first(where: { $0.id == document.auto }), let sequence = document.sequences.first(where: { $0.id == document.auto }), sequence.duration > 0 {
            for track in animated.properties {
                var actions: [SKAction] = []; var time = 0.0
                for frame in track.frames {
                    let delay = max(0, frame.time - time); time = frame.time
                    // Apply visibility/frame changes at original key times; interpolate transforms.
                    let change: SKAction
                    switch track.name {
                    case "position": let p = point(frame.value.values.map(\.number) + [spec.numbers("position", [0, 0, 0]).last ?? 0], parent: container); change = .move(to: p, duration: delay)
                    case "rotation": change = .rotate(toAngle: -frame.value.number * .pi / 180, duration: delay)
                    case "scale": let v = frame.value.values; guard v.count == 2 else { continue }; change = .group([.scaleX(to: v[0].number, duration: delay), .scaleY(to: v[1].number, duration: delay)])
                    case "opacity": change = .fadeAlpha(to: frame.value.number / 255, duration: delay)
                    case "visible": change = .sequence([.wait(forDuration: delay), .run { [weak node] in node?.isHidden = frame.value.number == 0 }])
                    case "displayFrame": let v = frame.value.values; guard v.count == 2, let t = sprites.texture(sheet: v[0].string, frame: v[1].string), let art = node.childNode(withName: "art") as? SKSpriteNode else { continue }; change = .sequence([.wait(forDuration: delay), .run { art.texture = t; art.size = t.size() }])
                    default: continue
                    }
                    actions.append(change)
                }
                actions.append(.wait(forDuration: max(0, sequence.duration - time)))
                let run = SKAction.sequence(actions); node.run(sequence.chain == sequence.id ? .repeatForever(run) : run)
            }
        }
        return node
    }
    /// Original .8089 sprite groups also back the entry screen; they are not CCB children.
    func addSpriteGroup(_ file: String, into parent: SKNode) {
        guard !file.hasPrefix("/"), !file.split(separator: "/").contains(".."),
              let data = try? Data(contentsOf: sprites.content.root.appendingPathComponent("assets/" + file)),
              let text = String(data: data, encoding: .isoLatin1),
              let regex = try? NSRegularExpression(pattern: "<begin=Sprite>([\\s\\S]*?)<end>") else { return }
        let source = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            var values: [String: String] = [:]
            for line in source.substring(with: match.range(at: 1)).split(whereSeparator: \.isNewline) {
                let pair = (line.split(separator: ";", maxSplits: 1).first ?? "").split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
                if pair.count == 2 { values[pair[0]] = pair[1] }
            }
            guard let path = values["path"], let image = sprites.content.image(path) else { continue }
            let sprite = SKSpriteNode(texture: SKTexture(image: image)); sprite.anchorPoint = .zero
            sprite.position = CGPoint(x: Double(values["src_x"] ?? "0") ?? 0, y: Double(values["src_y"] ?? "0") ?? 0)
            sprite.xScale = CGFloat(Double(values["scale_x"] ?? "1") ?? 1); sprite.yScale = CGFloat(Double(values["scale_y"] ?? "1") ?? 1)
            parent.addChild(sprite)
        }
    }
    func addEntryBackground() {
        let background = SKNode(); background.name = "LoginBack"; background.zPosition = -100; addChild(background)
        for (index, file) in [8, 7, 6, 5, 2, 4, 3, 0, 9, 1].enumerated() {
            let layer = SKNode(); layer.zPosition = CGFloat(index); background.addChild(layer)
            addSpriteGroup("LoginBack/Move\(file).8089", into: layer)
        }
    }
    func addCloseButton(into parent: SKNode, at point: CGPoint) {
        guard let texture = sprites.texture(sheet: "UI/IphoneLogin_Button.plist", frame: "DLclose_01") else { return }
        let button = SKSpriteNode(texture: texture); button.position = point; button.zPosition = 20
        button.userData = ["callback": "close"]; parent.addChild(button)
    }
    func updateLabels(_ values: [String: String]) { for (name, value) in values { (bindings[name]?.childNode(withName: "text") as? SKLabelNode)?.text = value } }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first else { return }; start = touch.location(in: self)
        pressed = nodes(at: start).compactMap { node -> SKNode? in var n: SKNode? = node; while let current = n { if current.userData?["callback"] != nil { return current }; n = current.parent }; return nil }.first
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        defer { pressed = nil }; guard let touch = touches.first else { return }; let end = touch.location(in: self)
        guard hypot(end.x - start.x, end.y - start.y) < 16, let pressed, pressed.calculateAccumulatedFrame().contains(convert(end, to: pressed.parent ?? self)), let callback = pressed.userData?["callback"] as? String else { return }; action?(callback)
    }
}
