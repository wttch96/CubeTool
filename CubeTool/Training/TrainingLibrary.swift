import Foundation

enum TrainingStage: String, Codable, CaseIterable, Identifiable {
    case f2l = "F2L", oll = "OLL", pll = "PLL"
    var id: String { rawValue }
    var successCriterion: String {
        switch self {
        case .f2l: "前两层已完成"
        case .oll: "前两层已完成，顶面已统一"
        case .pll: "六面均已复原"
        }
    }
    var title: String {
        switch self {
        case .f2l: "前两层配对"
        case .oll: "顶面翻色"
        case .pll: "顶层归位"
        }
    }
}

struct TrainingCase: Codable, Identifiable {
    let id: String
    let title: String
    let stage: TrainingStage
    let group: String
    let formula: String
    var nickname: String? = nil
    var initialFacelets: String? = nil

    var displayTitle: String { nickname.map { title + " · " + $0 } ?? title }
}

enum TrainingLibrary {
    /// 不改动原来的 F2L 分组和公式字典。首条复原公式作为默认练习，
    /// 不把同一条旧路径中的其他转移误当作标准案例。
    static func load(directory: URL) throws -> [TrainingCase] {
        let decoder = JSONDecoder()
        func data(_ name: String) throws -> Data {
            try Data(contentsOf: directory.appendingPathComponent(name).appendingPathExtension("json"))
        }
        let sections = try decoder.decode([String:[F2LSection]].self, from: data("StateList"))
        let transitions = try decoder.decode(CubeTransition.self, from: data("F2L-transition"))
        let f2l = try (sections["F2L"] ?? []).flatMap { section in
            try section.state.map { number in
                let index = String(format: "%02d", number)
                guard let solve = transitions.transition[index]?.first(where: { $0.reach == 0 }) else {
                    throw LibraryError.missingFormula("F2L " + index)
                }
                return TrainingCase(id: "F2L-" + index, title: "F2L " + index,
                                    stage: .f2l, group: section.title,
                                    formula: transitions.completeFormula(solve),
                                    // 33 的宽下层转动会换四个侧中心；直接倒推整颗复原体会
                                    // 得到另一套持方。用项目保存的原始 33（确切的 54 格）。
                                    initialFacelets: number == 33
                                        ? "RULUULFURDUUFRRFRRURFFFRFFUDDLDDDDDDUBRLLLLLLBFBBBBBBB"
                                        : nil)
            }
        }
        let last = try decoder.decode([TrainingCase].self, from: data("LastLayerTraining"))
        let cases = f2l + last.map(ollPresentation)
        guard Set(cases.map(\.id)).count == cases.count,
              cases.filter({ $0.stage == .f2l }).count == 41,
              cases.filter({ $0.stage == .oll }).count == 57,
              cases.filter({ $0.stage == .pll }).count == 21 else { throw LibraryError.incomplete }
        return cases
    }
    // 使用通行编号对应的形状分类，只改展示，不改原始编号、公式或起点。
    // 形状参考：https://www.speedcubedb.com/a/3x3/OLL
    private static func ollPresentation(_ entry: TrainingCase) -> TrainingCase {
        guard entry.stage == .oll, let number = Int(entry.id.suffix(2)) else { return entry }
        let groups: [(String,[Int])] = [
            ("十字已成 · 翻角", Array(21...27)), ("四角已朝上 · 翻棱", [28,57]),
            ("点形", [1,2,3,4,17,18,19,20]), ("方块形", [5,6]), ("T 形", [33,45]),
            ("P 形", [31,32,43,44]), ("W 形", [36,38]), ("C 形", [34,46]),
            ("鱼形", [9,10,35,37]), ("闪电形", [7,8,11,12,39,40]),
            ("马步形", [13,14,15,16]), ("不规则形", [29,30,41,42]),
            ("小 L 形", [47,48,49,50,53,54]), ("一字形", [51,52,55,56])
        ]
        let names = [26:"反小鱼（Anti-Sune）",27:"小鱼（Sune）",28:"Stealth"]
        let group = groups.first { $0.1.contains(number) }?.0 ?? entry.group
        return TrainingCase(id:entry.id, title:entry.title, stage:entry.stage,
                            group:group, formula:entry.formula, nickname:names[number])
    }
    private struct F2LSection: Decodable { let title: String; let state: [Int] }
    private enum LibraryError: LocalizedError {
        case missingFormula(String), incomplete
        var errorDescription: String? {
            switch self {
            case .missingFormula(let id): "缺少 \(id) 的复原公式"
            case .incomplete: "公式库数量异常或有重复编号"
            }
        }
    }
}

