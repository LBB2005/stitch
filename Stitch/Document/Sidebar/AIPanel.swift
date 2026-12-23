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

    var body: some View {
        @Bindable var ui = ui
        let ai = ui.ai
        PanelScaffold(title: "Ask AI") {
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
                }
                Button { controller.explainSelection() } label: {
                    Label("Explain the selected text", systemImage: "text.quote")
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .help("Select text in the PDF, then click to have it explained in plain English")
                HStack(spacing: 4) {
                    TextField("Ask about this PDF", text: $ui.ai.question)
                        .textFieldStyle(.roundedBorder)
                        .focused($questionFocused)
                        .onSubmit { controller.askAIQuestion() }
                    Button { controller.askAIQuestion() } label: { Image(systemName: "arrow.up.circle.fill") }
                        .buttonStyle(.borderless)
                        .font(.system(size: 16))
                        .disabled(ai.question.trimmingCharacters(in: .whitespaces).isEmpty)
                        .help("Ask")
                        .accessibilityLabel("Ask")
                }
            }
            .controlSize(.small)
            .disabled(ai.cliMissing)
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
                        AnswerView(ai: ai, request: request) { controller.goToCitedPage($0) }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(request.title)
                .font(.system(size: 12, weight: .semibold))
                .lineLimit(3)
            if !ai.answer.isEmpty {
                Text(AIAnswerText.linked(ai.answer, pageCount: ai.pageCount))
                    .font(.system(size: 12))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { url in
                        guard url.scheme == "stitch-page", let n = Int(url.host() ?? "") else { return .discarded }
                        goToPage(n)
                        return .handled
                    })
            }
            switch ai.phase {
            case .running:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(ai.sent == nil ? "Reading the pages…" : ai.answer.isEmpty ? "Asking Claude…" : "Writing…")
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
            case .idle, .done:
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

/// The answer's text as the panel shows it.
enum AIAnswerText {
    /// The answer with each "(p. N)" a link to its page, and its "- " bullets shown as "•".
    static func linked(_ answer: String, pageCount: Int) -> AttributedString {
        let text = bulleted(answer)
        var out = AttributedString(text)
        for citation in AIAnalysis.citations(in: text, pageCount: pageCount) {
            guard let page = citation.pages.first, let url = URL(string: "stitch-page://\(page)") else { continue }
            let start = text.distance(from: text.startIndex, to: citation.range.lowerBound)
            let length = text.distance(from: citation.range.lowerBound, to: citation.range.upperBound)
            guard start + length <= out.characters.count else { continue }
            let lower = out.characters.index(out.startIndex, offsetBy: start)
            let upper = out.characters.index(lower, offsetBy: length)
            out[lower..<upper].link = url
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
        var parts = ["The text of \(sent.sentPages.count == 1 ? "page" : "pages") \(AIAnalysis.pageList(sent.sentPages)) (\(sent.characters.formatted()) characters), with your question, went to Claude Code on this Mac, which sends it to Anthropic. Nothing else was sent, and Claude Code ran without tools or files."]
        if !sent.emptyPages.isEmpty {
            let one = sent.emptyPages.count == 1
            parts.append("\(one ? "Page" : "Pages") \(AIAnalysis.pageList(sent.emptyPages)) \(one ? "has" : "have") no text (a scan) and \(one ? "was" : "were") left out.")
        }
        if !sent.cutPages.isEmpty {
            let one = sent.cutPages.count == 1
            parts.append("The PDF is long, so \(one ? "page" : "pages") \(AIAnalysis.pageList(sent.cutPages)) \(one ? "was" : "were") left out or cut short.")
        }
        return parts.joined(separator: " ")
    }
}
