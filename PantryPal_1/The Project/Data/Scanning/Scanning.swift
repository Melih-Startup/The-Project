//
//  Scanning.swift
//  PantryPal · Data/Scanning  (iOS ADAPTERS — AVFoundation / VisionKit / PhotosUI)
//
//  Windows port note: these are intentionally thin SwiftUI representables.
//  WinUI 3 swaps them for MediaCapture + Windows.Devices.PointOfService
//  barcode APIs feeding the SAME ViewModel intents
//  (processCapturedImage / processBarcode).
//
//  Info.plist requirements:
//    NSCameraUsageDescription — "PantryPal uses the camera to identify
//    ingredients and scan barcodes."
//

import SwiftUI
import PhotosUI
import VisionKit

// MARK: - Image pipeline

enum ImagePipeline {
    /// Downscale + recompress before upload: keeps payloads well under
    /// gateway body limits and cuts vision-token cost dramatically.
    static func preparedJPEG(from uiImage: UIImage, maxDimension: CGFloat = 1280, quality: CGFloat = 0.72) -> Data? {
        let largest = max(uiImage.size.width, uiImage.size.height)
        let scale = min(1, maxDimension / max(largest, 1))
        let targetSize = CGSize(width: uiImage.size.width * scale, height: uiImage.size.height * scale)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let resized = renderer.image { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: targetSize))
        }
        return resized.jpegData(compressionQuality: quality)
    }
}

// MARK: - Camera capture (UIImagePickerController — smallest reliable surface
// for single-shot capture; upgrade path is a custom AVCaptureSession view)

struct CameraCaptureView: UIViewControllerRepresentable {
    let onCapture: (Data) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraCaptureView
        init(_ parent: CameraCaptureView) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage,
               let data = ImagePipeline.preparedJPEG(from: image) {
                parent.onCapture(data)
            } else {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}

// MARK: - Photo library picker (lets users scan an existing haul photo)

struct LibraryPickerView: View {
    let onPick: (Data) -> Void
    @State private var selection: PhotosPickerItem?

    var body: some View {
        PhotosPicker(selection: $selection, matching: .images) {
            Label("Choose from Library", systemImage: "photo.on.rectangle")
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data),
                   let jpeg = ImagePipeline.preparedJPEG(from: image) {
                    onPick(jpeg)
                }
            }
        }
    }
}

// MARK: - Barcode scanner (VisionKit DataScanner — Decision #5 input)

struct BarcodeScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void
    let onUnavailable: () -> Void

    static var isSupported: Bool {
        DataScannerViewController.isSupported && DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.ean13, .ean8, .upce, .code128, .qr])],
            qualityLevel: .balanced,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        if Self.isSupported {
            try? scanner.startScanning()
        } else {
            onUnavailable()
        }
        return scanner
    }

    func updateUIViewController(_ controller: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let parent: BarcodeScannerView
        private var lastEmitted: (code: String, at: Date)?

        init(_ parent: BarcodeScannerView) { self.parent = parent }

        func dataScanner(_ scanner: DataScannerViewController, didAdd added: [RecognizedItem], allItems: [RecognizedItem]) {
            for item in added {
                guard case .barcode(let barcode) = item,
                      let payload = barcode.payloadStringValue else { continue }
                // Debounce: cameras re-detect the same code many times/second.
                if let last = lastEmitted, last.code == payload, Date.now.timeIntervalSince(last.at) < 2 { continue }
                lastEmitted = (payload, .now)
                parent.onScan(payload)
            }
        }
    }
}
