// Included inside Vivaldi's panel controller by patch.mjs.
xeidaSecondStorage = "xeida.native-split-panels.v3";
xeidaBothStorage = "xeida.panels.both";
xeidaManagerPanel = {
  id: "WEBPANEL_xeida-extension-manager", title: "Manage Extensions",
  url: "chrome://extensions/", showPanel: false
};

xeidaMountNativeRails() {
  const key = Symbol.for("xeida.vivaldi.native-split-panels");
  globalThis[key] ??= new Map();
  globalThis[key].set(this.winId, this);
  this.context.document.defaultView.chrome.storage.onChanged.addListener(this.xeidaOnSettingsChanged);
  void this.xeidaRestoreSecond();
}

xeidaUnmountNativeRails() {
  this.xeidaUnmounted = true;
  const registry = globalThis[Symbol.for("xeida.vivaldi.native-split-panels")];
  if (registry?.get(this.winId) === this) registry.delete(this.winId);
  this.context.document.defaultView.chrome.storage.onChanged.removeListener(this.xeidaOnSettingsChanged);
}

xeidaOnSettingsChanged = (changes, area) => {
  if (area === "local" && Object.hasOwn(changes, this.xeidaBothStorage)) {
    this.setState({ xeidaBoth: changes[this.xeidaBothStorage].newValue === true, xeidaSecondEditor: false });
  }
};

async xeidaRestoreSecond() {
  try {
    const storage = this.context.document.defaultView.chrome.storage.local;
    const data = await storage.get([this.xeidaSecondStorage, this.xeidaBothStorage]);
    if (this.xeidaUnmounted) return;
    const saved = data[this.xeidaSecondStorage];
    let order = Array.isArray(saved?.order) ? saved.order.filter(id => typeof id === "string") : [];
    const toolbar = [..._.Z.get(Z.kToolbarsPanel)];
    const legacy = order.some(id => xeidaRailStructureTypes.has(id));
    if (legacy) {
      order = order.map(id => {
        if (!xeidaRailStructureTypes.has(id)) return id;
        const index = toolbar.lastIndexOf(id);
        if (index >= 0) toolbar.splice(index, 1);
        return xeidaNewRailStructure(id);
      });
    }
    this.setState({
      xeidaBoth: data[this.xeidaBothStorage] === true,
      xeidaSecondId: typeof saved?.id === "string" ? saved.id : "",
      xeidaWidth: Number.isFinite(saved?.width) ? saved.width : 360,
      xeidaOrder: order
    }, () => {
      if (!legacy || ie.ZP.isIncognito(this.winId)) return;
      x.Z.set(Z.kToolbarsPanel, toolbar);
      void this.xeidaSaveSecond();
    });
  } catch {
    // Keep the native single rail when storage is unavailable.
  }
}

xeidaUpdateSecond(change, afterUpdate) {
  this.setState(change, () => {
    afterUpdate?.();
    void this.xeidaSaveSecond();
  });
}

xeidaSaveSecond = async () => {
  if (ie.ZP.isIncognito(this.winId)) return;
  try {
    const storage = this.context.document.defaultView.chrome.storage.local;
    await storage.set({ [this.xeidaSecondStorage]: {
      id: this.state.xeidaSecondId, order: this.state.xeidaOrder, width: this.state.xeidaWidth
    } });
  } catch {
    // The current window can still use the panel.
  }
};

xeidaMainFilter = id => !this.xeidaIsExtra(id);
xeidaExtraFilter = id => id === "PanelWeb" || this.xeidaIsExtra(id) && id !== this.xeidaManagerPanel.id;
xeidaIsExtra = id => this.state.xeidaBoth && (id === this.xeidaManagerPanel.id || this.state.xeidaOrder.includes(id));
xeidaCanMove = id => this.state.xeidaBoth && typeof id === "string"
  && !["PanelWeb", "OverflowButton", this.xeidaManagerPanel.id].includes(id);

xeidaOpenSecondEditor = () => this.setState({ showEditor: false, xeidaSecondEditor: !this.state.xeidaSecondEditor });
xeidaCloseSecondEditor = () => this.setState({ xeidaSecondEditor: false });

xeidaAddSite = url => {
  const id = IC.Z.getWebPanelId();
  this.xeidaUpdateSecond(state => ({ xeidaOrder: [...state.xeidaOrder, id], xeidaSecondId: id }),
    () => IC.Z.addBySpec(this.winId, { id, url, showPanel: false }));
};

