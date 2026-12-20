const engine = globalThis.mermaid?.default ?? globalThis.mermaid;
engine.initialize({
  startOnLoad: false,
  securityLevel: "strict",
  htmlLabels: false,
  maxTextSize: 3200,
  maxEdges: 24,
  theme: "base",
  themeVariables: {
    fontFamily: '-apple-system, "PingFang SC", sans-serif',
    fontSize: "16px",
    primaryColor: "#edf5f1",
    primaryTextColor: "#172b25",
    primaryBorderColor: "#689789",
    lineColor: "#48675d",
    textColor: "#172b25"
  },
  flowchart: { useMaxWidth: false, htmlLabels: false, wrappingWidth: 360, padding: 12, rankSpacing: 29, nodeSpacing: 24 },
  sequence: { useMaxWidth: false, actorMargin: 36, mirrorActors: false, messageFontSize: 16 }
});

// Insert only our own line breaks. Model-supplied HTML is rejected by Swift.
function wrapLabel(label) {
  if (label.length <= 12 || !/[\u3400-\u9fff]/.test(label)) return label;
  const words = new Intl.Segmenter("zh", {granularity: "word"}).segment(label);
  const lines = [];
  let line = "";
  for (const {segment} of words) {
    if (line && line.length + segment.length > 12 && !/^[。，、：；！？）]/.test(segment)) {
      lines.push(line.trim());
      line = "";
    }
    line += segment;
  }
  lines.push(line.trim());
  return lines.join("<br/>");
}
async function renderDiagram(source, wrapped = false) {
  if (!wrapped && source.startsWith("flowchart")) {
    source = source.replace(/"([^"\n]+)"/g, (_, label) => '"' + wrapLabel(label) + '"');
  }
  const host = document.getElementById("diagram");
  const { svg } = await engine.render("drawing", source, host);
  const documentSVG = new DOMParser().parseFromString(svg, "image/svg+xml").documentElement;
  if (documentSVG.localName !== "svg" || documentSVG.querySelector("script, foreignObject, a, image")) {
    throw new Error("Unsupported diagram");
  }
  const box = documentSVG.getAttribute("viewBox")?.trim().split(/[\s,]+/).map(Number);
  if (!box || box.length !== 4 || !box.every(Number.isFinite) ||
      box[2] <= 0 || box[3] <= 0 || box[2] > 2500 || box[3] > 2500) {
    throw new Error("Invalid diagram size");
  }
  // Use vertical layout for a very wide chain without changing its edges.
  if (source.startsWith("flowchart LR") && box[2] > 520 && box[2] > 2.6 * box[3]) {
    return renderDiagram(source.replace(/^flowchart LR/, "flowchart TD"), true);
  }
  // Preserve root style: Mermaid stores the theme's CSS variables there.
  // Keep the live SVG paths and text for WebKit's vector PDF output.
  const width = Math.ceil(box[2]);
  const height = Math.ceil(box[3]);
  documentSVG.setAttribute("width", width);
  documentSVG.setAttribute("height", height);
  documentSVG.querySelectorAll(".node rect,rect.actor").forEach(rect => {
    rect.setAttribute("rx", "9");
    rect.setAttribute("ry", "9");
    rect.style.strokeWidth = "1.25px";
  });
  documentSVG.querySelectorAll(".flowchart-link").forEach(path => {
    path.style.strokeWidth = "1.6px";
  });
  const theme = document.createElement("style");
  theme.textContent = Array.from(documentSVG.querySelectorAll("style"), tag => tag.textContent).join("\n");
  documentSVG.querySelectorAll("style").forEach(tag => tag.remove());
  host.replaceChildren(theme,documentSVG);
  await document.fonts.ready;
  return {width, height};
}
