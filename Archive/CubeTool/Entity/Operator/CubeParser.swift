enum CubeParser {
    static func validatedMoves(from formula: String) throws -> [CubeMove] {
        try TrainingNotation.parse(formula).flatMap { move -> [CubeMove] in
            let token = String(move.symbol) + (move.turns < 0 ? "'" : "")
            guard let legacy = CubeMove(rawValue: token) else {
                throw TrainingNotation.Invalid(position: 1, reason: "旧演示不支持「(token)」")
            }
            return move.turns == 2 ? [legacy, legacy] : [legacy]
        }
    }

    static func parseMoves(from formula: String) -> [CubeMove] {
        // 旧演示没有错误控件，出错时整条不执行；训练页直接展示解析错误。
        (try? validatedMoves(from: formula)) ?? []
    }
}
