import Foundation

@main
struct TrainingRegression {
    static func check(_ condition: @autoclosure () -> Bool, _ context: String) throws {
        if !condition() { throw Failure(context: context) }
    }
    struct Failure: LocalizedError {
        let context: String
        var errorDescription: String? { context }
    }

    static func rejects(_ formula: String) -> Bool {
        do { _ = try TrainingNotation.parse(formula); return false }
        catch { return error is TrainingNotation.Invalid }
    }

    @MainActor
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        let cases = try TrainingLibrary.load(directory: root)
        let all = try cases.map { try TrainingSession(entry:$0) }
        try check(all.count == 119, "总数为 119")
        let solved = TrainingCube.solved
        for s in all {
            let id = s.entry.id
            try check(!s.boards[0].isSolved, "练习不能从复原态开始： " + id)
            try check(s.boards[0].stickers.count == 54, "贴纸数量： " + id)
            try check(s.reachesGoal, "必须完成本阶段： " + id)
            if s.entry.initialFacelets == nil {
                try check(s.boards.last == solved, "逆推默认态应回到确切复原态： " + id)
            }
            try check(s.moves.count + 1 == s.boards.count, "步数： " + id)
            for i in s.moves.indices {
                try check(s.boards[i+1].applying(s.moves[i].inverse) == s.boards[i], "上一步： " + id)
            }
            let defaultText = s.moves.map(\.label).joined(separator: " ")
            let paste = try TrainingSession(entry: s.entry, formula:defaultText)
            try check(paste.boards == s.boards, "粘贴公式一致： " + id)
        }
        let byStage = Dictionary(grouping:all, by:{ $0.entry.stage })
        let oll = byStage[.oll] ?? [], pll = byStage[.pll] ?? []
        try check(Set(oll.map { $0.entry.id }) == Set((1...57).map { String(format:"OLL-%02d",$0) }), "标准 OLL 编号")
        try check(Set(pll.map { String($0.entry.id.dropFirst(4)) }) ==
            Set("Aa Ab E F Ga Gb Gc Gd H Ja Jb Na Nb Ra Rb T Ua Ub V Y Z".split(separator:" ").map(String.init)), "标准 PLL 编号")
        let side = [1,2,4,5]
        let y = TrainingMove(symbol:"y",turns:1), u = TrainingMove(symbol:"U",turns:1)
        func lowerSolved(_ board: TrainingCube) -> Bool {
            board.face(3).allSatisfy { $0 == 3 } && side.allSatisfy { face in
                board.face(face).suffix(6).allSatisfy { $0 == face }
            }
        }
        func orientations(_ board: TrainingCube) -> [TrainingCube] {
            (0..<4).map { board.applying(Array(repeating:y,count:$0)) }
        }
        let ollKeys = try oll.map { s -> String in
            let b = s.boards[0]
            try check(lowerSolved(b), "OLL 前两层必须保留： " + s.entry.id)
            try check(b.face(0).contains(where:{ $0 != 0 }), "OLL 顶层确实未定向： " + s.entry.id)
            return orientations(b).map { candidate in
                ([0]+side).flatMap { face in
                    Array(candidate.face(face).prefix(face == 0 ? 9 : 3))
                }.map { $0 == 0 ? "Y" : "." }.joined()
            }.min() ?? ""
        }
        try check(Set(ollKeys).count == 57, "OLL 旋转视角后无重复")
        let ollGroups = Dictionary(grouping:oll, by:{ $0.entry.group })
        try check(ollGroups.count == 14 && ollGroups["十字已成 · 翻角"]?.count == 7 &&
                  ollGroups["四角已朝上 · 翻棱"]?.count == 2 && ollGroups["点形"]?.count == 8,
                  "OLL 形状分类覆盖 57 例且符合典型分组")
        try check(oll.first { $0.entry.id == "OLL-27" }?.entry.displayTitle == "OLL 27 · 小鱼（Sune）" &&
                  oll.first { $0.entry.id == "OLL-26" }?.entry.nickname?.contains("Anti-Sune") == true,
                  "保留 OLL 编号并显示常用昵称")
        let pllKeys = try pll.map { s -> String in
            let b = s.boards[0]
            try check(lowerSolved(b) && b.face(0).allSatisfy{$0==0}, "PLL 前两层和顶面必须正确： " + s.entry.id)
            // 允许练习前转 U 和换观察角度；把颜色用当前中心相对编码后再比较。
            return orientations(b).flatMap { candidate in
                (0..<4).map { turns -> String in
                    let state = candidate.applying(Array(repeating:u,count:turns))
                    let centers = (0..<6).map { state.face($0)[4] }
                    return side.flatMap { Array(state.face($0).prefix(3)) }
                        .map { String(centers.firstIndex(of:$0) ?? -1) }.joined()
                }
            }.min() ?? ""
        }
        try check(Set(pllKeys).count == 21, "PLL 顶层对齐和旋转视角后无重复")
        try pllArrowChecks(pll, nonPLL:oll)


