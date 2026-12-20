import Combine
import Foundation
import WebKit

@MainActor
public final class WebKitDownloadManager: NSObject, DownloadManager, WKDownloadDelegate {
    private struct Transfer {
        let id: UUID
        // The app owns the download after WebKit hands it off from the tab.
        let download: WKDownload
        var stagingURL: URL?
        var observation: NSKeyValueObservation?
    }

    private let directory: URL?
    private let files = FileManager.default
    private let updates = CurrentValueSubject<[DownloadItem], Never>([])
    private var transfers: [ObjectIdentifier: Transfer] = [:]

    public var items: AnyPublisher<[DownloadItem], Never> { updates.eraseToAnyPublisher() }

    public init(directory: URL? = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first) {
        self.directory = directory
    }

    func track(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard transfers[key] == nil else { return }
        let id = UUID()
        let name = safeName(download.originalRequest?.url?.lastPathComponent ?? "")
        transfers[key] = Transfer(id: id, download: download)
        updates.value.insert(DownloadItem(id: id, filename: name, status: .active(progress: nil)), at: 0)
        download.delegate = self
        transfers[key]?.observation = download.progress.observe(\.fractionCompleted, options: [.initial, .new]) {
            [weak self] _, _ in
            Task { @MainActor [weak self] in self?.updateProgress(for: key) }
        }
    }

    public func download(
        _ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String
    ) async -> URL? {
        let key = ObjectIdentifier(download)
        guard let transfer = transfers[key] else { return nil }
        let filename = safeName(suggestedFilename)
        update(transfer.id, filename: filename, status: .active(progress: nil))

        if let response = response as? HTTPURLResponse, !(200...299).contains(response.statusCode) {
            fail(key, message: "The server returned HTTP \(response.statusCode).")
            return nil
        }
        guard let directory else {
            fail(key, message: "The Downloads folder is unavailable.")
            return nil
        }

        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            // A private destination keeps partial files out of the visible Downloads list.
            let staging = directory.appending(path: ".browser-download-\(transfer.id)", directoryHint: .isDirectory)
            try files.createDirectory(at: staging, withIntermediateDirectories: false)
            let file = staging.appending(component: filename)
            transfers[key]?.stagingURL = file
            return file
        } catch {
            fail(key, message: "Couldn’t prepare the download. \(error.localizedDescription)")
            return nil
        }
    }

    public func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        guard let transfer = transfers[key], let directory, let stagingURL = transfer.stagingURL else { return }
        do {
            let file = try moveToDownloads(stagingURL, directory: directory)
            finish(key, filename: file.lastPathComponent, status: .completed(fileURL: file))
        } catch {
            fail(key, message: "Couldn’t save the file. \(error.localizedDescription)")
        }
    }

    public func download(_ download: WKDownload, didFailWithError error: any Error, resumeData: Data?) {
        fail(ObjectIdentifier(download), message: error.localizedDescription)
    }

    private func updateProgress(for key: ObjectIdentifier) {
        guard let transfer = transfers[key] else { return }
        let progress = transfer.download.progress
        let fraction = progress.totalUnitCount > 0 ? min(1, max(0, progress.fractionCompleted)) : nil
        update(transfer.id, status: .active(progress: fraction))
    }

    private func fail(_ key: ObjectIdentifier, message: String) {
        finish(key, status: .failed(message: message))
    }

    private func finish(_ key: ObjectIdentifier, filename: String? = nil, status: DownloadItem.Status) {
        guard let transfer = transfers.removeValue(forKey: key) else { return }
        transfer.observation?.invalidate()
        if let file = transfer.stagingURL {
            try? files.removeItem(at: file.deletingLastPathComponent())
        }
        update(transfer.id, filename: filename, status: status)
    }

    private func update(_ id: UUID, filename: String? = nil, status: DownloadItem.Status) {
        guard let index = updates.value.firstIndex(where: { $0.id == id }) else { return }
        let filename = filename ?? updates.value[index].filename
        updates.value[index] = DownloadItem(id: id, filename: filename, status: status)
    }

    private func safeName(_ suggested: String) -> String {
        let separators = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        let cleaned = suggested.components(separatedBy: separators).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned.isEmpty ? "Download" : cleaned
    }

    private func moveToDownloads(_ source: URL, directory: URL) throws -> URL {
        let name = source.lastPathComponent as NSString
        let stem = name.deletingPathExtension
        let suffix = name.pathExtension.isEmpty ? "" : ".\(name.pathExtension)"
        var index = 1
        while true {
            let candidate = index == 1 ? name as String : "\(stem) (\(index))\(suffix)"
            let file = directory.appending(component: candidate)
            do {
                try files.moveItem(at: source, to: file)
                return file
            } catch CocoaError.fileWriteFileExists {
                index += 1
            }
        }
    }
}
