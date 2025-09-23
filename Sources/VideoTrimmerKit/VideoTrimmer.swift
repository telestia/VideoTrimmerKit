//
//  VideoQuality.swift
//  VideoTrimmerKit
//
//  Created by Harun SUBAŞI on 23.09.2025.
//

import AVFoundation
import Photos
import SwiftUI

public class VideoTrimmer: ObservableObject {
    public init(){}
    public func trimVideo(
        sourceURL: URL,
        startTime: Int,
        endTime: Int,
        quality: VideoTrimQuality = .custom(videoBitrate: 2_000_000, audioBitrate: 128000)
    ) async throws -> URL {
        let asset = AVAsset(url: sourceURL)

        let fileManager = FileManager.default
        let documentDirectory = try fileManager.url(
            for: .cachesDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let outputURL = documentDirectory.appendingPathComponent(
            "trimmed_video.mp4"
        )

        if fileManager.fileExists(atPath: outputURL.path) {
            try fileManager.removeItem(at: outputURL)
        }

        // Eğer custom kalite değilse, normal export presetleri kullan
        if case .custom = quality {
            // Custom kalite için AVAssetWriter kullanalım
            return try await customQualityExport(
                asset: asset,
                sourceURL: sourceURL,
                outputURL: outputURL,
                timeRange: CMTimeRange(
                    start: CMTime(value: CMTimeValue(startTime), timescale: 1),
                    end: CMTime(value: CMTimeValue(endTime), timescale: 1)
                ),
                quality: quality
            )
        } else {
            // Standart kaliteler için normal yönteme devam et
            let composition = AVMutableComposition()

            // Video track ekleme
            guard
                let compositionVideoTrack = composition.addMutableTrack(
                    withMediaType: .video,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                ),
                let assetVideoTrack = try await asset.loadTracks(
                    withMediaType: .video
                ).first
            else {
                throw NSError(domain: "VideoTrimmer", code: 1, userInfo: nil)
            }

            // Int'ten CMTime'a dönüşüm
            let timeRange = CMTimeRange(
                start: CMTime(value: CMTimeValue(startTime), timescale: 1),
                end: CMTime(value: CMTimeValue(endTime), timescale: 1)
            )

            try compositionVideoTrack.insertTimeRange(
                timeRange,
                of: assetVideoTrack,
                at: .zero
            )

            // Audio track ekleme (varsa)
            if let assetAudioTrack = try await asset.loadTracks(
                withMediaType: .audio
            ).first {
                if let compositionAudioTrack = composition.addMutableTrack(
                    withMediaType: .audio,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                ) {
                    try compositionAudioTrack.insertTimeRange(
                        timeRange,
                        of: assetAudioTrack,
                        at: .zero
                    )
                }
            }

            let videoTransform = try await fixVideoOrientation(for: assetVideoTrack)
            compositionVideoTrack.preferredTransform = videoTransform

            // Seçilen kalite preset'i ile export session oluştur
            guard
                let exportSession = AVAssetExportSession(
                    asset: composition,
                    presetName: quality.preset
                )
            else {
                throw NSError(domain: "VideoTrimmer", code: 3, userInfo: nil)
            }

            exportSession.outputURL = outputURL
            exportSession.outputFileType = .mp4

            await exportSession.export()

            guard exportSession.status == .completed else {
                throw exportSession.error
                    ?? NSError(domain: "VideoTrimmer", code: 4, userInfo: nil)
            }

            return outputURL
        }
    }

    // Özel kalite ayarları için AVAssetWriter kullanan yeni fonksiyon
    // Fixed version using TaskGroup instead of DispatchGroup
    // Fixed version avoiding data races with actors and proper isolation
    private func customQualityExport(
        asset: AVAsset,
        sourceURL: URL,
        outputURL: URL,
        timeRange: CMTimeRange,
        quality: VideoTrimQuality
    ) async throws -> URL {
        // Bit hızı değerlerini al
        guard case .custom(let videoBitrate, let audioBitrate) = quality else {
            throw NSError(domain: "VideoTrimmer", code: 5, userInfo: [NSLocalizedDescriptionKey: "Geçersiz kalite seçeneği"])
        }

        // Video ve ses bilgilerini yükle
        let videoTrack = try await asset.loadTracks(withMediaType: .video).first!
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let hasAudio = !audioTracks.isEmpty

        // Video boyutunu ve dönüş bilgisini al
        let videoSize = try await videoTrack.load(.naturalSize)
        let videoTransform = try await videoTrack.load(.preferredTransform)

        // Reader oluştur
        let reader = try AVAssetReader(asset: asset)

        // Video çıkış ayarları
        let videoSettings: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]

        // Video okuma ayarları
        let videoReaderOutput = AVAssetReaderTrackOutput(
            track: videoTrack,
            outputSettings: videoSettings
        )
        videoReaderOutput.alwaysCopiesSampleData = false
        reader.add(videoReaderOutput)

        // Audio okuma ayarları
        var audioReaderOutput: AVAssetReaderTrackOutput?
        if hasAudio, let audioTrack = audioTracks.first {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM
            ]
            audioReaderOutput = AVAssetReaderTrackOutput(
                track: audioTrack,
                outputSettings: audioSettings
            )
            audioReaderOutput?.alwaysCopiesSampleData = false
            reader.add(audioReaderOutput!)
        }

        // Reader için zaman aralığını ayarla
        reader.timeRange = timeRange

