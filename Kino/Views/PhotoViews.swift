import SwiftUI
import PhotosUI
import UIKit

enum ImageProcessing {
    /// Verkleinert auf max. 1600 px Kantenlänge und komprimiert als JPEG.
    static func jpegData(from image: UIImage, maxDimension: CGFloat = 1600) -> Data? {
        let size = image.size
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.8)
    }
}

/// Foto-Abschnitt für Formulare: Kamera, Fotomediathek, Vorschau, Entfernen.
struct SeatPhotoSection: View {
    @Binding var photoData: Data?
    var footer = "Empfehlung: vom Platz aus mit Blick auf die Leinwand fotografieren – so lässt sich die Sicht später vergleichen."
    @State private var pickerItem: PhotosPickerItem?
    @State private var showingCamera = false

    var body: some View {
        Section {
            if let photoData, let image = UIImage(data: photoData) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                Button("Foto entfernen", systemImage: "trash", role: .destructive) {
                    self.photoData = nil
                }
            }
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(photoData == nil ? "Foto aufnehmen" : "Neues Foto aufnehmen", systemImage: "camera") {
                    showingCamera = true
                }
            }
            PhotosPicker(selection: $pickerItem, matching: .images) {
                Label("Aus Fotos wählen", systemImage: "photo.on.rectangle")
            }
        } header: {
            Text("Foto")
        } footer: {
            Text(footer)
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    photoData = ImageProcessing.jpegData(from: image)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showingCamera) {
            CameraPicker { image in
                photoData = ImageProcessing.jpegData(from: image)
            }
            .ignoresSafeArea()
        }
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage {
                parent.onImage(image)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

struct PhotoItem: Identifiable {
    let id = UUID()
    let data: Data
}

/// Vollbildansicht eines Fotos mit Zoom per Pinch.
struct PhotoViewer: View {
    let data: Data
    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image = UIImage(data: data) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .scaleEffect(zoom)
                        .gesture(MagnifyGesture()
                            .onChanged { zoom = max(1, $0.magnification) }
                            .onEnded { _ in withAnimation { zoom = 1 } })
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }
}

struct PhotoThumbnail: View {
    let data: Data
    var size: CGFloat = 48

    var body: some View {
        if let image = UIImage(data: data) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6))
        }
    }
}

extension UIImage {
    /// CGImage mit angewendeter EXIF-Ausrichtung (Screenshots/Fotos können gedreht gespeichert sein).
    nonisolated func normalizedCGImage() -> CGImage? {
        if imageOrientation == .up, let cgImage { return cgImage }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let pixelSize = CGSize(width: size.width * scale, height: size.height * scale)
        return UIGraphicsImageRenderer(size: pixelSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: pixelSize))
        }.cgImage
    }
}
