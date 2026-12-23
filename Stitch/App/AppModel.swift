import AppKit
import Observation
import SwiftUI

/// Everything the panel shows, and every action it can take.
@MainActor
@Observable
final class AppModel {
    enum Screen: Hashable { case home, arrange, working, done, settings }
    enum OrderMode { case smart, added }
    enum Banner: Equatable {
        case libreOffice
        case error(String)
    }
    struct DropIndicator: Equatable {
        let targetID: String
        let before: Bool
    }

    let prefs: Preferences
    @ObservationIgnored weak var panel: PanelController?

    private(set) var files: [InputFile] = []
    private(set) var screen: Screen = .home
    /// Direction of the last screen change, for the slide.
    private(set) var forward = true
    /// Files being dragged over the menu bar icon or the panel ("Release to add N files").
    var dropHover: Int?
    private(set) var orderMode: OrderMode = .smart
    private(set) var series: SeriesInfo?
    private(set) var arrangement = Arrangement(items: [])
    /// The files (and their page counts) `arrangement` was built for, so Back and Merge again can carry it over.
    @ObservationIgnored private var arrangedFiles: [UUID: Int] = [:]
    /// The order mode `arrangement` was laid out in: a different one chosen on Home since reorders the grid.
    @ObservationIgnored private var arrangedOrder: OrderMode = .smart
    private(set) var prepared: [UUID: PreparedFile] = [:]
    private(set) var skipped: [UUID: String] = [:]
    private(set) var outputName = ""
    /// A folder chosen with Save to… for this job only; nil uses the default from Settings.
    private(set) var oneOffFolder: URL?
    private(set) var progress = JobProgress(message: "", fraction: nil)
    private(set) var result: JobResult?
    var banner: Banner?
    private(set) var toast: String?
    /// Bumped when the filename field should take focus with its name selected.
    private(set) var focusToken = 0
    private(set) var draggingTileID: String?
    private(set) var dropIndicator: DropIndicator?

    @ObservationIgnored private var nameEdited = false
    @ObservationIgnored private var returnScreen: Screen = .home
    @ObservationIgnored private var job: Task<Void, Never>?
    /// The running job's id. A cancelled or replaced job no longer matches, so its late progress and its
    /// completion are ignored and can't touch the screen of the job that runs now.
    @ObservationIgnored private var jobID: UUID?
    @ObservationIgnored private var workDir: URL?
    /// The last run's folder, kept while its over-limit result can still be split.
    @ObservationIgnored private var keptRunDir: URL?
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    init(prefs: Preferences) {
        self.prefs = prefs
    }

    // MARK: derived

    /// Files in merge order: by series number when a series was found (and not switched off), else as added.
    var orderedFiles: [InputFile] {
        guard orderMode == .smart, let series, series.order.count == files.count else { return files }
        return series.order.map { files[$0] }
    }

    var totalBytes: Int64 { files.reduce(0) { $0 + $1.bytes } }
    var destination: URL { oneOffFolder ?? prefs.saveFolder }
    var destinationName: String { FileManager.default.displayName(atPath: destination.path) }

    var canMerge: Bool {
        files.contains { $0.kind.isPDF || $0.kind.isImage || $0.kind == .csv || ($0.kind.isOffice && OfficeConverter.isInstalled) }
    }
    var canConvertToJPEG: Bool { files.contains { $0.kind == .image(jpeg: false) } }
    var canConvertToPDF: Bool { files.contains(where: \.kind.isImage) }
    var imageCount: Int { files.filter(\.kind.isImage).count }

    var orderLabel: String {
        guard let series else { return "Order added" }
        return orderMode == .smart ? series.label : "Order added"
    }

    /// Followed in the row by the limit menu: "6.8 MB · already under [30 MB]", "48 MB → under [30 MB]".
    var shrinkCaption: String {
        let total = totalBytes
        return total <= prefs.targetBytes
            ? "\(ByteSize.string(total)) · already under"
            : "\(ByteSize.string(total)) → under"
    }

    // MARK: files

