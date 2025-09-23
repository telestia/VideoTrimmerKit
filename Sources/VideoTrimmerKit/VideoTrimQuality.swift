//
//  File.swift
//  VideoTrimmerKit
//
//  Created by Harun SUBAŞI on 23.09.2025.
//

import Foundation
import AVFoundation

public enum VideoTrimQuality {
    case small  // 480p, düşük bitrate
    case medium  // medium
    case balanced  // 720p, orta bitrate
    case good  // 1080p, yüksek bitrate
    case original  // Orijinal çözünürlük korunur
    case custom(videoBitrate: Int, audioBitrate: Int)

    public var preset: String {
        switch self {
        case .small:
            return AVAssetExportPreset640x480
        case .medium:
            return AVAssetExportPresetMediumQuality
        case .balanced:
            return AVAssetExportPreset1280x720
        case .good:
            return AVAssetExportPreset1920x1080
        case .original:
            return AVAssetExportPresetPassthrough
        case .custom:
            return AVAssetExportPresetPassthrough
        }
    }
}
