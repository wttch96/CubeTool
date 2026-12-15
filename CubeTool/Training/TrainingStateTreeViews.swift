import SwiftUI

@MainActor
struct TrainingStateTreePage: View {
    @AppStorage("training-seconds-per-step") private var speed = 0.38
    @State private var stage: TrainingStage = .f2l
    @State private var current: TrainingSession?
    @State private var activeRoute: TrainingPracticeRoute?
    @State private var picker = false
    @State private var query = ""
    private static let graph: Result<TrainingStateTree, Error> = Result {
        guard let url = Bundle.main.resourceURL else { throw CocoaError(.fileNoSuchFile) }
        let cases = try TrainingLibrary.load(directory:url).map { try TrainingSession(entry:$0) }
        let routes = TrainingPracticeRoute.build(from:cases,links:TrainingStateLink.build(from:cases))
        return TrainingStateTree(cases:cases,practice:routes)
    }

    var body: some View {
        NavigationStack {
            switch Self.graph {
            case .failure(let error):
                ContentUnavailableView("无法打开状态树",systemImage:"exclamationmark.triangle",
                                       description:Text(error.localizedDescription))
            case .success(let graph):
                VStack(alignment:.leading,spacing:0) {
                    VStack(alignment:.leading,spacing:10) {
                        Picker("阶段",selection:Binding(get:{ stage },set:{ value in
                            if stage != value { stage = value; current = nil }
                        })) {
                            ForEach(TrainingStage.allCases) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        Button {
                            query = ""
                            picker = true
                        } label: {
                            HStack {
                                Label("选择当前状态",systemImage:"square.stack.3d.up")
                                Spacer()
                                Image(systemName:"chevron.down").font(.caption)
                            }
                        }.buttonStyle(.bordered)
                        Text("点贴图设为当前状态。横向拖动看其他分支；点 ▶ 播放该段转法。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal)
                    .padding(.vertical,10)
                    if let start = current ?? graph.cases.first(where:{ $0.entry.stage == stage }) {
                        if graph.outgoing[start.entry.id,default:[]].isEmpty && graph.finish[start.entry.id] == nil {
                            Text("已到达这条路线的终点。").font(.caption)
                                .foregroundStyle(.secondary).padding(.horizontal)
                        }
                        GeometryReader { bounds in
                            ScrollViewReader { proxy in
                                ScrollView([.horizontal,.vertical]) {
                                    TrainingStateMapCanvas(
                                        layout:TrainingStateMapLayout(graph:graph,current:start),
                                        minWidth:bounds.size.width,
                                        select:reroot, play:{ activeRoute = $0 })
                                }
                                .background(.secondary.opacity(0.05))
                                .task(id:start.entry.id) {
                                    await Task.yield()
                                    proxy.scrollTo(0,anchor:.top)
                                }
                            }
                        }
                    }
                }
                .navigationTitle("状态树")
                .sheet(isPresented:$picker) {
                    NavigationStack {
                        List(graph.cases.filter { s in
                            s.entry.stage == stage && (query.isEmpty ||
                                s.entry.displayTitle.localizedCaseInsensitiveContains(query))
                        },id:\.entry.id) { s in
                            Button(s.entry.displayTitle) { reroot(s); picker = false }
                        }
                        .searchable(text:$query,prompt:"搜索案例")
                        .navigationTitle("选择当前状态")
                        .toolbar {
                            ToolbarItem(placement:.cancellationAction) { Button("关闭") { picker = false } }
                        }
                    }
                }
                .sheet(item:$activeRoute) { route in TrainingPracticePlayer(route:route,seconds:speed) }
            }
        }
    }

    private func reroot(_ session: TrainingSession) {
        stage = session.entry.stage
        current = session
    }
}

/// 瓦片显示真实转入态，连线只画在卡片背后，点击贴图不触发播放。
@MainActor
struct TrainingStateMapCanvas: View {
    let layout: TrainingStateMapLayout
    let minWidth: CGFloat
    let select: (TrainingSession) -> Void
    let play: (TrainingPracticeRoute) -> Void
    private let cardWidth: CGFloat = 128
    private let cardHeight: CGFloat = 148
    private let pitchX: CGFloat = 146
    private let pitchY: CGFloat = 198
    private var rawWidth: CGFloat { CGFloat(layout.columns-1)*pitchX + cardWidth + 30 }
    private var width: CGFloat { max(rawWidth,minWidth) }
    private var height: CGFloat { CGFloat(layout.levels-1)*pitchY + cardHeight + 36 }

    private func center(_ node: TrainingStateMapLayout.Node) -> CGPoint {
        CGPoint(x:(width-rawWidth)/2+15+cardWidth/2 + CGFloat(node.column)*pitchX,
                y:18+cardHeight/2+CGFloat(node.depth)*pitchY)
    }

    var body: some View {
        ZStack(alignment:.topLeading) {
            Canvas { context, _ in
                for node in layout.nodes {
                    guard let id = node.parent else { continue }
                    let parent = layout.nodes[id]
                    let a = center(parent), b = center(node)
                    let start = CGPoint(x:a.x,y:a.y+cardHeight/2)
                    let end = CGPoint(x:b.x,y:b.y-cardHeight/2-2)
                    let gap = end.y-start.y
                    // 两侧控制点沿竖直方向：从父卡底边向下离开，从子卡上边进入。
                    var line = Path()
                    line.move(to:start)
                    line.addCurve(to:end,control1:CGPoint(x:start.x,y:start.y+gap*0.64),
                                  control2:CGPoint(x:end.x,y:end.y-gap*0.64))
                    let ink: Color = parent.session.entry.stage != node.session.entry.stage
                        ? .indigo : .accentColor.opacity(0.68)
                    context.stroke(line,with:.color(ink),style:StrokeStyle(lineWidth:2.0,
                                                                          dash:node.isLoop ? [4,4] : []))
                    var arrow = Path()
                    arrow.addLines([CGPoint(x:end.x-4,y:end.y-7),end,CGPoint(x:end.x+4,y:end.y-7)])
                    context.stroke(arrow,with:.color(ink),style:StrokeStyle(lineWidth:2,lineCap:.round,lineJoin:.round))
                }
            }.allowsHitTesting(false).accessibilityHidden(true)
            ForEach(layout.nodes) { node in
                tile(node)
                    .id(node.id)
                    .position(center(node))
            }
        }
        .frame(width:width,height:height)
    }

    private func tile(_ node: TrainingStateMapLayout.Node) -> some View {
        let root = node.parent == nil
        let stage = node.session.entry.stage
        return VStack(spacing:2) {
            Button {
                if !root { select(node.session) }
            } label: {
                VStack(spacing:2) {
                    TrainingDiagram(board:node.session.boards[0],angled:stage == .f2l,
                                    showsPLLArrows:stage == .pll)
                        .frame(width:57,height:57)
                    Text(node.session.entry.displayTitle)
                        .font(.caption.weight(.semibold))
                        .multilineTextAlignment(.center).lineLimit(2)
                    if root {
                        Text("当前状态").font(.caption2.bold()).foregroundStyle(Color.accentColor)
                    } else if node.isLoop {
                        Text("返回已有状态").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth:.infinity,minHeight:91)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(root ? "当前状态" : "设为当前状态")
            if let route = node.route {
                Button { play(route) } label: {
                    HStack(spacing:4) {
                        Image(systemName:"play.circle.fill").font(.body)
                        Text(route.steps).font(.caption2.monospaced())
                            .multilineTextAlignment(.leading).lineLimit(2)
                    }
                    .frame(maxWidth:.infinity,minHeight:37,alignment:.leading)
                    .padding(.horizontal,6)
                    .background(Color.accentColor.opacity(0.09),in:RoundedRectangle(cornerRadius:8))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .accessibilityLabel("播放 \(route.steps)")
            }
        }
        .padding(5)
        .frame(width:cardWidth,height:cardHeight,alignment:.top)
        .background(.background,in:RoundedRectangle(cornerRadius:14))
        .overlay { RoundedRectangle(cornerRadius:14)
            .strokeBorder(root ? Color.accentColor : Color.secondary.opacity(0.18),lineWidth:root ? 2 : 1) }
    }
}
