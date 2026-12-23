#if DEBUG
import AppKit
import CoreText
import PDFKit

/// Debug builds only: `-StitchDemo app` shows the empty Stitch window (`app-merge` with files on its merge
/// list, `app-search` with ⌘K open, `document-rename` a lease with its title being renamed), `document` opens a sample lease with a
/// signature, a date and a text box placed (Pages panel), `document-pages-wide` the same with a 460 pt sidebar, `document-pages-edit` with the Pages panel in Edit mode and pages 2–3 selected, `document-ai-pages` Ask AI about pages 2–3 with an answer cut short, `document-ai-signin` not signed in, `document-todo`, `-sign`, `-myinfo`,
/// `-history`, `-find` and `-folded` the same lease with that panel open or the sidebar folded, `form` a
/// fillable form, `welcome` first-launch setup (`welcome-info` and so on, one per `Onboarding.Step`), `appsettings` the Settings window (`-signatures`, `-yourinfo` those tabs, shown unlocked).
@MainActor
enum DocumentDemo {
    static let screens: Set<String> = ["app", "app-merge", "app-search", "app-flow", "ai-flow", "document-rename", "document", "document-pages-wide", "document-pages-edit", "document-todo", "document-sign", "document-myinfo", "document-history", "document-combine",
                                       "document-find", "document-ai", "document-ai-pages", "document-ai-signin", "document-folded", "form", "appsettings",
                                       "appsettings-signatures", "appsettings-yourinfo",
                                       "welcome", "welcome-flow", "welcome-defaultApp", "welcome-info", "welcome-signature", "welcome-menuBar"]

    /// Screens shown with sample details, signatures and initials (in the demo's own Keychain entries).
    /// Every other screen starts with those entries empty.
    static let seeded: Set<String> = ["document-sign", "document-myinfo", "form", "appsettings-signatures", "appsettings-yourinfo"]

    static func seedStore(_ on: Bool) {
        let store = SignatureStore.shared
        store.deleteAll()
        guard on else { return }
        var profile = Profile(firstName: "Liam", lastName: "Blackshaw-Brown", phone: "(213) 555-0142", studentID: "1234567890",
                              dateOfBirth: "01/01/2006", passportNumber: "X1234567", driversLicense: "D7654321")
        profile.emails = [Profile.Email(label: "Personal", address: "liam@example.com"),
                          Profile.Email(label: "School", address: "lbb@school.example.edu")]
        profile.addresses = [Profile.Address(label: "School", street: "1 University Way", city: "Los Angeles", state: "CA", zip: "90007")]
        try? store.setProfile(profile)
        for (text, font) in [("Liam Blackshaw-Brown", "SnellRoundhand"), ("L. Blackshaw-Brown", "SignPainter-HouseScript")] {
            try? store.addSignature(Signature.typed(text, fontName: font)!, initials: false)
        }
        for (text, font) in [("LBB", "SnellRoundhand"), ("LB", "BradleyHandITCTT-Bold")] {
            try? store.addSignature(Signature.typed(text, fontName: font)!, initials: true)
        }
    }

