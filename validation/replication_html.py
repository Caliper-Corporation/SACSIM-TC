"""Turn a replication summary (Markdown + PNGs beside it) into one HTML file.

    python replication_html.py <summary.md>

Writes <summary>.html beside it with every image embedded as base64, so the
file opens in any browser and travels on its own. Refuses to overwrite.
Needs the `markdown` package (user site, so run WITHOUT -I).
"""
import base64, os, re, struct, sys

import markdown

CSS = """
:root { --ink:#0b0b0b; --ink2:#52514e; --rule:#e4e3df; --surf:#fcfcfb; --head:#f2f1ee; }
* { box-sizing: border-box; }
body { margin: 0; background: var(--surf); color: var(--ink);
       font: 15px/1.55 "Segoe UI", system-ui, sans-serif; }
main { max-width: 1100px; margin: 0 auto; padding: 40px 32px 80px; }
h1 { font-size: 28px; line-height: 1.25; margin: 0 0 6px; }
h1 + p { color: var(--ink2); margin-top: 0; }
h2 { font-size: 21px; margin: 44px 0 10px; padding-top: 18px; border-top: 1px solid var(--rule); }
h3 { font-size: 17px; margin: 30px 0 8px; }
hr { display: none; }
p, li { max-width: 78ch; }
p:has(> img) { max-width: none; }
ul { padding-left: 22px; }
li { margin: 4px 0; }
img { display: block; max-width: 100%; height: auto; margin: 18px 0 22px; }
table { border-collapse: collapse; margin: 14px 0 22px; font-size: 14px; display: block; max-width: 100%; overflow-x: auto; }
th, td { padding: 6px 12px; border-bottom: 1px solid var(--rule); text-align: left; vertical-align: top; }
th { background: var(--head); font-weight: 600; }
td:not(:first-child) { font-variant-numeric: tabular-nums; }
code { font-family: Consolas, monospace; font-size: 13px; background: var(--head); padding: 1px 4px; border-radius: 3px; }
@media print {
  main { max-width: none; padding: 0; }
  h2 { break-before: page; border-top: none; }
  img, table { break-inside: avoid; }
}
"""


def main():
    src = os.path.abspath(sys.argv[1])
    out = os.path.splitext(src)[0] + ".html"
    if os.path.exists(out):
        sys.exit("refusing to overwrite " + out)
    folder = os.path.dirname(src)
    text = open(src, encoding="utf-8").read()
    body = markdown.markdown(text, extensions=["tables", "sane_lists"])

    def embed(m):
        name = m.group(1)
        path = os.path.join(folder, name)
        if not os.path.isfile(path):
            sys.exit("image not found: " + path)
        raw = open(path, "rb").read()
        # Charts are drawn at 200 dpi; show them at half their pixel width so a
        # small chart stays small, capped at the column width by the CSS.
        width = struct.unpack(">I", raw[16:20])[0] // 2
        data = base64.b64encode(raw).decode("ascii")
        return 'width="%d" src="data:image/png;base64,%s"' % (width, data)

    body = re.sub(r'src="([^":]+\.png)"', embed, body)
    if re.search(r'<img(?![^>]*data:image)', body):
        sys.exit("an image was left unembedded")
    title = re.search(r"<h1>(.*?)</h1>", body).group(1)
    html = ('<!DOCTYPE html>\n<html lang="en">\n<head>\n<meta charset="utf-8">\n'
            '<meta name="viewport" content="width=device-width, initial-scale=1">\n'
            "<title>%s</title>\n<style>%s</style>\n</head>\n<body>\n<main>\n%s\n</main>\n</body>\n</html>\n"
            % (title, CSS, body))
    with open(out, "x", encoding="utf-8") as f:
        f.write(html)
    print("%s  %.1f MB" % (out, os.path.getsize(out) / 1e6))


if __name__ == "__main__":
    main()
