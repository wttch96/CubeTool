import AppKit
import SceneKit
import Foundation

@main
struct TrainingSceneRegression {
    struct Mismatch: Error { let caseID: String; let frame: Int }
    struct Slot: Hashable {
        let cell: SIMD3<Int>
        let normal: SIMD3<Int>
    }

    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let sessions = try TrainingLibrary.load(directory:root).map { try TrainingSession(entry:$0) }
        // 用 sRGB 相对亮度量化区分度，防止改主题时把 OLL 灰重新调得接近黄色。
        func luminance(_ id: Int) -> Double {
            let (r,g,b) = TrainingPalette.rgb(id)
            func linear(_ x: Double) -> Double {
                x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }
        let yellow = luminance(0)
        let gray = luminance(TrainingCube.MaskTone.oll.rawValue)
        let contrast = (yellow + 0.05) / (gray + 0.05)
        guard contrast >= 6, gray < luminance(TrainingCube.MaskTone.f2l.rawValue) else {
            throw Mismatch(caseID:"OLL palette contrast",frame:0)
        }
        print(String(format:"PASS: OLL yellow to charcoal palette contrast %.2f:1",contrast))
        let renderer = TrainingScene()
        var frames = 0
        func intVector(_ v: SCNVector3) -> SIMD3<Int> {
            SIMD3(Int(v.x.rounded()),Int(v.y.rounded()),Int(v.z.rounded()))
        }
        func verify(_ board: TrainingCube, id: String, frame: Int, fullColors: Bool) throws {
            renderer.showsTrueColors = fullColors
            renderer.draw(board)
            var seen = Set<Slot>()
            var valid = true
            let expected = Dictionary(uniqueKeysWithValues:board.stickers.map {
                (Slot(cell:$0.cell,normal:$0.normal), fullColors ? $0.color : $0.displayColor)
            })
            renderer.scene.rootNode.enumerateChildNodes { node, _ in
                guard let plane = node.geometry as? SCNPlane, let parent = node.parent else { return }
                let n = intVector(node.convertVector(SCNVector3(0,0,1),to:parent))
                let offset = node.position
                let slot = Slot(cell:intVector(parent.position),normal:n)
                guard abs(offset.x - CGFloat(n.x) * 0.499) < 0.001,
                      abs(offset.y - CGFloat(n.y) * 0.499) < 0.001,
                      abs(offset.z - CGFloat(n.z) * 0.499) < 0.001,
                      let index = expected[slot], seen.insert(slot).inserted,
                      let ns = plane.firstMaterial?.diffuse.contents as? NSColor,
                      let actual = ns.usingColorSpace(.deviceRGB) else {
                    valid = false; return
                }
                let (r,g,b) = TrainingPalette.rgb(index)
                valid = valid && abs(actual.redComponent-r) < 0.01
                    && abs(actual.greenComponent-g) < 0.01 && abs(actual.blueComponent-b) < 0.01
            }
            guard valid && seen.count == 54 else { throw Mismatch(caseID:id,frame:frame) }
            frames += 1
        }
        // 使用 App 的 SceneKit 场景节点读取贴纸朝向、所在格和材质，不从 2D 图推断 3D 对不对。
        for session in sessions {
            for i in session.boards.indices {
                try verify(session.boards[i],id:session.entry.id,frame:i,fullColors:false)
            }
            try verify(session.boards[0],id:session.entry.id,frame:0,fullColors:true)
            try verify(session.boards[session.moves.count],id:session.entry.id,
                       frame:session.moves.count,fullColors:true)
        }
        print("PASS: native SceneKit sticker pose and materials for \(frames) frames")
    }
}
