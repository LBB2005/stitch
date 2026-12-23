import Foundation
import PDFKit

struct JobOptions: Sendable {
    var ocr: Bool
    var shrink: Bool
    var targetBytes: Int64
    var stripLocation: Bool
    var folder: URL
    /// The output name without extension; a folder's name when there are several outputs.
    var baseName: String
}

struct JobProgress: Sendable, Equatable {
    var message: String
    /// nil shows an indeterminate spinner.
    var fraction: Double?
}

typealias ProgressHandler = @Sendable (JobProgress) -> Void

/// What the Done screen shows.
struct JobResult: Sendable {
    struct Shrink: Sendable {
        let before: Int64
        let after: Int64
        let dpi: Int
    }

    /// The output didn't fit even at 150 DPI; it can still be split into parts.
    struct OverLimit: Sendable {
        let best: URL
        let bestBytes: Int64
        let target: Int64
        let baseName: String
        let folder: URL
        /// The image resolution of `best`, or nil when it's the full-quality file itself.
        var dpi: Int? = 150
        /// The full-quality file that was saved.
        var saved: URL?
    }

    var title: String
    var outputs: [URL]
    var pageCount: Int?
    var bytes: Int64
    var searchable = false
    var shrink: Shrink?
    var overLimit: OverLimit?
    var skipped: [String] = []
    var note: String?
}

/// Every job, start to finish. Runs off the main thread; reads inputs, writes new files only.
enum Pipeline {
    // MARK: merge

    /// Turns every file into a PDF Stitch can take pages from: PDFs as they are, images, CSVs and Office
    /// files converted into the work folder. Files that can't be used are in `skipped`, as "name (reason)".
    static func prepare(_ files: [InputFile], workDir: URL, progress: ProgressHandler) async throws
        -> (prepared: [UUID: PreparedFile], skipped: [UUID: String]) {
        var prepared: [UUID: PreparedFile] = [:]
        var skipped: [UUID: String] = [:]
        for (n, file) in files.enumerated() {
            try Task.checkCancellation()
            progress(JobProgress(message: "Preparing \(file.name)…", fraction: Double(n) / Double(files.count)))
            do {
                let url: URL
                switch file.kind {
                case .pdf:
                    url = file.url
                case .image:
                    url = workDir.appendingPathComponent("image-\(file.id.uuidString).pdf")
                    try ImageConverter.writePDF(images: [file.url], to: url)
                case .csv:
                    url = workDir.appendingPathComponent("csv-\(file.id.uuidString).pdf")
                    try CSVConverter.writePDF(from: file.url, to: url)
                case .word, .powerpoint, .excel:
                    guard OfficeConverter.isInstalled else {
                        skipped[file.id] = "\(file.name) (needs LibreOffice)"
                        continue
                    }
                    url = try await OfficeConverter.convert(file.url, workDir: workDir, fitSheetsToWidth: file.kind == .excel)
                }
                let doc = try PDFTools.open(url, name: file.name)
                guard doc.pageCount > 0 else {
                    skipped[file.id] = "\(file.name) (no pages)"
                    continue
                }
                prepared[file.id] = PreparedFile(fileID: file.id, pdfURL: url, pageCount: doc.pageCount, title: file.baseName)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                skipped[file.id] = "\(file.name) (\(reason(error)))"
            }
        }
        return (prepared, skipped)
    }

    static func merge(pages: [PageRef], sources: [UUID: PreparedFile], options: JobOptions, workDir: URL,
                      skipped: [String], progress: @escaping ProgressHandler) throws -> JobResult {
        progress(JobProgress(message: "Merging \(pages.count) pages…", fraction: nil))
        let merged = workDir.appendingPathComponent("merged-\(UUID().uuidString).pdf")
        let outline = try PDFTools.assemble(pages, sources: sources, to: merged)
        let final = try finalizePDF(merged, outline: outline, options: options, workDir: workDir, progress: progress)
        try Task.checkCancellation()
        let dest = try OutputNaming.moveIntoPlace(final.url, in: options.folder, base: options.baseName, ext: "pdf")

        let fileCount = Set(pages.map(\.fileID)).count
        var result = JobResult(title: fileCount == 1 ? "Saved 1 file as PDF" : "Merged \(fileCount) files",
                               outputs: [dest], pageCount: final.pages, bytes: PDFTools.size(dest))
        result.searchable = final.searchable
        result.shrink = final.shrink
        result.overLimit = final.overLimit(options, savedAs: dest)
        result.skipped = skipped
        return result
    }

