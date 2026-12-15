import Foundation

enum TrainingScanFace: Int, CaseIterable, Identifiable {
    // rawValue 与训练引擎的 URFDLB 面序一致；引导顺序独立于导入编码顺序。
    case up, right, front, down, left, back
    var id: Int { rawValue }
    static let order: [Self] = [.front, .right, .back, .left, .up, .down]
    var title: String { ["上", "右", "前", "下", "左", "后"][rawValue] }
    var guidance: String {
        switch self {
        case .front: "让前面朝向镜头，保持顶面朝上。记住前面和顶面的中心色。"
        case .right: "保持顶面朝上，把整颗魔方向左转，让原来的右面朝向镜头。"
        case .back: "保持顶面朝上，继续向左转，让后面朝向镜头。"
        case .left: "保持顶面朝上，再向左转，让左面朝向镜头。"
        case .up: "先回到前面朝镜头、顶面朝上的姿势。再让上面朝镜头，原前面靠画面下边。"
        case .down: "先回到前面朝镜头、顶面朝上的姿势。再让下面朝镜头，原前面靠画面上边。"
        }
    }
}

struct ScanRGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    var tuple: (Double, Double, Double) { (red,green,blue) }

    /// 颜色归到同一颗魔方的六个中心。色度为主，亮度差只占很小比重，
    /// 免得同色因衣物阴影、侧光被分为两个颜色。仍由完整状态验证兜底。
    func distance(to other: Self) -> Double {
        func chroma(_ p: Self) -> (Double, Double, Double) {
            let total = max(0.01,p.red+p.green+p.blue)
            return (p.red/total,p.green/total,p.blue/total)
        }
        let a = chroma(self), b = chroma(other)
        let dr = a.0-b.0, dg = a.1-b.1, db = a.2-b.2
        let lum = max(red,green,blue)-max(other.red,other.green,other.blue)
        return (dr*dr+dg*dg+db*db+0.018*lum*lum).squareRoot()
    }
}

struct TrainingScanState {
    private(set) var faces: [TrainingScanFace: [ScanRGB]] = [:]
    private var adjustments: [TrainingScanFace: [Int: TrainingScanFace]] = [:]
    var isComplete: Bool { faces.count == 6 }
    var next: TrainingScanFace? { TrainingScanFace.order.first { faces[$0] == nil } }

    enum Invalid: LocalizedError {
        case missing, duplicate(TrainingScanFace)
        var errorDescription: String? {
            switch self {
            case .missing: "请先扫完六面。"
            case .duplicate(let face): "中心颜色和「\(face.title)」面太像。请确认没有扫到同一个面，或换个光线再试。"
            }
        }
    }

    mutating func capture(_ colors: [ScanRGB], for face: TrainingScanFace) throws {
        guard colors.count == 9 else { throw Invalid.missing }
        for prior in TrainingScanFace.order where prior != face {
            if let center = faces[prior]?[4], colors[4].distance(to:center) < 0.048 {
                throw Invalid.duplicate(prior)
            }
        }
        faces[face] = colors
        // 只重置重新扫描的面；其他五面的取样和手动校正仍保留。
        adjustments[face] = nil
    }

    var centers: [ScanRGB] { TrainingScanFace.allCases.compactMap { faces[$0]?[4] } }

    func colorIndex(face: TrainingScanFace, cell: Int) -> Int? {
        if cell == 4 { return face.rawValue }
        if let saved = adjustments[face]?[cell] { return saved.rawValue }
        guard let color = faces[face]?[cell], isComplete else { return nil }
        let swatches = centers
        return swatches.indices.min { swatches[$0].distance(to:color) < swatches[$1].distance(to:color) }
    }

    mutating func setColor(_ color: TrainingScanFace, at cell: Int, on face: TrainingScanFace) {
        guard faces[face] != nil, (0..<9).contains(cell), cell != 4 else { return }
        adjustments[face, default:[:]][cell] = color
    }

    func validated() throws -> (TrainingCube, String) {
        guard isComplete else { throw Invalid.missing }
        let letters = Array("URFDLB")
        let code = String(TrainingScanFace.allCases.flatMap { face in
            (0..<9).compactMap { cell in colorIndex(face:face,cell:cell).map { letters[$0] } }
        })
        return (try TrainingFacelets.decode(code), code)
    }
}
