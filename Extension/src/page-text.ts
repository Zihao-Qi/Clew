// Where an article's text is on a page (SPEC "Progress"): the element holding most of
// the page's paragraph text, and its parts: paragraphs, headings, list items, quotes and
// code blocks.

const PARTS = "p, h1, h2, h3, h4, h5, h6, li, blockquote, pre";

/** Characters of paragraph text under `el`. */
function paragraphText(el: Element): number {
  let n = 0;
  for (const p of el.querySelectorAll("p")) n += (p.textContent ?? "").trim().length;
  return n;
}

/** Down from the body, into the child holding nearly all of the paragraph text, as long
 * as there is one: the article, without the page around it. Nothing without paragraphs. */
export function textRoot(doc: Document): Element | undefined {
  let at: Element | null = doc.body;
  if (!at) return undefined;
  let text = paragraphText(at);
  if (text === 0) return undefined;
  for (;;) {
    let best: Element | undefined;
    let bestText = 0;
    for (const child of at.children) {
      const t = paragraphText(child);
      if (t > bestText) {
        best = child;
        bestText = t;
      }
    }
    if (!best || bestText < 0.85 * text) return at;
    at = best;
    text = bestText;
  }
}

/** The parts of the text, in order; one inside another counts once, as the outer one
 * (a quote of three paragraphs is one part). Empty ones are left out. */
export function textParts(root: Element): Element[] {
  return [...root.querySelectorAll(PARTS)].filter((el) => {
    if (!(el.textContent ?? "").trim()) return false;
    for (let up = el.parentElement; up && up !== root; up = up.parentElement) {
      if (up.matches(PARTS)) return false;
    }
    return true;
  });
}
