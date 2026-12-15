import Foundation

/// Kociemba 54 面片：U、R、F、D、L、B；面对每一面按从左到右、从上到下读取。
/// 颜色使用当前中心面的代号，因此转动整个魔方后导出仍是一份可交换的合法状态。
enum TrainingFacelets {
    private static let names = Array("URFDLB")
    private static let slots = TrainingCube.solved.stickers
    private static let corners = [
        [8,9,20], [6,18,38], [0,36,47], [2,45,11],
        [29,26,15], [27,44,24], [33,53,42], [35,17,51]
    ]
    private static let edges = [
        [5,10], [7,19], [3,37], [1,46], [32,16], [28,25],
        [30,43], [34,52], [23,12], [21,41], [50,39], [48,14]
    ]

    enum Invalid: LocalizedError {
        case length, character, count, centers, pieces, corners, edges, parity
        var errorDescription: String? {
            switch self {
            case .length: "请输入正好 54 个贴纸字符（可以分成 6 行）。"
            case .character: "只能使用 U、R、F、D、L、B，灰色不是真实贴纸颜色。"
            case .count: "U、R、F、D、L、B 必须各出现 9 次。"
            case .centers: "六个面的中心必须按 U、R、F、D、L、B 对应。"
            case .pieces: "角块或棱块的颜色组合不正确，或有重复方块。"
            case .corners: "角块扭转不合法，无法用正常转动得到。"
            case .edges: "棱块翻转不合法，无法用正常转动得到。"
            case .parity: "角块与棱块的交换奇偶性不一致。"
            }
        }
    }

    static func encode(_ board: TrainingCube) -> String {
        let centers = (0..<6).map { board.face($0)[4] }
        let colorToFace = Dictionary(uniqueKeysWithValues: centers.enumerated().map { ($0.element,$0.offset) })
        return String((0..<6).flatMap { side in
            board.face(side).map { names[colorToFace[$0] ?? side] }
        })
    }

    static func decode(_ text: String) throws -> TrainingCube {
        let code = text.filter { !$0.isWhitespace }.uppercased()
        guard code.count == 54 else { throw Invalid.length }
        let colors = try code.map { letter -> Int in
            guard let i = names.firstIndex(of:letter) else { throw Invalid.character }
            return i
        }
        guard (0..<6).allSatisfy({ c in colors.filter { $0 == c }.count == 9 }) else {
            throw Invalid.count
        }
        guard (0..<6).allSatisfy({ colors[$0*9+4] == $0 }) else { throw Invalid.centers }
        // 不仅验证每色数量。用官方面片顺序还原角块、棱块 ID 和朝向，
        // 并验证角扭总和、棱翻总和与置换奇偶性；三者合起来排除所有不可达状态。
        let cornerColors = corners.map { $0.map { $0 / 9 } }
        let edgeColors = edges.map { $0.map { $0 / 9 } }
        var cornerOrder: [Int] = [], edgeOrder: [Int] = []
        var twists = 0, flips = 0
        for slot in corners {
            let c = slot.map { colors[$0] }
            guard let orientation = c.firstIndex(where:{ $0 == 0 || $0 == 3 }),
                  let piece = cornerColors.firstIndex(of:[
                    c[orientation],c[(orientation+1)%3],c[(orientation+2)%3]
                  ]) else { throw Invalid.pieces }
            cornerOrder.append(piece)
            twists += orientation
        }
        for slot in edges {
            let c = slot.map { colors[$0] }
            if let piece = edgeColors.firstIndex(of:c) { edgeOrder.append(piece) }
            else if let piece = edgeColors.firstIndex(of:Array(c.reversed())) {
                edgeOrder.append(piece)
                flips += 1
            } else { throw Invalid.pieces }
        }
        guard Set(cornerOrder).count == 8, Set(edgeOrder).count == 12 else { throw Invalid.pieces }
        guard twists % 3 == 0 else { throw Invalid.corners }
        guard flips % 2 == 0 else { throw Invalid.edges }
        guard parity(cornerOrder) == parity(edgeOrder) else { throw Invalid.parity }
        return TrainingCube(stickers:zip(slots,colors).map { slot,color in
            .init(cell:slot.cell,normal:slot.normal,color:color)
        })
    }

    private static func parity(_ order: [Int]) -> Int {
        var inversions = 0
        for i in order.indices {
            for j in order.indices where j > i && order[j] < order[i] { inversions += 1 }
        }
        return inversions % 2
    }

    static func lines(_ code: String) -> String {
        let chars = Array(code)
        return stride(from:0,to:chars.count,by:9).map {
            String(chars[$0..<min($0+9,chars.count)])
        }.joined(separator:"\n")
    }
}
