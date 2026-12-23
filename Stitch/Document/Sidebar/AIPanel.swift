import SwiftUI

/// Ask AI: summaries, dates, to-dos, clauses to check, plain-English explanations and questions about the PDF,
/// answered by the person's own Claude Code. Page references in the answer go to that page.
struct AIPanel: View {
    let controller: DocumentWindowController
    @Environment(DocumentUI.self) private var ui
    @FocusState private var questionFocused: Bool

    private static let quick: [(AIAnalysis.Request, String, String)] = [
        (.summarize, "Summarize", "text.alignleft"),
        (.keyDates, "Key dates", "calendar"),
        (.toDo, "What to do", "checklist"),
        (.risks, "Fine print", "exclamationmark.triangle"),
    ]

    /// "Summary", "Key dates · pages 2, 3": an earlier answer in the Earlier menu, a long question cut short.
    static func earlierLabel(_ item: AIState.Earlier) -> String {
        var title = item.request.title
        // Every explained passage is "Plain English": its first words tell them apart.
        if case .explain(let passage) = item.request {
            let words = passage.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            var start = words
            if words.count > 40 {
                var cut = words.prefix(40)
                if let space = cut.lastIndex(of: " ") { cut = cut[..<space] }
                start = String(cut) + "…"
            }
            title = "Plain English: “\(start)”"
        }
        let short = title.count > 60 ? String(title.prefix(59)) + "…" : title
        return item.scope.map { "\(short) · \(AIAnswerText.pagesLabel($0).lowercased())" } ?? short
    }