    // MARK: convert

    static func convertToJPEG(_ files: [InputFile], options: JobOptions, progress: ProgressHandler) throws -> JobResult {
        let images = files.filter { $0.kind == .image(jpeg: false) }
        // A multi-page TIFF makes one JPEG per page.
        let pages = images.map { ImageConverter.pageCount($0.url) }
        let folder = try outputFolder(count: pages.reduce(0, +), options: options)
        var outputs: [URL] = []
        var failed: [(name: String, error: Error)] = []
        do {
            for (n, file) in images.enumerated() {
                progress(JobProgress(message: "Converting \(file.name)…", fraction: Double(n) / Double(images.count)))
                let base = images.count == 1 ? options.baseName : file.baseName
                var mine: [URL] = []
                do {
                    for page in 0..<pages[n] {
                        try Task.checkCancellation()
                        // Written aside and moved into place: writing straight to the chosen name would replace a
                        // file another job (the menu bar and Combine can run at once) put there in the meantime.
                        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("stitch-\(UUID().uuidString).jpg")
                        defer { try? FileManager.default.removeItem(at: temp) }
                        try ImageConverter.writeJPEG(from: file.url, page: page, to: temp, stripLocation: options.stripLocation)
                        try Task.checkCancellation()
                        let name = pages[n] == 1 ? base : "\(base) page \(page + 1)"
                        mine.append(try OutputNaming.moveIntoPlace(temp, in: folder, base: name, ext: "jpg"))
                    }
                    outputs += mine
                } catch is CancellationError {
                    outputs += mine
                    throw CancellationError()
                } catch {
                    // This file is left out (with any pages of it already saved); the others still convert.
                    for url in mine { try? FileManager.default.removeItem(at: url) }
                    failed.append((file.name, error))
                }
            }
        } catch is CancellationError {
            discard(outputs, folder: folder, options: options)
            throw CancellationError()
        }
        if outputs.isEmpty, let first = failed.first {
            discard([], folder: folder, options: options)
            throw first.error
        }
        let converted = images.count - failed.count
        var result = JobResult(title: converted == 1 ? "Converted 1 image" : "Converted \(converted) images",
                               outputs: outputs, bytes: outputs.reduce(0) { $0 + PDFTools.size($1) })
        result.skipped = failed.map { "\($0.name) (\(reason($0.error)))" }
        let jpegs = files.filter { $0.kind == .image(jpeg: true) }.count
        let others = files.count - images.count - jpegs
        result.note = [jpegs > 0 ? "\(jpegs) already JPEG" : nil, others > 0 ? "\(others) not an image" : nil]
            .compactMap { $0 }.joined(separator: " · ").nilIfEmpty.map { "Left out: \($0)" }
        if options.stripLocation { result.note = [result.note, "Location removed"].compactMap { $0 }.joined(separator: " · ") }
        return result
    }

