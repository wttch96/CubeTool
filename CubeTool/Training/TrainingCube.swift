import Foundation

/// 训练、缩略图、回归测试共用的记号。180° 算一个步骤，不拆成两次点击。
struct TrainingMove: Equatable {
    let symbol: Character
    let turns: Int   // 1=顺时针，-1=逆时针，2=180°；方向相对于该面的外侧
    var label: String { String(symbol) + (turns == 2 ? "2" : turns < 0 ? "'" : "") }
    var inverse: Self { Self(symbol: symbol, turns: turns == 2 ? 2 : -turns) }

    /// 右手坐标系：x 向右、y 向上、z 向前。宽层取该面和中层；
    /// M/E/S 分别沿 L/D/F 的方向；x/y/z 分别沿 R/U/F 转整个魔方。
    var rotation: (axis: Int, layers: ClosedRange<Int>, quarter: Int) {
        let specification: (Int, ClosedRange<Int>, Int)
        switch symbol {
        case "R": specification = (0, 1...1, -1)
        case "L": specification = (0, -1 ... -1, 1)
        case "U": specification = (1, 1...1, -1)
        case "D": specification = (1, -1 ... -1, 1)
        case "F": specification = (2, 1...1, -1)
        case "B": specification = (2, -1 ... -1, 1)
        case "r": specification = (0, 0...1, -1)
        case "l": specification = (0, -1...0, 1)
        case "u": specification = (1, 0...1, -1)
        case "d": specification = (1, -1...0, 1)
        case "f": specification = (2, 0...1, -1)
        case "b": specification = (2, -1...0, 1)
        case "M": specification = (0, 0...0, 1)
        case "E": specification = (1, 0...0, 1)
        case "S": specification = (2, 0...0, -1)
        case "x": specification = (0, -1...1, -1)
        case "y": specification = (1, -1...1, -1)
        case "z": specification = (2, -1...1, -1)
        default: preconditionFailure("训练动作必须来自已验证的公式")
        }
        return (specification.0, specification.1, specification.2 * turns)
    }
}

enum TrainingNotation {
    struct Invalid: LocalizedError {
        let position: Int
        let reason: String
        var errorDescription: String? { "第 \(position) 个字符：\(reason)" }
    }

    /// 不跳过未知字符，否则误把 Rw 当成 R 播放。限制输入、括号深度和展开长度，
    /// 避免粘贴过长文本或多重分组导致 UI 阻塞。支持常用 Unicode 撇号。
    static func parse(_ text: String) throws -> [TrainingMove] {
        guard text.utf8.count <= 4096 else { throw Invalid(position: 1, reason: "公式太长") }
        var p = Scanner(chars: Array(text))
        let result = try p.group(depth: 0)
        guard !result.isEmpty else { throw Invalid(position: 1, reason: "请输入转法") }
        return result
    }

    private struct Scanner {
        let chars: [Character]
        var index = 0
        var current: Character? { index < chars.count ? chars[index] : nil }
        let primes = "'’′"
        func error(_ message: String) -> Invalid { Invalid(position: index + 1, reason: message) }

        mutating func group(depth: Int) throws -> [TrainingMove] {
            guard depth <= 12 else { throw error("括号嵌套过深") }
            var moves: [TrainingMove] = []
            while let next = current {
                if next.isWhitespace { index += 1; continue }
                if next == ")" {
                    guard depth > 0 else { throw error("多余的右括号") }
                    index += 1
                    guard !moves.isEmpty else { throw error("括号内没有可播放的动作") }
                    return moves
                }
                var expanded: [TrainingMove]
                if next == "(" {
                    index += 1
                    expanded = try group(depth: depth + 1)
                    var times = 1
                    if let digit = current, let value = Int(String(digit)), (2...9).contains(value) {
                        times = value; index += 1
                    }
                    if let prime = current, primes.contains(prime) {
                        expanded = expanded.reversed().map(\.inverse); index += 1
                    }
                    guard moves.count + expanded.count * times <= 512 else { throw error("展开后动作过多") }
                    for _ in 0..<times { moves += expanded }
                    continue
                }
                guard "RLUDFBrludfbMESxyz".contains(next) else { throw error("不支持的记号「\(next)」") }
                index += 1
                var symbol = next
                if "RLUDFBrludfb".contains(next), current == "w" || current == "W" {
                    symbol = Character(String(next).lowercased())
                    index += 1
                }
                var half = false, reverse = false
                for _ in 0..<2 {
                    if current == "2", !half { half = true; index += 1 }
                    else if let prime = current, primes.contains(prime), !reverse { reverse = true; index += 1 }
                    else { break }
                }
                expanded = [TrainingMove(symbol: symbol, turns: half ? 2 : reverse ? -1 : 1)]
                guard moves.count < 512 else { throw error("展开后动作过多") }
                moves += expanded
            }
            guard depth == 0 else { throw error("缺少右括号") }
            return moves
        }
    }
}

