# Stitch

A Mac app for everyday PDF work: merge files into one PDF, sign and fill forms, edit pages and text, and
ask questions about a document. It works on your Mac and never changes your originals: saving always
makes a new file.

![A lease open in Stitch, with Ask AI listing its key dates and the page each one is on](docs/images/document-ai.png)

**Download:** [lbb2005.github.io/stitch](https://lbb2005.github.io/stitch/) (Apple silicon, macOS 14 or later), or the
latest `Stitch.dmg` from [Releases](https://github.com/LBB2005/stitch/releases/latest).

## What it does

**Merge and convert** (from the menu bar icon or the Stitch window)
- Drop PDFs, Word, PowerPoint and Excel files, CSVs and images, and get one PDF. Arrange the pages first;
  numbered files (`Lecture 1` … `Lecture 10`) line up in the right order.
- Shrink the result to fit an upload limit: images are recompressed, text stays sharp. If it still won't
  fit, Stitch offers to split it.
- Make scans searchable: Stitch reads them on your Mac and adds an invisible text layer.
- Convert images (HEIC and others) to JPEG or PDF.

**Sign and fill**
- Draw or type your signature and initials once. They're kept in your Keychain, protected by Touch ID.
- Save your details (name, email, address and so on) and fill forms with them in a click.
- A To-Do list shows the fields still empty and the places waiting for a signature.

**Edit**
- Reorder, rotate, duplicate, delete and extract pages.
- Change existing text, move things around a page, add text boxes and dates.
- Cover something with a white box, and it's removed from the saved copy, not just hidden.
- Find and replace, a history of every change with undo, and merging other files without leaving the
  document you're in.

**Ask AI** (optional, uses your own Claude Code: see below)
- Summarize, list key dates (and add them to Calendar), say what you need to do, point out the fine
  print, explain a passage in plain English, suggest a file name, compare with another PDF, or answer your
  own question. Answers cite their pages, and the citations are links.

![Merging four files in the Stitch window](docs/images/app-merge.png)

## Requirements

- A Mac with Apple silicon, running macOS 14 or later
- Xcode 26 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- Optional: [LibreOffice](https://www.libreoffice.org) for Word, PowerPoint and Excel files
  (`brew install --cask libreoffice`)
- Optional: [Claude Code](https://code.claude.com) for Ask AI

## Build and run

To build it from source instead:

```bash
git clone https://github.com/LBB2005/stitch.git
cd stitch
scripts/build.sh
open build/DerivedData/Build/Products/Debug/Stitch.app
```

The first build fetches and compiles MuPDF, which takes a few minutes. To install a Release copy in
`/Applications` (needed for Open at Login), run `scripts/install.sh`. To run the tests, run `scripts/test.sh`.

Builds are ad-hoc signed, so each new build is a new app to macOS, which asks again for Keychain,
notification and login-item permission. To keep those, sign with a certificate of your own: list them with
`security find-identity -v -p codesigning`, then pass one to any of the scripts:

```bash
scripts/install.sh CODE_SIGN_IDENTITY="Apple Development: Your Name (TEAMID)"
```

With a Developer ID certificate, `scripts/release.sh` builds a notarized `Stitch.dmg` you can give to other people
(instructions at the top of the script).

## Ask AI and your privacy

Stitch makes no network connections of its own: no accounts, analytics or update checks. LibreOffice runs
with internet access blocked, and links in PDFs ask before they open.

The one way text leaves your Mac is Ask AI, and only when you click one of its buttons. Stitch has no AI of
its own. It runs **your own copy of [Claude Code](https://code.claude.com)**, the `claude` command:

1. Stitch takes the text of the pages you're asking about (reading scans on your Mac). Anything under a
   white box is left out.
2. It runs `claude -p` in an empty folder with every tool, MCP server and settings file turned off, so Claude can only
   read the text and reply. It can't open files or run commands.
3. The answer streams into the sidebar. "What was sent" shows exactly which pages went.

Requests go to Anthropic under whatever Claude Code is signed into: they count toward your Claude plan's
usage limits, or are billed to your API account. Stitch never sees your password or sign-in token. If
Claude Code isn't signed in, **Sign In in Terminal…** opens Terminal so you sign in with Anthropic directly.
Anthropic's terms for Claude Code apply. Stitch isn't made, endorsed or supported by Anthropic.

To try Ask AI against your real Claude Code from the tests (this sends a made-up two-page PDF under your
account):

```bash
TEST_RUNNER_STITCH_REAL_CLAUDE=1 scripts/test.sh -only-testing:StitchTests/RealClaudeTests
```

## For developers

Swift 6 and SwiftUI with AppKit. PDFKit shows documents and MuPDF edits them. `CLAUDE.md` describes the
layout of the code and the rules it keeps (it doubles as the guide for AI coding agents). `docs/` holds the
specs, plans and audits. `project.yml` generates the Xcode project, which isn't checked in.

## License

Copyright © 2026 Liam Blackshaw-Brown. Stitch is free software under the
[GNU Affero General Public License, version 3 or later](LICENSE). It includes MuPDF (also AGPL) and the
libraries MuPDF carries; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