    /// `-StitchDemoSnapshot /path.png`: after the demo is up, the frontmost Stitch window draws itself
    /// into that PNG (no Screen Recording permission needed), then Stitch quits.
    static func snapshotIfAsked() {
        guard let path = UserDefaults.standard.string(forKey: "StitchDemoSnapshot") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            let window = NSApp.windows.first { $0 is CommandPanel && $0.isVisible } ?? NSApp.keyWindow
                ?? NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.titled) && $0.level == .normal }
            if let frame = window?.contentView?.superview {
                // PDFKit draws pages in its own layers, which cacheDisplay skips: paint the visible pages
                // (with their annotations and the selection chrome) into an image view inside the PDF view
                // for the moment, so the window draws everything above it (rail, toolbar, bars) as usual.
                var cover: NSImageView?
                if let pdf = findPDFView(in: frame) {
                    let image = pageImage(pdf)
                    let view = NSImageView(frame: pdf.bounds)
                    view.image = image
                    view.imageScaling = .scaleNone
                    pdf.addSubview(view)
                    cover = view
                }
                frame.layoutSubtreeIfNeeded()
                if let rep = frame.bitmapImageRepForCachingDisplay(in: frame.bounds) {
                    frame.cacheDisplay(in: frame.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
                }
                cover?.removeFromSuperview()
                if let pdf = findPDFView(in: frame), let page = pdf.document?.page(at: 0) {
                    let file = NSApp.mainMenu?.item(withTitle: "File")?.submenu?.items
                        .map { "\($0.title)[\($0.keyEquivalentModifierMask.contains(.shift) ? "⇧" : "")\($0.keyEquivalent)]" } ?? []
                    let geo = "frame=\(frame.bounds) flipped=\(frame.isFlipped) pdfInFrame=\(pdf.convert(pdf.bounds, to: frame)) page0=\(pdf.convert(pdf.convert(page.bounds(for: .cropBox), from: page), to: frame)) window=\(frame.window?.frame ?? .zero)\n"
                    let sidebar = (frame.window?.contentViewController as? NSSplitViewController)?.splitViewItems.first?.viewController.view
                    let looks = "appearance window=\(frame.window?.effectiveAppearance.name.rawValue ?? "-") sidebar=\(sidebar?.effectiveAppearance.name.rawValue ?? "-") pdf=\(pdf.effectiveAppearance.name.rawValue)\n"
                    let info = looks + geo + "file-menu=\(file)\n" + "pages=\(pdf.document?.pageCount ?? -1) scale=\(pdf.scaleFactor) frame=\(pdf.frame) annotations=\(page.annotations.count) text=\(page.string?.prefix(40) ?? "")"
                    try? info.write(toFile: path + ".txt", atomically: true, encoding: .utf8)
                    let image = page.thumbnail(of: NSSize(width: 1224, height: 1584), for: .cropBox)
                    if let tiff = image.tiffRepresentation, let r = NSBitmapImageRep(data: tiff) {
                        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path + ".page.png"))
                    }
                }
            }
            exit(0)   // not terminate(): the demo document has unsaved changes and would ask
        }
    }

    /// The PDF view's visible pages, chrome on top, as an image the size of the view.
    private static func pageImage(_ pdf: PDFView) -> NSImage {
        NSImage(size: pdf.bounds.size, flipped: false) { _ in
            guard let cg = NSGraphicsContext.current?.cgContext, let doc = pdf.document else { return false }
            cg.setFillColor(NSColor.underPageBackgroundColor.cgColor)
            cg.fill(pdf.bounds)
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i) else { continue }
                let box = page.bounds(for: .cropBox)
                let r = pdf.convert(box, from: page)
                guard r.intersects(pdf.bounds) else { continue }
                cg.saveGState()
                cg.setFillColor(.white)
                cg.fill(r)
                cg.translateBy(x: r.minX, y: r.minY)
                cg.scaleBy(x: r.width / box.width, y: r.height / box.height)
                cg.translateBy(x: -box.minX, y: -box.minY)
                page.draw(with: .cropBox, to: cg)
                cg.restoreGState()
            }
            for sub in pdf.documentView?.subviews ?? [] where !sub.isHidden && sub.alphaValue > 0 && !(sub is NSScrollView) {
                let r = sub.convert(sub.bounds, to: pdf)
                guard r.intersects(pdf.bounds) else { continue }
                NSGraphicsContext.saveGraphicsState()
                let t = NSAffineTransform()
                t.translateX(by: r.minX, yBy: r.minY)
                t.concat()
                sub.draw(sub.bounds)
                NSGraphicsContext.restoreGraphicsState()
            }
            return true
        }
    }

    private static func findPDFView(in view: NSView) -> PDFView? {
        if let p = view as? PDFView { return p }
        for sub in view.subviews { if let p = findPDFView(in: sub) { return p } }
        return nil
    }

    static func run(_ screen: String, documents: DocumentController) {
        if screen == "app-flow" { return flow(documents) }
        if screen == "ai-flow" { return aiFlow(documents) }
        if screen == "welcome-flow" { return welcomeFlow(report: documents.prefs.saveFolder) }
        defer { snapshotIfAsked() }
        if let style = UserDefaults.standard.string(forKey: "StitchDemoAppearance") {
            NSApp.appearance = NSAppearance(named: style == "dark" ? .darkAqua : .aqua)
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StitchDocDemo", isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        seedStore(seeded.contains(screen))
        switch screen {
        case "app":
            documents.showHome()
        case let s where s.hasPrefix("welcome"):
            documents.showHome()
            let onboarding = Onboarding(prefs: documents.prefs, store: .shared,
                                        at: Onboarding.Step(rawValue: String(s.dropFirst("welcome-".count))) ?? .welcome)
            if onboarding.step == .signature {
                onboarding.saveSignature(Signature.typed("Liam Blackshaw-Brown", fontName: "SnellRoundhand")!, initials: false)
            }
            documents.starts.first?.show(onboarding)
        case "app-merge":
            documents.showHome()
            let files = ["Lecture 2.pdf", "Lecture 1.pdf", "Lecture 3.pdf"].map { name in
                let url = dir.appendingPathComponent(name)
                try? FileManager.default.copyItem(at: lease(dir), to: url)
                return url
            }
            documents.stageMerge(files + [form(dir)])
        case "app-search":
            _ = lease(dir)
            documents.showHome()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { documents.showCommandBar() }
        case "appsettings":
            SettingsOpener.open(tab: .general)
        case "appsettings-signatures", "appsettings-yourinfo":
            SettingsOpener.demoUnlocked = true
            SettingsOpener.open(tab: screen == "appsettings-signatures" ? .signatures : .yourInfo)
        case "form":
            let url = form(dir)
            documents.open(url)
            documents.current?.showPanel(.myInfo)
        default:
            // `document-pages-wide`: the sidebar opens at 460 pt (put back once the window is up).
            let savedWidth = DocumentSplitController.preferredWidth
            if screen == "document-pages-wide" { DocumentSplitController.preferredWidth = 460 }
            defer { DocumentSplitController.preferredWidth = savedWidth }
            let url = lease(dir)
            documents.open(url)
            guard let doc = documents.current else { return }
            let sig = Signature.typed("Liam Blackshaw-Brown", fontName: "SnellRoundhand")!
            doc.session.add(Overlay(page: 0, rect: CGRect(x: 80, y: 150, width: 200, height: 200 / sig.aspect), rotation: 0,
                                    kind: .signature(sig)), actionName: "Signature")
            let date = TextBox(text: "11/11/2026")
            doc.session.add(Overlay(page: 0, rect: CGRect(origin: CGPoint(x: 360, y: 156), size: date.naturalSize), rotation: 0,
                                    kind: .text(date)), actionName: "Date")
            var note = TextBox(text: "Unit 4B")
            note.ink = .blue
            let ov = Overlay(page: 0, rect: CGRect(origin: CGPoint(x: 398, y: 618), size: note.naturalSize), rotation: 0, kind: .text(note))
            doc.session.add(ov, actionName: "Text")
            if let window = doc.window, window.frame.width < 1100 {
                window.setContentSize(NSSize(width: 1100, height: window.frame.height))
            }
            switch screen {
            case "document-todo":
                doc.showPanel(.todo)
            case "document-sign":
                doc.ui.revealed = true
                doc.showPanel(.sign)
            case "document-myinfo":
                doc.ui.revealed = true
                doc.showPanel(.myInfo)
            case "document-history":
                doc.showPanel(.history)
                // Later events, so each is its own undo step.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    doc.session.add(Overlay(page: 1, rect: CGRect(x: 500, y: 48, width: 40, height: 20), rotation: 0,
                                            kind: .text(TextBox(text: "LB"))), actionName: "Text")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { doc.session.undoManager.undo() }
                }
            case "document-combine":
                doc.showPanel(.combine)
                let extra = doc.session.workDir.appendingPathComponent("Lecture 2.pdf")
                try? FileManager.default.copyItem(at: doc.session.original, to: extra)
                doc.combineAdd([doc.session.original, extra])
            case "document-find":
                doc.showPanel(.find)
                doc.ui.find.query = "notice"
                doc.findChanged()
            case "document-ai":
                doc.showPanel(.ai)
                let pages = doc.pdfView.document?.pageCount ?? 1
                // A Summary asked first and kept, so the Earlier menu has something in it.
                if let shown = doc.pdfView.document {
                    _ = doc.ui.ai.start(.summarize, pageCount: pages, document: shown, model: doc.prefs.aiModel)
                    doc.ui.ai.answer = "A one-year lease of Unit 4B at $1,200 a month (p. 1)."
                    doc.ui.ai.phase = .done
                    doc.ui.ai.keep(document: shown)
                    _ = doc.ui.ai.start(.keyDates, pageCount: pages, document: shown, model: doc.prefs.aiModel)
                }
                doc.ui.ai.request = .keyDates
                doc.ui.ai.pageCount = pages
                doc.ui.ai.answer = """
                    Here are the dates in this document, in order:

                    - March 1, 2027: the lease starts (p. 1).
                    - The 1st of each month: rent of $1,200 is due; a $75 late fee applies after the 5th (p. 1).
                    - December 31, 2027: last day to give 60 days' written notice if you don't want it to renew (p. \(min(2, pages))).
                    - February 29, 2028: the lease ends, then renews month to month unless notice was given (p. \(min(2, pages))).
                    """
                doc.ui.ai.sent = AIAnalysis.Prepared(prompt: "", sentPages: Array(1...pages), emptyPages: [], cutPages: [],
                                                     characters: 18_204)
                doc.ui.ai.phase = .done
            case "document-ai-signin":
                doc.showPanel(.ai)
                doc.ui.ai.request = .summarize
                doc.ui.ai.phase = .failed(AIAnalysis.notSignedIn)
            case "document-ai-pages":
                let slots = doc.ui.shownPlan.slots
                doc.askAIAbout(pages: Set(slots.dropFirst().prefix(2).map(\.id)))
                // An answer about pages 2–3 that ran over the send limit at page 3.
                doc.ui.ai.request = .summarize
                doc.ui.ai.pageCount = doc.pdfView.document?.pageCount ?? 1
                doc.ui.ai.answer = "The tenant must give 60 days' written notice before the lease renews (p. 2)."
                doc.ui.ai.sent = AIAnalysis.Prepared(prompt: "", sentPages: [2, 3], emptyPages: [], cutPages: [3, 4],
                                                     characters: 90_000)
                doc.ui.ai.phase = .done
            case "document-pages-edit":
                doc.showPanel(.pages)
                doc.setEditingPages(true)
                let slots = doc.ui.shownPlan.slots
                doc.clickPage(slots[1].id, command: false, shift: false)
                doc.clickPage(slots[2].id, command: false, shift: true)
            case "document-rename":
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { doc.beginRename() }
            case "document-folded":
                doc.pdfView.select(ov.id)
                doc.window?.setContentSize(NSSize(width: 1100, height: doc.window?.frame.height ?? 900))
                // By hand, once the window is up: the animated path.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { doc.toggleSidebar() }
            default:
                doc.showPanel(.pages)
                doc.pdfView.select(ov.id)
            }
        }
    }

    /// `-StitchDemo app-flow -saveFolder /some/folder`: drives the one-window flows for real (open into the
    /// empty window, rename, close back to it, merge there, then the Pages panel's page tools) and writes PASS/FAIL lines to
    /// `<saveFolder>/flow.txt`, then quits. The save folder argument keeps the merge out of Downloads.
    private static func flow(_ documents: DocumentController) {
        Task { @MainActor in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("StitchFlow", isDirectory: true)
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var log: [String] = []
            func check(_ name: String, _ ok: Bool) { log.append((ok ? "PASS " : "FAIL ") + name) }

            documents.showHome()
            let window = documents.starts.first?.window
            check("launch shows one empty window", window?.isVisible == true && documents.windows.isEmpty && documents.starts.count == 1)

            let url = lease(dir)
            documents.open(url)
            check("a PDF opens in that same window", documents.windows.first?.window === window && documents.starts.isEmpty)
            if let doc = documents.windows.first {
                let renamed = dir.appendingPathComponent("Lease signed.pdf")
                check("rename moves the file", doc.rename(to: "Lease signed") && fm.fileExists(atPath: renamed.path)
                      && !fm.fileExists(atPath: url.path))
                check("rename updates the window and Recent", doc.session.name == "Lease signed.pdf" && window?.title == "Lease signed.pdf"
                      && documents.recents.first?.lastPathComponent == "Lease signed.pdf")
                try? fm.copyItem(at: renamed, to: dir.appendingPathComponent("Other.pdf"))
                check("rename never replaces another file", !doc.rename(to: "Other.pdf") && fm.fileExists(atPath: renamed.path))
                check("rename refuses an empty name", !doc.rename(to: " .. "))
                check("case-only rename works", doc.rename(to: "lease signed") && doc.session.name == "lease signed.pdf"
                      && (try? fm.contentsOfDirectory(atPath: dir.path))?.contains("lease signed.pdf") == true)

                window?.performClose(nil)
                try? await Task.sleep(for: .milliseconds(600))
                check("closing the last PDF keeps the window, empty", documents.windows.isEmpty
                      && documents.starts.first?.window === window && window?.isVisible == true)

                let one = dir.appendingPathComponent("Lecture 1.pdf"), two = dir.appendingPathComponent("Lecture 2.pdf")
                try? fm.copyItem(at: dir.appendingPathComponent("lease signed.pdf"), to: one)
                try? fm.copyItem(at: one, to: two)
                documents.stageMerge([two, one])
                if let start = documents.starts.first {
                    check("files go on that window's merge list", start.window === window && start.job.files.count == 2)
                    check("smart order", start.job.files.map(\.name) == ["Lecture 1.pdf", "Lecture 2.pdf"])
                    start.run()
                    for _ in 0..<60 where documents.windows.isEmpty {
                        try? await Task.sleep(for: .milliseconds(500))
                    }
                    let merged = documents.windows.first
                    check("the merged PDF opens in the same window", merged?.window === window && documents.starts.isEmpty)
                    check("merged PDF has every page", merged?.session.pageCount == 6)
                    check("the originals are untouched", fm.fileExists(atPath: one.path) && fm.fileExists(atPath: two.path))
                    documents.newTab()
                    check("New Tab adds an empty tab beside it", documents.starts.count == 1 && (window?.tabbedWindows?.count ?? 1) == 2)
                }
            }
            await pageTools(documents, dir: dir, check: check) { log.append($0) }
            // ⌘K's Spotlight search: any PDF in the home folder whose name has "license" in it.
            let spotlight = SpotlightSearch()
            var found: [URL] = []
            spotlight.onResults = { urls, _ in if !urls.isEmpty { found = urls } }
            spotlight.search("license")
            for _ in 0..<20 where found.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
            spotlight.stop()
            log.append("INFO Spotlight found \(found.count) PDF(s) for “license”: " + found.prefix(3).map(\.lastPathComponent).joined(separator: ", "))
            let out = documents.prefs.saveFolder.appendingPathComponent("flow.txt")
            try? log.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    /// The Pages panel's page tools on a fresh 3-page lease: reorder, rotate, duplicate, delete and Undo, Edit
    /// mode's ⌘A and Delete keys, Extract (opens a tab), then Save Copy, checking the saved pages' order and count.
    private static func pageTools(_ documents: DocumentController, dir: URL, check: (String, Bool) -> Void,
                                  log: (String) -> Void) async {
        let fm = FileManager.default
        let folder = dir.appendingPathComponent("Pages", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = lease(folder)
        documents.open(url)
        guard let doc = documents.windows.first(where: { $0.session.original.lastPathComponent == url.lastPathComponent
                                                         && $0.session.original.deletingLastPathComponent().lastPathComponent == "Pages" })
        else { return check("page tools: the lease opens", false) }
        doc.showPanel(.pages)
        func until(_ done: () -> Bool) async {
            for _ in 0..<80 where !done() { try? await Task.sleep(for: .milliseconds(250)) }
        }
        /// Each action in its own event, as a person's clicks are; then wait for the rearranged pages.
        func act(_ body: () -> Void) async {
            try? await Task.sleep(for: .milliseconds(150))
            body()
            await until { !doc.pagesPending }
            try? await Task.sleep(for: .milliseconds(150))
        }
        func slot(_ i: Int) -> UUID { doc.ui.shownPlan.slots[i].id }
        func titles() -> [String] {
            (0..<(doc.pdfView.document?.pageCount ?? 0)).map { doc.pdfView.document?.page(at: $0)?.string?.components(separatedBy: "\n").first ?? "" }
        }
        let lease = "Residential Lease Agreement", notice = "Notice and Repairs", ending = "Ending the Lease"

        await act { doc.movePages([slot(2)], to: 0) }
        check("page tools: reorder", titles() == [ending, lease, notice])
        await act { doc.rotatePages([slot(0)], by: 90) }
        check("page tools: rotate", doc.pdfView.document?.page(at: 0)?.rotation == 90)
        await act { doc.duplicatePages([slot(1)]) }
        check("page tools: duplicate", titles() == [ending, lease, lease, notice])
        await act { doc.deletePages([slot(3)]) }
        let deleted = titles()
        await act { doc.session.undoManager.undo() }
        check("page tools: delete, then Undo brings it back", deleted == [ending, lease, lease] && titles() == [ending, lease, lease, notice])

        // Edit mode's keys go to the grid, which takes focus when editing starts.
        doc.setEditingPages(true)
        try? await Task.sleep(for: .milliseconds(400))
        // Edit → Select All (⌘A) sends selectAll: to the key window's first responder. The flow runs in the
        // background, so it sends it there itself rather than taking the person's keyboard.
        let responder = doc.window?.firstResponder
        let handled = responder?.tryToPerform(#selector(NSResponder.selectAll(_:)), with: nil) ?? false
        log("INFO ⌘A: first responder \(responder.map { String(describing: type(of: $0)).prefix(40) } ?? "none"), handled \(handled)")
        try? await Task.sleep(for: .milliseconds(200))
        check("page tools: ⌘A selects every page while editing", doc.selectedPages.count == 4)
        doc.clickPage(slot(2), command: false, shift: false)
        if let window = doc.window, let delete = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                                  windowNumber: window.windowNumber, context: nil,
                                                                  characters: "\u{7f}", charactersIgnoringModifiers: "\u{7f}",
                                                                  isARepeat: false, keyCode: 51) {
            await act { window.sendEvent(delete) }
        }
        let keyed = titles()
        await act { doc.session.undoManager.undo() }
        check("page tools: Delete removes the selected page", keyed == [ending, lease, notice] && titles() == [ending, lease, lease, notice])
        doc.setEditingPages(false)
        check("page tools: Done clears the selection", doc.ui.pageSelection.isEmpty && !doc.ui.editingPages)

        let before = documents.windows.count
        doc.extractPages([slot(1), slot(3)])
        await until { documents.windows.count > before }
        let extracted = documents.windows.first { !$0.session.original.path.hasPrefix(folder.path) && $0 !== doc
                                                  && $0.session.original.lastPathComponent.hasPrefix("Lease") }
        let tabbed = extracted?.window.map { doc.window?.tabbedWindows?.contains($0) == true } ?? false
        check("page tools: extract opens a 2-page PDF in a new tab", extracted?.session.pageCount == 2 && tabbed)

        var saved: Bool?
        doc.saveCopy { saved = $0 }
        await until { saved != nil }
        let copy = doc.session.savedCopy.flatMap { PDFDocument(url: $0) }
        let savedTitles = (0..<(copy?.pageCount ?? 0)).map { copy?.page(at: $0)?.string?.components(separatedBy: "\n").first ?? "" }
        check("page tools: Save Copy keeps the order and count", saved == true && savedTitles == [ending, lease, lease, notice]
              && copy?.page(at: 0)?.rotation == 90)
        check("page tools: the original is untouched", PDFDocument(url: url)?.pageCount == 3)
    }

    /// `-StitchDemo welcome-flow -saveFolder /some/folder`: first-launch setup in a real window, with its own
    /// empty preferences and Keychain entries: pressing Return through it, closing and reopening halfway, a PDF
    /// opening over it, and showing it again. Writes PASS/FAIL lines to `<saveFolder>/flow.txt`, then quits.
    private static func welcomeFlow(report: URL) {
        Task { @MainActor in
            let suite = "StitchWelcomeFlow"
            UserDefaults().removePersistentDomain(forName: suite)
            seedStore(false)
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("StitchWelcomeFlow", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var log: [String] = []
            // Written as it goes, so a run that gets stuck says where.
            func check(_ name: String, _ ok: Bool) {
                log.append((ok ? "PASS " : "FAIL ") + name)
                try? log.joined(separator: "\n").write(to: report.appendingPathComponent("flow.txt"), atomically: true, encoding: .utf8)
            }
            @MainActor func launch() -> DocumentController {
                let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
                Onboarding.prepare(prefs: prefs, store: .shared)
                let documents = DocumentController(model: AppModel(prefs: prefs))
                documents.resumesOnboarding = true
                documents.showHome()
                return documents
            }
            func settle() async { try? await Task.sleep(for: .milliseconds(700)) }
            @MainActor func pressReturn(_ window: NSWindow?) async {
                guard let window, let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                               windowNumber: window.windowNumber, context: nil, characters: "\r",
                                                               charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36) else { return }
                if !window.performKeyEquivalent(with: event) { window.sendEvent(event) }
                await settle()
            }

            var app = launch()
            await settle()
            var start = app.starts.first
            check("a new user's first window shows setup", start?.state.onboarding?.step == .welcome)
            await pressReturn(start?.window)
            await pressReturn(start?.window)
            check("Return moves through the steps", start?.state.onboarding?.step == .info)
            start?.state.onboarding?.firstName = "Ada"
            start?.window?.performClose(nil)
            await settle()
            check("closing halfway keeps typed details", SignatureStore.shared.profile.firstName == "Ada" && app.starts.isEmpty)

            app = launch()
            await settle()
            start = app.starts.first
            check("the next launch picks up at the same step", start?.state.onboarding?.step == .info)
            let window = start?.window
            app.open(lease(dir))
            await settle()
            check("a PDF opens over setup", app.windows.first?.window === window && app.starts.isEmpty)
            window?.performClose(nil)
            await settle()
            check("closing it shows the normal empty window", app.starts.first != nil && app.starts.first?.state.onboarding == nil)
            app.starts.first?.window?.performClose(nil)
            await settle()

            app = launch()
            await settle()
            start = app.starts.first
            check("setup is still there at the next launch", start?.state.onboarding?.step == .info)
            for _ in 0..<3 { await pressReturn(start?.window) }
            check("finishing leaves the empty window", start?.state.onboarding == nil && start?.window?.isVisible == true && app.starts.count == 1)
            app.showWelcome()
            check("Welcome to Stitch… shows it again in that window", start?.state.onboarding?.step == .welcome && app.starts.count == 1)
            start?.window?.performClose(nil)
            await settle()
            app = launch()
            await settle()
            check("finished setup doesn't come back", app.starts.first != nil && app.starts.first?.state.onboarding == nil)

            seedStore(false)
            UserDefaults().removePersistentDomain(forName: suite)
            exit(0)
        }
    }

    static func lease(_ dir: URL) -> URL {
        let url = dir.appendingPathComponent("Lease.pdf")
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { return url }
        ctx.beginPDFPage(nil)
        text("Residential Lease Agreement", ctx, CGPoint(x: 72, y: 700), 22, bold: true)
        let body = [
            "This agreement is made between the Landlord and the Tenant for the",
            "property at 1200 Figueroa Street, Los Angeles, CA 90007, Unit ____.",
            "The term begins on the first day of the month and runs twelve months.",
            "Rent is due on the first of each month. Late payments incur a fee.",
        ]
        for (i, line) in body.enumerated() { text(line, ctx, CGPoint(x: 72, y: 640 - CGFloat(i) * 18), 12, bold: false) }
        ctx.setStrokeColor(CGColor(gray: 0.4, alpha: 1))
        ctx.setLineWidth(0.75)
        for x in [72.0, 340.0] {
            ctx.move(to: CGPoint(x: x, y: 150)); ctx.addLine(to: CGPoint(x: x + 200, y: 150)); ctx.strokePath()
        }
        text("Tenant signature", ctx, CGPoint(x: 72, y: 136), 9, bold: false)
        text("Date", ctx, CGPoint(x: 340, y: 136), 9, bold: false)
        text("Initials ________", ctx, CGPoint(x: 460, y: 50), 10, bold: false)
        ctx.endPDFPage()
        for p in 2...3 {
            ctx.beginPDFPage(nil)
            text("\(p == 2 ? "Notice and Repairs" : "Ending the Lease")", ctx, CGPoint(x: 72, y: 700), 16, bold: true)
            let lines = p == 2 ? [
                "The Landlord will give the Tenant 24 hours' written notice before entering.",
                "The Tenant will give notice of any repair that is needed as soon as possible.",
                "Notice may be given by email to the addresses on the first page.",
            ] : [
                "Either party may end this lease with 60 days' written notice.",
                "The deposit is returned within 21 days of the Tenant moving out.",
            ]
            for (i, line) in lines.enumerated() { text(line, ctx, CGPoint(x: 72, y: 660 - CGFloat(i) * 18), 11, bold: false) }
            text("Initials ________", ctx, CGPoint(x: 460, y: 50), 10, bold: false)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }

    private static func form(_ dir: URL) -> URL {
        let blank = lease(dir)
        let doc = PDFDocument(url: blank)!
        let page = doc.page(at: 0)!
        for (i, name) in ["First Name", "Last Name", "Email", "USC ID"].enumerated() {
            let w = PDFAnnotation(bounds: CGRect(x: 72, y: 500 - CGFloat(i) * 34, width: 260, height: 22), forType: .widget, withProperties: nil)
            w.widgetFieldType = .text
            w.fieldName = name
            w.font = NSFont.systemFont(ofSize: 12)
            page.addAnnotation(w)
        }
        let url = dir.appendingPathComponent("Application Form.pdf")
        doc.write(to: url)
        return url
    }

    private static func text(_ s: String, _ ctx: CGContext, _ at: CGPoint, _ size: CGFloat, bold: Bool) {
        let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
        ]))
        ctx.textPosition = at
        CTLineDraw(line, ctx)
    }
}
#endif
