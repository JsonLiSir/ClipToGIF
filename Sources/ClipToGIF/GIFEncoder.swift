import AVFoundation
import ImageIO
import UniformTypeIdentifiers

enum ClipError: LocalizedError {
    case invalidVideo, invalidRange, writeFailed
    var errorDescription: String? {
        switch self {
        case .invalidVideo: return AppLanguage.current.text("This video could not be read. Choose a file your Mac can play.")
        case .invalidRange: return AppLanguage.current.text("Choose valid start and end times.")
        case .writeFailed: return AppLanguage.current.text("Could not save the GIF. Check the destination and available disk space.")
        }
    }
}

enum GIFEncoder {
    static func write(source: URL, from start: Double, to end: Double, fps: Int,
                      longestEdge: Int, output: URL, progress: (Double) async -> Void) async throws {
        let asset = AVURLAsset(url: source)
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, start >= 0, end <= duration, end > start, fps > 0, longestEdge > 0 else {
            throw ClipError.invalidRange
        }
        // Finalize beside the destination so a failed export cannot damage an older file.
        let temporary = output.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let engines = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        if let engine = engines.first(where: FileManager.default.isExecutableFile(atPath:)) {
            try await encodeWithFFmpeg(engine, source: source, start: start, length: end - start,
                                       fps: fps, edge: longestEdge, output: temporary, progress: progress)
        } else {
            try await encodeNative(asset, start: start, end: end, fps: fps, longestEdge: longestEdge,
                                   temporary: temporary, progress: progress)
        }
        try Task.checkCancellation()
        if FileManager.default.fileExists(atPath: output.path) {
            _ = try FileManager.default.replaceItemAt(output, withItemAt: temporary)
        } else {
            try FileManager.default.moveItem(at: temporary, to: output)
        }
    }

    private static func encodeWithFFmpeg(_ executable: String, source: URL, start: Double, length: Double,
                                         fps: Int, edge: Int, output: URL, progress: (Double) async -> Void) async throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        // One palette for the whole animation keeps colors consistent between frames.
        let filter = "[0:v:0]trim=duration=\(length),setpts=PTS-STARTPTS,fps=\(fps):round=up," +
            "scale='min(\(edge),iw)':'min(\(edge),ih)':force_original_aspect_ratio=decrease:flags=lanczos," +
            "split[a][b];[a]palettegen[p];[b][p]paletteuse=dither=sierra2_4a[out]"
        process.arguments = ["-nostdin", "-hide_banner", "-loglevel", "error", "-progress", "pipe:1",
                             "-ss", String(start), "-i", source.path, "-filter_complex", filter,
                             "-map", "[out]", "-loop", "0", "-y", output.path]
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        try await withTaskCancellationHandler {
            var lastError = ""
            for try await line in pipe.fileHandleForReading.bytes.lines {
                if line.hasPrefix("out_time_us="), let us = Double(line.dropFirst(12)) {
                    await progress(min(0.99, max(0, us / 1_000_000 / length)))
                } else if !line.contains("=") { lastError = String(line.suffix(300)) }
            }
            process.waitUntilExit()
            try Task.checkCancellation()
            guard process.terminationStatus == 0,
                  let gif = CGImageSourceCreateWithURL(output as CFURL, nil), CGImageSourceGetCount(gif) > 0 else {
                throw NSError(domain: "ClipToGIF", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: [AppLanguage.current.text("Could not generate frames for this selection."), lastError].filter { !$0.isEmpty }.joined(separator: "\n")])
            }
            await progress(1)
        } onCancel: {
            if process.isRunning { process.terminate() }
        }
    }

    private static func encodeNative(_ asset: AVURLAsset, start: Double, end: Double, fps: Int,
                                     longestEdge: Int, temporary: URL, progress: (Double) async -> Void) async throws {
        let count = max(1, Int(ceil((end - start) * Double(fps) - 0.0000001)))
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: longestEdge, height: longestEdge)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        guard let target = CGImageDestinationCreateWithURL(temporary as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw ClipError.writeFailed
        }
        CGImageDestinationSetProperties(target, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        var ticks = 0
        for index in 0..<count {
            try Task.checkCancellation()
            let time = start + Double(index) / Double(fps)
            let frame = try await generator.image(at: CMTime(seconds: time, preferredTimescale: 60000)).image
            // GIF delay is in hundredths. Round cumulative time to avoid drift.
            let elapsed = min(end - start, Double(index + 1) / Double(fps))
            let nextTicks = Int((elapsed * 100).rounded())
            let delay = Double(max(1, nextTicks - ticks)) / 100
            ticks = nextTicks
            CGImageDestinationAddImage(target, frame, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
            await progress(Double(index + 1) / Double(count))
        }
        guard CGImageDestinationFinalize(target) else { throw ClipError.writeFailed }
    }
}
