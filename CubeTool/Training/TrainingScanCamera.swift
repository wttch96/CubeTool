#if os(iOS)
import AVFoundation
import SwiftUI
import UIKit
import Vision

final class TrainingScanCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label:"CubeTool.face-scan", qos:.userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var configured = false
    private var armed: UUID?
    private var pending: [ScanRGB] = []
    private var stable = 0
    private var readyAfter = 0.0
    private var lastAnalysis = 0.0
    private var manual = false
    private var callback: ((UUID, [ScanRGB]) -> Void)?

    func start(onSample: @escaping (UUID, [ScanRGB]) -> Void, onError: @escaping () -> Void) {
        queue.async {
            self.callback = onSample
            guard self.configured || self.configure() else {
                DispatchQueue.main.async { onError() }
                return
            }
            if !self.session.isRunning { self.session.startRunning() }
        }
    }

    func stop() {
        queue.async {
            self.armed = nil
            self.callback = nil
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func arm(_ token: UUID?, manual: Bool = false) {
        queue.async {
            self.armed = token
            self.manual = manual
            self.readyAfter = ProcessInfo.processInfo.systemUptime + (manual ? 0 : 0.60)
            self.pending = []
            self.stable = 0
        }
    }

    private func configure() -> Bool {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for:.video, position:.back),
              let input = try? AVCaptureDeviceInput(device:camera) else { return false }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .vga640x480
        guard session.canAddInput(input), session.canAddOutput(output) else { return false }
        session.addInput(input)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue:queue)
        session.addOutput(output)
        if let c = output.connection(with:.video), c.isVideoRotationAngleSupported(90) {
            c.videoRotationAngle = 90
        }
        configured = true
        return true
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        let now = ProcessInfo.processInfo.systemUptime
        guard let token = armed, now >= readyAfter, now-lastAnalysis >= 0.13,
              let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lastAnalysis = now
        let width = Double(CVPixelBufferGetWidth(buffer)), height = Double(CVPixelBufferGetHeight(buffer))
        let span = min(width,height)
        let quad: [CGPoint]
        if manual {
            // 取景为正方形 aspect-fill，手动按钮只取屏幕框内对应的真实像素。
            let radius = span*0.36
            quad = [CGPoint(x:width/2-radius,y:height/2-radius), CGPoint(x:width/2+radius,y:height/2-radius),
                    CGPoint(x:width/2-radius,y:height/2+radius), CGPoint(x:width/2+radius,y:height/2+radius)]
        } else {
            let request = VNDetectRectanglesRequest()
            request.minimumConfidence = 0.64
            request.minimumSize = 0.29
            request.minimumAspectRatio = 0.66
            request.maximumObservations = 12
            request.quadratureTolerance = 15
            do { try VNImageRequestHandler(cvPixelBuffer:buffer, orientation:.up).perform([request]) }
            catch { stable = 0; return }
            // 自动采集必须有实际近方形外框，且四角靠近取景框；不会从整帧随便取九个点。
            let candidates = (request.results ?? []).map { r in
                [r.topLeft,r.topRight,r.bottomLeft,r.bottomRight].map { CGPoint(x:$0.x*width,y:(1-$0.y)*height) }
            }
            func alignment(_ q: [CGPoint]) -> Double? {
                let expected = [(-1.0,-1.0),(1,-1),(-1,1),(1,1)]
                let delta = zip(q,expected).map { p,s in
                    hypot((p.x-width/2)/span-s.0*0.36, (p.y-height/2)/span-s.1*0.36)
                }
                guard delta.allSatisfy({ $0 < 0.112 }) else { return nil }
                return delta.reduce(0,+)
            }
            guard let best = candidates.compactMap({ q in alignment(q).map { (q,$0) } }).min(by:{ $0.1 < $1.1 }) else {
                stable = 0
                pending = []
                return
            }
            quad = best.0
        }
        guard let colors = Self.sample(buffer, in:quad) else { stable = 0; return }
        if !manual {
            // 连续四帧颜色接近才收下。转动、短时遮挡或曝光变化都要重新等待。
            let quiet = pending.count == 9 && zip(pending,colors).allSatisfy { $0.distance(to:$1) < 0.032 }
            stable = quiet ? stable+1 : 1
            pending = colors
            guard stable >= 4 else { return }
        }
        armed = nil
        if let callback { DispatchQueue.main.async { callback(token,colors) } }
    }

    private static func sample(_ buffer: CVPixelBuffer, in q: [CGPoint]) -> [ScanRGB]? {
        guard CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        return (0..<9).map { cell in
            let u = (Double(cell%3)+0.5)/3, v = (Double(cell/3)+0.5)/3
            let x = (q[0].x*(1-u)+q[1].x*u)*(1-v)+(q[2].x*(1-u)+q[3].x*u)*v
            let y = (q[0].y*(1-u)+q[1].y*u)*(1-v)+(q[2].y*(1-u)+q[3].y*u)*v
            var r:[UInt8] = [], g:[UInt8] = [], b:[UInt8] = []
            let radius = max(3,min(width,height)/56)
            for dy in -2...2 { for dx in -2...2 {
                let col = min(width-1,max(0,Int(x)+dx*radius/2))
                let row = min(height-1,max(0,Int(y)+dy*radius/2))
                let loc = row*stride+col*4
                b.append(bytes[loc]); g.append(bytes[loc+1]); r.append(bytes[loc+2])
            }}
            return ScanRGB(red:Double(r.sorted()[12])/255,
                           green:Double(g.sorted()[12])/255,
                           blue:Double(b.sorted()[12])/255)
        }
    }
}

struct TrainingScanPreview: UIViewRepresentable {
    let session: AVCaptureSession

    final class CameraView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = preview.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }

    func makeUIView(context: Context) -> CameraView {
        let v = CameraView()
        v.preview.session = session
        v.preview.videoGravity = .resizeAspectFill
        return v
    }

    func updateUIView(_ uiView: CameraView, context: Context) {}
}
#endif
