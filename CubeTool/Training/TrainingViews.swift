import SwiftUI
import SceneKit
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

struct TrainingHome: View {
    @State private var stage: TrainingStage = .f2l
    @State private var query = ""
    @AppStorage(TrainingMastery.storageKey) private var savedMastery = ""
    @AppStorage(TrainingMastery.filterKey) private var masteryFilter: TrainingMastery.Filter = .all
    private static let library: Result<[TrainingSession], Error> = Result {
        guard let root = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        return try TrainingLibrary.load(directory: root).map { try TrainingSession(entry: $0) }
    }

    private static let links = (try? library.get()).map { TrainingStateLink.build(from:$0) } ?? []

    private static let practice = (try? library.get()).map {
        TrainingPracticeRoute.build(from:$0, links:links)
    } ?? [:]

    var body: some View {
        NavigationStack {
            switch Self.library {
            case .success(let sessions):
                VStack(spacing: 0) {
                    Picker("公式分类", selection: $stage) {
                        ForEach(TrainingStage.allCases) { category in
                            Text("\(category.rawValue) \(sessions.filter { $0.entry.stage == category }.count)")
                                .tag(category)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding([.horizontal, .top])
                    let mastered = TrainingMastery.ids(from:savedMastery)
                    HStack {
                        Spacer()
                        Menu {
                            Picker("熟记筛选", selection:$masteryFilter) {
                                ForEach(TrainingMastery.Filter.allCases) { filter in
                                    Text(filter.title).tag(filter)
                                }
                            }
                        } label: {
                            Label(masteryFilter.title, systemImage:"line.3.horizontal.decrease.circle")
                        }
                        .accessibilityLabel("熟记筛选")
                        .accessibilityValue(masteryFilter.title)
                    }
                    .padding(.horizontal)
                    .padding(.vertical,6)
                    let visible = sessions.filter {
                        $0.entry.stage == stage && masteryFilter.includes(mastered.contains($0.entry.id)) &&
                            (query.isEmpty ||
                            "\($0.entry.displayTitle) \($0.entry.group) \($0.entry.formula)"
                                .localizedCaseInsensitiveContains(query))
                    }
                    if visible.isEmpty {
                        if masteryFilter != .all {
                            ContentUnavailableView {
                                Label("没有符合条件的公式", systemImage:"line.3.horizontal.decrease.circle")
                            } description: {
                                Text("可以切回全部公式。")
                            } actions: {
                                Button("显示全部公式") { masteryFilter = .all }.buttonStyle(.bordered)
                            }
                        } else {
                            ContentUnavailableView.search(text:query)
                        }
                    } else {
                        List {
                            if query.isEmpty && masteryFilter == .all && !Self.links.isEmpty {
                                NavigationLink {
                                    List {
                                        Section("重复同一公式") {
                                            ForEach(Self.links.filter(\.repeatsFormula)) { link in
                                                transitionRow(link)
                                            }
                                        }
                                        Section("转到新状态再还原") {
                                            ForEach(Self.links.filter { !$0.repeatsFormula }) { link in
                                                transitionRow(link)
                                            }
                                        }
                                    }
                                    .navigationTitle("状态转换")
                                } label: {
                                    Label("状态转换 · 常用还原路线", systemImage:"arrow.triangle.branch")
                                }
                            }
                            ForEach(groupNames(visible), id: \.self) { group in
                                Section(group) {
                                    ForEach(visible.filter { $0.entry.group == group }, id: \.entry.id) { session in
                                        NavigationLink(value:session.entry.id) {
                                            TrainingCaseRow(session:session, isMastered:mastered.contains(session.entry.id))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .navigationDestination(for:String.self) { id in
                    if let session = sessions.first(where:{ $0.entry.id == id }) {
                        TrainingDetail(standard:session, relations:Self.links,
                                       practice:Self.practice[id] ?? [])
                    }
                }
                .navigationTitle("魔方公式")
                .searchable(text: $query, prompt: "编号、分类或转法")
            case .failure(let error):
                ContentUnavailableView("无法读取公式库", systemImage: "exclamationmark.triangle",
                                       description: Text(error.localizedDescription))
            }
        }
    }

    private func transitionRow(_ link: TrainingStateLink) -> some View {
        NavigationLink {
            TrainingDetail(standard:link.source, relations:Self.links, practice:Self.practice[link.source.entry.id] ?? [], preferredLink:link)
        } label: {
            VStack(alignment:.leading, spacing:4) {
                Text("\(link.source.entry.title) → \(link.intermediate.entry.title) → 复原")
                    .font(.headline)
                Text(link.intermediate.entry.nickname ?? link.transitionFormula)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func groupNames(_ sessions: [TrainingSession]) -> [String] {
        sessions.reduce(into: []) { result, session in
            if !result.contains(session.entry.group) { result.append(session.entry.group) }
        }
    }
}

private func faceletKey(_ id: String) -> String { "training-start-facelets." + id }

private struct TrainingCaseRow: View {
    let session: TrainingSession
    let isMastered: Bool
    @AppStorage private var savedInitial: String

    init(session: TrainingSession, isMastered: Bool) {
        self.session = session
        self.isMastered = isMastered
        _savedInitial = AppStorage(wrappedValue:"",faceletKey(session.entry.id))
    }

    var body: some View {
        let custom = try? TrainingFacelets.decode(savedInitial)
        let preview = custom?.applyingInitialTrainingMask(for:session.entry.stage)
        let board = preview ?? session.boards[0]
        let isPLL = session.entry.stage == .pll
        HStack(spacing: 14) {
            TrainingDiagram(board:board, angled:session.entry.stage == .f2l, showsPLLArrows:isPLL)
                .frame(width:isPLL ? 68 : 47, height:isPLL ? 68 : 47)
            VStack(alignment:.leading,spacing:5) {
                HStack(spacing:6) {
                    Text(session.entry.displayTitle).font(.headline)
                    if isMastered {
                        Image(systemName:"checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("已熟记")
                    }
                }
                Text(custom != nil ? "自定义起始状态" : session.entry.formula)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
        .padding(.vertical,3)
    }
}

struct TrainingDiagram: View {
    let board: TrainingCube
    var angled = false
    var showsTrueColors = false
    var showsPLLArrows = false
    private func faceColors(_ face: Int) -> [Int] {
        showsTrueColors ? board.face(face) : board.displayFace(face)
    }
    var body: some View {
        Canvas { context, size in
            if angled {
                drawAngled(context, size)
                return
            }
            let cell = min(size.width,size.height) / (showsPLLArrows ? 4.5 : 5)
            let x = (size.width - 3 * cell) / 2
            let y = (size.height - 3 * cell) / 2
            func tile(_ color: Int, _ px: Double, _ py: Double, _ w: Double, _ h: Double) {
                let rect = CGRect(x: px+1, y: py+1, width: max(0,w-2), height: max(0,h-2))
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                             with: .color(TrainingPalette.color(color)))
            }
            let top = faceColors(0)
            for i in 0..<9 { tile(top[i], x + Double(i%3)*cell, y + Double(i/3)*cell, cell, cell) }
            let band = cell * 0.6
            for i in 0..<3 {
                let offset = Double(i) * cell
                tile(faceColors(2)[i], x+offset, y+3*cell, cell, band)
                tile(faceColors(5)[2-i], x+offset, y-band, cell, band)
                tile(faceColors(4)[i], x-band, y+offset, band, cell)
                tile(faceColors(1)[2-i], x+3*cell, y+offset, band, cell)
            }
            if showsPLLArrows {
                drawPLLArrows(context, cycles:board.pllCycles, x:x, y:y, cell:cell)
            }
        }
        .accessibilityHidden(true)
    }

    /// 两块互换画一条双箭头；循环则沿每条有向边标出下一格。
    /// 白边让箭头跨过格线和交叉处仍清楚。角、棱用两种深色区分。
    private func drawPLLArrows(_ context: GraphicsContext, cycles: [[Int]],
                               x: CGFloat, y: CGFloat, cell: CGFloat) {
        func point(_ slot: Int) -> CGPoint {
            CGPoint(x:x + (CGFloat(slot % 3) + 0.5) * cell,
                    y:y + (CGFloat(slot / 3) + 0.5) * cell)
        }
        var shafts: [(Path, Color)] = []
        var heads: [(Path, Color)] = []
        let width = max(1.15, cell * 0.093)
        for cycle in cycles {
            let isCorner = cycle[0].isMultiple(of: 2)
            let ink: Color = isCorner ? Color(red:0.10, green:0.23, blue:0.48) :
                Color(red:0.14, green:0.12, blue:0.13)
            for index in 0..<(cycle.count == 2 ? 1 : cycle.count) {
                let a = point(cycle[index]), b = point(cycle[(index+1) % cycle.count])
                let dx = b.x-a.x, dy = b.y-a.y, length = hypot(dx,dy)
                let ux = dx/length, uy = dy/length
                let pad = cell * 0.16
                let start = CGPoint(x:a.x+ux*pad, y:a.y+uy*pad)
                let end = CGPoint(x:b.x-ux*pad, y:b.y-uy*pad)
                let headLength = cell*0.28, headWidth = cell*0.19
                func arrowhead(at tip: CGPoint, direction: CGFloat) -> Path {
                    let base = CGPoint(x:tip.x-direction*ux*headLength, y:tip.y-direction*uy*headLength)
                    var path = Path()
                    path.addLines([tip, CGPoint(x:base.x-uy*headWidth, y:base.y+ux*headWidth),
                                        CGPoint(x:base.x+uy*headWidth, y:base.y-ux*headWidth)])
                    path.closeSubpath()
                    return path
                }
                var shaft = Path()
                let tail = cycle.count == 2 ? headLength * 0.7 : 0
                shaft.addLines([CGPoint(x:start.x+ux*tail,y:start.y+uy*tail),
                                CGPoint(x:end.x-ux*headLength*0.7,y:end.y-uy*headLength*0.7)])
                shafts.append((shaft, ink))
                heads.append((arrowhead(at:end, direction:1), ink))
                if cycle.count == 2 { heads.append((arrowhead(at:start, direction:-1), ink)) }
            }
        }
        // 先画所有线身再画箭头，交叉时不会让线盖住方向。
        for (shaft, ink) in shafts {
            context.stroke(shaft, with:.color(.white), style:StrokeStyle(lineWidth:width+1.4,lineCap:.round))
            context.stroke(shaft, with:.color(ink), style:StrokeStyle(lineWidth:width,lineCap:.round))
        }
        for (head, ink) in heads {
            context.stroke(head, with:.color(.white), style:StrokeStyle(lineWidth:1.2,lineJoin:.round))
            context.fill(head, with:.color(ink))
        }
    }

    /// F2L 要看前右两面的中、下层，俯视图只画顶层会漏掉配对的位置。
    private func drawAngled(_ context: GraphicsContext, _ size: CGSize) {
        let unit = min(size.width, size.height) / 6.8
        let center = CGPoint(x: size.width/2, y: size.height/2 - unit*0.25)
        func node(_ right: Double, _ up: Double, _ depth: Double) -> CGPoint {
            CGPoint(x:center.x+(right-depth)*unit, y:center.y+((right+depth)*0.47-up)*unit)
        }
        func face(_ id: Int, _ point: (Double,Double) -> CGPoint) {
            let colors = faceColors(id)
            for row in 0..<3 { for column in 0..<3 {
                let x = Double(column), y = Double(row), pad = 0.07
                let corners = [
                    point(x+pad,y+pad), point(x+1-pad,y+pad),
                    point(x+1-pad,y+1-pad), point(x+pad,y+1-pad)
                ]
                var tile = Path()
                tile.addLines(corners); tile.closeSubpath()
                context.fill(tile,with:.color(TrainingPalette.color(colors[row*3+column])))
            }}
        }
        face(0) { x,y in node(x-1.5,1.5,y-1.5) }
        face(2) { x,y in node(x-1.5,1.5-y,1.5) }
        face(1) { x,y in node(1.5,1.5-y,1.5-x) }
    }
}

@MainActor
private struct TrainingDetail: View {
    let standard: TrainingSession
    let relations: [TrainingStateLink]
    @AppStorage(TrainingMastery.storageKey) private var savedMastery = ""
    private var isMastered: Bool { TrainingMastery.ids(from:savedMastery).contains(standard.entry.id) }
    let practice: [TrainingPracticeRoute]
    let setup: TrainingPracticeRoute?
    @State private var activePractice: TrainingPracticeRoute?
    @State private var playback: TrainingPlayback
    @State private var scene: TrainingScene?
    @Environment(\.scenePhase) private var scenePhase
    private var session: TrainingSession { playback.session }
    private var cursor: Int { playback.cursor }
    @State private var editing = false
    @State private var showsTrueColors = false
    @State private var draft = ""
    @State private var validation: String?
    @AppStorage private var savedInitial: String
    @State private var exchange: FaceletSheet?
    @State private var importedText = ""
    @State private var stateError: String?
    @State private var copyStatus: String?
    private enum FaceletSheet: String, Identifiable {
        case importing, exportingInitial, exportingCurrent
        var id: String { rawValue }
    }
    @AppStorage("training-seconds-per-step") private var speed = 0.38

    init(standard: TrainingSession, relations: [TrainingStateLink], practice: [TrainingPracticeRoute],
         preferredLink: TrainingStateLink? = nil) {
        self.standard = standard
        self.relations = relations
        self.practice = practice
        self.setup = TrainingPracticeRoute.setup(for:standard)
        let initial = preferredLink?.playbackSession(for:standard.boards[0]) ?? standard
        _playback = State(initialValue: TrainingPlayback(session:initial))
        _savedInitial = AppStorage(wrappedValue:"",faceletKey(standard.entry.id))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button {
                    savedMastery = TrainingMastery.toggling(standard.entry.id, in:savedMastery)
                } label: {
                    Label(isMastered ? "已熟记 · 点击取消" : "我已熟记",
                          systemImage:isMastered ? "checkmark.circle.fill" : "checkmark.circle")
                }
                .buttonStyle(.bordered)
                if let scene {
                    SceneView(scene: scene.scene, pointOfView: scene.camera,
                              options: [.allowsCameraControl, .autoenablesDefaultLighting])
                        .frame(height: 300)
                        .accessibilityLabel("三维魔方，可拖动改变视角")
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 18))
                    if standard.entry.stage != .pll {
                        Button(showsTrueColors ? "恢复训练配色" : "查看真实颜色",
                               systemImage:showsTrueColors ? "circle.lefthalf.filled" : "paintpalette") {
                            // 先停止当前半转再重画；换色不会重置或推进当前步骤。
                            playback.pause()
                            showsTrueColors.toggle()
                            scene.showsTrueColors = showsTrueColors
                            scene.draw(playback.board)
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if session.boards[0] == standard.boards[0] && (!practice.isEmpty || setup != nil) {
                    practiceGuide
                }
                let outgoing = relations.filter { $0.source.entry.id == standard.entry.id }
                if !outgoing.isEmpty && session.boards[0] == standard.boards[0] {
                    Text("可以到哪里去").font(.headline)
                    ForEach(outgoing) { relation in
                        if let linked = relation.playbackSession(for:session.boards[0]) {
                            relationCard(relation, linked:linked)
                        }
                    }
                }
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cursor == 0 ? "起始状态" : "第 \(cursor) / \(session.moves.count) 步")
                            .font(.headline)
                        Text(cursor == session.moves.count
                             ? (playback.board.isSolved ? "六面均已复原" :
                                 session.reachesGoal ? standard.entry.stage.successCriterion :
                                 "公式播完，未达成该阶段目标")
                             : "下一步：\(session.moves[cursor].label)")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    TrainingDiagram(board:session.boards[cursor], angled:standard.entry.stage == .f2l,
                                    showsTrueColors:showsTrueColors,
                                    showsPLLArrows:standard.entry.stage == .pll && cursor == 0)
                        .frame(width: standard.entry.stage == .pll ? 84 : 56,
                               height: standard.entry.stage == .pll ? 84 : 56)
                }
                if session.moves == standard.moves {
                    Text(standard.entry.formula)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .accessibilityLabel("GAN 公式：" + standard.entry.formula)
                    let alternatives = (standard.entry.alternateFormulas ?? []).compactMap { formula in
                        (try? TrainingSession(entry:standard.entry, formula:formula,
                                              initial:session.boards[0])).map { (formula, $0) }
                    }
                    ForEach(alternatives, id:\.0) { formula, alternate in
                        Button { playback.replace(with:alternate) } label: {
                            Label("另解：" + formula, systemImage:"arrow.triangle.branch")
                                .font(.caption.monospaced())
                        }
                        .buttonStyle(.bordered)
                    }
                }
                if let guide = TrainingMemory.guide(for:session.moves) {
                    DisclosureGroup {
                        VStack(alignment:.leading,spacing:8) {
                            Text(guide.headline).font(.callout)
                            ForEach(guide.chunks.indices,id: \.self) { i in
                                let chunk = guide.chunks[i]
                                let prior = guide.chunks.prefix(i).reduce(0) { $0 + $1.moves.count }
                                let active = cursor >= prior && cursor < prior + chunk.moves.count
                                VStack(alignment:.leading,spacing:3) {
                                    Text(chunk.name ?? "连接动作").font(.caption).foregroundStyle(.secondary)
                                    Text(chunk.text).font(.callout.monospaced()).textSelection(.enabled)
                                }
                                .padding(.leading,8)
                                .background(alignment:.leading) {
                                    if active { Capsule().fill(Color.accentColor).frame(width:3) }
                                }
                            }
                        }
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .padding(.top,6)
                    } label: {
                        Label("记忆技巧",systemImage:"lightbulb").font(.headline)
                    }
                    .padding(12)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:12))
                }
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        HStack(spacing: 7) {
                            ForEach(session.moves.indices, id: \.self) { index in
                                Button { playback.jump(to:index+1) } label: {
                                    Text(session.moves[index].label)
                                        .font(.body.monospaced())
                                        .padding(.horizontal,8).padding(.vertical,7)
                                        .background(index+1 == cursor ? Color.accentColor : Color.secondary.opacity(0.14),
                                                    in: RoundedRectangle(cornerRadius: 7))
                                        .foregroundStyle(index+1 == cursor ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                                .id(index)
                                .accessibilityLabel("第 \(index+1) 步 \(session.moves[index].label)")
                            }
                        }
                    }
                    .onChange(of: cursor) { _, value in
                        withAnimation(.easeInOut(duration:0.18)) { proxy.scrollTo(max(0,value-1), anchor: .center) }
                    }
                }
                HStack(spacing: 0) {
                    control("重置", "arrow.counterclockwise") { playback.jump(to:0) }
                    control("上一步", "backward.end.fill") { playback.step(-1) }.disabled(!playback.canGoBack)
                    let canPause = playback.isPlaying || playback.isMoving
                    control(canPause ? "暂停" : "播放", canPause ? "pause.fill" : "play.fill") {
                        if canPause { playback.pause() }
                        else if let active = outgoing.first(where: {
                            $0.playbackSession(for:session.boards[0])?.moves == session.moves
                        }) {
                            if cursor == session.moves.count { playback.jump(to:0) }
                            playback.play(until:cursor < active.round.count ? active.round.count : session.moves.count)
                        } else { playback.toggle() }
                    }
                    control("下一步", "forward.end.fill") { playback.step(1) }.disabled(!playback.canGoForward)
                }
                .padding(.vertical,8)
                HStack {
                    Text("动画速度")
                    Slider(value: $speed, in: 0.15...1.0, step:0.01).accessibilityLabel("每步用时")
                    Text(speed.formatted(.number.precision(.fractionLength(2))) + " 秒")
                        .monospacedDigit().font(.caption)
                }
                if !savedInitial.isEmpty && !session.reachesGoal {
                    Label("已使用自定义起始状态，当前公式未达成该阶段。可粘贴适用公式。",systemImage:"info.circle")
                        .font(.footnote)
                }
                Menu("导入／导出状态",systemImage:"arrow.left.arrow.right") {
                    Button("导入并替换起始状态") { openExchange(.importing) }
                    Button("导出当前画面") { openExchange(.exportingCurrent) }
                    Button("导出起始状态") { openExchange(.exportingInitial) }
                    if !savedInitial.isEmpty {
                        Button("恢复内置起始状态") {
                            savedInitial = ""
                            playback.replace(with:standard)
                        }
                    }
                }
                .buttonStyle(.bordered)
                Button("粘贴其他公式",systemImage:"doc.on.clipboard") {
                    playback.pause()
                    draft = session.moves.map(\.label).joined(separator:" ")
                    validation = nil; editing = true
                }
                .buttonStyle(.bordered)
                if session.moves != standard.moves {
                    Button("恢复默认公式") {
                        playback.replace(with:standard.replacingInitial(session.boards[0]))
                    }
                }
            }
            .padding()
            .frame(maxWidth: 670)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(standard.entry.displayTitle)
        .onAppear {
            if scene == nil {
                if let loaded = try? TrainingFacelets.decode(savedInitial) {
                    if loaded != standard.boards[0] {
                        playback.replace(with:standard.replacingInitial(loaded))
                    }
                }
                let renderer = TrainingScene()
                renderer.showsTrueColors = showsTrueColors
                playback.attach(renderer)
                scene = renderer
            }
        }
        .onChange(of: speed, initial: true) { _, newSpeed in playback.setDuration(newSpeed) }
        .onChange(of: scenePhase) { _, phase in if phase != .active { playback.pause() } }
        .onDisappear { playback.pause() }
        .sheet(item:$activePractice) { route in
            TrainingPracticePlayer(route:route, seconds:speed)
        }
        .sheet(isPresented: $editing) { editor }
        .sheet(item:$exchange) { mode in faceletEditor(mode) }
    }

    private var practiceGuide: some View {
        VStack(alignment:.leading, spacing:10) {
            Label("练习指引 · 怎么到这一例", systemImage:"point.topleft.down.to.point.bottomright.curvepath")
                .font(.headline)
            ForEach(practice.prefix(3)) { route in practiceRow(route) }
            if let setup { practiceRow(setup) }
        }
        .padding(12)
        .frame(maxWidth:.infinity, alignment:.leading)
        .background(.quaternary, in:RoundedRectangle(cornerRadius:12))
    }

    private func practiceRow(_ route: TrainingPracticeRoute) -> some View {
        VStack(alignment:.leading, spacing:4) {
            Button {
                playback.pause()
                activePractice = route
            } label: {
                HStack(alignment:.center, spacing:8) {
                    if route.source != nil {
                        TrainingDiagram(board:route.playback.boards[0], angled:route.target.entry.stage == .f2l,
                                        showsPLLArrows:route.target.entry.stage == .pll)
                            .frame(width:44,height:44)
                    }
                    VStack(alignment:.leading, spacing:2) {
                        Text("从「\(route.sourceTitle)」出发").font(.subheadline.weight(.semibold))
                        Text("\(route.playback.moves.count) 步到 \(route.target.entry.title)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName:"play.circle")
                }
                .frame(minHeight:44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Text(route.steps).font(.caption.monospaced()).textSelection(.enabled)
        }
    }

    private func relationCard(_ relation: TrainingStateLink, linked: TrainingSession) -> some View {
        let selected = session.moves == linked.moves
        let cut = relation.round.count
        return VStack(alignment:.leading, spacing:8) {
            Text("\(standard.entry.title) → \(relation.intermediate.entry.title) → 六面复原")
                .font(.subheadline.bold())
            if relation.repeatsFormula {
                Text(relation.compactFormula).font(.caption.monospaced()).textSelection(.enabled)
            } else {
                Text("转换：\(relation.transitionFormula)").font(.caption.monospaced()).textSelection(.enabled)
                Text("还原：\(relation.finish.map(\.label).joined(separator:" "))")
                    .font(.caption.monospaced()).textSelection(.enabled)
            }
            if !relation.intermediateIsExact {
                Text("中间状态与库中该案例的持方角度不同；两轮之间不用换握。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if selected && cursor == cut {
                Text("当前状态：\(relation.intermediate.entry.displayTitle)").font(.callout.bold())
            } else if selected && cursor == linked.moves.count {
                Text("六面已复原").font(.callout.bold())
            }
            Button {
                if !selected { playback.replace(with:linked) }
                if playback.cursor == linked.moves.count { playback.jump(to:0) }
                playback.play(until:playback.cursor < cut ? cut : linked.moves.count)
            } label: {
                Text(!selected ? "播放转换" :
                    cursor == linked.moves.count ? "重新练习" :
                    cursor < cut ? "播放转换" : "继续还原")
            }
            .buttonStyle(.borderedProminent)
            .disabled(playback.isMoving)
        }
        .padding(12)
        .frame(maxWidth:.infinity, alignment:.leading)
        .background(.quaternary, in:RoundedRectangle(cornerRadius:12))
    }

    private var editor: some View {
        NavigationStack {
            Form {
                Section("目标：\(standard.entry.stage.successCriterion)") {
                    TextEditor(text: $draft)
                        .font(.body.monospaced())
                        .frame(minHeight:95)
                        .accessibilityLabel("公式")
                    Text("支持 Rw、S′、R2 和括号重复，例如 (R U R′ U′)2。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let validation { Text(validation).foregroundStyle(.red) }
                }
            }
            .navigationTitle("替换练习公式")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { editing = false } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("验证并使用") {
                        do {
                            let checked = try TrainingSession(entry:standard.entry,formula:draft,initial:session.boards[0])
                            playback.replace(with:checked)
                            editing = false
                        } catch { validation = error.localizedDescription }
                    }
                }
            }
        }
        .frame(minHeight:280)
    }

    private func openExchange(_ mode: FaceletSheet) {
        playback.pause()
        stateError = nil
        copyStatus = nil
        // 导入框预填当前起始态，便于修改单个面。导出当前画面时只取已播完的步。
        let board = mode == .exportingCurrent ? playback.board : session.boards[0]
        importedText = TrainingFacelets.lines(TrainingFacelets.encode(board))
        exchange = mode
    }

    private func faceletEditor(_ mode: FaceletSheet) -> some View {
        NavigationStack {
            Form {
                Section("上 U、右 R、前 F、下 D、左 L、后 B") {
                    if mode == .importing {
                        TextEditor(text:$importedText)
                            .font(.body.monospaced())
                            .frame(minHeight:150)
                            .accessibilityLabel("54 字符状态")
                    } else {
                        Text(importedText).font(.body.monospaced()).textSelection(.enabled)
                    }
                    Text("每面 9 字符，从左上逐行读取。训练灰色只影响显示，不写进状态。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let stateError { Text(stateError).foregroundStyle(.red) }
                    if let copyStatus { Text(copyStatus).foregroundStyle(.secondary) }
                }
            }
            .navigationTitle(mode == .importing ? "替换当前案例起始状态" : "导出魔方状态")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) {
                    Button(mode == .importing ? "取消" : "完成") { exchange = nil }
                }
                ToolbarItem(placement:.confirmationAction) {
                    if mode == .importing {
                        Button("导入") {
                            do {
                                let board = try TrainingFacelets.decode(importedText)
                                savedInitial = TrainingFacelets.encode(board)
                                playback.replace(with:session.replacingInitial(board))
                                exchange = nil
                            } catch { stateError = error.localizedDescription }
                        }
                    } else {
                        Button("复制") {
                            let code = importedText.filter { !$0.isWhitespace }
                            #if os(iOS)
                            UIPasteboard.general.string = code
                            #else
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(code,forType:.string)
                            #endif
                            copyStatus = "已复制 54 字符"
                        }
                    }
                }
            }
        }
        .frame(minHeight:300)
    }

    private func control(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing:5) { Image(systemName:icon); Text(title).font(.caption2) }
                .frame(maxWidth:.infinity, minHeight:44)
        }
        .buttonStyle(.borderless)
    }

}


/// 准备路线单独播放；关闭后仍留在原案例，既不覆盖导入状态，也不替换默认公式。
@MainActor
struct TrainingPracticePlayer: View {
    let route: TrainingPracticeRoute
    let seconds: Double
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback: TrainingPlayback
    @State private var scene: TrainingScene?

    init(route: TrainingPracticeRoute, seconds: Double) {
        self.route = route
        self.seconds = seconds
        _playback = State(initialValue:TrainingPlayback(session:route.playback))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading, spacing:12) {
                    Text("\(route.sourceTitle) → \(route.target.entry.displayTitle)").font(.headline)
                    if let scene {
                        SceneView(scene:scene.scene, pointOfView:scene.camera,
                                  options:[.allowsCameraControl, .autoenablesDefaultLighting])
                            .frame(height:260)
                            .accessibilityLabel("准备练习的三维魔方，可拖动视角")
                            .background(.quaternary, in:RoundedRectangle(cornerRadius:16))
                    }
                    Text(route.steps).font(.callout.monospaced()).textSelection(.enabled)
                    let end = route.playback.moves.count
                    if playback.cursor == end {
                        Label("已到达 \(route.target.entry.title)", systemImage:"checkmark.circle.fill")
                            .font(.headline)
                        Button("回到案例练习") { dismiss() }.buttonStyle(.borderedProminent)
                    } else {
                        Text("第 \(playback.cursor) / \(end) 步 · 下一步：\(route.playback.moves[playback.cursor].label)")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("上一步", systemImage:"backward.end.fill") { playback.step(-1) }
                            .disabled(!playback.canGoBack)
                        Button(playback.isPlaying ? "暂停" : playback.cursor == end ? "重播" : "播放",
                               systemImage:playback.isPlaying ? "pause.fill" : "play.fill") {
                            playback.toggle()
                        }
                        .disabled(playback.isMoving && !playback.isPlaying)
                        Button("下一步", systemImage:"forward.end.fill") { playback.step(1) }
                            .disabled(!playback.canGoForward)
                    }
                    .buttonStyle(.bordered)
                    .labelStyle(.iconOnly)
                }
                .padding()
                .frame(maxWidth:570)
                .frame(maxWidth:.infinity)
            }
            .navigationTitle("摆到这一例")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { dismiss() } }
            }
        }
        .frame(minWidth:300, minHeight:420)
        .onAppear {
            if scene == nil {
                let renderer = TrainingScene()
                // 摆练习态时需要对照手上的真实六色，不能按目标阶段把起点遮灰。
                renderer.showsTrueColors = true
                playback.setDuration(seconds)
                playback.attach(renderer)
                scene = renderer
            }
        }
        .onChange(of:scenePhase) { _, phase in if phase != .active { playback.pause() } }
        .onDisappear { playback.pause() }
    }
}
