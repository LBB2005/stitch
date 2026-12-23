#if DEBUG
import AppKit
import PDFKit

/// `-StitchDemo ai-flow -saveFolder <dir>`: drives the Ask AI panel in a real window against a stand-in for
/// `claude` (a script that streams canned answers and logs each call), so the whole path is checked with no
/// network and no Claude account: streaming, kept answers, Ask again, follow-ups, Stop, a not-signed-in
/// failure, answers going stale after an edit or a turned page, and the original never written to. Writes
/// PASS/FAIL lines to `<saveFolder>/flow.txt`, then quits.
extension DocumentDemo {
    /// The stand-in. It reads the prompt from stdin like `claude -p`, logs what kind of request it was, and
    /// answers in the CLI's stream-json lines; "FAILTEST" answers as the real CLI does when not signed in,
    /// "SLOWTEST" never answers (for Stop).
    private static let fakeCLI = #"""
        #!/bin/bash
        prompt=$(cat)
        log="$(dirname "$0")/calls.txt"
        kind=other
        case "$prompt" in
          *"<earlier_answer"*) kind=followup ;;
          *"<other_document"*) kind=compare ;;
          *"Summarize this document"*) kind=summarize ;;
          *"List every date"*) kind=keydates ;;
          *"What does the reader need to do"*) kind=todo ;;
        esac
        case "$prompt" in *FAILTEST*) kind=fail ;; *SLOWTEST*) kind=slow ;; esac
        base=$kind
        case "$prompt" in *EDITEDMARK*) kind="$kind+edited" ;; esac
        echo "$kind" >> "$log"
        printf '%s' "$prompt" > "$(dirname "$0")/last-prompt.txt"
        if [ "$base" = fail ]; then
          echo '{"type":"assistant","error":"authentication_failed","is_api_error_message":true,"message":{"model":"<synthetic>","role":"assistant","content":[{"type":"text","text":"Not logged in · Please run /login"}]}}'
          echo '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}'
          exit 1
        fi
        if [ "$base" = slow ]; then echo $$ > "$(dirname "$0")/slow.pid"; exec sleep 30; fi
        echo '{"type":"stream_event","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"Fake "}}}'
        text="$kind (p. 1)."
        if [ "$base" = keydates ]; then text="$kind (p. 1).\n- March 1, 2027: the lease starts (p. 1)."; fi
        if [ "$base" = compare ]; then text="$kind (p. 1), the other (other p. 2)."; fi
        echo "{\"type\":\"stream_event\",\"event\":{\"type\":\"content_block_delta\",\"delta\":{\"type\":\"text_delta\",\"text\":\"$text\"}}}"
        echo "{\"type\":\"result\",\"subtype\":\"success\",\"is_error\":false,\"result\":\"Fake $text\"}"
        """#

    static func aiFlow(_ documents: DocumentController) {
        Task { @MainActor in
            let fm = FileManager.default
            let dir = fm.temporaryDirectory.appendingPathComponent("StitchAIFlow", isDirectory: true)
            try? fm.removeItem(at: dir)
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            var log: [String] = []
            func check(_ name: String, _ ok: Bool, _ detail: String = "") {
                log.append((ok ? "PASS " : "FAIL ") + name + (ok ? "" : " — " + detail))
            }
            /// A check this run can't make (not a pass, and not Stitch's failure).
            func skip(_ name: String, _ why: String) { log.append("SKIP " + name + " — " + why) }
            let cli = dir.appendingPathComponent("claude")
            try? fakeCLI.write(to: cli, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: cli.path)
            DocumentWindowController.aiCLIOverride = cli
            let calls = dir.appendingPathComponent("calls.txt")
            func called() -> [String] {
                ((try? String(contentsOf: calls, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
            }

            let url = lease(dir)
            let original = try? Data(contentsOf: url)
            documents.open(url)
            guard let doc = documents.windows.first else {
                check("the lease opens", false, "no window")
                return finish(log, documents)
            }
            doc.showPanel(.ai)
            check("⌘7's panel is Ask AI", doc.ui.panel == .ai)

            @MainActor func settle(_ seconds: Double = 10) async {
                let deadline = Date().addingTimeInterval(seconds)
                while doc.ui.ai.isRunning, Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
            }

            doc.askAI(.summarize)
            check("asking shows it's working at once", doc.ui.ai.phase == .running)
            await settle()
            check("the answer streams in", doc.ui.ai.phase == .done && doc.ui.ai.answer == "Fake summarize (p. 1).",
                  "\(doc.ui.ai.phase) \(doc.ui.ai.answer)")
            check("what was sent: every page", doc.ui.ai.sent?.sentPages == Array(1...max(doc.session.pageCount, 1)),
                  "\(String(describing: doc.ui.ai.sent?.sentPages)) of \(doc.session.pageCount)")
            check("one call to Claude Code", called() == ["summarize"], called().description)

            doc.askAI(.keyDates)
            await settle()
            doc.askAI(.summarize)
            check("asking again shows the kept answer at once", doc.ui.ai.phase == .done && doc.ui.ai.fromEarlier
                  && doc.ui.ai.answer == "Fake summarize (p. 1).", "\(doc.ui.ai.phase) \(doc.ui.ai.answer)")
            check("…without running Claude Code again", called() == ["summarize", "keydates"], called().description)
            doc.askAI(.summarize, fresh: true)
            await settle()
            check("Ask again runs it again", called().last == "summarize" && called().count == 3 && !doc.ui.ai.fromEarlier,
                  called().description)
            // The Earlier menu: Key dates, kept from before, shown again without running anything.
            let earlier = doc.earlierAIAnswers()
            check("the Earlier menu lists the answers before this one", earlier.map(\.request) == [.keyDates],
                  earlier.map(\.request.title).description)
            if let dates = earlier.first {
                doc.showEarlierAIAnswer(dates)
                check("choosing one shows it again without running Claude Code", doc.ui.ai.request == .keyDates
                      && doc.ui.ai.fromEarlier && called().count == 3
                      && doc.earlierAIAnswers().map(\.request) == [.summarize], called().description)
                doc.askAI(.summarize)
            }

            doc.ui.ai.question = "When is it due?"
            doc.askAIQuestion()
            await settle()
            check("a question under an answer follows up on it", called().last == "followup"
                  && doc.ui.ai.answer == "Fake followup (p. 1).", called().description)
            check("the field is cleared for the next question", doc.ui.ai.question.isEmpty)

            // Typed into the real field, key by key, then Return: the keys go through AppKit's field editor
            // to SwiftUI's onSubmit, as a person's would.
            if let window = doc.window, let field = questionField(in: window.contentView) {
                let before = called().count
                window.makeFirstResponder(field)
                for character in "Is there a deposit?" { press(String(character), keyCode: 0, in: window) }
                check("typing fills the question", doc.ui.ai.question == "Is there a deposit?", doc.ui.ai.question)
                press("\r", keyCode: 36, in: window)
                await settle()
                check("Return in the field asks", called().count == before + 1 && called().last == "followup",
                      called().description)

                // Opening the panel puts the cursor in the question; Escape there clears it, or stops an answer.
                NSApp.activate()
                window.makeKeyAndOrderFront(nil)
                await settle()
                window.makeFirstResponder(doc.pdfView)
                doc.showPanel(.pages)
                await settle()
                doc.showPanel(.ai)
                await settle()
                let inQuestion = {
                    guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
                    return (editor.delegate as AnyObject?) === questionField(in: window.contentView)
                }
                // SwiftUI moves focus only in the key window (with the screen locked, none is), as Find does.
                if window.isKeyWindow {
                    check("opening Ask AI puts the cursor in the question", inQuestion(),
                          String(describing: window.firstResponder))
                } else {
                    skip("opening Ask AI puts the cursor in the question", "the window isn't key (screen locked?)")
                }
                if !inQuestion(), let again = questionField(in: window.contentView) { window.makeFirstResponder(again) }
                for character in "Never mind" { press(String(character), keyCode: 0, in: window) }
                press("\u{1b}", keyCode: 53, in: window)
                check("Escape in the question clears it", doc.ui.ai.question.isEmpty, doc.ui.ai.question)
                forgetSlowRun(cli)
                doc.askAI(.ask("SLOWTEST, escape me"))
                try? await Task.sleep(for: .milliseconds(600))
                if !inQuestion(), let again = questionField(in: window.contentView) { window.makeFirstResponder(again) }
                press("\u{1b}", keyCode: 53, in: window)
                await settle()
                check("Escape in the question stops an answer", doc.ui.ai.phase == .stopped, "\(doc.ui.ai.phase)")
            } else {
                check("the question field is found", false, "no field")
            }

            // Pages panel → Ask AI on page 2: only page 2 is read and sent; × asks about the whole PDF again.
            let slots = doc.ui.shownPlan.slots
            if slots.count >= 2 {
                doc.askAIAbout(pages: [slots[1].id])
                check("Ask AI on a selected page chooses only it", doc.ui.ai.scope == [2] && doc.ui.panel == .ai,
                      "\(String(describing: doc.ui.ai.scope))")
                doc.askAI(.summarize)
                await settle()
                let prompt = (try? String(contentsOf: dir.appendingPathComponent("last-prompt.txt"), encoding: .utf8)) ?? ""
                check("only page 2 is sent, and the prompt says so", prompt.contains("<page number=\"2\"")
                      && !prompt.contains("<page number=\"1\"") && prompt.contains("Only page 2 of this"),
                      String(prompt.prefix(200)))
                check("what was sent: page 2", doc.ui.ai.sent?.sentPages == [2] && !doc.ui.ai.fromEarlier,
                      "\(String(describing: doc.ui.ai.sent?.sentPages))")
                doc.askAIAboutWholePDF()
                doc.askAI(.summarize)
                check("× asks about the whole PDF again, its kept answer back at once", doc.ui.ai.scope == nil
                      && doc.ui.ai.fromEarlier && doc.ui.ai.sent?.sentPages.count == slots.count,
                      "\(String(describing: doc.ui.ai.sent?.sentPages))")
            } else {
                check("the lease has two pages", false, "\(slots.count)")
            }

            // Compare with a second open PDF: both go to Claude, the other in its own tags; a follow-up on the
            // comparison sends it too. The second file is only read.
            let v2Folder = dir.appendingPathComponent("v2", isDirectory: true)
            try? fm.createDirectory(at: v2Folder, withIntermediateDirectories: true)
            let v2 = v2Folder.appendingPathComponent("Lease v2.pdf")
            try? fm.moveItem(at: lease(v2Folder), to: v2)
            let v2Bytes = try? Data(contentsOf: v2)
            documents.open(v2)
            let opened = Date().addingTimeInterval(10)
            while documents.windows.count < 2, Date() < opened { try? await Task.sleep(for: .milliseconds(50)) }
            let callsBefore = called().count
            doc.compareAI(with: doc.session.original)
            check("comparing a PDF with itself is refused", called().count == callsBefore && doc.ui.ai.request != .compare(doc.session.original))
            let candidates = doc.comparisonCandidates()
            check("the other open PDF is offered to compare", candidates.map(\.name) == ["Lease v2.pdf"],
                  candidates.map(\.name).description)
            if let other = candidates.first {
                doc.compareAI(with: other.url)
                await settle()
                let prompt = lastPrompt(dir)
                check("comparing sends both PDFs, the other in its own tags", called().last == "compare"
                      && prompt.contains("<other_document title=\"Lease v2\">") && prompt.contains("(other p. N)"),
                      called().description)
                // "(other p. 2)" links to page 2 of Lease v2, in its tab.
                let otherLinks = AIAnswerText.linked(doc.ui.ai.answer, pageCount: doc.ui.ai.linkedPageCount,
                                                     otherPages: doc.ui.ai.sent?.otherSentPages ?? [])
                    .runs.compactMap(\.link).map(\.absoluteString)
                let v2Tab = documents.windows.first { $0 !== doc }
                v2Tab?.goToPage(0)
                doc.goToOtherCitedPage(2)
                let v2Page = v2Tab.flatMap { tab in tab.pdfView.currentPage.flatMap { tab.pdfView.document?.index(for: $0) } }
                check("“(other p. 2)” goes to page 2 of the other PDF", otherLinks.contains("stitch-other-page://2")
                      && v2Page == 1, "links \(otherLinks), other tab at index \(String(describing: v2Page))")
                check("what was sent names the other PDF", doc.ui.ai.sent?.otherTitle == "Lease v2"
                      && doc.ui.ai.sent?.otherSentPages.isEmpty == false && doc.ui.ai.request == .compare(other.url))
                doc.ui.ai.question = "Which one has the higher rent?"
                doc.askAIQuestion()
                await settle()
                check("a follow-up on the comparison sends the other PDF too", called().last == "followup"
                      && lastPrompt(dir).contains("<other_document"), called().description)
                // Turning a page of the other PDF, in its tab: the comparison says it's out of date and its
                // "(other p. N)" links stop; this PDF's own page links still work.
                check("the comparison isn't out of date before", !doc.ui.ai.otherStale)
                v2Tab?.rotateFromMenu(by: 90)
                let turned = Date().addingTimeInterval(10)
                while !doc.ui.ai.otherStale, Date() < turned { try? await Task.sleep(for: .milliseconds(50)) }
                check("turning a page of the other PDF makes the comparison out of date", doc.ui.ai.otherStale
                      && !doc.ui.ai.stale && doc.ui.ai.linkedPageCount > 0)
            }
            check("the other PDF was never written to", (try? Data(contentsOf: v2)) == v2Bytes)

            // A PDF over the send limit (a small Debug limit, for the short lease): the answer offers the pages
            // left out, and asking about them sends only those.
            if doc.ui.ai.scope != nil { doc.askAIAboutWholePDF() }
            DocumentWindowController.aiBudgetOverride = 40
            doc.askAI(.summarize, fresh: true)
            await settle()
            let rest = doc.ui.ai.leftOut
            check("a long PDF's answer offers the pages left out", doc.ui.ai.sent?.sentPages == [1] && rest == [2, 3],
                  "sent \(String(describing: doc.ui.ai.sent?.sentPages)), offered \(String(describing: rest))")
            doc.askAIAboutLeftOut()
            await settle()
            let restPrompt = lastPrompt(dir)
            check("asking about the rest sends only those pages", doc.ui.ai.scope == [2, 3]
                  && restPrompt.contains("<page number=\"2\"") && !restPrompt.contains("<page number=\"1\"")
                  && doc.ui.ai.request == .summarize, String(restPrompt.prefix(160)))
            check("and offers what's still left", doc.ui.ai.leftOut == [3], "\(String(describing: doc.ui.ai.leftOut))")
            DocumentWindowController.aiBudgetOverride = nil
            doc.askAIAboutWholePDF()

            // Key dates → Calendar: the dated line becomes an all-day event in an .ics file handed to Calendar.
            var handed: URL?
            DocumentWindowController.aiOpenOverride = { handed = $0 }
            doc.askAI(.keyDates, fresh: true)
            await settle()
            check("a key dates answer offers its dated lines for Calendar",
                  AICalendar.events(in: doc.ui.ai.answer).map(\.title) == ["The lease starts"], doc.ui.ai.answer)
            doc.addKeyDatesToCalendar()
            let ics = handed.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            check("Add to Calendar hands Calendar an .ics with the date", handed?.pathExtension == "ics"
                  && ics.contains("DTSTART;VALUE=DATE:20270301") && ics.contains("SUMMARY:The lease starts")
                  && handed?.path.hasPrefix(Workspace.root.path) == true, handed?.path ?? "nothing opened")
            DocumentWindowController.aiOpenOverride = nil

            forgetSlowRun(cli)
            doc.askAI(.ask("SLOWTEST, never answers"))
            try? await Task.sleep(for: .milliseconds(600))
            check("…a slow answer is running before Stop", running(cli))
            doc.stopAI()
            check("Stop stops it", doc.ui.ai.phase == .stopped, "\(doc.ui.ai.phase)")
            try? await Task.sleep(for: .milliseconds(800))
            check("…and no Claude Code is left running", !running(cli))

            doc.askAI(.ask("FAILTEST"))
            await settle()
            if case .failed(let message) = doc.ui.ai.phase {
                check("not signed in is said plainly", message.contains("isn't signed in") && !message.contains("/login"), message)
            } else {
                check("not signed in is said plainly", false, "\(doc.ui.ai.phase)")
            }
            check("…and the error isn't shown as an answer", doc.ui.ai.answer.isEmpty, doc.ui.ai.answer)
            var script: URL?
            DocumentWindowController.aiOpenOverride = { script = $0 }
            doc.signInToClaude()
            DocumentWindowController.aiOpenOverride = nil
            let scriptText = script.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            let mode = script.flatMap { try? fm.attributesOfItem(atPath: $0.path)[.posixPermissions] as? Int }
            check("Sign In in Terminal… opens a script that runs their claude", doc.ui.ai.needsSignIn
                  && script?.pathExtension == "command" && scriptText.contains("exec '\(cli.path)'") && mode == 0o700
                  && script?.path.hasPrefix(Workspace.root.path) == true, script?.path ?? "nothing opened")

            doc.askAI(.toDo)
            await settle()
            if let block = doc.session.blocks(onPage: 0).first {
                let before = doc.session.workingCopy
                doc.session.commitText("EDITEDMARK Residential Lease", for: block, editing: nil)
                let deadline = Date().addingTimeInterval(15)
                while doc.session.workingCopy == before, Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
                try? await Task.sleep(for: .milliseconds(200))
                check("an edit makes the answer shown stale", doc.ui.ai.stale)
                doc.askAI(.toDo)
                await settle()
                check("after an edit, the same question asks afresh, about the edited text", called().last == "todo+edited",
                      called().description)
            } else {
                check("the lease has text to edit", false, "no blocks")
            }

            // A white box over "EDITEDMARK": Save would redact it, so asking (or explaining a selection across
            // it) must not send it.
            if let page = doc.pdfView.document?.page(at: 0), let pageDoc = doc.pdfView.document {
                let text = (page.string ?? "") as NSString
                let word = text.range(of: "EDITEDMARK"), line = text.range(of: "EDITEDMARK Residential")
                if word.location != NSNotFound, let box = page.selection(for: word)?.bounds(for: page) {
                    doc.session.add(Overlay(page: 0, rect: box.insetBy(dx: -2, dy: -2), rotation: 0,
                                            kind: .text(TextBox(text: "", whiteBackground: true))), actionName: "Text")
                    doc.askAI(.summarize, fresh: true)
                    await settle()
                    let asked = lastPrompt(dir)
                    check("text under a white box isn't sent", !asked.contains("EDITEDMARK") && asked.contains("Residential"),
                          String(asked.prefix(200)))
                    check("What was sent says so", doc.ui.ai.sent?.coveredPages == [1]
                          && doc.ui.ai.sent.map(AIAnswerText.describe)?.contains("white box") == true,
                          "\(String(describing: doc.ui.ai.sent?.coveredPages))")
                    if let selection = pageDoc.page(at: 0)?.selection(for: line) {
                        doc.pdfView.setCurrentSelection(selection, animate: false)
                        doc.explainSelection()
                        await settle()
                        let explained = lastPrompt(dir)
                        check("…nor when a selection explained runs across it", called().last == "other"
                              && !explained.contains("EDITEDMARK") && explained.contains("Residential"), called().description)
                        doc.pdfView.clearSelection()
                    }
                } else {
                    check("the edited lease shows EDITEDMARK", false, String((text as String).prefix(80)))
                }
            }

            // "Compare with…"'s menu (a full-width button opens it): the other open tab, then Choose a PDF…;
            // choosing the tab compares with it.
            let compareMenu = doc.compareMenu()
            let titles = compareMenu.items.map(\.title)
            if let v2Index = titles.firstIndex(where: { $0.contains("Lease v2") }), titles.last == "Choose a PDF…" {
                let before = called().count
                compareMenu.performActionForItem(at: v2Index)
                try? await Task.sleep(for: .milliseconds(100))
                await settle()
                check("Compare with… lists the other tab and Choose a PDF…, and choosing the tab compares",
                      called().count == before + 1 && called().last == "compare", called().suffix(2).description)
            } else {
                check("Compare with…'s menu lists the other tab, then Choose a PDF…", false, titles.description)
            }

            // Renaming the other PDF from its title: the comparison keeps watching it under its new name, so
            // turning one of its pages still makes the comparison out of date.
            if let v2Tab = documents.windows.first(where: { $0 !== doc && $0.session.name.contains("Lease v2") }),
               doc.ui.ai.comparedWith != nil, !doc.ui.ai.otherStale {
                let renamed = v2Tab.rename(to: "Lease 2027")
                v2Tab.rotateFromMenu(by: 90)
                let turned = Date().addingTimeInterval(10)
                while !doc.ui.ai.otherStale, Date() < turned { try? await Task.sleep(for: .milliseconds(50)) }
                check("after the other PDF is renamed, turning its page still makes the comparison out of date",
                      renamed && doc.ui.ai.comparedWith?.lastPathComponent == "Lease 2027.pdf" && doc.ui.ai.otherStale,
                      "\(renamed) \(String(describing: doc.ui.ai.comparedWith?.lastPathComponent)) \(doc.ui.ai.otherStale)")
            } else {
                check("a comparison with Lease v2 to rename", false, "\(documents.windows.map(\.session.name))")
            }

            // Explain from the right-click menu on selected text, as a person would.
            if let page = doc.pdfView.document?.page(at: 0), let window = doc.pdfView.window {
                let text = (page.string ?? "") as NSString
                let range = text.range(of: "Late payments")
                if range.location != NSNotFound, let selection = page.selection(for: range) {
                    doc.pdfView.setCurrentSelection(selection, animate: false)
                    let box = doc.pdfView.convert(selection.bounds(for: page), from: page)
                    let point = doc.pdfView.convert(NSPoint(x: box.midX, y: box.midY), to: nil)
                    let menu = NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [],
                                                  timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: 1).flatMap { doc.pdfView.menu(for: $0) }
                    let index = menu?.indexOfItem(withTitle: "Explain with Ask AI") ?? -1
                    if let menu, index >= 0 {
                        let before = called().count
                        menu.performActionForItem(at: index)
                        try? await Task.sleep(for: .milliseconds(100))
                        await settle()
                        check("Explain with Ask AI in the right-click menu explains the selection",
                              called().count == before + 1 && called().last == "other" && lastPrompt(dir).contains("Late payments"),
                              called().suffix(2).description)
                    } else {
                        check("the right-click menu on selected text has Explain with Ask AI", false,
                              menu?.items.map(\.title).description ?? "no menu")
                    }
                    doc.pdfView.clearSelection()
                } else {
                    check("the lease has “Late payments”", false, String((text as String).prefix(120)))
                }
            }

            doc.askAI(.keyDates, fresh: true)
            await settle()
            doc.rotateFromMenu(by: 90)
            let deadline = Date().addingTimeInterval(15)
            while !doc.ui.ai.stale, Date() < deadline { try? await Task.sleep(for: .milliseconds(50)) }
            check("a turned page makes the answer stale, its page links off", doc.ui.ai.stale && doc.ui.ai.linkedPageCount == 0)

            check("the original was never written to", (try? Data(contentsOf: url)) == original)

            // What to do on a form: it's told which fields are filled in (their labels, never what's in them) and
            // where a signature is placed. Its own folder: the form is made from a fresh lease.
            let formFolder = dir.appendingPathComponent("form", isDirectory: true)
            try? fm.createDirectory(at: formFolder, withIntermediateDirectories: true)
            let windowsBefore = documents.windows.count
            documents.open(form(formFolder))
            let formOpened = Date().addingTimeInterval(10)
            while documents.windows.count <= windowsBefore, Date() < formOpened { try? await Task.sleep(for: .milliseconds(50)) }
            if let formTab = documents.windows.last, formTab !== doc,
               let field = formTab.pdfView.document?.page(at: 0)?.annotations.first(where: { $0.fieldName == "First Name" }),
               let sig = Signature.typed("Liam Blackshaw-Brown", fontName: "SnellRoundhand") {
                field.widgetStringValue = "ZEDVALUE"
                formTab.session.add(Overlay(page: 0, rect: CGRect(x: 80, y: 150, width: 200, height: 200 / sig.aspect),
                                            rotation: 0, kind: .signature(sig)), actionName: "Signature")
                formTab.showPanel(.ai)
                formTab.askAI(.toDo, fresh: true)
                try? await Task.sleep(for: .milliseconds(100))
                let asked = Date().addingTimeInterval(10)
                while formTab.ui.ai.isRunning, Date() < asked { try? await Task.sleep(for: .milliseconds(50)) }
                let prompt = lastPrompt(dir)
                check("What to do is told which fields are filled in and where you signed, never what's in them",
                      called().last == "todo" && prompt.contains("“First Name” (p. 1)") && prompt.contains("signature (p. 1)")
                      && !prompt.contains("“Last Name”") && !prompt.contains("ZEDVALUE"),
                      "\(called().suffix(1)) " + String(prompt.suffix(300)))
            } else {
                check("the form opens with its fields", false, "\(documents.windows.count) windows")
            }

            // Quitting while Claude Code is still answering stops it (last: it clears the work folder).
            forgetSlowRun(cli)
            doc.askAI(.ask("SLOWTEST, still answering at quit"))
            try? await Task.sleep(for: .milliseconds(600))
            check("…a slow answer is running", running(cli),
                  "\(doc.ui.ai.phase) pending: \(doc.pagesPending) calls: \(called().suffix(2))")
            NSApp.delegate?.applicationWillTerminate?(Notification(name: NSApplication.willTerminateNotification))
            try? await Task.sleep(for: .milliseconds(800))
            check("quitting stops Claude Code", !running(cli))
            DocumentWindowController.aiCLIOverride = nil
            finish(log, documents)
        }
    }

    private static func lastPrompt(_ dir: URL) -> String {
        (try? String(contentsOf: dir.appendingPathComponent("last-prompt.txt"), encoding: .utf8)) ?? ""
    }

    /// The panel's question field (SwiftUI's TextField is an NSTextField underneath).
    private static func questionField(in view: NSView?) -> NSTextField? {
        guard let view else { return nil }
        if let field = view as? NSTextField, field.isEditable,
           (field.placeholderString ?? field.placeholderAttributedString?.string ?? "").hasPrefix("Ask") {
            return field
        }
        for sub in view.subviews { if let field = questionField(in: sub) { return field } }
        return nil
    }

    @MainActor private static func press(_ characters: String, keyCode: UInt16, in window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil,
                                               characters: characters, charactersIgnoringModifiers: characters,
                                               isARepeat: false, keyCode: keyCode) else { continue }
            window.sendEvent(event)
        }
    }

    /// Whether the slow stand-in is still running: it writes its process id before it `exec`s `sleep`, so its
    /// command line no longer names the folder (a pgrep for it would never match).
    private static func running(_ cli: URL) -> Bool {
        let file = cli.deletingLastPathComponent().appendingPathComponent("slow.pid")
        guard let text = try? String(contentsOf: file, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        return kill(pid, 0) == 0
    }

    private static func forgetSlowRun(_ cli: URL) {
        try? FileManager.default.removeItem(at: cli.deletingLastPathComponent().appendingPathComponent("slow.pid"))
    }

    private static func finish(_ log: [String], _ documents: DocumentController) {
        let out = documents.prefs.saveFolder.appendingPathComponent("flow.txt")
        try? log.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
        exit(0)
    }
}
#endif
