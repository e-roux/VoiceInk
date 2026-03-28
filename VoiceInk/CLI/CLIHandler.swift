import Foundation
import SwiftData

/// Handles `voiceink://` URL commands issued from the terminal CLI script.
///
/// URL scheme commands:
///   voiceink://toggle                              – start/stop recording
///   voiceink://dismiss                             – cancel recording
///   voiceink://transcribe?file=<path>&output=<path> – transcribe file, write text to output
///   voiceink://last?output=<path>                  – write last transcription to output
@MainActor
final class CLIHandler {
    static let shared = CLIHandler()

    // Path to write the next transcription result into (set by transcribe command).
    private var pendingOutputPath: String?

    private let lastTranscriptionURL: URL = {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("com.prakashjoshipax.VoiceInk")
            .appendingPathComponent("last-transcription.txt")
    }()

    private var transcriptionObserver: Any?

    private init() {
        transcriptionObserver = NotificationCenter.default.addObserver(
            forName: .transcriptionCompleted,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self, let transcription = notification.object as? Transcription else { return }
            self.handleTranscriptionCompleted(transcription)
        }
    }

    // MARK: - URL dispatch

    func handle(url: URL, engine: VoiceInkEngine, modelContext: ModelContext) {
        guard url.scheme == "voiceink" else { return }
        switch url.host {
        case "toggle":
            NotificationCenter.default.post(name: .toggleMiniRecorder, object: nil)
        case "dismiss":
            NotificationCenter.default.post(name: .dismissMiniRecorder, object: nil)
        case "transcribe":
            handleTranscribe(url: url, engine: engine, modelContext: modelContext)
        case "last":
            handleLast(url: url)
        default:
            break
        }
    }

    // MARK: - Commands

    private func handleTranscribe(url: URL, engine: VoiceInkEngine, modelContext: ModelContext) {
        guard
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
            let filePath = items.first(where: { $0.name == "file" })?.value,
            let outputPath = items.first(where: { $0.name == "output" })?.value
        else { return }

        pendingOutputPath = outputPath
        AudioTranscriptionManager.shared.startProcessing(
            url: URL(fileURLWithPath: filePath),
            modelContext: modelContext,
            engine: engine
        )
    }

    private func handleLast(url: URL) {
        guard
            let outputPath = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "output" })?.value
        else { return }

        guard let text = try? String(contentsOf: lastTranscriptionURL, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return }  // empty output → CLI detects timeout → "no history" error

        writeOutput(text, to: outputPath)
    }

    // MARK: - Transcription observer

    private func handleTranscriptionCompleted(_ transcription: Transcription) {
        let text = transcription.text

        // Persist for `voiceink last`
        let dir = lastTranscriptionURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? text.write(to: lastTranscriptionURL, atomically: true, encoding: .utf8)

        // Satisfy pending CLI `transcribe` command
        if let outputPath = pendingOutputPath {
            writeOutput(text, to: outputPath)
            pendingOutputPath = nil
        }
    }

    // MARK: - Helpers

    private func writeOutput(_ text: String, to path: String) {
        let content = text.hasSuffix("\n") ? text : text + "\n"
        try? content.write(toFile: path, atomically: true, encoding: .utf8)
    }
}
