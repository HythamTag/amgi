//
//  TypedLinesPage.swift
//  Handwriting
//

import Foundation

package extension [ReadSign] {
    /// The same formula, and every sign can be found on the page as `s` with
    /// its number.
    var markedTeX: String { TypedLinesPage.marked(self) }
}

/// The web page that shows what was read: one block for each line. Every sign
/// of a formula can be touched.
enum TypedLinesPage {
    /// The same signs, each one with a class of its own. Nothing is wrapped
    /// where LaTeX wants a bare sign, such as after `\left`.
    static func marked(_ signs: [ReadSign]) -> String {
        var parts: [String] = [], argument = 0, depth = 0, option = false, columns = false
        for (number, sign) in signs.enumerated() {
            let last = number > 0 ? signs[number - 1].text : ""
            // The columns in "\begin{array}{cc}".
            if sign.text == "{", last.hasPrefix("\\begin{array") || last.hasPrefix("\\begin{tabular") { columns = true }
            // The number of a root, or the space after "\\".
            if sign.text == "[", last == "\\sqrt" || last == "\\\\" { option = true }
            if sign.text == "{", spaces.contains(last) { argument = 1 }
            if argument > 0 || columns {
                if sign.text == "{" { depth += 1 }
                if sign.text == "}" { depth -= 1 }
            }
            let isBare = columns || option || argument > 0 || bare.contains(last)
            parts.append(isBare || !isMarkable(sign.text) ? sign.text : "\\class{s\(number)}{\(sign.text)}")
            if option, sign.text == "]" { option = false }
            if depth == 0, sign.text == "}" { (columns, argument) = (false, 0) }
        }
        return TeXSigns.joined(parts)
    }

    private static let bare: Set<String> = [
        "\\left", "\\right", "\\middle", "\\big", "\\Big", "\\bigg", "\\Bigg", "\\bigl", "\\bigr", "\\Bigl", "\\Bigr", "\\not",
    ]
    private static let spaces: Set<String> = ["\\hspace", "\\vspace", "\\kern", "\\rule", "\\phantom", "\\tag", "\\label"]

    private static func isMarkable(_ sign: String) -> Bool {
        TeXSigns.isVisible(sign) && !unmarkable.contains(sign)
    }

    /// Orders for the signs around them, or signs that MathJax puts together
    /// with their neighbours.
    private static let unmarkable: Set<String> = [
        "\\hspace", "\\vspace", "\\kern", "\\rule", "\\tag", "\\label", "\\color", "\\cr", "\\over", "\\choose", "\\atop", "\\mod", "\\bmod", "'", "\\limits",
        "\\nonumber", "\\notag", "\\rm", "\\bf", "\\it", "\\cal", "\\tiny", "\\small", "\\large", "\\Large", "\\ensuremath", "\\cancel", "\\boxed", "#", "%", "$",
    ]