xeidaOpenManager = () => {
  const { id } = this.xeidaManagerPanel;
  if (!_.Z.get(Z.kPanelsWebElements).some(panel => panel.id === id)) {
    if (ie.ZP.isIncognito(this.winId)) return ee.Z.showExtensions(this.winId);
    IC.Z.addBySpec(this.winId, this.xeidaManagerPanel);
    IC.Z.setMobileMode(id, false, this.winId);
  } else if (!_.Z.get(Z.kToolbarsPanel).includes(id) && !ie.ZP.isIncognito(this.winId)) {
    x.Z.set(Z.kToolbarsPanel, [..._.Z.get(Z.kToolbarsPanel), id]);
  }
  this.xeidaRoute(id, "toggle");
};

xeidaRestorePanel = id => {
  if (!zs.ZP.isWebPanel(id) || this.state.webPanels.some(panel => panel.id === id)) return;
  if (IC.Z.isExtPanel(id)) void IC.Z.installExtensionById(this.winId, id);
  else IC.Z.restoreById(this.winId, id, true, false);
};

xeidaApplyEditor = (items, extra) => {
  const selected = items.filter(item => item.checked).map(item => item.type);
  const listed = new Set(items.map(item => item.type));
  const current = _.Z.get(Z.kToolbarsPanel);
  const preserve = current.filter(id => !listed.has(id) || this.xeidaIsExtra(id) !== extra);
  const buttons = [...selected.filter(id => !preserve.includes(id)), ...preserve];
  for (const id of selected) this.xeidaRestorePanel(id);
  const order = extra
    ? [...selected, ...this.state.xeidaOrder.filter(id => !listed.has(id))]
    : this.state.xeidaOrder.filter(id => !selected.includes(id));
  const id = this.state.xeidaSecondId;
  this.xeidaUpdateSecond({
    xeidaOrder: order,
    xeidaSecondId: id === this.xeidaManagerPanel.id || order.includes(id) ? id : ""
  }, () => {
    x.Z.set(Z.kToolbarsPanel, buttons);
    if (this.state.contentVisible && (!buttons.includes(this.state.selectedPanel) || this.xeidaIsExtra(this.state.selectedPanel))) {
      Ai.Z.closePanel(this.winId);
    }
  });
};

xeidaApplySecondEditor = items => this.xeidaApplyEditor(items, true);
xeidaResetSecond = () => this.xeidaApplySecondEditor(this.state.xeidaOrder.map(type => ({ type, checked: false })));
xeidaRemoveSecond = id => {
  if (!this.state.xeidaOrder.includes(id)) return false;
  this.xeidaApplySecondEditor([{ type: id, checked: false }]);
  return true;
};

xeidaEditorArrange = (id, extra, target, after, sourceIndex) => {
  if (!this.xeidaCanMove(id) || id === target) return;
  const structure = xeidaRailStructureType(id);
  const nativeStructure = xeidaRailStructureTypes.has(id);
  if (structure || nativeStructure) {
    const buttons = [..._.Z.get(Z.kToolbarsPanel)];
    const order = this.state.xeidaOrder.filter(button => button !== id);
    if (extra) {
      if (nativeStructure && buttons[sourceIndex] === id) buttons.splice(sourceIndex, 1);
      const index = order.indexOf(target);
      order.splice(index < 0 ? order.length : index + (after ? 1 : 0), 0, structure ? id : xeidaNewRailStructure(id));
    } else {
      const index = buttons.indexOf(target);
      const plus = buttons.indexOf("PanelWeb");
      buttons.splice(index < 0 ? (plus < 0 ? buttons.length : plus) : index + (after ? 1 : 0), 0, structure || id);
    }
    this.xeidaUpdateSecond({ xeidaOrder: order }, () => x.Z.set(Z.kToolbarsPanel, buttons));
    return;
  }
  const wasExtra = this.xeidaIsExtra(id);
  const wasOpen = wasExtra ? this.state.xeidaSecondId === id
    : this.state.contentVisible && this.state.selectedPanel === id;
  const order = this.state.xeidaOrder.filter(button => button !== id);
  const buttons = _.Z.get(Z.kToolbarsPanel).filter(button => button !== id && button !== "OverflowButton");
  const insert = (items, anchor, fallback) => {
    const index = items.indexOf(anchor);
    items.splice(index < 0 ? fallback : index + (after ? 1 : 0), 0, id);
  };
  if (extra) insert(order, target, order.length);
  const plus = buttons.indexOf("PanelWeb");
  insert(buttons, extra ? null : target, plus < 0 ? buttons.length : plus);
  this.xeidaRestorePanel(id);
  this.xeidaUpdateSecond({
    xeidaOrder: order,
    xeidaSecondId: wasOpen && extra !== wasExtra ? (extra ? id : "") : this.state.xeidaSecondId
  }, () => {
    x.Z.set(Z.kToolbarsPanel, buttons);
    if (wasOpen && extra !== wasExtra) {
      if (extra) Ai.Z.closePanel(this.winId);
      else Ai.Z.showContent(this.winId, id);
    }
  });
};

