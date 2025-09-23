//
//  SwiftUIView.swift
//  VideoTrimmerKit
//
//  Created by Harun SUBAŞI on 20.09.2025.
//

import AVFoundation
import SwiftUI

public struct VideoTrimmerView: View {
    let asset: AVAsset
    @Binding var startTime: Int
    @Binding var endTime: Int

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
    ) {
        self.asset = asset
        self._startTime = startTime
        self._endTime = endTime
    }

    public var body: some View {
        GeometryReader { geo in
            let totalW = geo.size.width
            let thumbCount = min(Int(totalW / 20), 10)  // az sayıda thumbnail
            let thumbW = totalW / CGFloat(thumbCount)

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
                            .frame(width: totalW - (CGFloat(thumbnails.count) * thumbW))
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(hex: "323232"), lineWidth: 3))

                // Custom overlay (artık sadece bu var)
                overlayView()
                    .frame(width: overlayWidth, height: geo.size.height)
                    .offset(x: overlayOffset)
            }
            .onAppear {
                // Görünüm genişliğini kaydet
                viewWidth = totalW
                // İlk kez overlay'i ayarla
                configureInitialOverlay(totalWidth: totalW)
            }
            .onChange(of: geo.size) { newSize in
                // Boyut değiştiğinde overlay'i yeniden ayarla
                viewWidth = newSize.width
//                configureInitialOverlay(totalWidth: newSize.width)
            }
        }
        .frame(height: 60)
        .background(Color.gray.opacity(0.2))
        .cornerRadius(10)
        .padding(.horizontal, 16)
        .onAppear {
            generateThumbnails()
        }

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
                .stroke(Color.yellow, lineWidth: 4)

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

    // Overlay ortasından sürükleme
    private func overlayDrag() -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                // Yatay hareket
                let dragAmount = value.translation.width

                // Yeni pozisyonu hesapla
                let targetPosition = overlayOffset + dragAmount

                // Sınırlar içinde kal
                let newOffset = max(0, min(targetPosition, viewWidth - overlayWidth))

                // Değeri güncelle
                overlayOffset = newOffset

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    // SOL handle sürükleme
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

                // Minimum genişlik kontrolü
                if newWidth >= minOverlayWidth {
                    // Eğer yeterli genişlik varsa değerleri güncelle
                    overlayOffset = newOffset
                    overlayWidth = newWidth
                } else {
                    // Minimum genişliği koru, offset'i buna göre ayarla
                    overlayWidth = minOverlayWidth
                    overlayOffset = max(0, rightEdgePosition - minOverlayWidth)
                }

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    // SAĞ handle sürükleme
    private func rightHandleDrag() -> some Gesture {
        DragGesture(minimumDistance: 1)
            .onChanged { value in
                // Delta değerini hesapla (yatay hareket)
                let delta = value.translation.width

                // Yeni genişliği hesapla
                let newWidth = overlayWidth + delta

                // Sınırlar içinde tutma kontrolü
                let maxWidth = viewWidth - overlayOffset

                // Genişliği güncelle (minimum ve maksimum limitler arasında)
                overlayWidth = min(maxWidth, max(minOverlayWidth, newWidth))

                // Zamanları güncelle
                updateTimes(totalWidth: viewWidth)
            }
    }

    private func configureInitialOverlay(totalWidth: CGFloat) {
        guard totalWidth > 0 else { return }

        // Başlangıçta tam ekrana sığacak şekilde ayarla
        overlayOffset = 0
        overlayWidth = totalWidth

        // İlk zaman değerlerini ayarla
        startTime = 0
        endTime = Int(asset.duration.seconds)
    }

    private func updateTimes(totalWidth: CGFloat) {
        guard totalWidth > 0 else { return }

        let assetDuration = max(0.1, asset.duration.seconds)  // 0'a bölme hatası önlemek için

        // Zaman hesaplama (oranla)
        let startTimeDouble = Double(overlayOffset / totalWidth) * assetDuration
        let endTimeDouble = min(Double((overlayOffset + overlayWidth) / totalWidth) * assetDuration, assetDuration)

        // Double değerlerini Int'e çevir
        startTime = Int(startTimeDouble)
        endTime = Int(endTimeDouble)
    }

    private func generateThumbnails() {
        thumbnails = []
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 0)

        let count = 10  // Önce sabit sayı kullan, sonra onAppear'da boyut belirlenince ayarla
        let duration = asset.duration.seconds
        guard count > 0, duration > 0 else { return }

        let interval = duration / Double(count)
        let times = (0..<count).map { i -> NSValue in
            NSValue(time: CMTimeMakeWithSeconds(Double(i) * interval, preferredTimescale: 600))
        }

        generator.generateCGImagesAsynchronously(forTimes: times) { _, cgImg, _, result, _ in
            if result == .succeeded, let cg = cgImg {
                let ui = UIImage(cgImage: cg)
                DispatchQueue.main.async {
                    thumbnails.append(ui)
                }
            }
        }
    }
}

#Preview {
    // Apple'ın test videosu
    let sampleURL = URL(string: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4")!

    VideoTrimmerView(
        asset: AVAsset(url: sampleURL),
        startTime: .constant(10),
        endTime: .constant(60)
    )
}
