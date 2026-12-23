# Third-party notices

Stitch is copyright © 2026 Liam Blackshaw-Brown and licensed under the GNU Affero General Public License,
version 3 or (at your option) any later version. See [LICENSE](LICENSE).

## Built into Stitch

Stitch links **MuPDF** statically, for editing PDFs. MuPDF is copyright © Artifex Software, Inc. and
licensed under the GNU AGPL, version 3 or later. Stitch uses the 1.28.x maintenance branch (version
1.28.7, commit `464c506fc`), included as the git submodule `vendor/mupdf` from
https://github.com/ArtifexSoftware/mupdf.

MuPDF carries these libraries, and they're compiled into Stitch with it. Each one's full license is in its
folder under `vendor/mupdf/thirdparty/`.

| Library | What it does in MuPDF | License | License file |
|---|---|---|---|
| Brotli | compression | MIT | `brotli/LICENSE` |
| cmark-gfm | Markdown | BSD 2-Clause (and others, listed in its file) | `cmark-gfm/COPYING` |
| extract | DOCX and ODT output | GNU AGPL 3.0 | `extract/COPYING` |
| FreeType 2.14.3 | font rendering | FreeType License (FTL) | `freetype/LICENSE.TXT`, `freetype/docs/FTL.TXT` |
| Gumbo | HTML parsing | Apache 2.0 | `gumbo-parser/COPYING` |
| HarfBuzz | text shaping | "Old MIT" | `harfbuzz/COPYING` |
| jbig2dec | JBIG2 images | GNU AGPL 3.0 or later | `jbig2dec/LICENSE` |
| Little CMS (lcms2mt) | color management | MIT | `lcms2/LICENSE` |
| libjpeg | JPEG images | IJG License | `libjpeg/README` |
| MuJS | JavaScript engine (compiled in; Stitch turns JavaScript off) | ISC | `mujs/COPYING` |
| OpenJPEG | JPEG 2000 images | BSD 2-Clause | `openjpeg/LICENSE` |
| zlib | compression | zlib License | `zlib/LICENSE` |

MuPDF's other third-party folders (curl, freeglut, Leptonica, Tesseract, zint, zxing-cpp) aren't built:
`scripts/build-mupdf.sh` turns them off.

### Acknowledgements these licenses ask for

- This software is based in part on the work of the Independent JPEG Group.
- Portions of this software are copyright © 2026 The FreeType Project (https://freetype.org). All rights
  reserved.

## Used if you have them, not included

- **LibreOffice** (Mozilla Public License 2.0): if it's installed, Stitch runs it to turn Word, PowerPoint
  and Excel files into PDFs.
- **Claude Code** (Anthropic): if it's installed, Ask AI runs your own copy, signed in to your own account,
  under Anthropic's terms. Stitch doesn't include it and isn't made or endorsed by Anthropic.