xeidaRenderSidebarEditor(extra) {
  return as.createElement(H4, {
    onClose: extra ? this.xeidaCloseSecondEditor : this.#jn,
    xeidaItems: items => this.xeidaNativeEditorItems(items, extra),
    xeidaCommit: (items, tail) => this.xeidaCommitNativeEditor(items, extra, tail),
    xeidaReset: () => this.xeidaUpdateSecond({ xeidaOrder: [], xeidaSecondId: "" }),
    xeidaAdd: extra ? this.xeidaAddSite : undefined
  });
}

xeidaEditorDividers(extra) {
  const otherIsRight = extra === (this.props.position === "right");
  return [
    { id: "xeida-active-rail", type: "Divider", title: otherIsRight ? "Left panel" : "Right panel", xeidaDivider: "active" },
    { id: "xeida-other-rail", type: "Divider", title: otherIsRight ? "Right panel" : "Left panel", xeidaDivider: "rail" },
    { id: "xeida-available-panels", type: "Divider", title: "Available panels", xeidaDivider: "available" }
  ];
}

xeidaNativeEditorItems(items, extra) {
  const primary = [];
  const secondary = [];
  const available = [];
  const extensionLabel = { title: (0, k.Z)("Extensions"), icon: Pe.v9y.large };
  for (const entry of items) {
    const item = entry.type === "Extensions" ? { ...entry, ...extensionLabel } : entry;
    if (item.type === "PanelWeb" || item.type === this.xeidaManagerPanel.id) continue;
    if (!item.checked) available.push(item);
    else if (this.xeidaIsExtra(item.type)) secondary.push(item);
    else primary.push(item);
  }
  if (!items.some(item => item.type === "Extensions")) {
    available.push({
      id: "Extensions", type: "Extensions", ...extensionLabel, checked: false
    });
  }
  for (const id of this.state.xeidaOrder) {
    const type = xeidaRailStructureType(id);
    if (type) secondary.push({ ...B4(this.winId, type, true, 0), id, xeidaStructure: id });
  }
  const ranks = new Map(this.state.xeidaOrder.map((id, index) => [id, index]));
  secondary.sort((a, b) => (ranks.get(a.xeidaStructure || a.type) ?? Infinity) - (ranks.get(b.xeidaStructure || b.type) ?? Infinity));
  const [heading, railDivider, availableDivider] = this.xeidaEditorDividers(extra);
  return extra
    ? [heading, ...secondary, railDivider, ...primary, availableDivider, ...available]
    : [heading, ...primary, railDivider, ...secondary, availableDivider, ...available];
}