        for sym in "RLUDFBrludfbMESxyz" {
            let m = TrainingMove(symbol:sym,turns:1)
            try check(solved.applying([m,m,m,m]) == solved, "四次同向复原 \(sym)")
            try check(solved.applying([m,m.inverse]) == solved, "正反对消 \(sym)")
        }
        let parse: (String) throws -> [String] = { try TrainingNotation.parse($0).map(\.label) }
        let expanded = try parse("(Rw U′)2 S' R2' Lw")
        try check(expanded == ["r","U'","r","U'","S'","R2","l"], "宽层、撇号、括号重复")
        let inv = try parse("(R U)'")
        try check(inv == ["U'","R'"], "括号逆序")
        for invalid in ["R?", "(R", "R)", "()", "3Rw", "R22", "","((((((R)9)9)9)9)9)9"] {
            try check(rejects(invalid), "无效输入应整体失败： " + invalid)
        }
        let r = solved.applying(TrainingMove(symbol:"R",turns:1))
        try check(r.face(0)[2] == 2 && r.face(2)[2] == 3 && r.face(3)[2] == 5 &&
                  r.face(5)[0] == 0, "R 的四个相邻面必须按右手坐标预期轮换")
        let f = solved.applying(TrainingMove(symbol:"F",turns:1))
        try check(f.face(1)[0] == 0 && f.face(3)[0] == 1, "F 的上边应转向右边")
        do {
            if let entry = oll.first?.entry {
                _ = try TrainingSession(entry:entry, formula:"U")
                throw Failure(context:"合法记号但不能复原的公式被错误接受")
            }
        } catch { if error is Failure { throw error } }

