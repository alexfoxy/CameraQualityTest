import SwiftUI
import AVFoundation

struct CameraView: View {
    @StateObject private var cameraManager = CameraManager()
    
    @State private var zoomLevel: CGFloat = 1.0
    @State private var isProRAW: Bool = false
    @State private var qualityPrioritization: AVCapturePhotoOutput.QualityPrioritization = .balanced
    
    var body: some View {
        ZStack {
            CameraPreview(session: cameraManager.session)
                .ignoresSafeArea()
            
            VStack {
                Spacer()
                
                // Controls
                VStack(spacing: 20) {
                    // Lens Picker
                    Picker("Lens", selection: Binding(
                        get: { cameraManager.currentLens },
                        set: { cameraManager.switchLens(to: $0) }
                    )) {
                        Text("Wide (1x)").tag(CameraManager.CameraLens.wide)
                        Text("Telephoto (4x)").tag(CameraManager.CameraLens.telephoto)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal)

                    // Zoom Slider
                    HStack {
                        let multiplier = (cameraManager.currentLens == .telephoto) ? 4.0 : 1.0
                        Text("Zoom: \(String(format: "%.1fx", zoomLevel * multiplier))")
                            .foregroundColor(.white)
                        Slider(value: $zoomLevel, in: 1...8, step: 0.1)
                            .onChange(of: zoomLevel) { newValue in
                                cameraManager.zoomFactor = newValue
                            }
                    }
                    .padding(.horizontal)
                    
                    // Format Toggle
                    Toggle("ProRAW", isOn: $isProRAW)
                        .foregroundColor(.white)
                        .padding(.horizontal)
                    
                    // Quality Picker
                    Picker("Quality", selection: $qualityPrioritization) {
                        Text("Balanced").tag(AVCapturePhotoOutput.QualityPrioritization.balanced)
                        Text("Quality").tag(AVCapturePhotoOutput.QualityPrioritization.quality)
                        Text("Speed").tag(AVCapturePhotoOutput.QualityPrioritization.speed)
                    }
                    .pickerStyle(SegmentedPickerStyle())
                    .padding(.horizontal)
                    
                    // Capture Button
                    Button(action: {
                        cameraManager.capturePhoto(isProRAW: isProRAW, qualityPrioritization: qualityPrioritization)
                    }) {
                        ZStack {
                            Circle()
                                .fill(Color.white)
                                .frame(width: 70, height: 70)
                                .overlay(
                                    Circle()
                                        .stroke(Color.black.opacity(0.8), lineWidth: 2)
                                        .frame(width: 59, height: 59)
                                )
                            
                            if cameraManager.isCapturing {
                                ProgressView()
                                    .progressViewStyle(CircularProgressViewStyle(tint: .black))
                            }
                        }
                    }
                    .disabled(cameraManager.isCapturing)
                    .padding(.bottom, 30)
                }
                .background(Color.black.opacity(0.5))
                .cornerRadius(15)
                .padding()
            }
        }
        .onAppear {
            cameraManager.checkPermissions()
            cameraManager.startSession()
        }
        .onDisappear {
            cameraManager.stopSession()
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    class VideoPreviewView: UIView {
        override class var layerClass: AnyClass {
             AVCaptureVideoPreviewLayer.self
        }
        
        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            return layer as! AVCaptureVideoPreviewLayer
        }
    }
    
    let session: AVCaptureSession
    
    func makeUIView(context: Context) -> VideoPreviewView {
        let view = VideoPreviewView()
        view.backgroundColor = .black
        view.videoPreviewLayer.cornerRadius = 0
        view.videoPreviewLayer.session = session
        view.videoPreviewLayer.videoGravity = .resizeAspectFill
        return view
    }
    
    func updateUIView(_ uiView: VideoPreviewView, context: Context) {
        
    }
}
