async function xeidaSecondRailContextMenu(panel, event) {
  if (event.defaultPrevented || event.target.closest?.("button, .button-toolbar, .ToolbarButtonPopup")) return;
  event.preventDefault();
  event.stopPropagation();
  event.persist();
  const customize = { ...((0, io.Z)("Customize Panels")), handler: panel.xeidaOpenSecondEditor };
  const menu = (await panel.toolbarMenu()) || [];
  const items = menu.filter(item => item.labelEnglish !== customize.labelEnglish);
  (0, Ao.Z)(panel.context, [customize, Ze.Z.separatorItem, ...items])(event);
}

function xeidaExtensionOrder() {
  const extensions = n(26376).Z.getState();
  const prefs = n(87241).Z;
  const stored = prefs.getSync("EXTENSION_BUTTON_ORDER_BROWSER") || [];
  const ranks = new Map(stored.map((id, index) => [id, index]));
  const ordered = [...extensions.keys()].sort((a, b) => (ranks.get(a) ?? -1) - (ranks.get(b) ?? -1));
  return { extensions, prefs, ordered };
}

function xeidaExtensionEntries(windowId) {
  const { extensions, ordered } = xeidaExtensionOrder();
  const privateWindow = ie.ZP.isIncognito(windowId);
  return ordered.flatMap(id => {
    const info = extensions.get(id)?.get(-1);
    if (!info || id === n(42481).Ug || (privateWindow && !info.allowInIncognito)) return [];
    return [{ id: "xeida-extension-row:" + id, extensionId: id, title: info.name || id, icon: info.badgeIcon }];
  });
}

