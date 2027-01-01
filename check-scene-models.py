"""Run the production CCBI decoder against bundled layouts using macOS Swift."""
import pathlib
import subprocess
import tempfile

root = pathlib.Path(__file__).resolve().parent
source = (root / "Sources/App/OriginalScene.swift").read_text(encoding="utf-8")
start = source.index("private enum CCBValue")
end = source.index("// Reads original TexturePacker")
decoder = source[start:end]
checks = r'''
do {
    let decoder = JSONDecoder()
    let property = try decoder.decode(CCBProperty.self, from: Data(#"{"name":"fontSize","type":26,"value":[18,0]}"#.utf8))
    assert(property.value.number == 18, "FontSizeScale lost its font size")
    let node = try decoder.decode(CCBNode.self, from: Data(#"{"cls":"CCNode","binding":"","props":[{"name":"scale","type":7,"value":1}],"animations":[],"children":[]}"#.utf8))
    assert(node.numbers("scale", [0,0,0]) == [1,1,0], "Uniform scale must have both axes")
    assert(node.numbers("position", [0,0,0]) == [0,0,0])
    let layouts = ["GameEnter", "MainMenu", "MenuButton", "BagHeroLayer", "BagHero", "BagLayer", "BagStuff", "RewardLayer", "EmailCCB", "EmailOpenLayer", "TaskLayer", "RewardCCB", "PvpLayer", "PvpEnemyInfoCCB1", "RecruitLayerWithAnimation", "Activity_month", "Activity_MonthCCB", "Activity_ContinuousLoginLayer", "Activity_ContinuousLoginCCB", "FightHeroDetail", "FightHeroDetail1", "FightHeroDetail3", "WeaponInfo", "WeaponInfoDetail1", "WeaponInfoDetail2", "BagWeapon", "RewardItemInfoCCB"]
    var nodes = 0
    func visit(_ node: CCBNode) {
        nodes += 1
        assert(node.numbers("scale", [1,1,0]).count >= 2)
        if let font = node.value("fontSize"), (font.values.first?.number ?? 0) > 0 {
            assert(node.number("fontSize", 0) > 0)
        }
        node.children.forEach(visit)
    }
    for layout in layouts {
        let url = URL(fileURLWithPath: "Resources/GameContent/scenes/\(layout).ccbi.json")
        let document = try decoder.decode(CCBDocument.self, from: Data(contentsOf: url))
        assert(document.version == 5)
        visit(document.root)
    }
    print("Validated \(layouts.count) original CCBI layouts and \(nodes) nodes")
}
'''
with tempfile.TemporaryDirectory(prefix="3q-scene-models-") as directory:
    test = pathlib.Path(directory) / "SceneModels.swift"
    test.write_text("import Foundation\n" + decoder + checks, encoding="utf-8")
    subprocess.run(["swift", str(test)], cwd=root, check=True)