struct TrainingSession {
    let entry: TrainingCase
    let moves: [TrainingMove]
    /// 第 0 个快照是待复原状态，之后每一步都严格由该步转法产生。
    /// 预先计算 54 贴纸的快照，以便前后切换复用同一数据，不依赖动画剩余时间。
    let boards: [TrainingCube]

    var reachesGoal: Bool { boards.last?.completes(entry.stage) == true }

    init(entry: TrainingCase, formula: String? = nil, initial custom: TrainingCube? = nil) throws {
        let standard = TrainingNotation.fixedGrip(try TrainingNotation.parse(entry.formula))
        let reference = try entry.initialFacelets.map(TrainingFacelets.decode)
        let initial = custom ?? reference ?? TrainingCube.solved.applying(standard.reversed().map(\.inverse))
        let steps = try formula.map { try TrainingNotation.parse($0) } ?? standard
        self.init(entry:entry,initial:initial,moves:steps)
        if formula != nil && !reachesGoal {
            throw AlternateError.notSolved(entry.stage)
        }
    }

    /// 可以先导入任意合法起始态；若当前公式不适用，页面标明未达标，
    /// 用户仍能查看或继续粘贴新的复原转法，不把导入错误当成公式错误。
    func replacingInitial(_ initial: TrainingCube) -> TrainingSession {
        Self(entry:entry,initial:initial,moves:moves)
    }

    fileprivate init(entry: TrainingCase, initial: TrainingCube, moves: [TrainingMove]) {
        self.entry = entry
        self.moves = moves
        // 只在生成起点时决定哪张贴纸为灰色。后续快照（包括倒播、跳步）
        // 都从同一组贴纸推演，不因为它到达顶层就改变显示标记。
        var states = [initial.applyingInitialTrainingMask(for:entry.stage)]
        for move in moves { states.append(states[states.count-1].applying(move)) }
        self.boards = states
    }

    private enum AlternateError: LocalizedError {
        case notSolved(TrainingStage)
        var errorDescription: String? {
            switch self {
            case .notSolved(let stage):
                "这条转法未达成 \(stage.rawValue) 目标（\(stage.successCriterion)）。请检查持方朝向或试试默认公式。"
            }
        }
    }
}

extension TrainingCube {
    /// 持方方向变化不算复原失败：只要每个面自身一色，就已经复原。
    var isSolved: Bool {
        (0..<6).allSatisfy { Set(face($0)).count == 1 }
    }
}


extension TrainingCube {
    /// 以白底（颜色 3）当前的中心法线为基准，同一状态整体换握不应变成失败。
    /// 检查侧面靠底的两排是否各自与中心一致；OLL 额外要求对面的九格同色。
    func completes(_ stage: TrainingStage) -> Bool {
        if stage == .pll { return isSolved }
        guard let bottom = stickers.first(where: { $0.color == 3 && $0.cell == $0.normal }) else { return false }
        let down = bottom.normal
        let up = SIMD3<Int>(-down.x,-down.y,-down.z)
        func dot(_ a: SIMD3<Int>, _ b: SIMD3<Int>) -> Int {
            a.x*b.x + a.y*b.y + a.z*b.z
        }
        let centers = Dictionary(uniqueKeysWithValues: stickers.filter { $0.cell == $0.normal }
            .map { ($0.normal,$0.color) })
        for s in stickers {
            if s.normal == down && s.color != 3 { return false }
            if dot(s.normal, down) == 0 && dot(s.cell, down) >= 0 &&
                s.color != centers[s.normal] { return false }
            if stage == .oll && s.normal == up && s.color != centers[up] { return false }
        }
        return true
    }
}

/// 起点必须是公式库的现有案例，中途必须对应另一个现有案例，
/// 最后一轮必须让 54 张贴纸完全归位；不把单纯的转动循环当成还原公式。
struct TrainingStateLink: Identifiable {
    let source: TrainingSession
    let intermediate: TrainingSession
    let round: [TrainingMove]
    let finish: [TrainingMove]
    let intermediateIsExact: Bool
    var id: String { source.entry.id + "→" + intermediate.entry.id }
    var repeatsFormula: Bool { round == finish }
    var transitionFormula: String { round.map(\.label).joined(separator:" ") }
    var compactFormula: String {
        if repeatsFormula { return "(" + transitionFormula + ")2" }
        return (round + finish).map(\.label).joined(separator:" ")
    }