    static func convertToPDF(_ files: [InputFile], combine: Bool, options: JobOptions, workDir: URL,
                             progress: @escaping ProgressHandler) throws -> JobResult {
        let images = files.filter(\.kind.isImage)
        if combine || images.count == 1 {
            progress(JobProgress(message: "Making a PDF of \(images.count == 1 ? "1 image" : "\(images.count) images")…", fraction: nil))
            let temp = workDir.appendingPathComponent("images-\(UUID().uuidString).pdf")
            try ImageConverter.writePDF(images: images.map(\.url), to: temp)
            let final = try finalizePDF(temp, outline: [], options: options, workDir: workDir, progress: progress)
            try Task.checkCancellation()
            let dest = try OutputNaming.moveIntoPlace(final.url, in: options.folder, base: options.baseName, ext: "pdf")
            var result = JobResult(title: images.count == 1 ? "Converted 1 image" : "Combined \(images.count) images",
                                   outputs: [dest], pageCount: final.pages, bytes: PDFTools.size(dest))
            result.searchable = final.searchable
            result.shrink = final.shrink
            result.overLimit = final.overLimit(options, savedAs: dest)
            return result
        }

        let folder = try outputFolder(count: images.count, options: options)
        var outputs: [URL] = []
        var searchable = true
        var overs: [(name: String, over: JobResult.OverLimit)] = []
        var shrinks: [JobResult.Shrink] = []
        var failed: [(name: String, error: Error)] = []
        do {
            for (n, file) in images.enumerated() {
                try Task.checkCancellation()
                progress(JobProgress(message: "Converting \(file.name)…", fraction: Double(n) / Double(images.count)))
                let temp = workDir.appendingPathComponent("image-\(UUID().uuidString).pdf")
                let final: Finalized
                do {
                    try ImageConverter.writePDF(images: [file.url], to: temp)
                    final = try finalizePDF(temp, outline: [], options: options, workDir: workDir) { _ in }
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // This file is left out; the others still convert.
                    failed.append((file.name, error))
                    continue
                }
                searchable = searchable && final.searchable
                try Task.checkCancellation()
                let dest = try OutputNaming.moveIntoPlace(final.url, in: folder, base: file.baseName, ext: "pdf")
                outputs.append(dest)
                var own = options
                own.baseName = dest.deletingPathExtension().lastPathComponent
                own.folder = folder
                if let over = final.overLimit(own, savedAs: dest) { overs.append((dest.lastPathComponent, over)) }
                if let shrink = final.shrink { shrinks.append(shrink) }
            }
        } catch is CancellationError {
            discard(outputs, folder: folder, options: options)
            throw CancellationError()
        }
        if outputs.isEmpty, let first = failed.first {
            discard([], folder: folder, options: options)
            throw first.error
        }
        var result = JobResult(title: outputs.count == 1 ? "Converted 1 image" : "Converted \(outputs.count) images",
                               outputs: outputs, pageCount: outputs.count,
                               bytes: outputs.reduce(0) { $0 + PDFTools.size($1) })
        result.skipped = failed.map { "\($0.name) (\(reason($0.error)))" }
        result.searchable = options.ocr && searchable
        // Each file was shrunk on its own: report what was shrunk, and what's still over the limit (Split takes
        // one file, so it's offered when one is).
        if let lowest = shrinks.map(\.dpi).min() {
            result.shrink = JobResult.Shrink(before: shrinks.reduce(0) { $0 + $1.before },
                                             after: shrinks.reduce(0) { $0 + $1.after }, dpi: lowest)
        }
        if overs.count == 1 {
            result.overLimit = overs[0].over
        } else if !overs.isEmpty {
            result.note = "Still over \(ByteSize.string(options.targetBytes)): " + overs.map(\.name).joined(separator: ", ")
        }
        return result
    }

    // MARK: split

    static func split(_ over: JobResult.OverLimit, progress: ProgressHandler) throws -> JobResult {
        progress(JobProgress(message: "Splitting into parts under \(ByteSize.string(over.target))…", fraction: nil))
        let parts = try PDFShrinker.split(over.best, target: over.target, folder: over.folder, base: over.baseName)
        var result = JobResult(title: "Split into \(parts.count) parts", outputs: parts,
                               bytes: parts.reduce(0) { $0 + PDFTools.size($1) })
        let tooBig = parts.filter { PDFTools.size($0) > over.target }.count
        result.note = tooBig > 0
            ? "\(tooBig) part\(tooBig == 1 ? " is" : "s are") a single page that's still over \(ByteSize.string(over.target))."
            : "Each part is under \(ByteSize.string(over.target)), \(over.dpi.map { "images at \($0) DPI" } ?? "at full quality")."
        return result
    }

    // MARK: finishing a PDF

    struct Finalized {
        var url: URL
        var pages: Int
        var searchable: Bool
        var shrink: JobResult.Shrink?
        /// The copy to offer for splitting when the result is over the limit: the smallest shrink step, or
        /// the full-quality file itself (`dpi` nil) when shrinking made it no smaller.
        var best: (url: URL, bytes: Int64, dpi: Int?)?

        /// `dest` is where the full-quality file was saved, for when it's the one offered.
        func overLimit(_ options: JobOptions, savedAs dest: URL? = nil) -> JobResult.OverLimit? {
            best.map { best in
                JobResult.OverLimit(best: best.url == url ? dest ?? url : best.url, bestBytes: best.bytes,
                                    target: options.targetBytes, baseName: options.baseName, folder: options.folder,
                                    dpi: best.dpi, saved: dest)
            }
        }
    }

