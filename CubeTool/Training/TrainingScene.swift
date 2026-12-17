import SwiftUI
import SceneKit

/// 展示只消费训练模型的快照。拖动的是镜头，逐步播放改变的是贴纸状态，两者互不干扰。
@MainActor
final class TrainingScene: TrainingPlaybackRenderer {
    let scene = SCNScene()
    let camera = SCNNode()
    private let body = SCNNode()
    private let pivot = SCNNode()
    private var blocks: [SIMD3<Int>: SCNNode] = [:]
    private var tiles: [Facelet: SCNNode] = [:]
    private var tileGeometry: [Int:SCNPlane] = [:]
    var showsTrueColors = false

    private struct Facelet: Hashable {
        let cell: SIMD3<Int>
        let normal: SIMD3<Int>
    }

    init(scanColors: [ScanRGB] = []) {
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 37
        camera.position = SCNVector3(5.6, 5.5, 7.1)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)
        scene.rootNode.addChildNode(body)
        body.addChildNode(pivot)

        let plastic = SCNBox(width: 0.985, height: 0.985, length: 0.985, chamferRadius: 0.07)
        plastic.firstMaterial?.diffuse.contents = Self.platformColor((0.075,0.083,0.10))
        for x in -1...1 { for y in -1...1 { for z in -1...1 {
            let node = SCNNode(geometry:plastic)
            node.position = SCNVector3(x,y,z)
            body.addChildNode(node)
            blocks[[x,y,z]] = node
        }}}

        for color in TrainingCube.MaskTone.allCases.map(\.rawValue) + Array(0..<6) {
            let tile = SCNPlane(width:0.84,height:0.84)
            tile.cornerRadius = 0.10
            tile.firstMaterial?.diffuse.contents = Self.platformColor(scanColors.indices.contains(color) ? scanColors[color].tuple : TrainingPalette.rgb(color))
            tile.firstMaterial?.isDoubleSided = true
            tileGeometry[color] = tile
        }
        for slot in TrainingCube.solved.stickers {
            let node = SCNNode(geometry:tileGeometry[slot.color])
            let n = slot.normal
            node.position = SCNVector3(Float(n.x)*0.499,Float(n.y)*0.499,Float(n.z)*0.499)
            if n.x != 0 { node.eulerAngles.y = .init(n.x) * .pi / 2 }
            if n.y != 0 { node.eulerAngles.x = -.init(n.y) * .pi / 2 }
            if n.z < 0 { node.eulerAngles.y = .pi }
            blocks[slot.cell]?.addChildNode(node)
            tiles[Facelet(cell:slot.cell,normal:n)] = node
        }
    }

    /// 方块按格子复用，色片按面格复用。转完后将节点放回格点，再以整数
    /// 快照换色；无需反复创建节点，也不会把 SceneKit 浮点误差带入下一步。
    func draw(_ board: TrainingCube) {
        pivot.removeAllActions()
        for node in pivot.childNodes {
            node.removeFromParentNode()
            body.addChildNode(node)
        }
        pivot.transform = SCNMatrix4Identity
        for sticker in board.stickers {
            let key = Facelet(cell:sticker.cell,normal:sticker.normal)
            // 使用贴纸本身的显示标记，不根据转完后的层高重涂。
            // 动画期间同一面片节点跟着方块走，落位之后也不会突然变灰。
            let geometry = tileGeometry[showsTrueColors ? sticker.color : sticker.displayColor]
            if let tile = tiles[key], tile.geometry !== geometry { tile.geometry = geometry }
        }
    }

    func animate(_ move: TrainingMove, duration: TimeInterval,
                 completion: @escaping @MainActor () -> Void) {
        let rotation = move.rotation
        for (cell,node) in blocks where rotation.layers.contains(cell[rotation.axis]) {
            node.removeFromParentNode()
            pivot.addChildNode(node)
        }
        var axis = SIMD3<Float>(repeating:0)
        axis[rotation.axis] = 1
        let motion = SCNAction.rotate(by:CGFloat(rotation.quarter) * .pi / 2,
                                      around:SCNVector3(axis.x,axis.y,axis.z),duration:duration)
        motion.timingMode = .easeInEaseOut
        pivot.runAction(motion) {
            // 回调可在渲染线程发生；状态与下一个动作统一回主线程。
            Task { @MainActor in completion() }
        }
    }

    #if os(iOS)
    private static func platformColor(_ rgb: (Double,Double,Double)) -> UIColor {
        UIColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
    }
    #else
    private static func platformColor(_ rgb: (Double,Double,Double)) -> NSColor {
        NSColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
    }
    #endif
}

enum TrainingPalette {
    static func rgb(_ id: Int) -> (Double,Double,Double) {
        switch id {
        case 0: (1,0.79,0.13)
        case 1: (0.88,0.16,0.18)
        case 2: (0.09,0.7,0.39)
        case 3: (0.96,0.96,0.98)
        case 4: (1,0.42,0.13)
        case 5: (0.16,0.42,0.92)
        case TrainingCube.MaskTone.oll.rawValue: (0.23,0.25,0.28)
        default: (0.42,0.45,0.50)
        }
    }
    static func color(_ id: Int) -> Color {
        let (r,g,b) = rgb(id)
        return Color(red: r, green: g, blue: b)
    }
}