        // 不能只拿默认公式作例子：特意让合法替代公式停在该阶段终点，而非六面复原。
        func notation(_ m: [TrainingMove]) -> String { m.map(\.label).joined(separator:" ") }
        let f2lExample = try require(byStage[.f2l]?.first, "F2L 样例")
        let ollExample = try require(oll.first, "OLL 样例")
        let pllExample = try require(pll.first, "PLL 样例")
        let validF2L = try TrainingSession(entry:f2lExample.entry,formula:
            notation(f2lExample.moves + ollExample.moves.reversed().map(\.inverse)) + " x")
        let f2lEnd = try require(validF2L.boards.last, "F2L 结尾")
        try check(f2lEnd.completes(.f2l) && !f2lEnd.completes(.oll), "F2L 接受顶面未定向")
        let validOLL = try TrainingSession(entry:ollExample.entry,formula:
            notation(ollExample.moves + pllExample.moves.reversed().map(\.inverse)) + " z")
        let ollEnd = try require(validOLL.boards.last, "OLL 结尾")
        try check(ollEnd.completes(.oll) && !ollEnd.completes(.pll), "OLL 接受顶面定向但未归位")
        do {
            _ = try TrainingSession(entry:pllExample.entry,formula:notation(pllExample.moves) + " U")
            throw Failure(context:"PLL 不接受未完成的顶层对齐")
        } catch { if error is Failure { throw error } }
        do {
            _ = try TrainingSession(entry:ollExample.entry,formula:notation(ollExample.moves) + " F")
            throw Failure(context:"OLL 不接受破坏前两层的结果")
        } catch { if error is Failure { throw error } }
        try referenceAudit(all, root:root)
        try playbackChecks(f2lExample, replacement:ollExample)
        try faceletChecks(all, f2l:f2lExample)
        try stateRelationshipChecks(all)
        try practiceChecks(all)
        try masteryChecks(all)
        try scanChecks()
        try stateTreeChecks(all)
        try f2lMaskChecks(all)
        try memoryChecks(all)
        print("PASS: 41 F2L / 57 OLL / 21 PLL; unique last-layer cases, quarter-turn directions, undo, paste, CFOP goals, event-driven playback, 54-facelet round trips, reachability and resource integrity")
    }


    static func pllArrowChecks(_ pll: [TrainingSession], nonPLL: [TrainingSession]) throws {
        // 独立的 Kociemba 侧色格位表计算 21 张图的有向端点。U 面 B 朝上，
        // F 朝下，0...8 逐行。两块互换记录双向，不能只核参与换位的集合。
        let expectedDiagrams: [String: Set<[Int]>] = [
            "PLL-Aa": [[0, 2], [2, 6], [6, 0]],
            "PLL-Ab": [[0, 8], [2, 0], [8, 2]],
            "PLL-E": [[0, 6], [2, 8], [6, 0], [8, 2]],
            "PLL-Ua": [[3, 7], [5, 3], [7, 5]],
            "PLL-Ub": [[3, 5], [5, 7], [7, 3]],
            "PLL-H": [[1, 7], [3, 5], [5, 3], [7, 1]],
            "PLL-Z": [[1, 3], [3, 1], [5, 7], [7, 5]],
            "PLL-Ga": [[1, 7], [2, 8], [3, 1], [5, 3], [7, 5], [8, 2]],
            "PLL-Gb": [[1, 3], [2, 8], [3, 5], [5, 7], [7, 1], [8, 2]],
            "PLL-Gc": [[1, 5], [2, 8], [3, 7], [5, 3], [7, 1], [8, 2]],
            "PLL-Gd": [[1, 7], [2, 8], [3, 5], [5, 1], [7, 3], [8, 2]],
            "PLL-T": [[2, 8], [3, 5], [5, 3], [8, 2]],
            "PLL-F": [[1, 7], [2, 8], [7, 1], [8, 2]],
            "PLL-Ja": [[1, 5], [2, 8], [5, 1], [8, 2]],
            "PLL-Jb": [[3, 7], [6, 8], [7, 3], [8, 6]],
            "PLL-Ra": [[1, 5], [5, 1], [6, 8], [8, 6]],
            "PLL-Rb": [[0, 2], [2, 0], [5, 7], [7, 5]],
            "PLL-Na": [[2, 6], [3, 5], [5, 3], [6, 2]],
            "PLL-Nb": [[0, 8], [3, 5], [5, 3], [8, 0]],
            "PLL-V": [[0, 8], [1, 5], [5, 1], [8, 0]],
            "PLL-Y": [[0, 8], [1, 3], [3, 1], [8, 0]],
        ]
        let slots = TrainingCube.tiles(TrainingCube.normals[0])
        let solved = TrainingCube.solved
        for session in pll {
            let initial = session.boards[0]
            let end = try require(session.boards.last, "PLL 终点")
            // 用公式实际移动的同一张顶面贴纸验证箭头方向，不重复按色组合计算。
            // 例如 Ua 和 Ub 的三循环方向正好相反，不能只比较参与换位的块。
            let expected = initial.stickers.indices.compactMap { i -> [Int]? in
                let a = initial.stickers[i], b = end.stickers[i]
                guard a.normal == TrainingCube.normals[0],
                      let source = slots.firstIndex(of:a.cell), let destination = slots.firstIndex(of:b.cell),
                      source != destination else { return nil }
                return [source, destination]
            }
            let cycles = initial.pllCycles
            let actual = cycles.flatMap { cycle in
                cycle.indices.map { [cycle[$0], cycle[($0+1) % cycle.count]] }
            }
            try check(!expected.isEmpty && Set(actual) == Set(expected) && actual.count == expected.count,
                      "PLL 箭头必须从当前格指向实际归位格：" + session.entry.id)
            try check(Set(actual) == expectedDiagrams[session.entry.id],
                      "对照独立格位表，箭头必须准确到达对应色块：" + session.entry.id)
            let counts = [1, 2, -1].map {
                initial.applying(TrainingMove(symbol:"U", turns:$0)).pllCycles.reduce(0) { $0 + $1.count }
            }
            try check(counts.allSatisfy { $0 >= actual.count }, "默认练习图不应多画可先对齐的一整层：" + session.entry.id)
            let imported = try TrainingFacelets.decode(TrainingFacelets.encode(initial))
            try check(imported.pllCycles == cycles, "导入态的换位方向应一致：" + session.entry.id)
        }
        try check(solved.pllCycles.isEmpty && nonPLL.allSatisfy { $0.boards[0].pllCycles.isEmpty },
                  "已复原或尚未完成 OLL 时不画 PLL 箭头")
        print("PASS: all 21 PLL diagrams match actual source-to-destination moves")
    }

    struct ReferenceCase: Decodable {
        let id: String
        let boards: [String]
        let originalF2L: String?
    }

    /// 期望值由独立 JavaScript 引擎生成，F2L 原始起点来自旧项目经过
    /// 四元数还原的存档。不能用当前 Swift 公式反推，再拿 Swift 自己验证。
    static func referenceAudit(_ sessions: [TrainingSession], root: URL) throws {
        let data = try Data(contentsOf:root.appendingPathComponent("FormulaAudit.json"))
        let rows = try JSONDecoder().decode([ReferenceCase].self, from:data)
        try check(rows.count == 119 && Set(rows.map(\.id)) == Set(sessions.map { $0.entry.id }),
                  "独立验收覆盖所有案例")
        let references = Dictionary(uniqueKeysWithValues:rows.map { ($0.id,$0) })
        let colors = Array("URFDLB")
        var stepCount = 0
        for session in sessions {
            let expected = try require(references[session.entry.id], "独立案例参考")
            let actual = session.boards.map { board in
                String((0..<6).flatMap { board.face($0) }.map { colors[$0] })
            }
            try check(actual.count == expected.boards.count, "独立步数 " + expected.id)
            for i in actual.indices {
                try check(actual[i] == expected.boards[i], "独立 54 格 " + expected.id + " 第 \(i) 帧")
            }
            stepCount += actual.count - 1
            if let original = expected.originalF2L {
                let legacy = try TrainingFacelets.decode(original)
                // 黄层的内部排列不影响 F2L 案例编号；其余所有贴纸必须与旧案例相同，
                // 并且该条公式也应能在旧版真实起点上完成前两层。
                func signature(_ b: TrainingCube) -> [String] {
                    let ignored = b.lastLayerCubies
                    return b.stickers.filter { !ignored.contains($0.cell) }
                        .map { "\($0.cell)-\($0.normal)-\($0.color)" }.sorted()
                }
                try check(signature(legacy) == signature(session.boards[0]), "旧版 F2L 配对 " + expected.id)
                try check(legacy.applying(session.moves).completes(.f2l), "旧版起点能完成 " + expected.id)
            }
        }
        print("PASS: independent 54-facelet replay for 119 formulas / \(stepCount) moves; 41 archived F2L cases")
    }


    @MainActor
    static func stateRelationshipChecks(_ sessions: [TrainingSession]) throws {
        let links = TrainingStateLink.build(from:sessions)
        let names = Set(links.map { $0.source.entry.id + "/" + $0.intermediate.entry.id })
        let repeated = Set(["PLL-Ua/PLL-Ub", "PLL-Ub/PLL-Ua", "PLL-Aa/PLL-Ab", "PLL-Ab/PLL-Aa",
                            "OLL-28/OLL-57", "OLL-57/OLL-28"])
        let twoSteps = Set(["OLL-06/OLL-52", "F2L-01/F2L-36", "F2L-04/F2L-21", "F2L-08/F2L-20"])
        try check(names == repeated.union(twoSteps), "十条路线以实际还原验证为准；当前 " + names.sorted().joined(separator:","))
        try check(Set(links.filter(\.repeatsFormula).map { $0.source.entry.id + "/" + $0.intermediate.entry.id }) == repeated,
                  "区分同公式重复两遍与转换后换另一条公式")
        let y = TrainingMove(symbol:"y",turns:1)
        for link in links {
            let start = link.source.boards[0]
            let alternate = try require(link.playbackSession(for:start), "标准状态应提供真实复原公式")
            let cut = link.round.count
            try check(alternate.moves == link.round + link.finish, "播放必须严格执行转换及还原两段动作")
            try check(alternate.boards[0] == start && alternate.boards.last == .solved, "真实起点到完整复原")
            let middle = alternate.boards[cut]
            try check(!middle.isSolved && middle != start, "第一段停在另一个未复原状态")
            if link.source.entry.stage != .pll {
                try check(link.intermediateIsExact && middle == link.intermediate.boards[0],
                          "历史路线中间 54 格必须精确等于当前目标案例，不能只比较顶面形状")
            }
            let aligned = (0..<4).map { offset in
                TrainingFacelets.encode(link.intermediate.boards[0].applying(Array(repeating:y,count:offset)))
            }
            try check(aligned.contains(TrainingFacelets.encode(middle)), "中间态的 54 个面片对齐后匹配现有案例")
            try check(link.playbackSession(for:.solved) == nil && link.playbackSession(for:middle) == nil,
                      "不把默认公式推荐给不同的导入状态")

            let renderer = DelayedRenderer()
            let playback = TrainingPlayback(session:alternate)
            playback.attach(renderer)
            playback.play(until:cut)
            for i in 0..<cut { renderer.completions[i]() }
            try check(playback.cursor == cut && playback.board == middle && !playback.isPlaying &&
                      !playback.isMoving && renderer.actions.count == cut, "第一轮到中间状态自动暂停")
            playback.play(until:alternate.moves.count)
            try check(playback.board == middle && renderer.actions.last == link.finish.first, "继续时不重置")
            for i in cut..<alternate.moves.count { renderer.completions[i]() }
            try check(playback.board == .solved && !playback.isPlaying && !playback.isMoving,
                      "第二轮结束时完全复原并停止")
        }
        print("PASS: 10 verified existing-state relationships, exact 54-facelet resolution and two-round playback")
    }

    @MainActor
    static func practiceChecks(_ sessions: [TrainingSession]) throws {
        let links = TrainingStateLink.build(from:sessions)
        let byTarget = TrainingPracticeRoute.build(from:sessions, links:links)
        let allRoutes = byTarget.values.flatMap { $0 }
        for target in sessions {
            let setup = try require(TrainingPracticeRoute.setup(for:target), "每个案例都应有准备路线")
            try check(setup.playback.boards[0] == target.boards.last &&
                      setup.playback.boards.last == target.boards[0], "从准确终点逆推：" + target.entry.id)
            try check(setup.playback.boards[0].isSolved || setup.sourceTitle != "六面复原",
                      "不能把阶段完成误写为六面复原")
            let routes = byTarget[target.entry.id, default:[]]
            try check(routes.map { $0.playback.moves.count } == routes.map { $0.playback.moves.count }.sorted(),
                      "同案优先短路线")
            for route in routes {
                let source = try require(route.source, "关联路线必须从现有案例出发")
                let middle = try require(route.playback.boards.last, "路线有终点")
                try check(source.entry.id != target.entry.id && route.playback.boards[0] == source.boards[0] &&
                          middle == target.boards[0] && middle.applying(target.moves) == target.boards.last,
                          "路线应精确进入本案例，并能继续用本案例的原公式：" + route.id)
            }
        }
        for (id, steps) in [("F2L-01→F2L-36", 3), ("OLL-21→OLL-27", 7), ("OLL-48→OLL-45", 6),
                            ("OLL-52→OLL-26", 8), ("PLL-Ua→PLL-Ub", 7)] {
            let route = try require(allRoutes.first { $0.id == id }, "应保留可复现的练习路线：" + id)
            // PLL 的默认公式可能选了较长版本；对 Ua/Ub 逐格检查已覆盖，不锁定教学步数。
            try check(id.hasPrefix("PLL") || route.playback.moves.count <= steps, "优先保留较短动作：" + id)
        }
        let sample = try require(allRoutes.first { $0.id == "OLL-21→OLL-27" }, "小鱼练习样例")
        let renderer = DelayedRenderer()
        let playback = TrainingPlayback(session:sample.playback)
        playback.attach(renderer)
        playback.toggle()
        for i in sample.playback.moves.indices { renderer.completions[i]() }
        try check(playback.board == sample.target.boards[0] && !playback.isPlaying &&
                  !playback.isMoving && renderer.actions.count == sample.playback.moves.count,
                  "只播放准备动作，停在要练的状态而不继续还原")
        print("PASS: \(sessions.count) verified manual setups; \(allRoutes.count) exact case-to-case practice routes across \(byTarget.count) targets")
    }

    static func masteryChecks(_ sessions: [TrainingSession]) throws {
        let first = "F2L-01", second = "OLL-27"
        let one = TrainingMastery.toggling(first, in:"")
        let two = TrainingMastery.toggling(second, in:one)
        let afterUndo = TrainingMastery.toggling(first, in:two)
        try check(TrainingMastery.ids(from:one) == [first] &&
                  TrainingMastery.ids(from:two) == [first,second] &&
                  TrainingMastery.ids(from:afterUndo) == [second],
                  "两个案例独立标记，重新读取后可取消")
        let marked = TrainingMastery.ids(from:afterUndo)
        func list(_ mode: TrainingMastery.Filter) -> [TrainingSession] {
            sessions.filter { mode.includes(marked.contains($0.entry.id)) }
        }
        try check(list(.all).count == 119 && list(.mastered).map(\.entry.id) == [second] &&
                  list(.unmastered).count == 118 &&
                  !list(.unmastered).contains(where:{ $0.entry.id == second }),
                  "三种筛选按实际熟记状态计算")
        print("PASS: reversible per-case mastery marks and all/unmastered/mastered filters")
    }

    static func scanChecks() throws {
        let colors = [(0.91,0.70,0.10),(0.84,0.14,0.15),(0.10,0.65,0.28),
                      (0.92,0.92,0.94),(0.98,0.43,0.08),(0.13,0.37,0.88)].map {
            ScanRGB(red:$0.0,green:$0.1,blue:$0.2)
        }
        let expected = TrainingCube.solved.applying(try TrainingNotation.parse("R U F2 D L'"))
        var scan = TrainingScanState()
        for (offset, face) in TrainingScanFace.order.enumerated() {
            try check(scan.next == face && scan.faces.count == offset, "进度按前右后左上下逐面推进")
            let samples = expected.face(face.rawValue).enumerated().map { k,c in
                let p = colors[c]
                let shade = k == 4 ? 1.0 : 0.84
                return ScanRGB(red:p.red*shade,green:p.green*shade,blue:p.blue*shade)
            }
            try scan.capture(samples,for:face)
        }
        let result = try scan.validated()
        try check(scan.next == nil && result.0 == expected &&
                  result.1 == TrainingFacelets.encode(expected), "六个缩略图精确合成同一 54 格状态")
        let previous = scan.faces[.right]
        do {
            try scan.capture(scan.faces[.front]!,for:.right)
            throw Failure(context:"重复扫描同一中心色应拒绝")
        } catch { if error is Failure { throw error } }
        try check(previous == scan.faces[.right], "失败重扫保留原缩略图")
        let original = expected.face(2)[0]
        scan.setColor(TrainingScanFace(rawValue:(original+1)%6)!,at:0,on:.front)
        do {
            _ = try scan.validated()
            throw Failure(context:"改错一格不得输出合法结果")
        } catch { if error is Failure { throw error } }
        scan.setColor(TrainingScanFace(rawValue:original)!,at:0,on:.front)
        let corrected = try scan.validated()
        try check(corrected.0 == expected, "改回单格后恢复合法状态")
        print("PASS: scan order, per-face thumbnails, duplicate rejection, correction and 54-facelet validation")
    }

    static func stateTreeChecks(_ sessions: [TrainingSession]) throws {
        let graph = TrainingStateTree(cases:sessions,practice:
            TrainingPracticeRoute.build(from:sessions,links:TrainingStateLink.build(from:sessions)))
        let edges = graph.outgoing.values.flatMap { $0 }
        try check(graph.cases.count == 119 && graph.finish.count == 119, "三阶段每个案例均能作为起点并含真实默认复原")
        try check(Set(edges.map(\.id)).count == edges.count, "同一方向只保留最短的一条分支")
        for (source, routes) in graph.outgoing {
            for route in routes {
                try check(route.source?.entry.id == source && route.target.entry.id != source &&
                          route.playback.boards.last == route.target.boards[0],
                          "树分支的转法必须精确落在目标状态")
            }
        }
        try check(graph.outgoing["OLL-21",default:[]].contains { $0.target.entry.id == "OLL-27" },
                  "小鱼转换可在树中找到")
        try check(graph.outgoing["PLL-Ua",default:[]].contains { $0.target.entry.id == "PLL-Ub" } &&
                  graph.outgoing["PLL-Ub",default:[]].contains { $0.target.entry.id == "PLL-Ua" },
                  "双向关系保留，由界面按路径停止循环")
        for current in sessions {
            let map = TrainingStateMapLayout(graph:graph,current:current)
            try check(map.nodes[0].session.entry.id == current.entry.id && map.nodes[0].parent == nil,
                      "选中案例必须成为根")
            try check(map.levels <= 3 && map.columns >= 1, "布局稳定为有限层级")
            for node in map.nodes.dropFirst() {
                let parent = map.nodes[node.parent!]
                try check(node.depth == parent.depth+1 && node.route?.source?.entry.id == parent.session.entry.id &&
                          node.route?.playback.boards.last == node.session.boards[0],
                          "每条向下连线对应同一个准确播放目标")
                if node.isLoop {
                    try check(!map.nodes.contains(where:{ $0.parent == node.id }), "返回节点不继续展开")
                }
            }
            for level in 0..<map.levels {
                let row = map.nodes.filter { $0.depth == level }.map(\.column).sorted()
                try check(zip(row,row.dropFirst()).allSatisfy { $1-$0 >= 1 }, "同层节点贴图不重叠")
            }
        }
        let cross = edges.filter { $0.source?.entry.stage != $0.target.entry.stage }.count
        print("PASS: state tree with \(edges.count) exact directed edges (\(cross) cross-stage) and 119 verified endings")
    }

    static func memoryChecks(_ all: [TrainingSession]) throws {
        let courses = all + TrainingStateLink.build(from:all).compactMap {
            $0.playbackSession(for:$0.source.boards[0])
        }
        for course in courses {
            guard let guide = TrainingMemory.guide(for:course.moves) else { continue }
            try check(guide.chunks.flatMap(\.moves) == course.moves, "记忆分段不能增减或调换动作")
        }
        let wrapped = try TrainingNotation.parse("F (R U R' U') F'")
        let repeated = try TrainingNotation.parse("(R U R' U')2")
        try check(TrainingMemory.guide(for:wrapped)?.chunks.map(\.name) == ["开头","右手四步","收尾"],
                  "前面翻开，四步，关回")
        try check(TrainingMemory.guide(for:repeated)?.chunks.count == 2, "同手法重复两遍")
        let unrelated = try TrainingNotation.parse("M E S")
        try check(TrainingMemory.guide(for:unrelated) == nil, "无依据时不编口诀")
        let mainCounts = Dictionary(grouping:all.filter { TrainingMemory.guide(for:$0.moves) != nil },
                                    by:{ $0.entry.stage.rawValue }).mapValues(\.count)
        try check(mainCounts.keys.count == 3, "覆盖 F2L、OLL、PLL")
        print("PASS: memory guides, default coverage",mainCounts.sorted{$0.key < $1.key})
    }

    static func f2lMaskChecks(_ sessions: [TrainingSession]) throws {
        let r = TrainingMove(symbol:"R", turns:1)
        let raw = TrainingCube.solved.applying(r.inverse)
        let entry = try require(sessions.first { $0.entry.stage == .f2l }?.entry, "F2L 遮罩样例")
        // 先编码/解码模拟从 iPhone 导入的完整颜色状态，固定 R 为唯一还原动作。
        let imported = try TrainingFacelets.decode(TrainingFacelets.encode(raw))
        let exercise = try TrainingSession(entry:entry, formula:"R", initial:imported)
        let initial = exercise.boards[0]
        let after = exercise.boards[1]
        try check(initial.stickers.filter(\.isMutedForTraining).count == 21,
                  "只遮 21 张属于黄层块的贴纸")
        try check(initial.stickers.contains { $0.cell.y == 1 && $0.color == 3 && $0.displayColor == 3 },
                  "已经来到顶层的白底配对块必须可见")
        try check(initial.stickers.contains { $0.cell.y != 1 && $0.color == 0 && $0.displayColor == -1 },
                  "离开顶层的黄层块仍按身份遮罩")
        let pairs = Array(zip(initial.stickers, after.stickers))
        let lifted = pairs.filter { $0.0.cell.y != 1 && $0.1.cell.y == 1 }
        let lowered = pairs.filter { $0.0.cell.y == 1 && $0.1.cell.y != 1 }
        try check(!lifted.isEmpty && !lowered.isEmpty &&
                  (lifted + lowered).allSatisfy { $0.0.displayColor == $0.1.displayColor },
                  "跨层和倒播不能重新涂色")
        try check(after.applying(r.inverse).stickers == initial.stickers, "倒播同时还原贴纸与遮罩")
        try check(after.isSolved && TrainingFacelets.encode(after) == TrainingFacelets.encode(.solved),
                  "遮罩不改变逻辑复原和 54 字符导出")
        for session in sessions {
            let start = session.boards[0]
            let expected = start.stickers.map { sticker -> Bool in
                switch session.entry.stage {
                case .f2l: return start.lastLayerCubies.contains(sticker.cell)
                case .oll: return sticker.cell.y == 1 && sticker.color != 0
                case .pll: return false
                }
            }
            if session.entry.stage == .oll {
                try check(expected.filter { $0 }.count == 12,
                          "OLL 顶层 21 张贴纸保留 9 张黄片，其余 12 张灰色")
                try check(start.displayFace(0) == start.face(0).map { $0 == 0 ? 0 : -1 },
                          "OLL 顶面缩略图只显示黄色和灰色")
                let imported = try TrainingFacelets.decode(TrainingFacelets.encode(start))
                try check(session.replacingInitial(imported).boards[0].stickers.map(\.displayColor) ==
                          imported.applyingInitialTrainingMask(for:.oll).stickers.map(\.displayColor),
                          "自定义起点的列表预览和播放使用同一套遮罩")
            }
            for board in session.boards {
                try check(board.stickers.map(\.isMutedForTraining) == expected,
                          "起点及跳步快照必须遮罩同一组贴纸：" + session.entry.id)
                try check(board.stickers.allSatisfy { !$0.isMutedForTraining || $0.displayColor == -1 },
                          "2D 与 3D 读取同一贴纸显示色")
            }
        }
        print("PASS: movable F2L and OLL masks, PLL colors, undo and export unaffected")
    }

    static func faceletChecks(_ sessions: [TrainingSession], f2l: TrainingSession) throws {
        let solvedText = "UUUUUUUUURRRRRRRRRFFFFFFFFFDDDDDDDDDLLLLLLLLLBBBBBBBBB"
        try check(TrainingFacelets.encode(.solved) == solvedText, "Kociemba 复原态顺序")
        let r = TrainingMove(symbol:"R", turns:1)
        let afterR = TrainingCube.solved.applying(r)
        try check(TrainingFacelets.encode(afterR) ==
            "UUFUUFUUFRRRRRRRRRFFDFFDFFDDDBDDBDDBLLLLLLLLLUBBUBBUBB", "独立核对 R 的六面顺序")
        for s in sessions {
            for board in s.boards {
                let code = TrainingFacelets.encode(board)
                let imported = try TrainingFacelets.decode(TrainingFacelets.lines(code.lowercased()))
                try check(TrainingFacelets.encode(imported) == code, "面片往返 " + s.entry.id)
                try check(!code.contains("X") && Set(code) == Set("URFDLB"), "灰色不能进入状态")
            }
        }
        let rotated = afterR.applying(TrainingMove(symbol:"x",turns:1))
        let normalized = TrainingFacelets.encode(rotated)
        let back = try TrainingFacelets.decode(normalized)
        try check(TrainingFacelets.encode(back) == normalized, "整颗换握后按中心重新归一")
        let override = try TrainingFacelets.decode(TrainingFacelets.encode(afterR))
        let custom = f2l.replacingInitial(override)
        try check(custom.entry.id == f2l.entry.id && custom.boards[0] == afterR,
                  "只替换当前 F2L 案例，原始记录不变")
        try check(custom.boards[0] != f2l.boards[0] && !custom.reachesGoal, "错配公式不阻止导入，也不能报告达标")
        let corrected = try TrainingSession(entry:f2l.entry,formula:"R'",initial:override)
        try check(corrected.reachesGoal && corrected.boards.last == .solved, "新公式按导入起始态验证")

        func requireError(_ text:String, _ expected:TrainingFacelets.Invalid) throws {
            do {
                _ = try TrainingFacelets.decode(text)
                throw Failure(context:"应拒绝非法面片： " + text)
            } catch let e as TrainingFacelets.Invalid { try check(e == expected, "面片拒绝原因： \(e)") }
        }
        try requireError("U",.length)
        try requireError("X"+String(solvedText.dropFirst()),.character)
        try requireError("R"+String(solvedText.dropFirst()),.count)
        var center = Array(solvedText)
        center.swapAt(4,13)
        try requireError(String(center),.centers)
        var twist = Array(solvedText)
        twist.swapAt(8,9); twist.swapAt(9,20)
        try requireError(String(twist),.corners)
        var flip = Array(solvedText)
        flip.swapAt(7,19)
        try requireError(String(flip),.edges)
        var parity = Array(solvedText)
        parity.swapAt(19,10)
        try requireError(String(parity),.parity)
        var impossible = Array(solvedText)
        impossible.swapAt(19,48)
        try requireError(String(impossible),.pieces)
    }

    static func require<T>(_ value: T?, _ label: String) throws -> T {
        guard let value else { throw Failure(context:label) }
        return value
    }

    @MainActor
    final class DelayedRenderer: TrainingPlaybackRenderer {
        var frames: [TrainingCube] = []
        var actions: [TrainingMove] = []
        var durations: [TimeInterval] = []
        var completions: [@MainActor () -> Void] = []
        func draw(_ board: TrainingCube) { frames.append(board) }
        func animate(_ move: TrainingMove, duration: TimeInterval, completion: @escaping @MainActor () -> Void) {
            actions.append(move)
            durations.append(duration)
            completions.append(completion)
        }
    }

    @MainActor
    static func playbackChecks(_ session: TrainingSession, replacement:TrainingSession) throws {
        let r = DelayedRenderer()
        let p = TrainingPlayback(session:session)
        p.attach(r)
        p.toggle()
        try check(p.cursor == 0 && p.isMoving && p.isPlaying, "动画未完成时不推进")
        p.jump(to:0)
        p.toggle()
        try check(r.actions.count == 2, "重置后可立即启动新动画")
        r.completions[0]()
        try check(p.cursor == 0 && p.isMoving && p.isPlaying && r.actions.count == 2, "旧完成事件不能推进或触发下一步")
        p.setDuration(0.66)
        r.completions[1]()
        try check(p.cursor == 1 && p.isPlaying && r.durations.last == 0.66 && r.frames.last == session.boards[1],
                  "有效完成事件提交快照并用新速度连续播放")
        r.completions[1]()
        try check(p.cursor == 1 && r.actions.count == 3, "重复完成事件不能推进")
        p.pause()
        r.completions[2]()
        try check(p.cursor == 1 && !p.isPlaying && !p.isMoving && r.frames.last == session.boards[1], "暂停保留最后完整步")
        p.step(-1)
        try check(r.actions.last == session.moves[0].inverse, "上一步用反向转法")
        r.completions[3]()
        try check(p.cursor == 0 && !p.isMoving && r.frames.last == session.boards[0], "单步后停止")
        p.step(1)
        p.replace(with:replacement)
        r.completions[4]()
        try check(p.cursor == 0 && p.session.entry.id == replacement.entry.id && r.frames.last == replacement.boards[0],
                  "替换公式不会接收旧回调")
        p.jump(to:replacement.moves.count-1)
        p.toggle()
        r.completions[5]()
        try check(p.cursor == replacement.moves.count && !p.isPlaying && !p.isMoving, "播放到末尾停止")
        p.toggle()
        try check(p.cursor == 0 && p.isPlaying && r.actions.last == replacement.moves[0], "完成后可从头重播")
    }
}
