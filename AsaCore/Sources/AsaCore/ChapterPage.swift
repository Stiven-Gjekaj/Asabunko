/// A place in a chapter. The page goes to the words, else to the element, and else to the part.
/// With no part, the page then stays where it is.
public struct ChapterPlace: Encodable, Equatable, Sendable {
    /// The part of the chapter before the screen, from 0 to 1.
    public var part: Double?
    /// The ID or the name of an element, such as a note.
    public var element: String?
    public var words: String?
    /// The number of the UTF-16 units of the chapter before the words, with no white space. The page goes to the
    /// words that are nearest to it. With nil, it goes to the first ones.
    public var start: Int?

    public static func part(_ part: Double) -> Self { Self(part: part) }
    public static func element(_ element: String) -> Self { Self(element: element) }
    public static func words(_ words: String, start: Int? = nil, part: Double? = nil) -> Self { Self(part: part, words: words, start: start) }
}

/// The scripts and the style that the app puts into the page of a chapter. They run in the world of the app,
/// so the scripts of the book do not see them.
public enum ChapterPage {
    /// Reports the place on each scroll and each tap that is not on a link.
    public static let reports = """
    (function () {
      // A chapter with no viewport is laid out at 980 points, so the text is too small.
      let viewport = document.querySelector('meta[name=viewport]');
      if (!viewport) { viewport = document.createElement('meta'); viewport.name = 'viewport'; (document.head || document.documentElement).appendChild(viewport); }
      viewport.content = 'width=device-width, initial-scale=1, viewport-fit=cover';
      let timer = null;
      window.addEventListener('scroll', function () {
        if (timer) return;
        timer = setTimeout(function () { timer = null; window.webkit.messageHandlers.reader.postMessage({ position: window.asabunko.place() }); }, 250);
      }, { passive: true });
      document.addEventListener('click', function (event) {
        if (event.target.closest('a')) return;
        window.webkit.messageHandlers.reader.postMessage({ tap: true });
      });
    })();
    """