/// 只用整数表示 54 张贴纸的位置和朝向，每次转完精确落回格点。
/// 3D 动画不参与逻辑计算，快进、倒退及重播都不会积累浮点误差。
struct TrainingCube: Equatable {
    enum MaskTone: Int, CaseIterable {
        case f2l = -1
        case oll = -2
    }

    struct Sticker: Equatable {
        var cell: SIMD3<Int>
        var normal: SIMD3<Int>
        let color: Int
        // 这是起始态上「可忽略贴纸」的展示标记，并非贴纸颜色。
        // 逐步转动会复制贴纸并改变坐标，标记自然跟着同一张贴纸移动。
        var trainingMask: MaskTone? = nil
        var isMutedForTraining: Bool { trainingMask != nil }
        var displayColor: Int { trainingMask?.rawValue ?? color }
    }

    static let normals: [SIMD3<Int>] = [
        [0, 1, 0], [1, 0, 0], [0, 0, 1], [0, -1, 0], [-1, 0, 0], [0, 0, -1]
    ]
    static let solved = TrainingCube(stickers: normals.enumerated().flatMap { color, normal in
        tiles(normal).map { Sticker(cell: $0, normal: normal, color: color) }
    })
    private(set) var stickers: [Sticker]

    init(stickers: [Sticker]) { self.stickers = stickers }

    // 快照的数组顺序可能是贴纸身份序，导入则是面格位序；
    // 比较魔方状态必须看每个位置上的颜色，而不能依赖数组内部排列。
    static func == (lhs: Self, rhs: Self) -> Bool {
        if lhs.stickers == rhs.stickers { return true }
        return (0..<6).allSatisfy { lhs.face($0) == rhs.face($0) }
    }

    func applying(_ moves: [TrainingMove]) -> Self {
        moves.reduce(self) { $0.applying($1) }
    }

    func applying(_ move: TrainingMove) -> Self {
        let r = move.rotation
        return Self(stickers: stickers.map { sticker in
            guard r.layers.contains(sticker.cell[r.axis]) else { return sticker }
            var s = sticker
            s.cell = Self.rotate(s.cell, axis: r.axis, quarter: r.quarter)
            s.normal = Self.rotate(s.normal, axis: r.axis, quarter: r.quarter)
            return s
        })
    }

    static func rotate(_ value: SIMD3<Int>, axis: Int, quarter: Int) -> SIMD3<Int> {
        var v = value
        for _ in 0..<((quarter % 4 + 4) % 4) {
            switch axis {
            case 0: v = [v.x, -v.z, v.y]
            case 1: v = [v.z, v.y, -v.x]
            default: v = [-v.y, v.x, v.z]
            }
        }
        return v
    }

    static func tiles(_ normal: SIMD3<Int>) -> [SIMD3<Int>] {
        (0..<9).map { i in
            let col = i % 3 - 1, row = i / 3 - 1
            if normal.y != 0 { return [col, normal.y, normal.y * row] }
            if normal.x != 0 { return [normal.x, -row, -normal.x * col] }
            return [normal.z * col, -row, normal.z]
        }
    }

    // F2L 应遮住属于最后一层的块，而不是遮住一开始占据那一层的块。
    // 带黄色贴纸的整块才属于黄色层；已经被带到顶层的白底角、无黄棱要保持颜色。
    var lastLayerCubies: Set<SIMD3<Int>> {
        Set(stickers.filter { $0.color == 0 }.map(\.cell))
    }

    /// 灰色只标记一次，之后随贴纸移动；OLL 保留黄色以便辨认朝向。
    /// PLL 需要侧色来辨别换位，不遮罩。
    func applyingInitialTrainingMask(for stage: TrainingStage) -> Self {
        let lastLayer = stage == .f2l ? lastLayerCubies : []
        return Self(stickers: stickers.map { sticker in
            var marked = sticker
            let isTopLayer = sticker.cell.y == 1
            switch stage {
            case .f2l: marked.trainingMask = lastLayer.contains(sticker.cell) ? .f2l : nil
            // OLL 用更深的石墨灰衬托黄色，F2L 继续用原灰色；
            // 色调跟随贴纸身份，转出顶层时也不重新着色。
            case .oll: marked.trainingMask = isTopLayer && sticker.color != 0 ? .oll : nil
            case .pll: marked.trainingMask = nil
            }
            return marked
        })
    }