    func playbackSession(for start: TrainingCube) -> TrainingSession? {
        // 导入了不同的起始态时，不把标准持方的公式推荐给用户。
        guard start == source.boards[0] else { return nil }
        return try? TrainingSession(entry: source.entry, formula: compactFormula, initial: start)
    }

    static func build(from sessions: [TrainingSession]) -> [Self] {
        let byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.entry.id, $0) })
        let pairs = [("Ua","Ub"), ("Ub","Ua"), ("Aa","Ab"), ("Ab","Aa")]
        let y = TrainingMove(symbol: "y", turns: 1)
        func holds(_ state: TrainingCube) -> Set<String> {
            Set((0..<4).map { turns in
                TrainingFacelets.encode(state.applying(Array(repeating: y, count: turns)))
            })
        }
        let repeatedPLL: [Self] = pairs.compactMap { sourceID, nextID in
            guard let source = byID["PLL-" + sourceID], let next = byID["PLL-" + nextID],
                  !source.boards[0].isSolved && !next.boards[0].isSolved else { return nil }

            // Aa/Ab 的库内持方不一定相同。把换握折叠成转法，连续播放时两轮
            // 不用转整个魔方；比较中间态用完整贴纸而不是只看顶面。
            let nextHolds = holds(next.boards[0])
            for offset in 0..<4 {
                let grip = Array(repeating: y, count: offset)
                let round = TrainingNotation.fixedGrip(grip + next.moves + grip.reversed().map(\.inverse))
                guard !round.isEmpty else { continue }
                let middle = source.boards[0].applying(round)
                guard !middle.isSolved, middle != source.boards[0],
                      nextHolds.contains(TrainingFacelets.encode(middle)),
                      middle.applying(round) == .solved else { continue }
                return Self(source: source, intermediate: next, round: round, finish:round,
                            intermediateIsExact: middle == next.boards[0])
            }
            return nil
        }
        // 从旧状态转移表挑出已与当前案例逐格对齐的路。F2L 的「配对看起来相同」
        // 或 OLL 的「黄顶形状相同」都不够；下方要同时校验中途和最终的 54 格。
        let legacy: [(String,String,String)] = [
            ("OLL-28","OLL-57","R U R' U' M' U R U' r'"),
            ("OLL-57","OLL-28","r U R' U' r' R U R U' R'"),
            ("OLL-06","OLL-52","U' F R U R' U' F' U"),
            ("F2L-01","F2L-36","R U' R'"),
            ("F2L-04","F2L-21","R U R' U'"),
            ("F2L-08","F2L-20","R U' R'")
        ]
        let historical: [Self] = legacy.compactMap { from, to, text in
            guard let source = byID[from], let next = byID[to],
                  let first = try? TrainingNotation.parse(text), !first.isEmpty,
                  !source.boards[0].isSolved, !next.boards[0].isSolved else { return nil }
            let middle = source.boards[0].applying(first)
            guard middle == next.boards[0], middle.applying(next.moves) == .solved else { return nil }
            return Self(source:source, intermediate:next, round:first, finish:next.moves,
                        intermediateIsExact:true)
        }
        return repeatedPLL + historical
    }
}


/// 只播放「摆到这一例」，不把后续复原动作混入准备步骤。
struct TrainingPracticeRoute: Identifiable {
    let source: TrainingSession?
    let target: TrainingSession
    let playback: TrainingSession
    var id: String { (source?.entry.id ?? "setup") + "→" + target.entry.id }
    var steps: String { playback.moves.map(\.label).joined(separator:" ") }
    var sourceTitle: String {
        if let source { return source.entry.displayTitle }
        if playback.boards[0].isSolved { return "六面复原" }
        return target.entry.stage.successCriterion
    }

    fileprivate init?(source: TrainingSession?, target: TrainingSession,
                  start: TrainingCube, moves: [TrainingMove]) {
        guard !moves.isEmpty, start != target.boards[0] else { return nil }
        let playback = TrainingSession(entry:target.entry, initial:start, moves:moves)
        // 练习的目标是当前案例可直接套公式的实际持方，而不只是同一张缩略图。
        guard playback.boards.last == target.boards[0] else { return nil }
        self.source = source
        self.target = target
        self.playback = playback
    }