    /// The calls of the reader. A sentence and a mark are ranges of the text of the page, and the CSS Custom
    /// Highlight API shows them with no change of the page.
    public static let tools = """
    (function () {
      function textNodes() {
        const walker = document.createTreeWalker(document.body || document.documentElement, NodeFilter.SHOW_TEXT, {
          acceptNode: (node) => node.nodeValue.trim() && !node.parentElement.closest('script, style') ? NodeFilter.FILTER_ACCEPT : NodeFilter.FILTER_REJECT });
        const list = [];
        while (walker.nextNode()) list.push(walker.currentNode);
        return list;
      }
      // All the text of the page in one string, with the start of each text node in it.
      function flat() {
        const nodes = textNodes(); const starts = []; let text = '';
        for (const node of nodes) { starts.push(text.length); text += node.nodeValue; }
        return { nodes, starts, text };
      }
      function locate(f, offset) {
        let low = 0, high = f.nodes.length - 1;
        while (low < high) { const mid = (low + high + 1) >> 1; if (f.starts[mid] <= offset) low = mid; else high = mid - 1; }
        return { node: f.nodes[low], offset: Math.min(offset - f.starts[low], f.nodes[low].nodeValue.length) };
      }
      function range(f, start, end) {
        const a = locate(f, start), b = locate(f, Math.max(end - 1, start));
        const r = document.createRange(); r.setStart(a.node, a.offset); r.setEnd(b.node, b.offset + 1); return r;
      }
      // The text with no white space and no soft hyphens, and the offset of each unit in the full text.
      // The words of two paragraphs have line breaks between them, and the text of the page can have none there.
      function dense(text) {
        let words = ''; const at = [];
        for (let i = 0; i < text.length; i++) if (!/[\\s\\u00ad]/.test(text[i])) { words += text[i]; at.push(i); }
        return { words, at };
      }
      // Small letters, with the same number of units.
      function small(text) {
        const all = text.toLowerCase();
        return all.length === text.length ? all : Array.from(text, (c) => c.toLowerCase().length === c.length ? c.toLowerCase() : c).join('');
      }
      function nearest(text, words, start) {
        let best = text.indexOf(words);
        for (let at = best; start != null && at >= 0; at = text.indexOf(words, at + 1)) if (Math.abs(at - start) < Math.abs(best - start)) best = at;
        return best;
      }
      // The range of the words in the page that are nearest to the start, or null. The same letters come before large and small letters that are not the same.
      function seek(f, text, start) {
        const page = f.dense || (f.dense = dense(f.text)), words = dense(String(text)).words;
        if (!words) return null;
        let at = nearest(page.words, words, start);
        if (at < 0) at = nearest(small(page.words), small(words), start);
        return at < 0 ? null : range(f, page.at[at], page.at[at + words.length - 1] + 1);
      }
      // A chapter with vertical lines scrolls from side to side. With "vertical-rl" it starts at the right,
      // and its scroll goes from 0 down.
      function axis() {
        const mode = getComputedStyle(document.body || document.documentElement).writingMode, root = document.documentElement;
        return /^(vertical|sideways)/.test(mode)
          ? { sideways: true, sign: mode.endsWith('-rl') ? -1 : 1, max: root.scrollWidth - window.innerWidth, at: Math.abs(window.scrollX) }
          : { sideways: false, sign: 1, max: root.scrollHeight - window.innerHeight, at: window.scrollY };
      }
      // The part of the chapter before the screen, from 0 to 1.
      function part() { const a = axis(); return a.max > 0 ? Math.min(Math.max(a.at / a.max, 0), 1) : 0; }
      function goToPart(part) { const a = axis(), to = a.sign * part * Math.max(a.max, 0); window.scrollTo(a.sideways ? to : 0, a.sideways ? 0 : to); }
      function show(r) {
        const rect = r.getBoundingClientRect(), a = axis(), width = window.innerWidth;
        if (a.sideways) {
          if (rect.left < 20 || rect.right > width - 20) window.scrollBy(a.sign < 0 ? rect.right - width * 2 / 3 : rect.left - width / 3, 0);
        } else if (rect.top < 60 || rect.bottom > window.innerHeight - 90) window.scrollBy(0, rect.top - window.innerHeight / 3);
      }
      let sentences = null;
      window.asabunko = {
        // The place for the library. A chapter that fits the screen is read.
        place() { return axis().max > 0 ? part() : 1; },
        // Goes to a ChapterPlace.
        go(place) {
          const words = place.words && seek(flat(), place.words, place.start);
          if (words) { CSS.highlights.set('asabunko-find', new Highlight(words)); show(words); return; }
          const element = place.element && (document.getElementById(place.element) || document.getElementsByName(place.element)[0]);
          if (element && element.getClientRects().length) { show(element); return; }
          if (place.part != null) goToPart(place.part);
        },
        // Puts the style of the reader into the page. The text keeps its place.
        applyStyle(css) {
          const old = part();
          let style = document.getElementById('asabunko-style');
          if (!style) { style = document.createElement('style'); style.id = 'asabunko-style'; document.head.appendChild(style); }
          style.textContent = css;
          goToPart(old);
        },
        sentences() {
          const f = flat(); const list = [];
          const pattern = /[^.!?\\u3002\\uff01\\uff1f\\u2026]+[.!?\\u3002\\uff01\\uff1f\\u2026]*["'\\u201d\\u2019\\u300d\\u300f)\\]]*\\s*/g;
          let m;
          while ((m = pattern.exec(f.text))) {
            const words = m[0].trim();
            if (words) list.push({ words, start: m.index, end: m.index + m[0].trimEnd().length });
          }
          sentences = { f, list };
          return list.map((s) => s.words);
        },
        markSentence(index) {
          if (!sentences || !sentences.list[index]) return;
          const s = sentences.list[index]; const r = range(sentences.f, s.start, s.end);
          CSS.highlights.set('asabunko-speech', new Highlight(r)); show(r);
        },
        clear(name) { CSS.highlights.delete(name); },
        // Shows the marks. Each one has its words and its start, as a ChapterPlace.
        marks(list) {
          const f = flat(); const h = new Highlight();
          for (const mark of list) { const r = seek(f, mark.words, mark.start); if (r) h.add(r); }
          CSS.highlights.set('asabunko-marks', h);
        },
        // The words that the user selected, as a ChapterPlace, or null.
        selection() {
          const selection = window.getSelection(), words = String(selection || '').trim();
          if (!words) return null;
          const r = selection.getRangeAt(0); let before = '';
          for (const node of textNodes()) {
            if (node === r.startContainer) { before += node.nodeValue.slice(0, r.startOffset); break; }
            if (r.comparePoint(node, 0) >= 0) break;
            before += node.nodeValue;
          }
          return { words, start: dense(before).words.length, part: part() };
        },
        visible() {
          for (const node of textNodes()) {
            const r = document.createRange(); r.selectNodeContents(node); const rect = r.getBoundingClientRect(), a = axis();
            if (a.sideways ? (a.sign < 0 ? rect.left < window.innerWidth : rect.right > 0) : rect.bottom > 60) return node.nodeValue.trim().slice(0, 80);
          }
          return '';
        },
      };
    })();
    """

    /// The rules of a content rule list that stop each load from a server. A filter cannot have a "|".
    public static let noServer = #"[{"trigger": {"url-filter": "^https?:"}, "action": {"type": "block"}}, {"trigger": {"url-filter": "^wss?:"}, "action": {"type": "block"}}]"#

    /// The colors of the sentence of the speech, of the marks, and of a result of a search.
    public static let css = """
    ::highlight(asabunko-speech) { background-color: rgba(230, 170, 40, 0.35); }
    ::highlight(asabunko-marks) { background-color: rgba(255, 214, 10, 0.45); }
    ::highlight(asabunko-find) { background-color: rgba(60, 150, 255, 0.35); }
    """
}