    func add(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard screen != .working else { return showToast(Self.busyMessage) }
        if screen == .done { startOver() }
        var known = Set(files.map(\.url.standardizedFileURL))
        var unsupported = 0
        var added = 0
        var duplicates = 0
        let expanded = urls.flatMap(Self.expandingFolders)
        for url in expanded {
            guard known.insert(url.standardizedFileURL).inserted else {
                duplicates += 1
                continue
            }
            guard let file = InputFile.load(url) else {
                unsupported += 1
                continue
            }
            files.append(file)
            added += 1
        }
        // Every drop says something when it adds nothing.
        if unsupported > 0 {
            showToast(unsupported == 1 ? "Skipped 1 file Stitch can't use" : "Skipped \(unsupported) files Stitch can't use")
        } else if added == 0, expanded.isEmpty {
            showToast(urls.count == 1 ? "Nothing in that folder Stitch can use" : "Nothing there Stitch can use")
        } else if added == 0, duplicates > 0 {
            showToast(duplicates == 1 ? "That file is already in the list" : "Those files are already in the list")
        }
        if files.contains(where: \.kind.isOffice), !OfficeConverter.isInstalled, !prefs.libreOfficeNoticeShown {
            banner = .libreOffice
            prefs.libreOfficeNoticeShown = true
        }
        filesChanged()
        if added > 0 {
            if screen != .home { go(.home, forward: false) }
            focusToken += 1
        }
    }

