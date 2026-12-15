import Foundation
import Observation

@MainActor
protocol TrainingPlaybackRenderer: AnyObject {
    func draw(_ board: TrainingCube)
    func animate(_ move: TrainingMove, duration: TimeInterval,
                 completion: @escaping @MainActor () -> Void)
}

/// 页面只发送用户动作。当前步只有在引擎回报「该步播完」后才能提交，
/// 不用计时器猜动画结束，也不让旧场景的回调推进新公式。
@MainActor
@Observable
final class TrainingPlayback {
    private(set) var session: TrainingSession
    private(set) var cursor = 0
    private(set) var isPlaying = false
    private(set) var isMoving = false

    @ObservationIgnored private weak var renderer: (any TrainingPlaybackRenderer)?
    @ObservationIgnored private var pending: UUID?
    @ObservationIgnored private var stopAt: Int?
    @ObservationIgnored private var duration: TimeInterval = 0.38

    var board: TrainingCube { session.boards[cursor] }
    var canGoBack: Bool { cursor > 0 && !isMoving }
    var canGoForward: Bool { cursor < session.moves.count && !isMoving }

    init(session: TrainingSession) { self.session = session }

    func attach(_ renderer: any TrainingPlaybackRenderer) {
        invalidate()
        self.renderer = renderer
        renderer.draw(board)
    }

    func setDuration(_ seconds: TimeInterval) {
        // 只影响尚未开始的动作，不改变用户正在看的这一帧。
        duration = min(1.0, max(0.15, seconds.isFinite ? seconds : 0.38))
    }

    func toggle() {
        if isPlaying || isMoving { pause(); return }
        if cursor == session.moves.count { jump(to:0) }
        guard renderer != nil, !session.moves.isEmpty else { return }
        isPlaying = true
        start(1)
    }

    /// 播到本轮的最后一步后自动停住。下一轮从当前完整状态接着播。
    func play(until index: Int) {
        guard renderer != nil, !isMoving, index > cursor,
              session.boards.indices.contains(index) else { return }
        stopAt = index
        isPlaying = true
        start(1)
    }

    func step(_ direction: Int) {
        guard !isMoving, direction == 1 || direction == -1 else { return }
        isPlaying = false
        start(direction)
    }

    func pause() {
        guard isMoving || isPlaying else { return }
        invalidate()
        renderer?.draw(board) // 暂停回到最后一个完整格点状态，而不是停在半转的位置。
    }

    func jump(to index: Int) {
        guard session.boards.indices.contains(index) else { return }
        invalidate()
        cursor = index
        renderer?.draw(board)
    }

    func replace(with newSession: TrainingSession) {
        invalidate()
        session = newSession
        cursor = 0
        renderer?.draw(board)
    }

    private func invalidate() {
        // 必须先失效再停止渲染。部分渲染器取消时也会回调 completion。
        pending = nil
        stopAt = nil
        isPlaying = false
        isMoving = false
    }

    private func start(_ direction: Int) {
        let destination = cursor + direction
        guard let renderer, session.boards.indices.contains(destination) else {
            isPlaying = false
            return
        }
        let token = UUID()
        pending = token
        isMoving = true
        let move = direction > 0 ? session.moves[cursor] : session.moves[destination].inverse
        renderer.animate(move, duration:duration) { [weak self] in
            guard let self, self.pending == token else { return }
            self.pending = nil
            self.cursor = destination
            self.isMoving = false
            self.renderer?.draw(self.board)
            if self.stopAt == destination {
                self.stopAt = nil
                self.isPlaying = false
            } else if self.isPlaying { self.start(1) }
        }
    }
}
