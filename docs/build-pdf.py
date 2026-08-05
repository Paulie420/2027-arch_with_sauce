#!/usr/bin/env python3
"""
Build the TechHeart Arch guide: USER-GUIDE.md -> guide.html -> PDF.

    python3 docs/build-pdf.py

Needs the `markdown` package and a Chrome/Chromium binary. Chrome is used as
the PDF engine because it is the one HTML renderer that is already on nearly
every machine and handles modern CSS without argument.

    pip install markdown
"""

import html
import re
import shutil
import subprocess
import sys
from pathlib import Path

try:
    import markdown
except ImportError:
    sys.exit("Missing dependency: pip install markdown")

HERE = Path(__file__).resolve().parent
SRC = HERE / "USER-GUIDE.md"
HTML_OUT = HERE / "guide.html"
PDF_OUT = HERE / "TechHeart-Arch-Guide.pdf"

CHROME_CANDIDATES = [
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "/Applications/Chromium.app/Contents/MacOS/Chromium",
    "/Applications/Brave Browser.app/Contents/MacOS/Brave Browser",
    "google-chrome", "google-chrome-stable", "chromium", "chromium-browser",
]

# TechHeart palette — the same values the scripts print in 24-bit ANSI, so the
# document and the terminal look like the same product.
CSS = r"""
:root{
  --bg:#0b0d12; --bg2:#11141c; --bg3:#151925;
  --fg:#d7dbe6; --fg-dim:#8b93a7; --fg-faint:#5c6478;
  --cyan:#22d3ee; --orange:#fb923c; --purple:#c084fc;
  --green:#4ade80; --rose:#f43f5e; --yellow:#facc15;
  --line:#232838;
  --mono:"SF Mono","JetBrains Mono","Menlo","DejaVu Sans Mono",monospace;
  --sans:"Inter","Helvetica Neue","Segoe UI",system-ui,sans-serif;
}
*{ -webkit-print-color-adjust:exact; print-color-adjust:exact; box-sizing:border-box; }
@page{ size:A4; margin:16mm 15mm 18mm 15mm; }
html,body{ background:var(--bg); }
body{
  font-family:var(--sans); font-size:10.2pt; line-height:1.62;
  color:var(--fg); margin:0; padding:0;
  -webkit-font-smoothing:antialiased;
}

/* ── cover ─────────────────────────────────────────────────────────── */
.cover{
  page-break-after:always; break-after:page;
  height:250mm; display:flex; flex-direction:column; justify-content:center;
  position:relative; padding-left:4mm;
}
.cover::before{
  content:""; position:absolute; inset:0;
  background:
    radial-gradient(900px 420px at 12% 14%, rgba(34,211,238,.16), transparent 62%),
    radial-gradient(760px 400px at 88% 84%, rgba(251,146,60,.14), transparent 62%);
}
.cover > *{ position:relative; }
.cover pre.art{
  font-family:var(--mono); font-size:6.4pt; line-height:1.16;
  color:var(--cyan); margin:0 0 12mm 0; white-space:pre; letter-spacing:0;
  text-shadow:0 0 22px rgba(34,211,238,.35);
}
.cover h1{
  font-family:var(--mono); font-size:30pt; font-weight:700;
  margin:0 0 2mm 0; letter-spacing:-.6pt; line-height:1.1;
  background-image:linear-gradient(96deg,#22d3ee 0%,#c084fc 52%,#fb923c 100%);
  -webkit-background-clip:text; background-clip:text;
  -webkit-text-fill-color:transparent; color:transparent;
}
.cover .sub{
  font-family:var(--mono); font-size:12.5pt; color:var(--fg-dim);
  margin:0 0 10mm 0; letter-spacing:.4pt;
}
.cover .rule{
  height:2px; width:74mm; margin:0 0 9mm 0;
  background:linear-gradient(90deg,var(--cyan),var(--orange),transparent);
}
.cover .facts{ font-family:var(--mono); font-size:9.4pt; color:var(--fg-dim); line-height:2; }
.cover .facts b{ color:var(--cyan); font-weight:600; }
.cover .foot{
  position:absolute; bottom:0; left:4mm;
  font-family:var(--mono); font-size:8.6pt; color:var(--fg-faint);
}
.cover .foot span{ color:var(--orange); }

/* ── headings ──────────────────────────────────────────────────────── */
h1,h2,h3,h4{ font-family:var(--mono); font-weight:700; letter-spacing:-.2pt; }
h2{
  font-size:16pt; color:var(--cyan); margin:11mm 0 4mm;
  padding:0 0 2.4mm 0; border-bottom:1px solid var(--line);
  page-break-after:avoid; break-after:avoid;
}
h2::before{ content:"── "; color:var(--orange); }
h3{
  font-size:11.6pt; color:var(--orange); margin:7mm 0 2.6mm;
  page-break-after:avoid; break-after:avoid;
}
h3::before{ content:"▸ "; color:var(--purple); }
h4{ font-size:10pt; color:var(--purple); margin:5mm 0 2mm; }
h1:not(.cover h1){ font-size:19pt; color:var(--fg); margin:0 0 3mm; }

p{ margin:0 0 3.4mm; }
a{ color:var(--cyan); text-decoration:none; border-bottom:1px dotted rgba(34,211,238,.45); }
strong{ color:#fff; font-weight:650; }
em{ color:var(--fg-dim); }
hr{ border:0; height:1px; background:var(--line); margin:9mm 0; }

ul,ol{ margin:0 0 3.6mm; padding-left:5.2mm; }
li{ margin:0 0 1.6mm; }
li::marker{ color:var(--orange); }

/* ── code ──────────────────────────────────────────────────────────── */
code{
  font-family:var(--mono); font-size:8.9pt;
  background:var(--bg3); color:var(--green);
  padding:.6mm 1.4mm; border-radius:2px; border:1px solid var(--line);
}
pre{
  background:var(--bg2); border:1px solid var(--line);
  border-left:2.6px solid var(--cyan); border-radius:3px;
  padding:3.4mm 4mm; margin:0 0 4.4mm; overflow:hidden;
  page-break-inside:avoid; break-inside:avoid;
}
pre code{
  background:none; border:0; padding:0; color:#c9d3e4;
  font-size:8.5pt; line-height:1.58; white-space:pre-wrap; word-break:break-word;
}
/* the comment half of a shell line, dimmed by the highlighter below */
pre code .c{ color:var(--fg-faint); font-style:italic; }
pre code .k{ color:var(--orange); }
pre code .s{ color:var(--green); }

/* ── tables ────────────────────────────────────────────────────────── */
table{
  width:100%; border-collapse:collapse; margin:0 0 5mm;
  font-size:9.1pt; page-break-inside:avoid; break-inside:avoid;
}
th{
  text-align:left; font-family:var(--mono); font-size:8.4pt;
  text-transform:uppercase; letter-spacing:.6pt;
  color:var(--cyan); background:var(--bg2);
  padding:2.2mm 2.6mm; border-bottom:1.6px solid var(--cyan);
}
td{ padding:2.2mm 2.6mm; border-bottom:1px solid var(--line); vertical-align:top; }
tr:nth-child(even) td{ background:rgba(255,255,255,.018); }
td code{ font-size:8.3pt; }

/* ── blockquote = the callout box ──────────────────────────────────── */
blockquote{
  margin:0 0 4.6mm; padding:3.2mm 4mm;
  background:linear-gradient(90deg, rgba(251,146,60,.10), rgba(251,146,60,.02));
  border:1px solid rgba(251,146,60,.30); border-left:2.6px solid var(--orange);
  border-radius:3px; page-break-inside:avoid; break-inside:avoid;
}
blockquote p{ margin:0 0 2mm; font-size:9.5pt; }
blockquote p:last-child{ margin:0; }
blockquote strong{ color:var(--orange); }
blockquote code{ font-size:8.4pt; }

/* ── contents list ─────────────────────────────────────────────────── */
.toc ol{ list-style:none; padding:0; counter-reset:toc; }
.toc li{ counter-increment:toc; font-family:var(--mono); font-size:10pt; margin:0 0 2.2mm; }
.toc li::before{
  content:counter(toc,decimal-leading-zero) "  ";
  color:var(--orange); font-weight:700;
}
.toc a{ border:0; color:var(--fg); }
"""