xeidaCommitNativeEditor(items, extra, tail) {
  const lanes = [[], [], []];
  let lane = 0;
  for (const item of items) {
    if (item.xeidaDivider === "rail") lane = 1;
    else if (item.xeidaDivider === "available") lane = 2;
    else if (item.xeidaDivider) continue;
    else if (!item.checked) lanes[2].push(item);
    else if (lane === 2) lanes[0].push(item);
    else lanes[lane].push(item);
  }
  const [first, second, available] = lanes;
  const primary = (extra ? second : first).map(item => item.xeidaStructure ? { ...item, xeidaStructure: undefined } : item);
  const secondary = (extra ? first : second).map(item => {
    if (!xeidaRailStructureTypes.has(item.type) || item.xeidaStructure) return item;
    const id = xeidaNewRailStructure(item.type);
    return { ...item, id, xeidaStructure: id };
  });
  const nativeItems = [...primary, ...secondary.filter(item => !item.xeidaStructure)];
  const current = _.Z.get(Z.kToolbarsPanel);
  const order = secondary.map(item => item.xeidaStructure || item.type);
  const enabled = nativeItems.map(item => item.type);
  const internalManager = current.includes(this.xeidaManagerPanel.id) ? [this.xeidaManagerPanel.id] : [];
  const structuralTail = [...internalManager, ...tail.filter(id => id !== this.xeidaManagerPanel.id)];
  if (!structuralTail.includes("PanelWeb") && !enabled.includes("PanelWeb")) structuralTail.push("PanelWeb");
  const buttons = [...enabled, ...structuralTail];
  const panelId = this.state.selectedPanel;
  const previous = this.state.xeidaSecondId;
  const moveOpenToExtra = this.state.contentVisible && order.includes(panelId);
  const moveOpenToMain = previous && primary.some(item => item.type === previous);
  const opened = moveOpenToExtra ? panelId
    : previous === this.xeidaManagerPanel.id || order.includes(previous) ? previous : "";
  for (const id of enabled) this.xeidaRestorePanel(id);
  this.xeidaUpdateSecond({ xeidaOrder: order, xeidaSecondId: opened }, () => {
    x.Z.set(Z.kPanelEditorItems, [...nativeItems, ...available].map(item => item.type).concat(structuralTail));
    x.Z.set(Z.kToolbarsPanel, buttons);
    if (this.state.contentVisible && (moveOpenToExtra || !buttons.includes(panelId))) Ai.Z.closePanel(this.winId);
    if (moveOpenToMain) Ai.Z.showContent(this.winId, previous);
  });
  const [heading, railDivider, availableDivider] = this.xeidaEditorDividers(extra);
  return extra
    ? [heading, ...secondary, railDivider, ...primary, availableDivider, ...available]
    : [heading, ...primary, railDivider, ...secondary, availableDivider, ...available];
}

xeidaToolbarDrop = (extra, id, target, after, sourceIndex) => {
  if (!this.xeidaCanMove(id)) return false;
  const wasExtra = this.xeidaIsExtra(id);
  if (!extra && !wasExtra) return false;
  if (target === id) return true;
  this.xeidaEditorArrange(id, extra, target, after, sourceIndex);
  return true;
};

xeidaRoute(id, intent) {
  if (!this.xeidaIsExtra(id) || !zs.ZP.isWebPanel(id) && !this.state.regPanels.some(panel => panel.id === id)) return false;
  const current = this.state.xeidaSecondId;
  if (intent === "close" && current !== id) return true;
  const target = intent === "close" || (intent === "toggle" && current === id) ? "" : id;
  if (target) os.Z.setPanelHasBeenVisible(this.winId, target, true);
  this.xeidaUpdateSecond({ xeidaSecondId: target });
  return true;
}

xeidaMenuFor = id => {
  if (!this.xeidaCanMove(id) || xeidaRailStructureTypes.has(id)) return null;
  const isExtra = this.xeidaIsExtra(id);
  const moveToRight = isExtra === (this.props.position === "right");
  const label = moveToRight ? "Move to right panel rail" : "Move to left panel rail";
  return { label, labelEnglish: label, handler: () => this.xeidaToolbarDrop(!isExtra, id) };
};

xeidaResize = x => {
  const dock = this.context.document.getElementById("xeida-secondary-panel-content")?.parentElement;
  if (!dock) return;
  const box = dock.getBoundingClientRect();
  const width = this.props.position === "right" ? x - box.left - 36 : box.right - 36 - x;
  this.setState({ xeidaWidth: Math.max(175, Math.min(Math.round(width), Math.round(this.context.innerWidth * 0.6))) });
};

