// Copy buttons on code blocks, and Windows / Linux tabs that stay in step
// across the page (the choice is remembered when the browser allows it).

document.querySelectorAll("pre").forEach((pre) => {
  const wrap = document.createElement("div");
  wrap.className = "codeblock";
  pre.replaceWith(wrap);
  wrap.appendChild(pre);
  const button = document.createElement("button");
  button.className = "copy";
  button.type = "button";
  button.textContent = "Copy";
  button.addEventListener("click", async () => {
    try {
      await navigator.clipboard.writeText(pre.innerText.replace(/\n$/, ""));
      button.textContent = "Copied";
    } catch {
      button.textContent = "Select and copy";
    }
    setTimeout(() => { button.textContent = "Copy"; }, 1500);
  });
  wrap.appendChild(button);
});

const KEY = "axt1800-oc-os";

function choose(os) {
  document.querySelectorAll(".tabs").forEach((tabs) => {
    const has = tabs.querySelector(`[data-os="${os}"]`);
    if (!has) return;
    tabs.querySelectorAll(".tablist button").forEach((b) => {
      b.setAttribute("aria-selected", String(b.dataset.os === os));
    });
    tabs.querySelectorAll(".tabpanel").forEach((p) => {
      p.hidden = p.dataset.os !== os;
    });
  });
  try { localStorage.setItem(KEY, os); } catch { /* storage unavailable */ }
}

document.querySelectorAll(".tabs").forEach((tabs) => {
  const list = document.createElement("div");
  list.className = "tablist";
  list.setAttribute("role", "tablist");
  tabs.querySelectorAll(".tabpanel").forEach((panel) => {
    const b = document.createElement("button");
    b.type = "button";
    b.setAttribute("role", "tab");
    b.dataset.os = panel.dataset.os;
    b.textContent = panel.dataset.label;
    b.addEventListener("click", () => choose(panel.dataset.os));
    list.appendChild(b);
  });
  tabs.prepend(list);
});

let saved = null;
try { saved = localStorage.getItem(KEY); } catch { /* storage unavailable */ }
choose(saved || "linux");