    /// OCR, then shrink-to-fit, then bookmarks — in that order because redrawing drops bookmarks.
    /// If even the smallest allowed step is over the limit, the full-quality file is kept and the small
    /// one is offered for splitting.
    static func finalizePDF(_ src: URL, outline: [OutlineEntry], options: JobOptions, workDir: URL,
                            progress: @escaping ProgressHandler) throws -> Finalized {
        var current = src
        var result = Finalized(url: src, pages: 0, searchable: false)

        if options.ocr {
            let out = workDir.appendingPathComponent("ocr-\(UUID().uuidString).pdf")
            try OCRService.makeSearchable(current, to: out) { n, total in
                progress(JobProgress(message: "Reading text · page \(n) of \(total)", fraction: Double(n - 1) / Double(total)))
            }
            current = out
        }

        if options.shrink {
            let before = PDFTools.size(current)
            let outcome = try PDFShrinker.fit(current, target: Int64(Double(options.targetBytes) * 0.98), workDir: workDir) { step in
                progress(JobProgress(message: "Shrinking to fit \(ByteSize.string(options.targetBytes)) · images at \(step.dpi) DPI", fraction: nil))
            }
            switch outcome {
            case .fits:
                break
            case .shrunk(let url, let step):
                current = url
                result.shrink = JobResult.Shrink(before: before, after: PDFTools.size(url), dpi: step.dpi)
            case .tooBig(let best, let step):
                result.best = (best, PDFTools.size(best), step.dpi)
            }
        }

        if !outline.isEmpty {
            let out = workDir.appendingPathComponent("outlined-\(UUID().uuidString).pdf")
            try PDFTools.addOutline(outline, to: current, writingTo: out)
            current = out
            if let shrink = result.shrink {
                result.shrink = JobResult.Shrink(before: shrink.before, after: PDFTools.size(out), dpi: shrink.dpi)
            }
        }

        let doc = try PDFTools.open(current)
        result.url = current
        if let best = result.best {
            // Shrink aims for 98% of the limit, so the full-quality file can fit after all; and a redraw that
            // came out bigger is never offered in its place.
            let full = PDFTools.size(current)
            if full <= options.targetBytes {
                result.best = nil
            } else if best.bytes >= full {
                result.best = (current, full, nil)
            }
        }
        result.pages = doc.pageCount
        result.searchable = OCRService.pagesNeedingOCR(doc, url: current).isEmpty
        return result
    }

    // MARK: helpers

    /// Several outputs go into a new folder named after the output name; one goes straight into the folder.
    /// The folder is this job's alone: if another job made one with the same name in between, the next free
    /// name is taken, so a cancelled job deleting its folder never deletes another job's.
    private static func outputFolder(count: Int, options: JobOptions) throws -> URL {
        guard count > 1 else { return options.folder }
        var taken = Set<URL>()
        while true {
            let folder = OutputNaming.uniqueURL(in: options.folder, base: options.baseName, ext: nil) {
                taken.contains($0) || FileManager.default.fileExists(atPath: $0.path)
            }
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
                return folder
            } catch let error as CocoaError where error.code == .fileWriteFileExists && taken.count < 100 {
                taken.insert(folder)
            }
        }
    }

    /// A job cancelled after it already finished (its result reached the caller too late) takes back the
    /// files that result saved, and any folder it made for them, as a job cancelled mid-run does.
    static func discard(_ result: JobResult, options: JobOptions) {
        let folders = Set(result.outputs.map { $0.deletingLastPathComponent() })
        discard(result.outputs, folder: options.folder, options: options)
        for folder in folders { discard([], folder: folder, options: options) }
    }

    /// A cancelled job takes back what it saved: the outputs it wrote, and the folder it made for them
    /// (only if nothing else ended up in it). Never touches anything it didn't write.
    private static func discard(_ outputs: [URL], folder: URL, options: JobOptions) {
        let fm = FileManager.default
        for url in outputs { try? fm.removeItem(at: url) }
        guard folder.standardizedFileURL != options.folder.standardizedFileURL,
              (try? fm.contentsOfDirectory(atPath: folder.path))?.isEmpty == true else { return }
        try? fm.removeItem(at: folder)
    }

    static func reason(_ error: Error) -> String {
        if let pdf = error as? PDFTools.Failure, case .locked = pdf { return "password-protected" }
        if error is OfficeConverter.Failure { return "LibreOffice couldn't convert it" }
        if let csv = error as? CSVConverter.Failure, case .empty = csv { return "no rows" }
        return "couldn't be read"
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