ASCII_ART = r"""
 ████████╗███████╗ ██████╗██╗  ██╗██╗  ██╗███████╗ █████╗ ██████╗ ████████╗
 ╚══██╔══╝██╔════╝██╔════╝██║  ██║██║  ██║██╔════╝██╔══██╗██╔══██╗╚══██╔══╝
    ██║   █████╗  ██║     ███████║███████║█████╗  ███████║██████╔╝   ██║
    ██║   ██╔══╝  ██║     ██╔══██║██╔══██║██╔══╝  ██╔══██║██╔══██╗   ██║
    ██║   ███████╗╚██████╗██║  ██║██║  ██║███████╗██║  ██║██║  ██║   ██║
    ╚═╝   ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝  ╚═╝╚══════╝╚═╝  ╚═╝╚═╝  ╚═╝   ╚═╝
"""

COVER = """
<div class="cover">
  <pre class="art">{art}</pre>
  <h1>Arch Linux<br>with extra sauce</h1>
  <div class="sub">The owner's manual</div>
  <div class="rule"></div>
  <div class="facts">
    <b>LUKS2</b> root · one keyslot · no passphrase exists<br>
    <b>USB keyfile</b> unlock · silent boot, nothing to type<br>
    <b>Btrfs</b> subvolumes · bootable snapshots in the GRUB menu<br>
    <b>KDE Plasma</b> + Hyprland · themed end to end
  </div>
  <div class="foot">v{version} &nbsp;·&nbsp; <span>techheart.life</span>
    &nbsp;·&nbsp; github.com/Paulie420/2027-arch_with_sauce</div>
</div>
"""

