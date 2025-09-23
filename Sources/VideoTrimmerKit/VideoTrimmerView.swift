//
//  SwiftUIView.swift
//  VideoTrimmerKit
//
//  Created by Harun SUBAŞI on 20.09.2025.
//

import AVFoundation
import SwiftUI

@available(iOS 17.0, *)
public struct VideoTrimmerView: View {
    let asset: AVAsset
    @Binding var startTime: Int
    @Binding var endTime: Int
    let maximumTrimDuration: Int? // Saniye cinsinden maksimum trim süresi

    // Daha az thumbnail kullanarak tam sığdırma
    @State private var thumbnails: [UIImage] = []

    // Overlay pozisyon ve genişlik
    @State private var overlayOffset: CGFloat = 0
    @State private var overlayWidth: CGFloat = 0

    // Görünüm genişliğini takip etmek için
    @State private var viewWidth: CGFloat = 0

    // Tutma noktalarının sabit genişliği
    private let handleWidth: CGFloat = 24
    private let minOverlayWidth: CGFloat = 60

    public init(
        asset: AVAsset,
        startTime: Binding<Int>,
        endTime: Binding<Int>,
        maximumTrimDuration: Int? = nil
    ) {
        self.asset = asset
        self._startTime = startTime
        self._endTime = endTime
        self.maximumTrimDuration = maximumTrimDuration
    }

    public var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let thumbCount = min(Int(totalW / 20), 10)  // az sayıda thumbnail
            let thumbW = totalW / CGFloat(max(thumbCount, 1)) // 0'a bölme önlemi