    /// 所有默认案例都能从其公式终点倒推；如果某个公式只完成阶段目标，
    /// 标为从已完成的阶段状态开始，不能把那个起点写成「六面复原」。
    static func setup(for target: TrainingSession) -> Self? {
        guard let end = target.boards.last, target.reachesGoal else { return nil }
        return Self(source:nil, target:target, start:end, moves:target.moves.reversed().map(\.inverse))
    }

    static func build(from sessions: [TrainingSession], links: [TrainingStateLink]) -> [String: [Self]] {
        let byID = Dictionary(uniqueKeysWithValues: sessions.map { ($0.entry.id, $0) })
        let byInitial = Dictionary(grouping:sessions) { TrainingFacelets.encode($0.boards[0]) }
        var unique: [String: Self] = [:]
        func add(_ source: TrainingSession, _ target: TrainingSession, _ moves: [TrainingMove],
                 allowReverse: Bool = false) {
            guard source.entry.stage == target.entry.stage, source.entry.id != target.entry.id,
                  let route = Self(source:source, target:target, start:source.boards[0], moves:moves) else { return }
            if moves.count < (unique[route.id]?.playback.moves.count ?? .max) {
                unique[route.id] = route
            }
            if allowReverse { add(target, source, moves.reversed().map(\.inverse)) }
        }

        for link in links {
            // 原有路线里 Aa/Ab 可能只在不同持方下等价；此处以精确格位复核，
            // 避免把需要转整个魔方的中间状态当作可直接套用当前公式。
            add(link.source, link.intermediate, link.round, allowReverse:true)
        }
        // 找默认公式开头就能到达的真实案例；面片码只做索引，add 仍比较真实颜色。
        for source in sessions {
            for cut in 1..<source.moves.count {
                let state = source.boards[cut]
                guard let targets = byInitial[TrainingFacelets.encode(state)] else { continue }
                for target in targets { add(source, target, Array(source.moves.prefix(cut)), allowReverse:true) }
            }
        }
        // 保留少量常见手法：小鱼、反小鱼和两个基本翻棱动作。候选要实际
        // 到达同一套 54 格才显示，今后库内持方发生变化也不会留下错误提示。
        let common: [(String, String, String)] = [
            ("OLL-21", "OLL-27", "R U R' U R U2 R'"),
            ("OLL-38", "OLL-33", "R U R' U R U2 R'"),
            ("OLL-41", "OLL-45", "R U R' U R U2 R'"),
            ("OLL-48", "OLL-45", "F R U R' U' F'"),
            ("OLL-51", "OLL-44", "F U R U' R' F'"),
            ("OLL-52", "OLL-26", "U F R U R' U' F' U'"),
        ]
        for (from, to, formula) in common {
            guard let source = byID[from], let target = byID[to],
                  let moves = try? TrainingNotation.parse(formula) else { continue }
            add(source, target, moves, allowReverse:true)
        }
        return Dictionary(grouping:unique.values, by:{ $0.target.entry.id }).mapValues {
            $0.sorted {
                ($0.playback.moves.count, $0.source?.entry.id ?? "") <
                ($1.playback.moves.count, $1.source?.entry.id ?? "")
            }
        }
    }
}


/// 按固定案例 ID 保存，不受分类顺序、公式别名或临时替代公式的影响。
enum TrainingMastery {
    static let storageKey = "training-mastered-case-ids-v1"
    static let filterKey = "training-mastery-filter-v1"

    enum Filter: String, CaseIterable, Identifiable {
        case all, unmastered, mastered
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "全部公式"
            case .unmastered: "仅看未熟记"
            case .mastered: "仅看已熟记"
            }
        }

        func includes(_ isMastered: Bool) -> Bool {
            switch self {
            case .all: true
            case .unmastered: !isMastered
            case .mastered: isMastered
            }
        }
    }

    static func ids(from saved: String) -> Set<String> {
        // 内置 ID 均不含逗号。空存储、旧重复条目都能恢复为同一个集合。
        Set(saved.split(separator:",").map(String.init))
    }

    static func toggling(_ id: String, in saved: String) -> String {
        var marked = ids(from:saved)
        if !marked.insert(id).inserted { marked.remove(id) }
        return marked.sorted().joined(separator:",")
    }
}

