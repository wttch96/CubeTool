#if os(iOS)
import AVFoundation
import SceneKit
import SwiftUI
import UIKit

@MainActor
struct TrainingScanTabs: View {
    enum Tab: Hashable { case formulas, camera, tree }
    @State private var tab: Tab = .formulas
    var body: some View {
        TabView(selection:$tab) {
            TrainingHome().tabItem { Label("公式",systemImage:"book.closed") }.tag(Tab.formulas)
            TrainingScanPage(isSelected:tab == .camera)
                .tabItem { Image(systemName:"camera.fill").accessibilityLabel("扫描魔方") }.tag(Tab.camera)
            TrainingStateTreePage()
                .tabItem { Label("状态树",systemImage:"point.3.connected.trianglepath.dotted") }.tag(Tab.tree)
        }
    }
}

struct TrainingScanResult: Identifiable {
    let id = UUID()
    let board: TrainingCube
    let code: String
    let centers: [ScanRGB]
}

@MainActor
struct TrainingScanPage: View {
    let isSelected: Bool
    @Environment(\.scenePhase) private var scenePhase
    @State private var camera = TrainingScanCamera()
    @State private var draft = TrainingScanState()
    @State private var face: TrainingScanFace? = .front
    @State private var token: UUID?
    @State private var problem: String?
    @State private var cameraPermission: String?
    @State private var live = false
    @State private var editing: TrainingScanFace = .front
    @State private var correction: ScanCorrection?
    @State private var result: TrainingScanResult?
    @State private var showReset = false
    private struct ScanCorrection: Identifiable { let cell: Int; var id: Int { cell } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    previews
                    if let face { capturePanel(face) }
                    else { completed }
                }
                .padding()
                .frame(maxWidth:510)
                .frame(maxWidth:.infinity)
            }
            .navigationTitle("扫描魔方")
            .toolbar {
                ToolbarItem(placement:.topBarTrailing) {
                    if !draft.faces.isEmpty { Button("重来") { showReset = true } }
                }
            }
        }
        .task(id:isSelected) {
            if isSelected { await ensureCamera() }
            else { stopCamera() }
        }
        .onChange(of:scenePhase) { _, value in
            if value == .active && isSelected { Task { await ensureCamera() } }
            else if value != .active { stopCamera() }
        }
        .onDisappear { stopCamera() }
        .confirmationDialog("清空本次扫描并重来？",isPresented:$showReset,titleVisibility:.visible) {
            Button("重新扫描",role:.destructive) {
                draft = TrainingScanState()
                face = .front
                refreshResult()
                Task { await ensureCamera() }
            }
        }
        .sheet(item:$correction) { item in
            NavigationStack {
                List(TrainingScanFace.order) { color in
                    Button {
                        draft.setColor(color,at:item.cell,on:editing)
                        correction = nil
                        refreshResult()
                    } label: {
                        HStack {
                            RoundedRectangle(cornerRadius:4).fill(swatch(draft.faces[color]?[4])).frame(width:28,height:28)
                            Text("\(color.title)面的中心色")
                        }
                    }
                    .buttonStyle(.plain)
                }
                .navigationTitle("修正第 \(item.cell+1) 格")
                .toolbar { ToolbarItem(placement:.cancellationAction) { Button("取消") { correction = nil } } }
            }
            .presentationDetents([.medium,.large])
        }
    }

    private var previews: some View {
        VStack(alignment:.leading, spacing:9) {
            Text("六面进度 · \(draft.faces.count) / 6").font(.headline)
            HStack(spacing:6) {
                ForEach(TrainingScanFace.order) { f in
                    Button {
                        if face == nil { editing = f }
                        else {
                            // 重扫前先保留整面数据；新取样通过后才覆盖。
                            face = f
                            problem = nil
                            restartCapture()
                        }
                    } label: {
                        VStack(spacing:4) {
                            grid(f, side:32)
                            Text(f.title).font(.caption2)
                        }
                        .frame(maxWidth:.infinity)
                        .padding(.vertical,7)
                        .background(.quaternary,in: RoundedRectangle(cornerRadius:8))
                        .overlay {
                            if (face ?? editing) == f {
                                RoundedRectangle(cornerRadius:8).strokeBorder(Color.accentColor,lineWidth:2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(draft.faces[f] == nil && f != face)
                    .accessibilityLabel("\(f.title)面，\(draft.faces[f] == nil ? "待扫" : "已扫")")
                }
            }
        }
    }

    private func capturePanel(_ f: TrainingScanFace) -> some View {
        VStack(alignment:.leading,spacing:12) {
            Text("镜头对准「\(f.title)」面").font(.title3.bold())
            Text(f.guidance).font(.subheadline)
            if let cameraPermission {
                ContentUnavailableView("相机不可用",systemImage:"camera.fill",description:Text(cameraPermission))
                Button("打开设置") {
                    if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.buttonStyle(.bordered)
            } else {
                GeometryReader { g in
                    TrainingScanPreview(session:camera.session)
                        .overlay {
                            let side = g.size.width*0.72
                            Path { path in
                                let unit = side/3
                                path.addRect(CGRect(x:0,y:0,width:side,height:side))
                                for i in 1...2 {
                                    let p = CGFloat(i)*unit
                                    path.move(to:CGPoint(x:p,y:0)); path.addLine(to:CGPoint(x:p,y:side))
                                    path.move(to:CGPoint(x:0,y:p)); path.addLine(to:CGPoint(x:side,y:p))
                                }
                            }.stroke(.white.opacity(0.82),lineWidth:1.4)
                                .frame(width:side,height:side)
                                .shadow(radius:2)
                                .accessibilityHidden(true)
                        }
                }
                .aspectRatio(1,contentMode:.fit)
                .background(.black)
                .clipShape(.rect(cornerRadius:16))
                Text(problem ?? "让整面贴合九宫格，保持稳定。识别后自动进入下一面。")
                    .font(.footnote).foregroundStyle(problem == nil ? Color.secondary : Color.orange)
                Button("手动取框内九格",systemImage:"viewfinder") { restartCapture(manual:true) }
                    .buttonStyle(.bordered)
                if draft.isComplete {
                    Button("查看上次扫描结果") { face = nil; stopCamera() }.buttonStyle(.bordered)
                }
            }
        }
    }

    private var completed: some View {
        VStack(alignment:.leading,spacing:14) {
            if let result {
                TrainingScanResultView(result:result, embedded:true)
            } else if let problem {
                Label(problem,systemImage:"exclamationmark.circle").foregroundStyle(.orange)
                Text("可重扫选中的面，也可点九宫格中的单格修改颜色。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Text("核对「\(editing.title)」面").font(.headline)
            let columns = Array(repeating:GridItem(.fixed(42),spacing:5),count:3)
            LazyVGrid(columns:columns,spacing:5) {
                ForEach(0..<9,id:\.self) { cell in
                    Button { correction = ScanCorrection(cell:cell) } label: {
                        RoundedRectangle(cornerRadius:5).fill(reviewColor(editing,cell)).frame(height:42)
                            .overlay { if cell == 4 { Image(systemName:"lock.fill").font(.caption).foregroundStyle(.black.opacity(0.7)) } }
                    }
                    .buttonStyle(.plain)
                    .disabled(cell == 4)
                    .accessibilityLabel("第 \(cell+1) 格")
                }
            }
            .frame(maxWidth:160)
            Button("重扫\(editing.title)面",systemImage:"camera") {
                face = editing
                problem = nil
                Task { await ensureCamera() }
            }
            .buttonStyle(.bordered)
        }
    }

    private func grid(_ f: TrainingScanFace, side: CGFloat) -> some View {
        let unit = side/3-1
        return VStack(spacing:1) {
            ForEach(0..<3,id:\.self) { row in
                HStack(spacing:1) {
                    ForEach(0..<3,id:\.self) { col in
                        let cell = row*3+col
                        RoundedRectangle(cornerRadius:1.5)
                            .fill(draft.isComplete ? reviewColor(f,cell) : swatch(draft.faces[f]?[cell]))
                            .frame(width:unit,height:unit)
                    }
                }
            }
        }.accessibilityHidden(true)
    }

    private func reviewColor(_ f: TrainingScanFace, _ cell: Int) -> Color {
        guard let index = draft.colorIndex(face:f,cell:cell), draft.centers.indices.contains(index) else {
            return swatch(draft.faces[f]?[cell])
        }
        return swatch(draft.centers[index])
    }

    private func swatch(_ color: ScanRGB?) -> Color {
        guard let color else { return .gray.opacity(0.20) }
        return Color(red:color.red,green:color.green,blue:color.blue)
    }

    private func ensureCamera() async {
        guard isSelected, scenePhase == .active, face != nil, !live else { return }
        let allowed: Bool
        switch AVCaptureDevice.authorizationStatus(for:.video) {
        case .authorized: allowed = true
        case .notDetermined: allowed = await AVCaptureDevice.requestAccess(for:.video)
        default: allowed = false
        }
        guard !Task.isCancelled, isSelected, scenePhase == .active, face != nil else { return }
        guard allowed else {
            cameraPermission = "请允许相机权限后再扫描。也可以继续在公式详情使用文字导入。"
            return
        }
        cameraPermission = nil
        live = true
        camera.start(onSample:receive) { cameraPermission = "这台设备没有可用的后置相机。" }
        restartCapture()
    }

    private func restartCapture(manual: Bool = false) {
        guard live, face != nil else { return }
        let next = UUID()
        token = next
        camera.arm(next,manual:manual)
    }

    private func stopCamera() {
        token = nil
        live = false
        camera.stop()
    }

    private func receive(_ capturedToken: UUID, _ colors: [ScanRGB]) {
        guard isSelected, live, token == capturedToken, let current = face else { return }
        do {
            try draft.capture(colors,for:current)
            problem = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            editing = current
            face = draft.next
            if face == nil {
                stopCamera()
                refreshResult()
            } else { restartCapture() }
        } catch {
            problem = error.localizedDescription
            restartCapture()
        }
    }

    private func refreshResult() {
        do {
            let (board,code) = try draft.validated()
            let output = TrainingScanResult(board:board,code:code,centers:draft.centers)
            result = output
            problem = nil
        } catch {
            result = nil
            if draft.isComplete { problem = error.localizedDescription }
        }
    }
}

@MainActor
struct TrainingScanResultView: View {
    let result: TrainingScanResult
    var embedded = false
    @State private var scene: TrainingScene?
    @State private var copied = false

    var body: some View {
        Group {
            if embedded { panel }
            else { ScrollView { panel.padding() } }
        }.onChange(of:result.id, initial:true) {
            let renderer = TrainingScene(scanColors:result.centers)
            renderer.draw(result.board)
            scene = renderer
            copied = false
        }
    }

    private var panel: some View {
        VStack(alignment:.leading,spacing:10) {
            Label("完整状态 · 已通过校验",systemImage:"checkmark.circle.fill").font(.headline)
            if let scene {
                SceneView(scene:scene.scene,pointOfView:scene.camera,
                          options:[.allowsCameraControl,.autoenablesDefaultLighting])
                    .frame(height:230)
                    .background(.quaternary,in:RoundedRectangle(cornerRadius:16))
                    .accessibilityLabel("扫描出的完整三维魔方")
            }
            Text(TrainingFacelets.lines(result.code)).font(.footnote.monospaced()).textSelection(.enabled)
            Button(copied ? "已复制" : "复制 54 格状态",systemImage:"doc.on.doc") {
                UIPasteboard.general.string = result.code
                copied = true
            }.buttonStyle(.bordered)
        }
        .frame(maxWidth:.infinity,alignment:.leading)
    }
}
#endif