        // Writer oluştur
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)

        // Video yazma ayarları
        let videoCompressionSettings: [String: Any] = [
            AVVideoAverageBitRateKey: videoBitrate,
            AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            AVVideoMaxKeyFrameIntervalKey: 30,
            AVVideoAllowFrameReorderingKey: true,
        ]

        let videoWriterSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: videoSize.width,
            AVVideoHeightKey: videoSize.height,
            AVVideoCompressionPropertiesKey: videoCompressionSettings,
        ]

        let videoWriterInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: videoWriterSettings
        )
        videoWriterInput.transform = videoTransform
        videoWriterInput.expectsMediaDataInRealTime = false
        writer.add(videoWriterInput)

        // Audio yazma ayarları
        var audioWriterInput: AVAssetWriterInput?
        if hasAudio {
            let audioSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: audioBitrate,
            ]

            audioWriterInput = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: audioSettings
            )
            audioWriterInput?.expectsMediaDataInRealTime = false
            writer.add(audioWriterInput!)
        }

        // İşlemi başlat
        guard reader.startReading() && writer.startWriting() else {
            throw reader.error ?? writer.error ?? NSError(domain: "VideoTrimmer", code: 6, userInfo: nil)
        }

        // Writer için bir başlangıç zamanı belirle
        let startTime = timeRange.start
        writer.startSession(atSourceTime: startTime)

        // Sıralı işleme yaklaşımı - önce video sonra ses
        // Bu yaklaşım data race'leri önler

        // Video işleme
        await processVideoTrack(
            writerInput: videoWriterInput,
            readerOutput: videoReaderOutput
        )

        // Audio işleme (eğer varsa)
        if let audioWriterInput = audioWriterInput,
            let audioReaderOutput = audioReaderOutput
        {
            await processAudioTrack(
                writerInput: audioWriterInput,
                readerOutput: audioReaderOutput
            )
        }

        // Yazma işlemini bitir
        if reader.status == .completed || reader.status == .cancelled {
            return try await withCheckedThrowingContinuation { continuation in
                writer.finishWriting {
                    if writer.status == .completed {
                        continuation.resume(returning: outputURL)
                    } else {
                        continuation.resume(throwing: writer.error ?? NSError(domain: "VideoTrimmer", code: 7, userInfo: nil))
                    }
                }
            }
        } else {
            throw reader.error ?? NSError(domain: "VideoTrimmer", code: 8, userInfo: nil)
        }
    }

    // Video track işleme için ayrı fonksiyon
    private func processVideoTrack(
        writerInput: AVAssetWriterInput,
        readerOutput: AVAssetReaderTrackOutput
    ) async {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "videoQueue", qos: .userInitiated)
            writerInput.requestMediaDataWhenReady(on: queue) { @Sendable in
                while writerInput.isReadyForMoreMediaData {
                    if let sampleBuffer = readerOutput.copyNextSampleBuffer() {
                        writerInput.append(sampleBuffer)
                    } else {
                        writerInput.markAsFinished()
                        continuation.resume()
                        break
                    }
                }
            }
        }
    }

    // Audio track işleme için ayrı fonksiyon
    private func processAudioTrack(
        writerInput: AVAssetWriterInput,
        readerOutput: AVAssetReaderTrackOutput
    ) async {
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "audioQueue", qos: .userInitiated)
            writerInput.requestMediaDataWhenReady(on: queue) { @Sendable in
                while writerInput.isReadyForMoreMediaData {
                    if let sampleBuffer = readerOutput.copyNextSampleBuffer() {
                        writerInput.append(sampleBuffer)
                    } else {
                        writerInput.markAsFinished()
                        continuation.resume()
                        break
                    }
                }
            }
        }
    }
    private func fixVideoOrientation(for track: AVAssetTrack) async throws
        -> CGAffineTransform
    {
        let transform = try await track.load(.preferredTransform)
        let size = try await track.load(.naturalSize)

        if transform.a == 0 && transform.b == 1.0 && transform.c == -1.0
            && transform.d == 0
        {
            // Portrait (90 derece saat yönünde döndürülmüş)
            return CGAffineTransform(rotationAngle: .pi / 2).translatedBy(
                x: 0,
                y: -size.width
            )
        } else if transform.a == 0 && transform.b == -1.0 && transform.c == 1.0
            && transform.d == 0
        {
            // PortraitUpsideDown (90 derece saat yönünün tersine döndürülmüş)
            return CGAffineTransform(rotationAngle: -(.pi / 2)).translatedBy(
                x: -size.height,
                y: 0
            )
        } else if transform.a == 1.0 && transform.b == 0 && transform.c == 0
            && transform.d == 1.0
        {
            // LandscapeRight (doğru oryantasyon, değişiklik yok)
            return CGAffineTransform.identity
        } else if transform.a == -1.0 && transform.b == 0 && transform.c == 0
            && transform.d == -1.0
        {
            // LandscapeLeft (180 derece döndürülmüş)
            return CGAffineTransform(rotationAngle: .pi).translatedBy(
                x: -size.width,
                y: -size.height
            )
        }

        // Bilinmeyen oryantasyon durumunda identity dönüşümü kullan
        return CGAffineTransform.identity
    }

    public func saveVideoToPhotos(videoURL: URL) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(
                atFileURL: videoURL
            )
        }
    }

    // Video boyutunu hesaplayan yardımcı fonksiyon
    public func estimateFileSize(videoBitrate: Int, audioBitrate: Int, durationInSeconds: Int) -> Double {
        let totalBitsPerSecond = videoBitrate + audioBitrate
        let totalBits = totalBitsPerSecond * durationInSeconds
        let totalBytes = totalBits / 8
        let totalMB = Double(totalBytes) / (1024 * 1024)
        return totalMB
    }
}