    /// 俯视图格号与 U 面一致。每个循环按「当前位置 → 归位位置」排列，
    /// 例如 [1, 7] 是互换，[1, 3, 7] 则是 1→3→7→1。已归位块不画箭头。
    var pllCycles: [[Int]] {
        // 导入态可能还没做完 OLL。只有黄顶已经同色、前两层已完成时才画 PLL。
        guard face(0).allSatisfy({ $0 == 0 }), completes(.oll) else { return [] }
        let top = Self.tiles(Self.normals[0])
        let centers = Dictionary(uniqueKeysWithValues: stickers.filter { $0.cell == $0.normal }
            .map { ($0.normal, $0.color) })
        let byCell = Dictionary(grouping: stickers.filter { $0.cell.y == 1 }, by: \.cell)
        let slots = top.indices.filter { $0 != 4 }
        func key(at cell: SIMD3<Int>) -> [Int] {
            // 朝上颜色相同，用整块的侧色组合认出角块或棱块；不依赖贴纸数组顺序。
            [SIMD3<Int>(cell.x, 0, 0), SIMD3<Int>(0, 0, cell.z)]
                .compactMap { centers[$0] }.sorted()
        }
        var destinations: [Int: Int] = [:]
        for source in slots {
            let colors = byCell[top[source], default: []].filter { $0.color != 0 }.map(\.color).sorted()
            guard let destination = slots.first(where: { key(at: top[$0]) == colors }) else { return [] }
            destinations[source] = destination
        }
        guard Set(destinations.values).count == slots.count else { return [] }

        var seen = Set<Int>()
        var cycles: [[Int]] = []
        for start in slots where !seen.contains(start) {
            var cycle: [Int] = []
            var current = start
            while seen.insert(current).inserted, let next = destinations[current] {
                cycle.append(current)
                current = next
            }
            if cycle.count > 1 { cycles.append(cycle) }
        }
        return cycles
    }

    func face(_ index: Int) -> [Int] { colors(on:index, key:\.color) }
    func displayFace(_ index: Int) -> [Int] { colors(on:index, key:\.displayColor) }

    private func colors(on index: Int, key: KeyPath<Sticker, Int>) -> [Int] {
        let n = Self.normals[index]
        return Self.tiles(n).map { cell in
            stickers.first { $0.cell == cell && $0.normal == n }?[keyPath:key] ?? -1
        }
    }
}

extension TrainingNotation {
    /// 资料中的 x/y/z 是换握。先记录坐标系变化，再把之后的动作换回
    /// 黄顶的初始视角，避免 Aa 等案例以侧面朝上；不改变实际贴纸运动。
    static func fixedGrip(_ moves: [TrainingMove]) -> [TrainingMove] {
        // basis[i] 是初始第 i 轴在当前持方视角下的位置。
        var basis: [SIMD3<Int>] = [[1,0,0], [0,1,0], [0,0,1]]
        let matching = "RLUDFBrludfbMES".flatMap { symbol in
            [1,-1,2].map { TrainingMove(symbol: symbol, turns: $0) }
        }
        func normalized(_ quarter: Int) -> Int { (quarter % 4 + 4) % 4 }
        var transformed: [TrainingMove] = []
        for move in moves {
            let r = move.rotation
            if "xyz".contains(move.symbol) {
                basis = basis.map { TrainingCube.rotate($0, axis: r.axis, quarter: r.quarter) }
                continue
            }
            guard let axis = basis.firstIndex(where: { $0[r.axis] != 0 }) else {
                preconditionFailure("坐标轴必须保持正交")
            }
            let sign = basis[axis][r.axis]
            let layers = sign > 0 ? r.layers : -r.layers.upperBound ... -r.layers.lowerBound
            let quarter = normalized(sign * r.quarter)
            guard let match = matching.first(where: {
                let candidate = $0.rotation
                return candidate.axis == axis && candidate.layers == layers &&
                    normalized(candidate.quarter) == quarter
            }) else { preconditionFailure("已支持的转法应有等价的固定视角动作") }
            transformed.append(match)
        }
        return transformed
    }
}
