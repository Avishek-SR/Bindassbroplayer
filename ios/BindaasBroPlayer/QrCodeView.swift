import SwiftUI
import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Native offline QR code generator built with CoreImage (replaces ZXing on iOS).
struct BindaasQrCodeBox: View {
    let content: String
    var size: CGFloat = 136
    let onTap: () -> Void

    private static let ciContext = CIContext()

    var body: some View {
        Button(action: onTap) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: 0xFFFBF0))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(GoldPalette.goldPrimary, lineWidth: 1.2)
                    )
                if let uiImage = generateQr(from: content) {
                    Image(uiImage: uiImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .padding(8)
                } else {
                    Text("QR")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(GoldPalette.textOnGold)
                }
            }
            .frame(width: size + 16, height: size + 16)
            .padding(6)
            .goldCard(cornerRadius: 14, background: GoldPalette.goldHeroTile, borderColor: GoldPalette.goldBright.opacity(0.45))
        }
        .buttonStyle(GoldPressButtonStyle())
    }

    private func generateQr(from text: String) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"

        guard let outputImage = filter.outputImage else { return nil }
        // Recolor QR code to deep gold-obsidian (#140D03) on warm cream (#FFFBF0)
        let colorFilter = CIFilter.falseColor()
        colorFilter.inputImage = outputImage
        colorFilter.color0 = CIColor(red: 0.078, green: 0.051, blue: 0.012)
        colorFilter.color1 = CIColor(red: 1.0, green: 0.984, blue: 0.941)

        let styled = (colorFilter.outputImage ?? outputImage).transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = Self.ciContext.createCGImage(styled, from: styled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
