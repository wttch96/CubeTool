import Foundation

/// 只分析正在播放的真实动作。自定义公式、换握展开、路线的中间暂停，
/// 都必须使用同一套动作，不能把另一条公式的口诀贴到当前页面上。
enum TrainingMemory {
    struct Chunk {
        var moves: [TrainingMove]
        let name: String?
        var text: String { moves.map(\.label).joined(separator: " ") }
    }
    struct Guide {
        let headline: String
        let chunks: [Chunk]
    }

    private static let known: [(String, [TrainingMove])] = [
        ("小鱼（Sune）", "R U R' U R U2 R'"),
        ("反小鱼（Anti-Sune）", "R U2 R' U' R U' R'"),
        ("右手四步", "R U R' U'"),
        ("右手四步的逆序反转", "U R U' R'"),
        ("左手镜像四步", "L' U' L U"),
        ("前面四步", "R' F R F'"),
        ("前面四步的逆序反转", "F R' F' R"),
        ("右侧带半转", "R U2 R'"),
        ("左侧带半转", "L' U2 L"),
        ("前侧带半转", "F' U2 F"),
        ("中层半转夹上层", "M2 U M2"),
        ("中层半转夹上层逆转", "M2 U' M2"),
        ("三步手法", "R U' R'"),
        ("三步手法", "R U R'"),
        ("三步手法", "L' U L"),
        ("三步手法", "L' U' L"),
        ("三步手法", "F' U' F"),
        ("三步手法", "F' U F")
    ].compactMap { name, formula in
        (try? TrainingNotation.parse(formula)).map { (name, $0) }
    }

    static func guide(for moves: [TrainingMove]) -> Guide? {
        guard moves.count >= 3, moves.count <= 128 else { return nil }
        if let (name, _) = known.first(where: { $0.1 == moves }) {
            let clue = switch name {
            case "小鱼（Sune）": "先做 R U R'，中间单独转 U，最后做 R U2 R'。"
            case "反小鱼（Anti-Sune）": "先做 R U2 R'，中间单独转 U'，最后做 R U' R'。"
            default: "把这几步练成一个连续动作，不用逐字背。"
            }
            return Guide(headline: name + "：" + clue, chunks:[Chunk(moves:moves,name:name)])
        }

        // 优先整段重复，避免把可一口气重复的长手法拆成零碎的动作。
        for width in 2...max(2,min(12,moves.count/2)) where moves.count % width == 0 && width < moves.count {
            let rounds = moves.count / width
            let block = Array(moves.prefix(width))
            if Array(repeating:block,count:rounds).flatMap({$0}) == moves {
                return Guide(headline:"同一段做 \(rounds) 遍，方向不变。",
                             chunks:(0..<rounds).map { _ in Chunk(moves:block,name:"重复手法") })
            }
        }

        // 只认真正成对的第一步和末一步，不把同一面不同方向的动作误写成归位。
        if moves.count >= 5, let first = moves.first, moves.last == first.inverse,
           let body = guide(for:Array(moves.dropFirst().dropLast())) {
            return Guide(headline:"先转 \(first.label)，做中间手法，最后用 \(first.inverse.label) 收回来。",
                         chunks:[Chunk(moves:[first],name:"开头")] + body.chunks +
                                [Chunk(moves:[first.inverse],name:"收尾")])
        }

        var chunks: [Chunk] = []
        var loose: [TrainingMove] = []
        var i = 0
        while i < moves.count {
            if let (name, pattern) = known.first(where: { _, p in
                moves[i...].starts(with:p)
            }) {
                if !loose.isEmpty { chunks.append(Chunk(moves:loose,name:nil)); loose = [] }
                chunks.append(Chunk(moves:pattern,name:name)); i += pattern.count
            } else {
                loose.append(moves[i]); i += 1
            }
        }
        if !loose.isEmpty { chunks.append(Chunk(moves:loose,name:nil)) }
        guard let named = chunks.first(where: { $0.name != nil })?.name else {
            // 没识别出常用手法时只提供有依据的分段：前后半段在 FTM 步数上
            // 等量划分并不能帮助记忆，因此不强制给每例一个假口诀。
            return nil
        }
        return Guide(headline:"先记住「\(named)」这段，其余转法按前后接起来。",chunks:chunks)
    }
}