    var body: some View {
        @Bindable var ui = ui
        let ai = ui.ai
        PanelScaffold(title: "Ask AI") {
            // One height for Stop and Copy, or the whole panel moves 2 points when an answer starts or ends.
            HStack(spacing: 8) {
            let earlier = controller.earlierAIAnswers()
            if !earlier.isEmpty {
                Menu {
                    ForEach(earlier, id: \.self) { item in
                        Button(Self.earlierLabel(item)) { controller.showEarlierAIAnswer(item) }
                    }
                } label: { Image(systemName: "clock.arrow.circlepath") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Earlier answers about this PDF: shown again, nothing is sent")
                .accessibilityLabel("Earlier answers")
            }
            Group {
                if ai.isRunning {
                    Button("Stop") { controller.stopAI() }
                        .controlSize(.small)
                        .keyboardShortcut(".", modifiers: .command)
                } else if !ai.answer.isEmpty {
                    Button { controller.copyAIAnswer() } label: { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.borderless)
                        .help("Copy the answer")
                        .accessibilityLabel("Copy the answer")
                }
            }
            }
            .frame(height: 20)
        } content: {
            VStack(alignment: .leading, spacing: 6) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ForEach(Self.quick, id: \.1) { request, label, symbol in
                        Button { controller.askAI(request) } label: {
                            Label(label, systemImage: symbol)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(1)
                        }
                        .help(request.instruction)
                    }
                    Button { controller.explainSelection() } label: {
                        Label("Explain", systemImage: "text.quote")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                    }
                    .help("Select text in the PDF, then click to have it explained in plain English")
                    Button { controller.askAI(.suggestName) } label: {
                        Label("Name it", systemImage: "character.cursor.ibeam")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .lineLimit(1)
                    }
                    .help("Suggest a file name that says what this PDF is, with a button to rename it")
                }
                // A button the width of the grid that opens the menu (SwiftUI's Menu only sizes to its title).
                Button { controller.showCompareMenu() } label: {
                    HStack(spacing: 4) {
                        Label("Compare with…", systemImage: "arrow.left.arrow.right")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down")
                            .imageScale(.small)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .help("What's different between this PDF and another: two versions of a lease, say")
                .accessibilityHint("Opens a menu of PDFs to compare with")
                if let scope = ai.scope {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                            .foregroundStyle(.secondary)
                        Text("Only \(AIAnswerText.pagesLabel(scope).lowercased())")
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Button { controller.askAIAboutWholePDF() } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless)
                            .foregroundStyle(.secondary)
                            .help("Ask about the whole PDF")
                            .accessibilityLabel("Ask about the whole PDF")
                    }
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.quaternary.opacity(0.6)))
                }
                HStack(spacing: 4) {
                    TextField(ai.phase == .done && !ai.answer.isEmpty ? "Ask a follow-up"
                                : ai.scope.map { "Ask about \(AIAnswerText.pagesLabel($0).lowercased())" } ?? "Ask about this PDF",
                              text: $ui.ai.question)
                        .textFieldStyle(.roundedBorder)
                        .focused($questionFocused)
                        .onSubmit { controller.askAIQuestion() }
                        .onExitCommand { controller.escapeInAIQuestion() }
                        .onChange(of: ai.focus) { questionFocused = true }
                        .onAppear { questionFocused = true }
                    Button { controller.askAIQuestion() } label: { Image(systemName: "arrow.up.circle.fill") }
                        .buttonStyle(.borderless)
                        .font(.system(size: 16))
                        .help("Ask (Return)")
                        .accessibilityLabel("Ask")
                        .disabled(ai.question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .controlSize(.small)
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 8)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if ai.cliMissing {
                        PanelNote(text: "Ask AI uses Claude Code, which isn't installed on this Mac. Install it from claude.com/code, sign in once by running “claude” in Terminal, then try again.",
                                  symbol: "sparkles")
                    } else if let request = ai.request {
                        AnswerView(ai: ai, request: request, goToPage: { controller.goToCitedPage($0) },
                                   goToOtherPage: { controller.goToOtherCitedPage($0) },
                                   askAgain: { controller.askAI(request, fresh: true) },
                                   currentName: controller.session.original.deletingPathExtension().lastPathComponent,
                                   rename: { controller.renameFromSuggestion($0) },
                                   askAboutLeftOut: { controller.askAIAboutLeftOut() },
                                   addToCalendar: { controller.addKeyDatesToCalendar() },
                                   signIn: { controller.signInToClaude() })
                    } else {
                        PanelNote(text: "Ask about this PDF: a summary, its dates, what you need to do, or anything else. Answers come from Claude Code on this Mac, which sends the PDF's text to Anthropic with your Claude account. Nothing is sent until you ask.",
                                  symbol: "sparkles")
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }
}

private struct AnswerView: View {
    let ai: AIState
    let request: AIAnalysis.Request
    let goToPage: (Int) -> Void
    let goToOtherPage: (Int) -> Void
    let askAgain: () -> Void
    let currentName: String
    let rename: (String) -> Void
    let askAboutLeftOut: () -> Void
    let addToCalendar: () -> Void
    let signIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                if case .followUp(_, let asked, _) = request {
                    Text("Following up on “\(asked)”")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(request.title)
                    .font(.system(size: 12, weight: .semibold))
                    .lineLimit(3)
            }
            if !ai.answer.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(AIAnswerText.paragraphs(ai.answer).enumerated()), id: \.offset) { _, paragraph in
                        ParagraphView(paragraph: paragraph, pageCount: ai.linkedPageCount,
                                      otherPages: ai.otherStale ? [] : ai.sent?.otherSentPages ?? [])
                    }
                }
                .font(.system(size: 12))
                .textSelection(.enabled)
                .environment(\.openURL, OpenURLAction { url in
                    guard let n = Int(url.host() ?? "") else { return .discarded }
                    switch url.scheme {
                    case "stitch-page": goToPage(n)
                    case "stitch-other-page": goToOtherPage(n)
                    default: return .discarded
                    }
                    return .handled
                })
            }
            switch ai.phase {
            case .running:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(ai.sent == nil ? ai.scanStatus ?? "Reading the pages…" : ai.answer.isEmpty ? "Asking Claude…" : "Writing…")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            case .stopped:
                Text("Stopped.").font(.system(size: 11)).foregroundStyle(.secondary)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if ai.needsSignIn {
                    Button("Sign In in Terminal…", action: signIn)
                        .controlSize(.small)
                        .help("Opens Terminal running Claude Code, which walks you through signing in")
                }
            case .done:
                if request == .suggestName, let name = AIAnalysis.suggestedName(ai.answer), name != currentName {
                    Button("Rename to “\(name)”") { rename(name) }
                        .controlSize(.small)
                        .lineLimit(2)
                        .help("Renames the file; nothing else about it changes")
                }
                if ai.stale {
                    Label("The pages have changed since this answer, so its page numbers may be off.",
                          systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                if ai.otherStale, let other = ai.sent?.otherTitle {
                    Label("“\(other)” has changed since this answer. Ask again to compare it as it is now.",
                          systemImage: "exclamationmark.arrow.triangle.2.circlepath")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                HStack(spacing: 4) {
                    if ai.fromEarlier {
                        Text("Answered earlier.").foregroundStyle(.secondary)
                    }
                    Button("Ask again", action: askAgain)
                        .buttonStyle(.link)
                        .help("Run this again, for a new answer")
                }
                .font(.system(size: 11))
                if request == .keyDates, case let count = AICalendar.events(in: ai.answer).count, count > 0 {
                    Button("Add \(count == 1 ? "This Date" : "\(count) Dates") to Calendar…", action: addToCalendar)
                        .controlSize(.small)
                        .help("Dates written with a year become all-day events; Calendar asks which calendar first")
                }
                if let rest = ai.leftOut {
                    Button("Ask about the rest: \(AIAnswerText.pagesLabel(rest).lowercased())", action: askAboutLeftOut)
                        .buttonStyle(.link)
                        .font(.system(size: 11))
                        .lineLimit(2)
                        .help("The PDF was too long to send whole: ask the same about the pages left out")
                }
            case .idle:
                EmptyView()
            }
            if let sent = ai.sent {
                DisclosureGroup("What was sent") {
                    Text(AIAnswerText.describe(sent))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
        }
    }
}

/// One paragraph of the answer; a bullet's wrapped lines hang under its text.
private struct ParagraphView: View {
    let paragraph: AIAnswerText.Paragraph
    let pageCount: Int
    var otherPages: [Int] = []

    var body: some View {
        if paragraph.text.isEmpty {
            Color.clear.frame(height: 4)
        } else if let marker = paragraph.marker {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(marker).foregroundStyle(.secondary)
                Text(AIAnswerText.displayed(paragraph.text, pageCount: pageCount, otherPages: otherPages))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, CGFloat(paragraph.level) * 12)
        } else {
            Text(AIAnswerText.displayed(paragraph.text, pageCount: pageCount, otherPages: otherPages))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The answer's text as the panel shows it.
enum AIAnswerText {
    struct Paragraph: Equatable {
        /// "•" for a "- " or "* " bullet, "1." or "1)" for a numbered one, nil for plain text.
        var marker: String?
        /// How far the bullet is indented: 0, or 1–3 for nested ones.
        var level: Int
        /// The words after the marker; empty for a blank line.
        var text: String
    }

    /// The answer line by line, with each line's bullet or number taken off and kept as its marker.
    static func paragraphs(_ answer: String) -> [Paragraph] {
        answer.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            let body = line.drop { $0 == " " || $0 == "\t" }
            let indent = line.distance(from: line.startIndex, to: body.startIndex)
            let level = min((indent + 1) / 2, 3)
            if body.hasPrefix("- ") || body.hasPrefix("* ") {
                return Paragraph(marker: "•", level: level, text: String(body.dropFirst(2)))
            }
            // "1. " or "12) ": at most two digits, so a year ("2027. ") or an amount ("1.5") stays text.
            let digits = body.prefix { $0.isASCII && $0.isNumber }
            if (1...2).contains(digits.count), let mark = body.dropFirst(digits.count).first, mark == "." || mark == ")",
               body.dropFirst(digits.count + 1).first == " " {
                return Paragraph(marker: String(body.prefix(digits.count + 1)), level: level,
                                 text: String(body.dropFirst(digits.count + 2)))
            }
            return Paragraph(marker: nil, level: 0, text: String(body))
        }
    }

    /// The answer with each "(p. N)" a link to its page, and its "- " bullets shown as "•".
    static func linked(_ answer: String, pageCount: Int, otherPages: [Int] = []) -> AttributedString {
        let text = bulleted(answer)
        var out = AttributedString(text)
        let mine = AIAnalysis.citations(in: text, pageCount: pageCount).map { ($0, "stitch-page") }
        let theirs = otherPages.isEmpty ? []
            : AIAnalysis.otherCitations(in: text, pages: otherPages).map { ($0, "stitch-other-page") }
        for (citation, scheme) in mine + theirs {
            guard let page = citation.pages.first, let url = URL(string: "\(scheme)://\(page)") else { continue }
            let start = text.distance(from: text.startIndex, to: citation.range.lowerBound)
            let length = text.distance(from: citation.range.lowerBound, to: citation.range.upperBound)
            guard start + length <= out.characters.count else { continue }
            let lower = out.characters.index(out.startIndex, offsetBy: start)
            let upper = out.characters.index(lower, offsetBy: length)
            out[lower..<upper].link = url
        }
        return out
    }

    /// "Page 3" or "Pages 2–4, 7".
    static func pagesLabel(_ pages: [Int]) -> String {
        (pages.count == 1 ? "Page " : "Pages ") + AIAnalysis.pageList(pages)
    }

    /// What the panel draws: `linked`, with each citation kept on one line (its spaces don't break and its
    /// dashes are joined to the numbers), so "(pp." never ends a line with "1–5)" on the next. Copy copies the
    /// answer as sent.
    static func displayed(_ answer: String, pageCount: Int, otherPages: [Int] = []) -> AttributedString {
        let linked = linked(answer, pageCount: pageCount, otherPages: otherPages)
        var out = AttributedString()
        for run in linked.runs {
            guard let url = run.link else {
                out.append(AttributedString(linked[run.range]))
                continue
            }
            var piece = AttributedString(unbreakable(String(linked[run.range].characters)))
            piece.link = url
            out.append(piece)
        }
        return out
    }

    /// "(pp. 1–5)" with no-break spaces and word joiners around its dashes.
    static func unbreakable(_ citation: String) -> String {
        var out = ""
        for character in citation {
            switch character {
            case " ": out.append("\u{00A0}")
            case "–", "-", "—": out.append("\u{2060}\(character)\u{2060}")
            default: out.append(character)
            }
        }
        return out
    }

    /// "- " or "* " at the start of a line (after any indent) becomes "• ". Copy still copies the answer as sent.
    static func bulleted(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            let body = line.drop { $0 == " " || $0 == "\t" }
            guard body.hasPrefix("- ") || body.hasPrefix("* ") else { return String(line) }
            return String(line[..<body.startIndex]) + "• " + body.dropFirst(2)
        }.joined(separator: "\n")
    }

    static func describe(_ sent: AIAnalysis.Prepared) -> String {
        var parts = ["The text of \(sent.sentPages.count == 1 ? "page" : "pages") \(AIAnalysis.pageList(sent.sentPages)) (\(sent.characters.formatted()) characters), with your request, went to Claude Code on this Mac, which sends it to Anthropic. Nothing else was sent, and Claude Code ran without tools or files."]
        if !sent.scannedPages.isEmpty {
            let one = sent.scannedPages.count == 1
            parts.append("\(one ? "Page" : "Pages") \(AIAnalysis.pageList(sent.scannedPages)) \(one ? "was a scan" : "were scans"), so Stitch read \(one ? "it" : "them") on this Mac first.")
        }
        if sent.toldWhatsDone {
            parts.append("So it knows what's done, it was told which form fields are filled in (not what's in them), on which pages boxes are ticked, and where you signed or initialed.")
        }
        if !sent.coveredPages.isEmpty {
            let one = sent.coveredPages.count == 1
            parts.append("Text under the white \(one ? "box" : "boxes") on \(one ? "page" : "pages") \(AIAnalysis.pageList(sent.coveredPages)) wasn't sent.")
        }
        if !sent.emptyPages.isEmpty {
            let one = sent.emptyPages.count == 1
            parts.append("\(one ? "Page" : "Pages") \(AIAnalysis.pageList(sent.emptyPages)) \(one ? "has" : "have") no text (a scan) and \(one ? "was" : "were") left out.")
        }
        if !sent.cutPages.isEmpty {
            let one = sent.cutPages.count == 1
            parts.append("The PDF is long, so \(one ? "page" : "pages") \(AIAnalysis.pageList(sent.cutPages)) \(one ? "was" : "were") left out or cut short.")
        }
        if let other = sent.otherTitle {
            parts.append(sent.otherSentPages.isEmpty
                ? "No text could be read from the other PDF, “\(other)”."
                : "To compare, the text of “\(other)” went too: \(sent.otherSentPages.count == 1 ? "page" : "pages") \(AIAnalysis.pageList(sent.otherSentPages)) (\(sent.otherCharacters.formatted()) characters).")
        }
        return parts.joined(separator: " ")
    }
}