    static let html = """
        <!doctype html><html><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <style>
        \(Letters.fontFaces)
        html, body { margin: 0; background: transparent; -webkit-user-select: none; user-select: none; }
        body { font-size: 24px; padding: 12px 14px; color: var(--ink); }
        .row { display: flex; flex-wrap: wrap; align-items: center; }
        .line { min-height: 44px; max-width: 100%; box-sizing: border-box; display: flex; align-items: center; margin: 2px 0; padding: 0 6px; overflow-x: auto; border: var(--frame, 0); border-radius: 10px; }
        .line > * { flex: none; }
        .words { white-space: pre-wrap; flex: 0 1 auto; padding: 6px 2px; }
        .empty { opacity: 0.6; }
        mjx-container { margin: 0 !important; padding: 8px 2px; cursor: pointer; }
        .unsure { outline: 2px dashed var(--mark); outline-offset: 2px; border-radius: 3px; }
        .open { outline: 2px solid var(--accent); outline-offset: 2px; border-radius: 3px; }
        </style>
        <script>
        window.MathJax = {
            tex: { packages: { '[+]': ['mathtools', 'html'], '[-]': ['noerrors', 'noundefined', 'textmacros'] } },
            loader: { load: ['[tex]/mathtools', '[tex]/html'], paths: { mathjax: 'amgi-asset://assets/mathjax/vendor' } },
            startup: { typeset: false },
            options: { enableMenu: false }
        };
        let last = 0, hadMath = false;
        function withinTime(work) {
            let timer;
            return Promise.race([
                work,
                new Promise((_, reject) => { timer = setTimeout(() => reject(new Error('Math preview timed out')), 2000); })
            ]).finally(() => clearTimeout(timer));
        }
        async function draw(tex) {
            const node = await MathJax.tex2chtmlPromise(tex, { em: 24, ex: 10.5, containerWidth: 1000, display: true });
            const error = node.querySelector('mjx-merror');
            if (error) throw new Error(error.dataset.mjxError ?? 'error');
            return node;
        }
        async function show(lines, look) {
            const mine = ++last;
            for (const [name, value] of Object.entries(look)) document.documentElement.style.setProperty('--' + name, value);
            document.body.style.fontFamily = look.font;
            document.body.style.fontSize = look.size;
            const all = document.createElement('div'), formulas = [], problems = [];
            let row = null;
            for (const [number, line] of lines.entries()) {
                const box = document.createElement('div');
                box.className = 'line';
                box.dataset.line = number;
                if (line.words !== undefined || !line.tex) {
                    const words = document.createElement('div');
                    words.className = line.words ? 'words' : 'words empty';
                    words.textContent = line.words || look.nothing;
                    box.append(words);
                } else {
                    const raw = document.createElement('code');
                    raw.className = 'words';
                    raw.dir = 'ltr';
                    raw.textContent = line.tex;
                    box.append(raw);
                    formulas.push({ line, number, raw });
                }
                if (!row || !line.beside) {
                    row = document.createElement('div');
                    row.className = 'row';
                    all.append(row);
                }
                row.append(box);
            }
            document.body.replaceChildren(all);
            if (formulas.length === 0 && !hadMath) return problems;
            try {
                await withinTime(MathJax.startup.promise);
                if (typeof MathJax.tex2chtmlPromise !== 'function') throw new Error('Math preview unavailable');
            } catch {
                return formulas.map(({ number }) => number);
            }
            for (const { line, number, raw } of formulas) {
                for (const tex of [line.marked, line.tex]) {
                    try {
                        const node = await withinTime(draw(tex));
                        if (mine !== last) return null;
                        for (const sign of line.unsure) node.querySelector('.s' + sign)?.classList.add('unsure');
                        if (line.open !== undefined) node.querySelector('.s' + line.open)?.classList.add('open');
                        raw.replaceWith(node);
                        break;
                    } catch {
                        if (tex === line.tex) problems.push(number);
                    }
                }
            }
            if (mine !== last) return null;
            MathJax.startup.document.clear();
            MathJax.startup.document.updateDocument();
            hadMath = formulas.length > 0;
            return problems;
        }
        // The sign below the finger, or else the nearest one of that line.
        function found(line, x, y) {
            let best = null, least = 28;
            for (const node of line.querySelectorAll('mjx-container [class]')) {
                const sign = [...node.classList].find((name) => /^s[0-9]+$/.test(name));
                if (!sign) continue;
                const area = node.getBoundingClientRect();
                const away = Math.hypot(Math.max(area.left - x, 0, x - area.right), Math.max(area.top - y, 0, y - area.bottom));
                // Of two that both lie below the finger the one with the nearer middle.
                const score = away + Math.hypot(area.left + area.width / 2 - x, area.top + area.height / 2 - y) / 50;
                if (score < least) { least = score; best = { sign: Number(sign.slice(1)), area }; }
            }
            return best;
        }
        document.addEventListener('click', (event) => {
            const line = event.target.closest('.line');
            if (!line) return;
            const best = found(line, event.clientX, event.clientY), area = best?.area ?? line.firstElementChild.getBoundingClientRect();
            window.webkit?.messageHandlers.touched.postMessage({
                line: Number(line.dataset.line), sign: best ? best.sign : -1, x: area.x, y: area.y, width: area.width, height: area.height
            });
        });
        </script>
        <script src="amgi-asset://assets/mathjax/vendor/tex-chtml-full.js"></script>
        </head><body></body></html>
        """
}
