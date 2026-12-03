import { describe, expect, test } from "bun:test";
import { parseHTML } from "linkedom";
import { textParts, textRoot } from "../src/page-text";

const long = (s: string) => `${s} `.repeat(40);

const page = `<html><body>
  <nav><p>Home</p><p>About</p></nav>
  <main><div class="wrap">
    <article id="post">
      <h1>The title</h1>
      <p>${long("First paragraph")}</p>
      <blockquote><p>${long("Quoted")}</p><p>${long("Quoted more")}</p></blockquote>
      <ul><li>One point</li><li><p>${long("A point with a paragraph")}</p></li></ul>
      <pre>let code = 1</pre>
      <p>   </p>
      <p>${long("Last paragraph")}</p>
    </article>
    <aside><p>${long("Related")}</p><p>${long("Related")}</p><p>${long("Related")}</p></aside>
  </div></main>
</body></html>`;

describe("the article's text", () => {
  test("is the element holding nearly all the paragraph text", () => {
    const { document } = parseHTML(page);
    // The aside holds a quarter of the text: the article alone is under 85%, so its wrapper.
    expect(textRoot(document as unknown as Document)?.className).toBe("wrap");
    const { document: lean } = parseHTML(page.replace(/<aside>.*<\/aside>/s, ""));
    expect(textRoot(lean as unknown as Document)?.id).toBe("post");
  });

  test("its parts, each counted once, in order", () => {
    const { document } = parseHTML(page.replace(/<aside>.*<\/aside>/s, ""));
    const root = textRoot(document as unknown as Document)!;
    expect(textParts(root).map((el) => el.tagName.toLowerCase())).toEqual(["h1", "p", "blockquote", "li", "li", "pre", "p"]);
  });

  test("a page without paragraphs has no text to read", () => {
    const { document } = parseHTML("<html><body><div>Just a div</div></body></html>");
    expect(textRoot(document as unknown as Document)).toBeUndefined();
  });
});