struct TrainingStateTree {
    let cases: [TrainingSession]
    private(set) var outgoing: [String: [TrainingPracticeRoute]] = [:]
    private(set) var finish: [String: TrainingPracticeRoute] = [:]

    init(cases: [TrainingSession], practice: [String: [TrainingPracticeRoute]]) {
        self.cases = cases
        let startIndex = Dictionary(grouping:cases) { TrainingFacelets.encode($0.boards[0]) }
        let singleMoves = Array("URFDLB").flatMap { symbol in
            [1,-1,2].map { TrainingMove(symbol:symbol,turns:$0) }
        }
        var unique: [String: TrainingPracticeRoute] = [:]
        func keep(_ route: TrainingPracticeRoute) {
            if route.playback.moves.count < (unique[route.id]?.playback.moves.count ?? .max) {
                unique[route.id] = route
            }
        }
        for route in practice.values.flatMap({ $0 }) { keep(route) }
        for source in cases {
            // 单步和默认公式的每个中间快照都可成为真实分支。允许跨阶段，
            // 但索引命中之后仍由 route 校验 54 个真实贴纸，不能只比黄顶。
            func connect(_ board: TrainingCube, moves: [TrainingMove]) {
                for target in startIndex[TrainingFacelets.encode(board), default:[]]
                    where target.entry.id != source.entry.id {
                    if let route = TrainingPracticeRoute(source:source,target:target,
                                                         start:source.boards[0],moves:moves) { keep(route) }
                }
            }
            for move in singleMoves { connect(source.boards[0].applying(move),moves:[move]) }
            for cut in 1..<source.moves.count {
                connect(source.boards[cut],moves:Array(source.moves.prefix(cut)))
            }
            if let end = source.boards.last, source.reachesGoal {
                let completion = TrainingCase(id:"end:"+source.entry.id,
                                              title:end.isSolved ? "六面复原" : source.entry.stage.successCriterion,
                                              stage:source.entry.stage,group:"",formula:"")
                let target = TrainingSession(entry:completion,initial:end,moves:[])
                finish[source.entry.id] = TrainingPracticeRoute(source:source,target:target,
                                                                start:source.boards[0],moves:source.moves)
            }
        }
        outgoing = Dictionary(grouping:unique.values,by:{ $0.source?.entry.id ?? "" }).mapValues {
            $0.sorted { ($0.playback.moves.count,$0.target.entry.id) < ($1.playback.moves.count,$1.target.entry.id) }
        }
    }
}

/// 每个节点占用一个不重叠的叶列区间。父节点在子树上方居中；
// 当前位置始终是根，不依赖上一次的展开路径。重复祖先只画节点，不继续展开。
struct TrainingStateMapLayout {
    struct Node: Identifiable {
        let id: Int
        let session: TrainingSession
        let parent: Int?
        let route: TrainingPracticeRoute?
        let depth: Int
        let column: Double
        let isLoop: Bool
    }
    let nodes: [Node]
    let columns: Int
    let levels: Int

    init(graph: TrainingStateTree, current: TrainingSession, depthLimit: Int = 2) {
        var built: [Node] = []
        var nextID = 0
        var nextColumn = 0
        func add(_ session: TrainingSession, parent: Int?, route: TrainingPracticeRoute?,
                 depth: Int, path: Set<String>) -> Double {
            let id = nextID
            nextID += 1
            let key = session.entry.id
            let loop = path.contains(key)
            var positions: [Double] = []
            if !loop, depth < depthLimit {
                var routes = graph.outgoing[key, default:[]]
                if let end = graph.finish[key] { routes.append(end) }
                positions = routes.map {
                    add($0.target,parent:id,route:$0,depth:depth+1,path:path.union([key]))
                }
            }
            let center: Double
            if let first = positions.first, let last = positions.last {
                center = (first+last)/2
            } else {
                center = Double(nextColumn)
                nextColumn += 1
            }
            built.append(Node(id:id,session:session,parent:parent,route:route,
                              depth:depth,column:center,isLoop:loop))
            return center
        }
        _ = add(current,parent:nil,route:nil,depth:0,path:[])
        nodes = built.sorted { $0.id < $1.id }
        columns = nextColumn
        levels = (built.map(\.depth).max() ?? 0)+1
    }
}