xeidaRenderSecond(position) {
  if (!this.state.xeidaBoth) return null;
  const side = position === "right" ? "left" : "right";
  const host = this.context.document.getElementById("xeida-second-host-" + side);
  if (!host) return null;
  const { xeidaSecondId: id, xeidaOrder, xeidaSecondEditor, xeidaWidth } = this.state;
  const registered = this.state.webPanels.filter(panel => this.xeidaIsExtra(panel.id));
  const chosen = registered.find(panel => panel.id === id);
  const builtIn = this.xeidaIsExtra(id) && this.state.regPanels.some(panel => panel.id === id);
  const open = Boolean(chosen || builtIn);
  const label = side === "left" ? "Left Panels" : "Right Panels";
  const toolbar = as.createElement(qR, {
    name: Z.kToolbarsPanel, label, className: "toolbar-panel xeida-native-secondary-toolbar",
    menuOrigin: side === "left" ? "topRight" : "topLeft",
    popupPosition: side === "left" ? "right" : "left",
    buttonMenu: this.toolbarMenu, orientation: "vertical", size: "medium",
    xeidaFilter: this.xeidaExtraFilter, xeidaPanelMenu: this.xeidaMenuFor,
    xeidaRequiredButtons: ["PanelWeb", ...xeidaOrder.filter(xeidaRailStructureType)],
    xeidaOpenManager: this.xeidaOpenManager, xeidaOrder, xeidaOnDrop: this.xeidaToolbarDrop,
    xeidaCustomize: this.xeidaOpenSecondEditor, xeidaRemove: this.xeidaRemoveSecond,
    xeidaReset: this.xeidaResetSecond, xeidaActiveId: open ? id : "", xeidaRail: "extra"
  });
  const rail = as.createElement("div", {
    className: "xeida-second-switch slim-scrollbar", onKeyDown: this.xeidaNativeRailKeys
  }, toolbar);
  const body = as.createElement("div", {
    className: "xeida-second-body", id: "xeida-secondary-panel-content",
    hidden: !open, inert: this.props.editToolbar || undefined,
    style: { "--xeida-panel-width": xeidaWidth + "px" }
  }, builtIn && this.xeidaRenderOfficialPanel(id, true, true), registered
    .filter(panel => panel === chosen || !this.props.prefValues[Z.kPanelsLazyLoad]
      || this.state.hasPanelBeenVisible?.has(panel.id))
    .map(panel => this.xeidaRenderNativeSecond(panel, panel === chosen)));
  const panes = side === "left" ? [rail, body] : [body, rail];
  const slidebar = open && as.createElement(HS.Z, {
    position: side, className: "xeida-second-resize", offset: 1,
    onSlidebarPosition: this.xeidaResize, onStop: this.xeidaSaveSecond,
    onDoubleClick: () => this.xeidaRoute(id, "close")
  });
  const editor = xeidaSecondEditor && this.xeidaRenderSidebarEditor(true);
  const dock = as.createElement("aside", {
    className: "xeida-second-dock panel-clickoutside-ignore " + side + (open ? " is-open" : ""),
    "aria-label": label, inert: (this.props.inert && !this.props.editToolbar) || undefined
  }, as.createElement("style", null, XEIDA_CSS_TOKEN), ...panes, slidebar, editor);
  return QG.createPortal(dock, host);
}

xeidaNativeRailKeys = event => {
  if (!["ArrowUp", "ArrowDown", "Home", "End"].includes(event.key)) return;
  const buttons = Array.from(event.currentTarget.querySelectorAll("button[data-name]:not([disabled])"));
  if (!buttons.length) return;
  const index = buttons.indexOf(event.target.closest("button"));
  let next = 0;
  if (event.key === "End") next = buttons.length - 1;
  else if (event.key === "ArrowDown") next = (index + 1) % buttons.length;
  else if (event.key === "ArrowUp") next = (index + buttons.length - 1) % buttons.length;
  event.preventDefault();
  buttons[next].focus();
};

xeidaRenderOfficialPanel(id, open, secondary = false) {
  const spec = dze[id];
  if (!spec) return null;
  const panel = id === "PanelNotes" && ss.Z.isEnabled("VivaldiNewNoteEditor") ? ESe : spec.panel;
  return as.createElement(WB, { key: "panel-" + id, level: "tabs" }, as.createElement(panel, {
    keyAccess: this.props.prefValues[Z.kKeyboardTabToAll], title: spec.title, panelId: id,
    open, onOpenDialog: this.onDialogOpen, showCloseButton: !secondary && this.shouldShowCloseButton(id),
    focusContent: !secondary && this.state.changeReason !== "layout"
  }));
}

xeidaRenderNativeSecond(panel, visible) {
  const data = this.state.tabData.get(panel.id);
  return as.createElement(zwe, {
    key: panel.id, xeidaSecondary: true, isVisible: visible, focusContent: false,
    panelUI: this.props.prefValues[Z.kPanelsWebToolbar], webPanel: panel,
    title: data?.title, tabId: data?.tabId, status: data?.status,
    showCloseButton: this.shouldShowCloseButton(panel.id), xeidaOnClose: () => this.xeidaRoute(panel.id, "close")
  });
}