function xeidaUseExtensionEditor(enabled, windowId) {
  const [expanded, setExpanded] = as.useState(false);
  const [entries, setEntries] = as.useState([]);
  const [marker, setMarker] = as.useState(null);
  const [announcement, setAnnouncement] = as.useState("");
  const dragged = as.useRef(null);
  const scrollFrame = as.useRef(0);
  const listId = as.useId();
  const active = enabled && expanded;

  as.useEffect(() => {
    if (!active) return;
    const store = n(26376).Z;
    const prefs = n(87241).Z;
    const update = () => setEntries(xeidaExtensionEntries(windowId));
    store.addListener(update);
    prefs.addListener("EXTENSION_BUTTON_ORDER_BROWSER", update);
    update();
    return () => {
      store.removeListener(update);
      prefs.removeListener("EXTENSION_BUTTON_ORDER_BROWSER", update);
    };
  }, [active, windowId]);

  as.useEffect(() => () => cancelAnimationFrame(scrollFrame.current), []);

  function move(id, target, after) {
    if (id === target) return;
    const { ordered, prefs } = xeidaExtensionOrder();
    const currentEntries = xeidaExtensionEntries(windowId);
    const visible = currentEntries.map(item => item.extensionId);
    const source = visible.indexOf(id);
    if (source < 0 || !visible.includes(target)) return;
    const destination = visible.filter(other => other !== id);
    const index = destination.indexOf(target) + Number(after);
    if (index === source) return;
    destination.splice(index, 0, id);
    const subset = new Set(visible);
    let next = 0;
    const result = ordered.map(id => subset.has(id) ? destination[next++] : id);
    prefs.set({ EXTENSION_BUTTON_ORDER_BROWSER: result });
    const entry = currentEntries[source];
    setAnnouncement(entry.title + " moved to position " + (index + 1) + " of " + visible.length);
  }

  function stopDrag() {
    dragged.current = null;
    cancelAnimationFrame(scrollFrame.current);
    scrollFrame.current = 0;
    setMarker(null);
  }

  function targetAt(drag) {
    const row = drag.editor.ownerDocument.elementFromPoint(drag.x, drag.y)?.closest("[data-xeida-extension]");
    if (!row || !drag.editor.contains(row)) return null;
    const box = row.getBoundingClientRect();
    return { id: row.dataset.xeidaExtension, edge: drag.y >= box.top + box.height / 2 ? "after" : "before" };
  }

  function refreshDrag() {
    const drag = dragged.current;
    if (!drag?.moved) return;
    const target = targetAt(drag);
    setMarker(previous => previous?.id === target?.id && previous?.edge === target?.edge ? previous : target);
    if (!drag.scrollArea) return;
    const box = drag.scrollArea.getBoundingClientRect();
    if (drag.x < box.left || drag.x > box.right || drag.y < box.top || drag.y > box.bottom) return;
    const speed = drag.y < box.top + 24 ? -8 : drag.y > box.bottom - 24 ? 8 : 0;
    if (!speed) return;
    const previousTop = drag.scrollArea.scrollTop;
    drag.scrollArea.scrollTop += speed;
    if (drag.scrollArea.scrollTop !== previousTop) scrollFrame.current = requestAnimationFrame(refreshDrag);
  }

  const arrow = enabled && as.createElement("button", {
    type: "button", className: "xeida-extension-editor-expand",
    "aria-label": active ? "Collapse extensions" : "Expand extensions", "aria-expanded": active,
    title: active ? "Collapse extensions" : "Expand extensions",
    onClick: event => { event.stopPropagation(); stopDrag(); setExpanded(value => !value); },
    onKeyDown: event => event.stopPropagation()
  }, as.createElement("span", { "aria-hidden": true }, active ? "▾" : "▸"));

  function row(item, offset) {
    const id = item.extensionId;
    return as.createElement("div", {
      className: "xeida-extension-editor-row",
      style: { transform: "translate3d(0, " + offset + "px, 0)" },
      "data-xeida-extension": id,
      "data-xeida-drop": marker?.id === id ? marker.edge : undefined
    },
    item.icon && as.createElement("img", { alt: "", src: item.icon, draggable: false }),
    as.createElement("span", { className: "xeida-extension-editor-name", title: item.title }, item.title),
    as.createElement("button", {
      type: "button", className: "xeida-extension-editor-handle",
      title: "Drag or use Alt+Up / Alt+Down",
      "aria-label": "Reorder " + item.title, "aria-describedby": listId,
      onKeyDown: event => {
        if (!event.altKey || !["ArrowUp", "ArrowDown"].includes(event.key)) return;
        event.preventDefault();
        event.stopPropagation();
        const down = event.key === "ArrowDown";
        const neighbor = entries[entries.findIndex(entry => entry.extensionId === id) + (down ? 1 : -1)];
        if (!neighbor) return;
        const button = event.currentTarget;
        move(id, neighbor.extensionId, down);
        requestAnimationFrame(() => { if (button.isConnected) button.scrollIntoView({ block: "nearest" }); });
      },
      onPointerDown: event => {
        if (event.button !== 0 || !event.isPrimary) return;
        const handle = event.currentTarget;
        const editor = handle.closest(".CustomizePanelPopup");
        let scrollArea = handle.parentElement;
        while (scrollArea && scrollArea !== editor.parentElement && !/auto|scroll/.test(getComputedStyle(scrollArea).overflowY)) {
          scrollArea = scrollArea.parentElement;
        }
        const { pointerId, clientX, clientY } = event;
        dragged.current = {
          id, pointerId, editor, startX: clientX, startY: clientY,
          scrollArea: scrollArea === editor.parentElement ? null : scrollArea
        };
        handle.setPointerCapture(pointerId);
        event.stopPropagation();
      },
      onPointerMove: event => {
        const drag = dragged.current;
        if (drag?.pointerId !== event.pointerId) return;
        drag.x = event.clientX;
        drag.y = event.clientY;
        drag.moved ||= Math.hypot(drag.x - drag.startX, drag.y - drag.startY) >= 4;
        cancelAnimationFrame(scrollFrame.current);
        refreshDrag();
      },
      onPointerUp: event => {
        const drag = dragged.current;
        if (drag?.pointerId !== event.pointerId) return;
        const target = drag.moved && targetAt({ ...drag, x: event.clientX, y: event.clientY });
        if (target) move(id, target.id, target.edge === "after");
        stopDrag();
      },
      onLostPointerCapture: stopDrag
    }, as.createElement(gS, { type: "reorder" })));
  }

  const status = active && as.createElement("div", { className: "xeida-extension-editor-status" },
    as.createElement("span", { id: listId }, "Use Alt+Up or Alt+Down to change position."),
    as.createElement("span", { role: "status" }, announcement)
  );
  return { entries: active ? entries : [], arrow, row, status };
}