    func add(_ providers: [NSItemProvider]) {
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = await Self.loadURL(provider) { urls.append(url) }
            }
            add(urls)
        }
    }

    func remove(_ file: InputFile) {
        files.removeAll { $0.id == file.id }
        filesChanged()
    }

    private func filesChanged() {
        series = SmartOrder.series(in: files.map(\.baseName))
        let ids = Set(files.map(\.id))
        prepared = prepared.filter { ids.contains($0.key) }
        skipped = skipped.filter { ids.contains($0.key) }
        if files.isEmpty {
            nameEdited = false
            outputName = ""
            oneOffFolder = nil
            orderMode = .smart
            if banner == .libreOffice { banner = nil }
        } else if !nameEdited {
            suggestName()
        }
    }

    private func suggestName() {
        outputName = OutputNaming.suggestion(baseNames: orderedFiles.map(\.baseName),
                                             series: orderMode == .smart ? series : nil)
    }

    func setName(_ name: String) {
        guard name != outputName else { return }
        outputName = name
        nameEdited = true
    }

    func setOrderMode(_ mode: OrderMode) {
        guard mode != orderMode else { return }
        orderMode = mode
        if !nameEdited { suggestName() }
        if screen == .arrange { rebuildArrangementKeepingRemovals() }
    }

    // MARK: navigation

    func go(_ screen: Screen, forward: Bool = true) {
        guard screen != self.screen else { return }
        self.forward = forward
        self.screen = screen
    }

    @ObservationIgnored private var settingsReturn: Screen = .home

    func openSettings() {
        guard screen != .settings, screen != .working else { return }
        settingsReturn = screen
        go(.settings)
    }

    /// Escape and the back arrows. Returns false when there is nowhere to go back to.
    @discardableResult
    func back() -> Bool {
        switch screen {
        case .arrange: go(.home, forward: false)
        case .settings: go(settingsReturn, forward: false)
        default: return false
        }
        return true
    }

    // MARK: dialogs

    func chooseFiles() {
        let urls: [URL] = panel?.runModal {
            let open = NSOpenPanel()
            open.allowsMultipleSelection = true
            open.canChooseDirectories = false
            open.allowedContentTypes = FileKind.pickerTypes
            open.prompt = "Add"
            open.message = "Choose PDFs, photos, Word, PowerPoint, Excel or CSV files"
            return open.runModal() == .OK ? open.urls : []
        } ?? []
        add(urls)
    }

    /// Save to…: a Finder save dialog for this one job's name and folder.
    func chooseSaveLocation() {
        panel?.runModal {
            let save = NSSavePanel()
            save.nameFieldStringValue = outputName
            save.directoryURL = destination
            save.canCreateDirectories = true
            save.prompt = "Choose"
            save.message = "Stitch saves here this time and never replaces an existing file."
            if save.runModal() == .OK, let url = save.url {
                oneOffFolder = url.deletingLastPathComponent()
                setName(url.lastPathComponent)
            }
        }
    }

    func useFolder(_ folder: URL?) {
        oneOffFolder = folder.flatMap { $0.standardizedFileURL == prefs.saveFolder.standardizedFileURL ? nil : $0 }
    }

    func chooseFolder(asDefault: Bool) {
        panel?.runModal {
            let open = NSOpenPanel()
            open.canChooseDirectories = true
            open.canChooseFiles = false
            open.canCreateDirectories = true
            open.directoryURL = asDefault ? prefs.saveFolder : destination
            open.prompt = "Choose"
            if open.runModal() == .OK, let url = open.url {
                if asDefault { prefs.saveFolder = url } else { useFolder(url) }
            }
        }
    }

    // MARK: merge

    func startMerge() {
        guard canMerge, screen == .home else { return }
        let missing = orderedFiles.filter { prepared[$0.id] == nil }
        guard !missing.isEmpty else { return showArrange() }
        guard let work = ensureWorkDir() else { return }
        run(message: "Preparing…") { progress in
            try await Pipeline.prepare(missing, workDir: work, progress: progress)
        } done: { [weak self] value in
            guard let self else { return }
            prepared.merge(value.prepared) { $1 }
            skipped.merge(value.skipped) { $1 }
            // A file left out last time and prepared on this retry (LibreOffice installed since) isn't left out now.
            for id in value.prepared.keys { skipped[id] = nil }
            if orderedFiles.allSatisfy({ prepared[$0.id] == nil }) {
                fail(message: "None of these files could be used: " + skipped.values.sorted().joined(separator: ", "))
            } else {
                showArrange()
            }
        }
    }

    /// Back and Merge again keeps what was done on Arrange: removed pages stay removed and the custom order stays,
    /// for the files still there; files added since go at the end. If the order was switched on Home in the
    /// meantime, the grid takes that order instead (still without the removed pages), as switching it on Arrange does.
    private func showArrange() {
        if orderMode == arrangedOrder {
            let usable = usableFiles
            arrangement = arrangement.keeping(files: usable, builtFrom: arrangedFiles)
            noteArranged(usable)
        } else {
            rebuildArrangementKeepingRemovals()
        }
        go(.arrange)
        focusToken += 1
    }

    /// The prepared files in order, with their page counts: what the grid is built from.
    private var usableFiles: [(id: UUID, pageCount: Int)] {
        orderedFiles.compactMap { file in prepared[file.id].map { (id: file.id, pageCount: $0.pageCount) } }
    }

    /// A new order mode: the default order for it, without the pages removed so far. Only files the grid was
    /// built for (with the same page count) can have removed pages; any other file comes in whole.
    private func rebuildArrangementKeepingRemovals() {
        let usable = usableFiles
        var removed = Set<PageRef>()
        let kept = Set(arrangement.pages)
        for file in usable where arrangedFiles[file.id] == file.pageCount {
            for i in 0..<file.pageCount where !kept.contains(PageRef(fileID: file.id, index: i)) {
                removed.insert(PageRef(fileID: file.id, index: i))
            }
        }
        arrangement = Arrangement(files: usable, removed: removed)
        noteArranged(usable)
    }

    private func noteArranged(_ usable: [(id: UUID, pageCount: Int)]) {
        arrangedFiles = Dictionary(usable.map { ($0.id, $0.pageCount) }, uniquingKeysWith: { $1 })
        arrangedOrder = orderMode
    }

    func merge() {
        let pages = arrangement.pages
        guard !pages.isEmpty, let work = makeRunDir() else { return }
        let sources = prepared, options = jobOptions()
        let skippedNames = orderedFiles.compactMap { skipped[$0.id] }
        run(message: "Merging…") { progress in
            do {
                return try Pipeline.merge(pages: pages, sources: sources, options: options, workDir: work,
                                          skipped: skippedNames, progress: progress)
            } catch {
                Workspace.remove(work)
                throw error
            }
        } done: { [weak self] in self?.finishRun($0, in: work) }
    }

    // MARK: arrange

    func removeTile(_ id: String) {
        withAnimation(.snappy(duration: 0.2)) { arrangement.remove(id) }
    }

    func expand(_ fileID: UUID) {
        withAnimation(.snappy(duration: 0.25)) { arrangement.expand(fileID) }
    }

    func collapse(_ fileID: UUID) {
        withAnimation(.snappy(duration: 0.25)) { arrangement.collapse(fileID) }
    }

    func toggleExpandAll() {
        withAnimation(.snappy(duration: 0.25)) {
            if arrangement.hasStacks { arrangement.expandAll() } else { arrangement.collapseAll() }
        }
    }

    func beginTileDrag(_ id: String) {
        draggingTileID = id
    }

    func updateDrop(over targetID: String, before: Bool) {
        guard let dragging = draggingTileID, dragging != targetID else {
            dropIndicator = nil
            return
        }
        let indicator = DropIndicator(targetID: targetID, before: before)
        if dropIndicator != indicator { dropIndicator = indicator }
    }

    func clearDrop(over targetID: String) {
        if dropIndicator?.targetID == targetID { dropIndicator = nil }
    }

    func performDrop() -> Bool {
        defer {
            draggingTileID = nil
            dropIndicator = nil
        }
        guard let dragging = draggingTileID, let indicator = dropIndicator else { return false }
        withAnimation(.snappy(duration: 0.25)) {
            arrangement.move(dragging, to: indicator.targetID, before: indicator.before)
        }
        return true
    }

    // MARK: convert

    func convertToJPEG() {
        guard canConvertToJPEG, screen == .home else { return }
        let files = orderedFiles, options = jobOptions()
        run(message: "Converting…") { progress in
            try Pipeline.convertToJPEG(files, options: options, progress: progress)
        } done: { [weak self] in self?.finish($0) }
    }

    func convertToPDF() {
        guard canConvertToPDF, screen == .home, let work = makeRunDir() else { return }
        let files = orderedFiles, options = jobOptions(), combine = prefs.combineImages
        run(message: "Converting…") { progress in
            do {
                return try Pipeline.convertToPDF(files, combine: combine, options: options, workDir: work, progress: progress)
            } catch {
                Workspace.remove(work)
                throw error
            }
        } done: { [weak self] in self?.finishRun($0, in: work) }
    }

    func splitIntoParts() {
        guard let over = result?.overLimit, let original = over.saved ?? result?.outputs.first else { return }
        run(message: "Splitting…") { progress in
            try Pipeline.split(over, progress: progress)
        } done: { [weak self] value in
            var value = value
            value.note = [value.note, "Full-quality copy kept as \(original.lastPathComponent)"].compactMap { $0 }.joined(separator: "\n")
            // Split was what the over-limit copy was kept for.
            Workspace.remove(self?.keptRunDir)
            self?.keptRunDir = nil
            self?.finish(value)
        }
    }

    // MARK: jobs

    private func jobOptions() -> JobOptions {
        JobOptions(ocr: prefs.ocr, shrink: prefs.shrink, targetBytes: prefs.targetBytes,
                   stripLocation: prefs.stripLocation, folder: destination,
                   baseName: OutputNaming.baseName(of: outputName))
    }

    /// The session's work folder, where prepared files stay until Start Over.
    var workFolder: URL? { workDir }

    /// A folder of its own for one run's in-between files (merged, OCR'd, shrunk copies), so they go when the run
    /// is over instead of piling up in the work folder until Start Over. Nil while a job is running (it wouldn't start).
    private func makeRunDir() -> URL? {
        guard screen != .working, let work = ensureWorkDir() else { return nil }
        Workspace.remove(keptRunDir)
        keptRunDir = nil
        let dir = work.appendingPathComponent("run-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            return dir
        } catch {
            fail(message: "Couldn't create a temporary folder: \(error.localizedDescription)")
            return nil
        }
    }

    /// The run is over and its output is in place: its folder goes, unless the result is over the size limit,
    /// since Split reads the best copy from there.
    private func finishRun(_ value: JobResult, in dir: URL) {
        if value.overLimit != nil { keptRunDir = dir } else { Workspace.remove(dir) }
        finish(value)
    }

    private func ensureWorkDir() -> URL? {
        if let workDir { return workDir }
        do {
            workDir = try Workspace.makeJobDir()
            return workDir
        } catch {
            fail(message: "Couldn't create a temporary folder: \(error.localizedDescription)")
            return nil
        }
    }

    /// Shows the working screen, runs `work` off the main thread, then calls `done` — or goes back to
    /// where it started, with the error shown, if it fails or is cancelled.
    private func run<T: Sendable>(message: String,
                                  work: @escaping @Sendable (@escaping ProgressHandler) async throws -> T,
                                  done: @escaping @MainActor (T) -> Void) {
        // One job at a time: a second click on Merge or Split while the first slides to Working would make
        // Working the screen to go back to, and Cancel couldn't leave it.
        guard screen != .working else { return }
        job?.cancel()
        let id = UUID()
        jobID = id
        banner = nil
        progress = JobProgress(message: message, fraction: nil)
        returnScreen = screen
        go(.working)
        let handler: ProgressHandler = { [weak self] update in
            Task { @MainActor in
                guard let self, self.jobID == id, self.screen == .working else { return }
                self.progress = update
            }
        }
        job = Task { [weak self] in
            let task = Task.detached(priority: .userInitiated) { try await work(handler) }
            let outcome = await withTaskCancellationHandler {
                await task.result
            } onCancel: {
                task.cancel()
            }
            // Cancelled or replaced: cancelJob, startOver or the newer job already set the screen. A job that
            // had already saved its files when Cancel came takes them back, as Combine and the start window do.
            guard let self, self.jobID == id, !Task.isCancelled else {
                if case .success(let value) = outcome, let result = value as? JobResult, let self {
                    Pipeline.discard(result, options: self.jobOptions())
                }
                return
            }
            jobID = nil
            job = nil
            switch outcome {
            case .success(let value):
                done(value)
            case .failure(let error) where error is CancellationError:
                go(returnScreen, forward: false)
            case .failure(let error):
                fail(message: error.localizedDescription)
            }
        }
    }

    func cancelJob() {
        job?.cancel()
        job = nil
        jobID = nil
        go(returnScreen, forward: false)
    }

    private func finish(_ result: JobResult) {
        self.result = result
        go(.done)
        guard panel?.isOpen != true, let first = result.outputs.first else { return }
        let what = result.outputs.count == 1 ? first.lastPathComponent : "\(result.outputs.count) files"
        Notifier.shared.post(title: result.title, body: "\(what) · \(ByteSize.string(result.bytes)) — in \(FileManager.default.displayName(atPath: first.deletingLastPathComponent().path))")
    }

    private func fail(message: String) {
        banner = .error(message)
        go(returnScreen == .working ? .home : returnScreen, forward: false)
        // With the panel closed nobody sees the banner: say it the way a finished job does.
        if panel?.isOpen != true { Notifier.shared.post(title: "Stitch couldn't finish", body: message) }
    }

    func startOver() {
        job?.cancel()
        job = nil
        jobID = nil
        files = []
        prepared = [:]
        skipped = [:]
        arrangement = Arrangement(items: [])
        arrangedFiles = [:]
        arrangedOrder = .smart
        result = nil
        banner = nil
        series = nil
        orderMode = .smart
        nameEdited = false
        outputName = ""
        oneOffFolder = nil
        Workspace.remove(workDir)
        workDir = nil
        keptRunDir = nil
        Task { await ThumbnailStore.shared.reset() }
        go(.home, forward: false)
    }

    // MARK: done

    func reveal() {
        guard let outputs = result?.outputs, !outputs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(outputs)
        panel?.close()
    }

    func openOutputs() {
        result?.outputs.forEach { NSWorkspace.shared.open($0) }
    }

    // MARK: helpers

    private func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    /// A dropped folder adds the supported files directly inside it, in Finder order.
    /// Shown when files arrive while a job runs (they aren't added).
    static let busyMessage = "Stitch is busy. Drop the files again when it's done."

    static func expandingFolders(_ url: URL) -> [URL] {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
        guard values?.isDirectory == true, values?.isPackage != true else { return [url] }
        let contents = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil,
                                                                      options: [.skipsHiddenFiles])) ?? []
        return contents.filter { FileKind.classify($0) != nil }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { cont in
            _ = provider.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
        }
    }
}
