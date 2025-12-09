import AVFoundation
import Photos
import UIKit
import Combine
import CoreImage
import ImageIO

class CameraManager: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    @Published var session = AVCaptureSession()
    @Published var alertError: AlertError?
    @Published var isSessionRunning = false
    @Published var isCapturing = false
    @Published var currentLens: CameraLens = .telephoto
    
    var exposureTargetBias = -0.01
    
    enum CameraLens {
        case wide
        case telephoto
    }
    
    private let sessionQueue = DispatchQueue(label: "com.cameraqualitytest.sessionQueue")
    private var videoDeviceInput: AVCaptureDeviceInput?
    private let photoOutput = AVCapturePhotoOutput()
    
    var videoDevice: AVCaptureDevice?
        
    // Configurable properties
    var zoomFactor: CGFloat = 1.0 {
        didSet {
            setZoom(zoomFactor)
        }
    }
    
    override init() {
        super.init()
        setupSession()
    }
    
    func checkPermissions() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            sessionQueue.suspend()
            AVCaptureDevice.requestAccess(for: .video) { granted in
                if !granted {
                    // Handle denied
                }
                self.sessionQueue.resume()
            }
        default:
            // Handle denied
            break
        }
    }
    
    private func setupSession() {
        sessionQueue.async {
            self.configureSession(for: self.currentLens)
        }
    }
    
    func switchLens(to lens: CameraLens) {
        sessionQueue.async {
            self.configureSession(for: lens)
            DispatchQueue.main.async {
                self.currentLens = lens
            }
        }
    }
    
    private func configureSession(for lens: CameraLens) {
        self.session.beginConfiguration()
        self.session.sessionPreset = .photo
        
        // Remove existing input
        if let currentInput = self.videoDeviceInput {
            self.session.removeInput(currentInput)
        }
        
        // Add video input
        let deviceType: AVCaptureDevice.DeviceType = (lens == .telephoto) ? .builtInTelephotoCamera : .builtInWideAngleCamera
        
        let discoverySession = AVCaptureDevice.DiscoverySession(
            deviceTypes: [deviceType],
            mediaType: .video,
            position: .back
        )
        
        guard let device = discoverySession.devices.first else {
            print("No suitable camera found for \(lens)")
            self.session.commitConfiguration()
            return
        }
        
        self.videoDevice = device
        
        do {
            let input = try AVCaptureDeviceInput(device: device)
            if self.session.canAddInput(input) {
                self.session.addInput(input)
                self.videoDeviceInput = input
            }
        } catch {
            print("Error creating device input: \(error)")
            self.session.commitConfiguration()
            return
        }
        
        // Add photo output if not already added
        if !self.session.outputs.contains(self.photoOutput) {
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }
        }
        
        // Configure Photo Output
        self.photoOutput.isAppleProRAWEnabled = self.photoOutput.isAppleProRAWSupported
        
        if let highestResolutionFormat = self.videoDeviceInput?.device.activeFormat.supportedMaxPhotoDimensions.max(by: { $0.width < $1.width }) {
            
            self.photoOutput.maxPhotoDimensions = highestResolutionFormat
            photoOutput.isAutoDeferredPhotoDeliveryEnabled = false
            
            print("isAutoDeferredPhotoDeliveryEnabled", photoOutput.isAutoDeferredPhotoDeliveryEnabled)
        }
        
        self.photoOutput.maxPhotoQualityPrioritization = .quality
        
        self.session.commitConfiguration()
        
        // Set initial zoom
        self.setZoom(self.zoomFactor)
    }
    
    func startSession() {
        sessionQueue.async {
            if !self.session.isRunning {
                self.session.startRunning()
                DispatchQueue.main.async {
                    self.isSessionRunning = true
                }
            }
        }
    }
    
    func stopSession() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
                DispatchQueue.main.async {
                    self.isSessionRunning = false
                }
            }
        }
    }
    
    func setZoom(_ factor: CGFloat) {
        sessionQueue.async {
            guard let device = self.videoDevice else { return }
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = max(device.minAvailableVideoZoomFactor, min(factor, device.maxAvailableVideoZoomFactor))
                
                //device.setExposureTargetBias(Float(self.exposureTargetBias), completionHandler: nil)
//                device.setExposureModeCustom(duration: CMTime(seconds: 0.03, preferredTimescale: CMTimeScale.max), iso: 800)
                // device.exposureMode = .continuousAutoExposure
                device.setExposureTargetBias(Float(self.exposureTargetBias), completionHandler: nil)
                
                device.unlockForConfiguration()
            } catch {
                print("Error setting zoom: \(error)")
            }
        }
    }
    
    func capturePhoto(isProRAW: Bool, qualityPrioritization: AVCapturePhotoOutput.QualityPrioritization) {
        DispatchQueue.main.async {
            self.isCapturing = true
        }

        var photoSettings: AVCapturePhotoSettings
            
        if isProRAW && self.photoOutput.isAppleProRAWSupported {
            let proRawFormats = self.photoOutput.availableRawPhotoPixelFormatTypes
                .filter { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0) }
            
            print("Available ProRAW formats: \(proRawFormats)")
            
            let proRawFormat = proRawFormats.max()
            
            if let format = proRawFormat {
                photoSettings = AVCapturePhotoSettings(rawPixelFormatType: format, processedFormat: nil)
            } else {
                photoSettings = AVCapturePhotoSettings()
            }
        } else {
            photoSettings = AVCapturePhotoSettings()
        }
        
        let exposureTime = self.videoDeviceInput?.device.exposureDuration.seconds ?? 1.0
        let iso = self.videoDeviceInput?.device.iso ?? 0
        let exposureTargetBias = self.videoDeviceInput?.device.exposureTargetBias
        let exposureTargetOffset = self.videoDeviceInput?.device.exposureTargetOffset
        
        // let isBrightScene = exposureTime < 0.04 && iso < 800

        photoSettings.photoQualityPrioritization = qualityPrioritization
        
        print("iso", iso)
        print("qualityPrioritization", photoSettings.photoQualityPrioritization)
        print("exposureDuration", exposureTime)
        print("exposureTargetBias", exposureTargetBias)
        print("exposureTargetOffset", exposureTargetOffset)

        self.photoOutput.capturePhoto(with: photoSettings, delegate: self)
    }
    private func savePhotoToLibrary(data: Data) {
        PHPhotoLibrary.requestAuthorization { status in
            if status == .authorized {
                PHPhotoLibrary.shared().performChanges {
                    let creationRequest = PHAssetCreationRequest.forAsset()
                    creationRequest.addResource(with: .photo, data: data, options: nil)
                } completionHandler: { success, error in
                    DispatchQueue.main.async {
                        self.isCapturing = false
                    }
                    if success {
                        print("Photo (or proxy) saved to library")
                    } else if let error = error {
                        print("Error saving photo: \(error)")
                        self.alertError = AlertError(message: error.localizedDescription)
                    }
                }
            } else {
                DispatchQueue.main.async {
                    self.isCapturing = false
                    self.alertError = AlertError(message: "Photo library access denied")
                }
            }
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            print("Error capturing photo: \(error)")
            DispatchQueue.main.async {
                self.alertError = AlertError(message: error.localizedDescription)
            }
            return
        }
        
        print("-------------------")
        
        if let metadata = photo.metadata as? [String: Any],
           let exif = metadata[kCGImagePropertyExifDictionary as String] as? [String: Any],
           let exposureBias = exif[kCGImagePropertyExifExposureBiasValue as String] as? Double {
            
            let target = self.exposureTargetBias
            let diff = exposureBias - target
            
            print("EV Difference: \(diff)")
        }
        
        print("Resolved Settings: \(photo.resolvedSettings)")
        
        guard let fileData = photo.fileDataRepresentation() else {
            print("No file data representation")
            DispatchQueue.main.async {
                self.alertError = AlertError(message: "No file data representation")
            }
            return
        }
        
        savePhotoToLibrary(data: fileData)
    }
}

struct AlertError: Identifiable {
    let id = UUID()
    let message: String
}