            ZStack(alignment: .leading) {
                // Thumbnails
                HStack(spacing: 0) {
                    ForEach(0..<min(thumbCount, thumbnails.count), id: \.self) { index in
                        Image(uiImage: thumbnails[index])
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: thumbW, height: geo.size.height)
                            .clipped()
                    }
                    // Eğer yeterince thumbnail yoksa dolgu ekleme
                    if thumbnails.count < thumbCount {
                        Rectangle()
                            .fill(Color.gray.opacity(0.3))
                            .frame(width: max(0, totalW - (CGFloat(thumbnails.count) * thumbW)))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "323232"), lineWidth: 6))

                // Custom overlay (artık sadece bu var)
                overlayView()
                    .frame(width: clampedOverlayWidth(totalWidth: totalW), height: geo.size.height)
                    .offset(x: clampedOverlayOffset(totalWidth: totalW))
            }
            .onAppear {
                // Görünüm genişliğini kaydet
                viewWidth = totalW
                // İlk kez overlay'i ayarla
                configureInitialOverlay(totalWidth: totalW)
            }
            .onChange(of: geo.size) { oldSize, newSize in
                // Boyut değiştiğinde overlay'i yeniden ayarla
                if newSize.width != oldSize.width && newSize.width > 0 {
                    viewWidth = newSize.width
                    recalculateOverlayForNewWidth(newWidth: newSize.width)
                }
            }
        }
        .frame(height: 60)
        .background(Color(hex: "323232"))
        .cornerRadius(10)
        .padding(.horizontal, 16)
        .onAppear {
            generateThumbnails()
        }
    }

    /// Güvenli overlay genişliği - sınırlar içinde tutar
    private func clampedOverlayWidth(totalWidth: CGFloat) -> CGFloat {
        let maxAllowed = calculateMaxAllowedWidth(totalWidth: totalWidth)
        let safeWidth = min(max(minOverlayWidth, overlayWidth), maxAllowed)
        return max(0, min(safeWidth, totalWidth))
    }

    /// Güvenli overlay offset'i - sınırlar içinde tutar
    private func clampedOverlayOffset(totalWidth: CGFloat) -> CGFloat {
        let safeWidth = clampedOverlayWidth(totalWidth: totalWidth)
        let maxOffset = max(0, totalWidth - safeWidth)
        return max(0, min(overlayOffset, maxOffset))
    }

    /// Overlay görünümü
    @ViewBuilder
    private func overlayView() -> some View {
        ZStack {
            // Clear arka plan - sürükleme için
            Rectangle()
                .fill(Color.clear)
                .contentShape(Rectangle())
                .gesture(overlayDrag())

            // Dış çizgi
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.yellow, lineWidth: 8)

            // Sarı kenar blokları ve oklar - SABİT GENİŞLİKLE
            HStack(spacing: 0) {
                ZStack {
                    Rectangle()
                        .fill(Color.yellow)
                        .frame(width: handleWidth)
                    Image("left", bundle: .module)
                }
                .contentShape(Rectangle())
                .gesture(leftHandleDrag())

                Spacer()

                ZStack {
                    Rectangle()
                        .fill(Color.yellow)
                        .frame(width: handleWidth)
                    Image("right", bundle: .module)
                }
                .contentShape(Rectangle())
                .gesture(rightHandleDrag())
            }
            .cornerRadius(10)
        }
        .cornerRadius(10)
    }

    // Overlay ortasından sürükleme - Normal drag'te maximum duration kontrolü YOK
    private func overlayDrag() -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                // Yatay hareket
                let dragAmount = value.translation.width

                // Yeni pozisyonu hesapla
                let targetPosition = overlayOffset + dragAmount

                // Güvenli genişlik hesapla
                let safeWidth = clampedOverlayWidth(totalWidth: viewWidth)

                // Sınırlar içinde kal
                let maxOffset = max(0, viewWidth - safeWidth)
                let newOffset = max(0, min(targetPosition, maxOffset))

                // Değeri güncelle
                overlayOffset = newOffset

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    // SOL handle sürükleme - Maximum duration kontrolü VAR
    private func leftHandleDrag() -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                // Delta değerini (yatay hareket) hesapla
                let delta = value.translation.width

                // Orijinal değerleri kopyala
                let originalOffset = overlayOffset
                let originalWidth = overlayWidth

                // Yeni offset'i hesapla (0'dan küçük olamaz)
                let newOffset = max(0, originalOffset + delta)

                // Yeni genişliği hesapla (sağ taraf sabit kalacak şekilde)
                let rightEdgePosition = originalOffset + originalWidth
                let newWidth = rightEdgePosition - newOffset

                // Maximum duration ve view sınırları kontrolü
                let maxAllowedWidth = calculateMaxAllowedWidth(totalWidth: viewWidth)
                let viewConstrainedWidth = min(newWidth, viewWidth - newOffset)
                let finalWidth = min(viewConstrainedWidth, maxAllowedWidth)

                // Minimum genişlik kontrolü
                if finalWidth >= minOverlayWidth {
                    // Eğer yeterli genişlik varsa değerleri güncelle
                    overlayWidth = finalWidth
                    overlayOffset = max(0, min(rightEdgePosition - finalWidth, viewWidth - finalWidth))
                } else {
                    // Minimum genişliği koru, offset'i buna göre ayarla
                    overlayWidth = minOverlayWidth
                    let maxPossibleOffset = max(0, min(rightEdgePosition - minOverlayWidth, viewWidth - minOverlayWidth))
                    overlayOffset = max(0, maxPossibleOffset)
                }

                // Son güvenlik kontrolü
                overlayOffset = clampedOverlayOffset(totalWidth: viewWidth)
                overlayWidth = clampedOverlayWidth(totalWidth: viewWidth)

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    // SAĞ handle sürükleme - Maximum duration kontrolü VAR
    private func rightHandleDrag() -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                // Delta değerini hesapla (yatay hareket)
                let delta = value.translation.width

                // Yeni genişliği hesapla
                let newWidth = overlayWidth + delta

                // View sınırları kontrolü
                let maxWidthByView = max(0, viewWidth - overlayOffset)
                
                // Maximum duration kontrolü
                let maxAllowedWidth = calculateMaxAllowedWidth(totalWidth: viewWidth)
                
                // Her iki sınırı da kontrol et
                let finalMaxWidth = min(maxWidthByView, maxAllowedWidth)

                // Genişliği güncelle (minimum ve maksimum limitler arasında)
                overlayWidth = max(minOverlayWidth, min(finalMaxWidth, newWidth))

                // Son güvenlik kontrolü
                overlayWidth = clampedOverlayWidth(totalWidth: viewWidth)

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    // Maximum allowed width hesaplama helper function - güvenli hesaplama
    private func calculateMaxAllowedWidth(totalWidth: CGFloat) -> CGFloat {
        guard totalWidth > 0 else { return minOverlayWidth }
        
        guard let maxDuration = maximumTrimDuration, maxDuration > 0 else {
            return totalWidth // Eğer maximum duration yoksa, tüm genişlik kullanılabilir
        }
        
        let assetDuration = max(0.1, asset.duration.seconds) // 0'a bölme önlemi
        let maxDurationRatio = min(1.0, Double(maxDuration) / assetDuration) // 1'i aşmasın
        
        let calculatedWidth = totalWidth * CGFloat(maxDurationRatio)
        return max(minOverlayWidth, min(totalWidth, calculatedWidth))
    }

    // Yeni genişlik için overlay'i yeniden hesapla
    private func recalculateOverlayForNewWidth(newWidth: CGFloat) {
        guard newWidth > 0 else { return }
        
        // Mevcut oranları koru
        let oldStartRatio = viewWidth > 0 ? overlayOffset / viewWidth : 0
        let oldWidthRatio = viewWidth > 0 ? overlayWidth / viewWidth : 1
        
        // Yeni değerleri hesapla
        let newOffset = oldStartRatio * newWidth
        let newOverlayWidth = oldWidthRatio * newWidth
        
        // Güvenli değerleri ata
        overlayOffset = max(0, min(newOffset, newWidth))
        overlayWidth = max(minOverlayWidth, min(newOverlayWidth, newWidth))
        
        // Maximum duration kontrolü
        let maxAllowed = calculateMaxAllowedWidth(totalWidth: newWidth)
        overlayWidth = min(overlayWidth, maxAllowed)
        
        // Final güvenlik kontrolü
        overlayOffset = clampedOverlayOffset(totalWidth: newWidth)
        overlayWidth = clampedOverlayWidth(totalWidth: newWidth)
        
        // Zamanları güncelle
        updateTimes(totalWidth: newWidth)
    }

    private func configureInitialOverlay(totalWidth: CGFloat) {
        guard totalWidth > 0 else {
            overlayOffset = 0
            overlayWidth = minOverlayWidth
            return
        }

        // Maximum duration kontrolü ile başlangıç genişliği
        let maxAllowedWidth = calculateMaxAllowedWidth(totalWidth: totalWidth)

        // Başlangıçta tam ekrana sığacak şekilde ayarla, ama maximum duration'ı aşmayacak şekilde
        overlayOffset = 0
        overlayWidth = min(totalWidth, maxAllowedWidth)

        // İlk zaman değerlerini güvenli şekilde ayarla
        let assetDuration = max(0.1, asset.duration.seconds)
        startTime = 0
        
        if let maxDuration = maximumTrimDuration, maxDuration > 0 {
            endTime = min(Int(assetDuration), maxDuration)
        } else {
            endTime = max(1, Int(assetDuration))
        }
    }

    private func updateTimes(totalWidth: CGFloat) {
        guard totalWidth > 0 else {
            startTime = 0
            endTime = 1
            return
        }

        let assetDuration = max(0.1, asset.duration.seconds)  // 0'a bölme hatası önlemek için

        // Güvenli oranlar hesapla
        let safeOffset = clampedOverlayOffset(totalWidth: totalWidth)
        let safeWidth = clampedOverlayWidth(totalWidth: totalWidth)
        
        let startRatio = safeOffset / totalWidth
        let endRatio = min(1.0, (safeOffset + safeWidth) / totalWidth)

        // Zaman hesaplama (oranla)
        let startTimeDouble = Double(startRatio) * assetDuration
        let endTimeDouble = min(Double(endRatio) * assetDuration, assetDuration)

        // Double değerlerini Int'e çevir - güvenli aralıkta
        startTime = max(0, Int(startTimeDouble))
        endTime = max(startTime + 1, min(Int(assetDuration), Int(endTimeDouble)))
        
        // Maximum duration kontrolü
        if let maxDuration = maximumTrimDuration {
            let actualDuration = endTime - startTime
            if actualDuration > maxDuration {
                endTime = startTime + maxDuration
            }
        }
    }

    private func generateThumbnails() {
        thumbnails = []
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 0)

        let count = 10  // Önce sabit sayı kullan
        let duration = asset.duration.seconds
        guard count > 0, duration > 0 else { return }

        let interval = duration / Double(count)
        let times = (0..<count).map { i -> NSValue in
            let timeValue = max(0, min(duration, Double(i) * interval))
            return NSValue(time: CMTimeMakeWithSeconds(timeValue, preferredTimescale: 600))
        }

        generator.generateCGImagesAsynchronously(forTimes: times) { _, cgImg, _, result, _ in
            if result == .succeeded, let cg = cgImg {
                let ui = UIImage(cgImage: cg)
                DispatchQueue.main.async {
                    self.thumbnails.append(ui)
                }
            }
        }
    }
}


#Preview {
    // Apple'ın test videosu
    let sampleURL = URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4")!

    if #available(iOS 17.0, *) {
        VideoTrimmerView(
            asset: AVAsset(url: sampleURL),
            startTime: .constant(10),
            endTime: .constant(60),
            maximumTrimDuration: 300 // 30 saniye maximum trim
        )
    } else {
        // Fallback on earlier versions
    }
}