VERSION = "3.0"


def highlight_shell(code_html: str) -> str:
    """Dim trailing shell comments. Deliberately minimal: a real syntax
    highlighter on a page this dark adds noise, not information."""
    out = []
    for line in code_html.split("\n"):
        # only when # starts a comment, not inside an obvious string/param
        m = re.search(r"(\s)(#(?!\{).*)$", line)
        if m and not line.lstrip().startswith("#!"):
            line = line[: m.start(1)] + m.group(1) + '<span class="c">' + m.group(2) + "</span>"
        elif line.lstrip().startswith("#") and not line.lstrip().startswith("#!"):
            line = '<span class="c">' + line + "</span>"
        out.append(line)
    return "\n".join(out)


def build_html() -> str:
    md_text = SRC.read_text(encoding="utf-8")

    # The cover replaces the markdown title block, and the hand-written
    # Contents list becomes the styled TOC.
    md_text = re.sub(r"^# Arch Linux.*?\n---\n", "", md_text, count=1, flags=re.S)

    body = markdown.markdown(
        md_text,
        extensions=["tables", "fenced_code", "attr_list", "sane_lists"],
    )

    # Dim shell comments inside code blocks only.
    body = re.sub(
        r"(<pre><code[^>]*>)(.*?)(</code></pre>)",
        lambda m: m.group(1) + highlight_shell(m.group(2)) + m.group(3),
        body,
        flags=re.S,
    )

    # Wrap the Contents ordered list so it picks up the .toc styling.
    body = re.sub(
        r"(<h2[^>]*>Contents</h2>\s*)(<ol>.*?</ol>)",
        lambda m: m.group(1) + '<div class="toc">' + m.group(2) + "</div>",
        body,
        flags=re.S,
    )

    cover = COVER.format(art=html.escape(ASCII_ART.strip("\n")), version=VERSION)
    return (
        "<!doctype html><html><head><meta charset='utf-8'>"
        "<title>Arch Linux with extra sauce — the owner's manual</title>"
        f"<style>{CSS}</style></head><body>{cover}{body}</body></html>"
    )


def find_chrome() -> str:
    for c in CHROME_CANDIDATES:
        if Path(c).exists():
            return c
        found = shutil.which(c)
        if found:
            return found
    sys.exit("No Chrome/Chromium found — install one, or add its path to CHROME_CANDIDATES.")


def main() -> None:
    HTML_OUT.write_text(build_html(), encoding="utf-8")
    print(f"wrote {HTML_OUT.name} ({HTML_OUT.stat().st_size:,} bytes)")

    chrome = find_chrome()
    subprocess.run(
        [
            chrome,
            "--headless",
            "--disable-gpu",
            "--no-sandbox",
            "--no-pdf-header-footer",
            "--run-all-compositor-stages-before-draw",
            "--virtual-time-budget=10000",
            f"--print-to-pdf={PDF_OUT}",
            HTML_OUT.as_uri(),
        ],
        check=True,
        capture_output=True,
    )

    if not PDF_OUT.exists() or PDF_OUT.stat().st_size < 20_000:
        sys.exit("Chrome produced no usable PDF.")
    print(f"wrote {PDF_OUT.name} ({PDF_OUT.stat().st_size:,} bytes)")


if __name__ == "__main__":
    main()
