<#
Vivaldi Dual Panels

The setup functions below read, back up, and replace Vivaldi's local UI bundle.
Each patch rule names an exact text match and its replacement. Both are plain
text in the Patch rules section. The installer uses no network requests.
#>
[CmdletBinding()]
param(
    [ValidateSet('Install', 'Restore')][string]$Action,
    [string]$ApplicationDirectory
)

$ErrorActionPreference = 'Stop'
$interactive = !$Action
$encoding = [Text.UTF8Encoding]::new($false, $true)
$testedOriginalHash = '16769aa2c79fcf2c11a4dee383c1cb1fcbaaec48c445ac37468f48476f71864c'
$legacyInstall = '128F0BB5D8ABE370AAB7822F672B5246DDE79E970B69213FC9F3504874CC6A60'
$panelsMarker = 'xeida.native-split-panels.v3'
$extensionsMarker = '/* XEIDA_DUAL_PANELS_EXTENSION_ORDER_V1 */'
$widthMarker = '/* XEIDA_DUAL_PANELS_WIDTH_V1 */'
$autoHideMarker = '/* XEIDA_DUAL_PANELS_AUTO_HIDE_V1 */'
$comparison = [StringComparison]::Ordinal

function Get-TextHash([string]$Value) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($encoding.GetBytes($Value))).Replace('-', '') }
    finally { $sha.Dispose() }
}

function Get-PatchedText([string]$Source, [array]$Rules, [switch]$Reverse) {
    $skipped = @()
    $ordered = @($Rules.Clone())
    if ($Reverse) { [Array]::Reverse($ordered) }
    foreach ($rule in $ordered) {
        if ($Reverse) { $find = $rule.after; $insert = $rule.before }
        else { $find = $rule.before; $insert = $rule.after }
        $begin = 0
        $end = $Source.Length
        if ($rule.start) {
            $begin = $Source.IndexOf($rule.start, $comparison)
            if ($begin -ge 0) { $end = $Source.IndexOf($rule.end, $begin, $comparison) }
        }
        $index = -1
        if ($begin -ge 0 -and $end -gt $begin) {
            $index = $Source.IndexOf($find, $begin, $end - $begin, $comparison)
        }
        $duplicate = $false
        if ($index -ge 0) {
            $next = $index + $find.Length
            $duplicate = $Source.IndexOf($find, $next, $end - $next, $comparison) -ge 0
        }
        if ($index -lt 0 -or $duplicate) {
            if (!$rule.optional) { throw "This Vivaldi build changed $($rule.name). No files were changed." }
            $skipped += $rule.name
            continue
        }
        $Source = $Source.Remove($index, $find.Length).Insert($index, $insert)
    }
    return @{ Text = $Source; Skipped = $skipped }
}

function Invoke-VivaldiSetup([string]$app, [string]$choice) {
    $exe = Get-Item -LiteralPath (Join-Path $app 'vivaldi.exe')
    $version = $exe.VersionInfo.ProductVersion
    if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw 'Could not identify the Vivaldi version.' }
    $bundle = Join-Path $app "$version\resources\vivaldi\bundle.js"
    if (!(Test-Path -LiteralPath $bundle -PathType Leaf)) { throw "The UI file for Vivaldi $version was not found." }
    $backup = "$bundle.xeida-original.bak"

    $prefix = $app.TrimEnd('\') + '\'
    $running = Get-Process -Name vivaldi -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -and $_.Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)
    } | Select-Object -First 1
    if ($running) { throw 'Fully quit Vivaldi, then retry.' }

    $live = [IO.File]::ReadAllText($bundle, $encoding)
    $liveHash = (Get-FileHash -LiteralPath $bundle).Hash
    $hasBackup = Test-Path -LiteralPath $backup -PathType Leaf
    $original = $live
    $originalHash = $liveHash
    if ($hasBackup) {
        $original = [IO.File]::ReadAllText($backup, $encoding)
        $originalHash = (Get-FileHash -LiteralPath $backup).Hash
        if ($original.Contains('xeida.native-split-panels.v3')) { throw 'The saved original already contains the mod.' }
    } elseif ($live.Contains('xeida.native-split-panels.v3')) {
        throw 'The installed mod has no original backup for this Vivaldi version.'
    }
    if ((Get-TextHash $original) -ne $originalHash) { throw 'Unrecognized encoding in the original UI file.' }

    $hasPanels = $live.Contains($panelsMarker)
    $hasExtensionEditor = $live.Contains($extensionsMarker)
    $hasWidthUpdate = $live.Contains($widthMarker)
    $hasAutoHide = $live.Contains($autoHideMarker)
    if ($choice -eq 'Restore') {
        if (!$hasPanels) { Write-Host 'Dual Panels is already removed.'; return }
        $rules = if ($hasExtensionEditor) { $patchRules + $extensionRules } else { $patchRules }
        if ($hasWidthUpdate) { $rules += $widthRules }
        if ($hasAutoHide) { $rules += $autoHideRules }
        $result = Get-PatchedText $live $rules -Reverse
    } else {
        if ($hasAutoHide) {
            Write-Host 'This version of Dual Panels is already installed.'
            return
        }
        if ($originalHash -ne $testedOriginalHash) {
            Write-Host 'Checking the patch against this Vivaldi build...'
        }
        $source = if ($liveHash -eq $legacyInstall) { $original } else { $live }
        $rules = @()
        if (!$hasPanels) { $rules += $patchRules }
        if (!$hasExtensionEditor) { $rules += $extensionRules }
        if (!$hasWidthUpdate) { $rules += $widthRules }
        $rules += $autoHideRules
        $result = Get-PatchedText $source $rules
    }
    $replacement = $result.Text
    $skipped = $result.Skipped

    $pending = "$bundle.xeida-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        [IO.File]::WriteAllText($pending, $replacement, $encoding)
        if ((Get-FileHash -LiteralPath $bundle).Hash -ne $liveHash) { throw 'Vivaldi changed during setup. Try again.' }
        if ($hasBackup) { [IO.File]::Replace($pending, $bundle, [NullString]::Value) }
        else { [IO.File]::Replace($pending, $bundle, $backup) }
        if ((Get-FileHash -LiteralPath $bundle).Hash -ne (Get-TextHash $replacement)) { throw 'Could not verify the installed file.' }
    } finally {
        if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending }
    }

    if ($choice -eq 'Restore') { Write-Host 'Dual Panels removed.' }
    else {
        Write-Host 'Dual Panels installed. Reopen Vivaldi and enable Both in Settings > Panel > Panel Position.'
        foreach ($feature in $skipped) { Write-Host "Skipped $feature" }
    }
}

# Patch rules
# The original and replacement JavaScript are shown in PowerShell here-strings.
$patchRules = @(
    @{
        name = 'native panel component'
        optional = $false
        before = @'
class gze extends as.PureComponent{
'@
        after = @'

const xeidaRailStructureTypes = new Set(["Divider", "Spacer", "FlexibleSpacer"]);
function xeidaRailStructureType(id) {
  if (typeof id !== "string" || !id.startsWith("xeida-rail-structure:")) return "";
  const type = id.split(":")[1];
  return xeidaRailStructureTypes.has(type) ? type : "";
}
function xeidaNewRailStructure(type) {
  return "xeida-rail-structure:" + type + ":" + crypto.randomUUID();
}

function xeidaBothPanelsSetting() {
  const { document } = as.useContext(As.Z);
  const storage = document.defaultView.chrome.storage;
  const key = "xeida.panels.both";
  const [checked, setChecked] = as.useState(false);
  as.useEffect(() => {
    let active = true;
    const changed = (changes, area) => {
      if (area === "local" && Object.hasOwn(changes, key)) setChecked(changes[key].newValue === true);
    };
    storage.onChanged.addListener(changed);
    storage.local.get(key).then(prefs => { if (active) setChecked(prefs[key] === true); });
    return () => { active = false; storage.onChanged.removeListener(changed); };
  }, [storage]);
  return as.createElement("label", { className: "setting-single-column" },
    as.createElement("input", {
      type: "checkbox", id: "xeida-panel-position-both", checked,
      onChange: event => { void storage.local.set({ [key]: event.currentTarget.checked }); }
    }), "Both");
}

/* XEIDA_DUAL_PANELS_PATCH */
class gze extends as.PureComponent{// Included inside Vivaldi's panel controller by patch.mjs.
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
  }, as.createElement("style", null, `.xeida-second-host:empty {
  display: none;
}

.xeida-second-host {
  display: flex;
  flex: none;
  min-block-size: 0;
  z-index: 1;
}

.xeida-second-dock {
  display: flex;
  position: relative;
  min-inline-size: 0;
  min-block-size: 0;
  background: var(--colorBg);
  color: var(--colorFg);
}

.xeida-second-dock.right {
  border-inline-start: 1px solid var(--colorBorder);
}

.xeida-second-dock.left {
  border-inline-end: 1px solid var(--colorBorder);
}

.xeida-second-switch {
  display: flex;
  flex: 0 0 36px;
  inline-size: 36px;
  flex-direction: column;
  overflow: auto;
  overscroll-behavior: contain;
  background: var(--colorBgLight);
}

.xeida-native-secondary-toolbar,
.xeida-native-secondary-toolbar .toolbar-extensions {
  flex-direction: column;
  inline-size: 100%;
}

.xeida-native-secondary-toolbar .button-toolbar {
  min-block-size: 34px;
  inline-size: 100%;
}

.xeida-second-body {
  display: flex;
  flex: 0 0 min(var(--xeida-panel-width), 60vw);
  inline-size: min(var(--xeida-panel-width), 60vw);
  flex-direction: column;
  min-inline-size: 0;
  min-block-size: 0;
}

.xeida-second-dock .xeida-second-resize {
  position: absolute;
  top: 0;
  width: 7px;
  height: 100%;
  inset-inline: auto;
  z-index: 2;
  cursor: ew-resize;
}

.xeida-second-dock.right .xeida-second-resize {
  left: -3px;
}

.xeida-second-dock.left .xeida-second-resize {
  right: -3px;
}

.xeida-second-dock .CustomizePanelPopup {
  position: absolute;
  top: 0;
  bottom: auto;
  max-height: 100%;
  overflow: auto;
  z-index: 3;
}

.xeida-second-dock.right .CustomizePanelPopup {
  right: 36px;
  left: auto;
}

.xeida-second-dock.left .CustomizePanelPopup {
  left: 36px;
  right: auto;
}

.xeida-native-sidebar-divider {
  position: absolute;
  inset-inline: 8px;
  display: flex;
  align-items: center;
  gap: 8px;
  height: 30px;
  font-weight: 600;
}

.xeida-native-sidebar-divider::after {
  content: "";
  flex: 1;
  border-block-start: 1px solid var(--colorBorder);
}

.xeida-second-body .webpanel,
.xeida-second-body .webpanel-content {
  display: flex;
  flex: 1 1 0;
  flex-direction: column;
  position: relative;
  min-block-size: 0;
  min-inline-size: 0;
  padding: 0;
}

.xeida-second-body > .panel {
  flex: 1 1 0;
  min-block-size: 0;
  min-inline-size: 0;
}

.xeida-second-body[hidden],
.xeida-second-body .webpanel:not(.visible) {
  display: none;
}

.xeida-second-body .webpanel-header {
  padding: 5px 8px;
  border-block-end: 1px solid var(--colorBorder);
}

.xeida-second-body .webpanel-title {
  min-inline-size: 0;
  margin: 0;
  overflow: clip;
  white-space: nowrap;
}

.xeida-second-body webview {
  display: flex;
  flex: 1 1 0;
  min-block-size: 0;
}
`), ...panes, slidebar, editor);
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

'@
    }

    @{
        name = 'Both setting below Panel Position'
        optional = $false
        before = @'
children:[M,(0,ms.jsx)(T$.C,{text:(0,k.Z)("Right Side"),children:Wwe})]})]
'@
        after = @'
children:[M,(0,ms.jsx)(T$.C,{text:(0,k.Z)("Right Side"),children:Wwe})]}),(0,ms.jsx)(xeidaBothPanelsSetting,{})]
'@
    }

    @{
        name = 'Both setting in the current Settings layout'
        optional = $false
        start = 'const ADe={key:"panelPosition"'
        end = 'ODe={key:"TabBarPosition"'
        before = @'
children:[u,p]}
'@
        after = @'
children:[u,p,(0,ms.jsx)(xeidaBothPanelsSetting,{})]}
'@
    }

    @{
        name = 'panel startup'
        optional = $false
        before = @'
showEditor:!1,...i}}componentDidMount(){const{selectWindow:e}=this.context;
'@
        after = @'
showEditor:!1,...i,xeidaBoth:!1,xeidaSecondEditor:!1,xeidaSecondId:"",xeidaOrder:[],xeidaWidth:360}}componentDidMount(){this.xeidaMountNativeRails();const{selectWindow:e}=this.context;
'@
    }

    @{
        name = 'panel teardown'
        optional = $false
        before = @'
componentWillUnmount(){this.context.addEventListener("resize",this.onWindowResize,!1),Oi.ZP.removeListener(this._onPanelStoreChange)
'@
        after = @'
componentWillUnmount(){this.xeidaUnmountNativeRails();this.context.removeEventListener("resize",this.onWindowResize,!1),Oi.ZP.removeListener(this._onPanelStoreChange)
'@
    }

    @{
        name = 'single native view per panel'
        optional = $false
        before = @'
children:this.state.webPanels.map(e=>!this.props.prefValues[Z.kPanelsLazyLoad]
'@
        after = @'
children:this.state.webPanels.filter(e=>!this.xeidaIsExtra(e.id)).map(e=>!this.props.prefValues[Z.kPanelsLazyLoad]
'@
    }

    @{
        name = 'native built-in panels on either rail'
        optional = $false
        before = @'
this.state.regPanels.map(e=>{const t=e.id,n=dze[t];if(n)return"PanelNotes"===t&&ss.Z.isEnabled("VivaldiNewNoteEditor")&&(n.panel=ESe),(0,ms.jsx)(WB,{level:"tabs",children:(0,ms.jsx)(n.panel,{keyAccess:this.props.prefValues[Z.kKeyboardTabToAll],title:n.title,panelId:t,open:this.isPanelOpen(t),onOpenDialog:this.onDialogOpen,showCloseButton:this.shouldShowCloseButton(t),focusContent:"layout"!==this.state.changeReason})},"panel-"+t)}).filter(Boolean)
'@
        after = @'
this.state.regPanels.filter(e=>!this.xeidaIsExtra(e.id)).map(e=>this.xeidaRenderOfficialPanel(e.id,this.isPanelOpen(e.id))).filter(Boolean)
'@
    }

    @{
        name = 'main native rail'
        optional = $false
        before = @'
className:"toolbar-panel",menuOrigin:"left"===s?
'@
        after = @'
className:"toolbar-panel",xeidaFilter:this.state.xeidaBoth?this.xeidaMainFilter:undefined,xeidaPanelOrder:this.state.xeidaOrder,xeidaPanelMenu:this.xeidaMenuFor,xeidaOnDrop:this.xeidaToolbarDrop,menuOrigin:"left"===s?
'@
    }

    @{
        name = 'split the native toolbar registry'
        optional = $false
        before = @'
this.state.buttons.forEach((e,t)=>{const{name:n,selectedWidth:i,selectedHeight:s}=e,o=this._toolbarOverflowEnabled
'@
        after = @'
let xeidaItems=this.state.buttons;if(this.props.xeidaRequiredButtons){const missing=this.props.xeidaRequiredButtons.filter(id=>!xeidaItems.some(item=>item.name===id));xeidaItems=[...this._buttonInitialisation(missing),...xeidaItems];const ranks=new Map(this.props.xeidaOrder?.map((id,index)=>[id,index]));if(ranks.size)xeidaItems.sort((a,b)=>(ranks.get(a.name)??Infinity)-(ranks.get(b.name)??Infinity))}xeidaItems.forEach((e,t)=>{const{name:n,selectedWidth:i,selectedHeight:s}=e;if(this.props.xeidaFilter&&!this.props.xeidaFilter(n))return;const o=!this.props.xeidaFilter&&this._toolbarOverflowEnabled
'@
    }

    @{
        name = 'native toolbar drops between panel rails'
        optional = $false
        before = @'
e.stopPropagation(),DR=!0;let s=this.state.buttons.map(e=>e.name).slice();
'@
        after = @'
e.stopPropagation();const xeidaTarget=e.target.closest?.(".toolbar-extensions")?"Extensions":BR(e.target)?.name,xeidaExtra=this.props.xeidaRail==="extra",xeidaFromPanel=e.dataTransfer.getData(ER)===Z.kToolbarsPanel;if(this.props.xeidaOnDrop?.(xeidaExtra,i,xeidaTarget,n==="bottom",xeidaFromPanel?Number.parseInt(e.dataTransfer.getData(NR),10):undefined)||xeidaExtra){DR=xeidaExtra&&!xeidaFromPanel&&!this.state.editMode;return}DR=!0;let s=this.state.buttons.map(e=>e.name).slice();
'@
    }

    @{
        name = 'offer panel moves in the toolbar context menu'
        optional = $false
        before = @'
getButtonMenu=async(e,t)=>{if(ie.ZP.isGuest())return[];let n=[];
'@
        after = @'
getButtonMenu=async(e,t)=>{if(ie.ZP.isGuest())return[];const xeidaMove=this.props.xeidaPanelMenu?.(e);let n=xeidaMove?[xeidaMove]:[];
'@
    }

    @{
        name = 'remove from the selected toolbar'
        optional = $false
        before = @'
removeButtonByName=(e,t)=>{if(!e)return;const n=this.findButtonIndex
'@
        after = @'
removeButtonByName=(e,t)=>{if(!e||this.props.xeidaRemove?.(e))return;const n=this.findButtonIndex
'@
    }

    @{
        name = 'native context menu opens the selected sidebar editor'
        optional = $false
        before = @'
handler:()=>ps.Z.onCommand(this.context.vivaldiWindowId,"COMMAND_CUSTOMIZE_PANELS"),...(0,io.Z)("Customize Panels")
'@
        after = @'
handler:()=>this.props.xeidaCustomize?this.props.xeidaCustomize():ps.Z.onCommand(this.context.vivaldiWindowId,"COMMAND_CUSTOMIZE_PANELS"),...(0,io.Z)("Customize Panels")
'@
    }

    @{
        name = 'reset the selected toolbar'
        optional = $false
        before = @'
handler:this.reset,...(0,io.Z)("Reset Toolbar to Default")}]),n};onToolbarContextMenu=
'@
        after = @'
handler:this.props.xeidaReset??this.reset,...(0,io.Z)("Reset Toolbar to Default")}]),n};onToolbarContextMenu=
'@
    }

    @{
        name = 'native toolbar button props'
        optional = $false
        before = @'
sendButtonLayoutData:this._updateDimensions,isHidden:o,buttons:this.state.buttons}
'@
        after = @'
sendButtonLayoutData:this._updateDimensions,isHidden:o,buttons:this.state.buttons,xeidaPanelMenu:this.props.xeidaPanelMenu,xeidaRail:this.props.xeidaRail,xeidaActiveId:this.props.xeidaActiveId,xeidaOpenManager:this.props.xeidaOpenManager,xeidaCustomize:this.props.xeidaCustomize}
'@
    }

    @{
        name = 'native panel button delegation'
        optional = $false
        before = @'
preview:n,sendButtonLayoutData:g,isHidden:b};if(t.startsWith("COMMAND_"))
'@
        after = @'
preview:n,sendButtonLayoutData:g,isHidden:b,xeidaPanelMenu:this.props.xeidaPanelMenu,xeidaRail:this.props.xeidaRail,xeidaActiveId:this.props.xeidaActiveId,xeidaOpenManager:this.props.xeidaOpenManager,xeidaCustomize:this.props.xeidaCustomize};const xeidaStructure=xeidaRailStructureType(t);if(xeidaStructure&&this.props.xeidaRail==="extra")return(0,ms.jsx)(BW,{...f,index:e,inEditor:h,xeidaStructure});if(t==="COMMAND_SHOW_EXTENSIONS"&&this.props.xeidaRail==="extra")return(0,ms.jsx)(Ds.ZP,{...f,image:Pe.v9y[f.size],tooltip:(0,k.Z)("Manage Extensions"),onClick:this.props.xeidaOpenManager});if(t.startsWith("COMMAND_"))
'@
    }

    @{
        name = 'reuse the native spacer icons'
        optional = $false
        before = @'
getImage=()=>{switch(this.props.name){case"PanelWidthSpacer"
'@
        after = @'
getImage=()=>{switch(this.props.xeidaStructure??this.props.name){case"PanelWidthSpacer"
'@
    }

    @{
        name = 'render independent separators with the native component'
        optional = $false
        before = @'
if("Divider"===this.props.name)return(0,ms.jsx)(Ds.ZP,
'@
        after = @'
const xeidaType=this.props.xeidaStructure??this.props.name;if("Divider"===xeidaType)return(0,ms.jsx)(Ds.ZP,
'@
    }

    @{
        name = 'reuse the native spacer layout'
        optional = $false
        before = @'
"toolbar-spacer-flexible":"FlexibleSpacer"===this.props.name,"toolbar-spacer":"Spacer"===this.props.name
'@
        after = @'
"toolbar-spacer-flexible":"FlexibleSpacer"===xeidaType,"toolbar-spacer":"Spacer"===xeidaType
'@
    }

    @{
        name = 'extension context menu opens the panel manager'
        optional = $true
        before = @'
{handler:()=>d.Z.showExtensions(this.context.vivaldiWindowId),...(0,_.Z)("Manage Extensions")}
'@
        after = @'
{handler:()=>this.props.xeidaOpenManager?this.props.xeidaOpenManager():d.Z.showExtensions(this.context.vivaldiWindowId),...(0,_.Z)("Manage Extensions")}
'@
    }

    @{
        name = 'secondary native add button'
        optional = $false
        before = @'
{...m,id:"customizepanel",menu:this.customizePanelButtonMenu,keyAccess:-1}
'@
        after = @'
{...m,id:"customizepanel",menu:this.customizePanelButtonMenu,keyAccess:-1,xeidaCustomize:this.props.xeidaCustomize}
'@
    }

    @{
        name = 'route each native add button to its editor'
        optional = $false
        before = @'
const s=i;let o,a;return t[2]===Symbol.for("react.memo_cache_sentinel")?(o=(0,k.Z)("Customize Panel")
'@
        after = @'
const s=e.xeidaCustomize??i;let o,a;return t[2]===Symbol.for("react.memo_cache_sentinel")?(o=(0,k.Z)("Customize Panel")
'@
    }

    @{
        name = 'open the shared sidebar editor'
        optional = $false
        before = @'
this.state.showEditor&&(0,ms.jsx)(H4,{onClose:this.#jn})
'@
        after = @'
this.state.showEditor&&(this.state.xeidaBoth?this.xeidaRenderSidebarEditor(!1):(0,ms.jsx)(H4,{onClose:this.#jn}))
'@
    }

    @{
        name = 'switch the editor to the original rail'
        optional = $false
        before = @'
"COMMAND_CUSTOMIZE_PANELS"===t&&this.setState({showEditor:!0})
'@
        after = @'
"COMMAND_CUSTOMIZE_PANELS"===t&&this.setState({showEditor:!0,xeidaSecondEditor:!1})
'@
    }

    @{
        name = 'add the address to the selected sidebar'
        optional = $false
        before = @'
s=(0,pn.q9)(s),IC.Z.addByUrl(n.vivaldiWindowId,s,!0),r("")
'@
        after = @'
s=(0,pn.q9)(s),e.xeidaAdd?e.xeidaAdd(s):IC.Z.addByUrl(n.vivaldiWindowId,s,!0),r("")
'@
    }

    @{
        name = 'keep the native sidebar editor'
        optional = $false
        before = @'
const H4=function(e){const t=(0,rs.c)(73)
'@
        after = @'
const H4=function(e){const xeidaOptions=e,xeidaEditorItems=(n,l)=>{const items=j4(n,l);return xeidaOptions.xeidaItems?xeidaOptions.xeidaItems(items):items};const t=(0,rs.c)(73)
'@
    }

    @{
        name = 'show both rails in the native sidebar list'
        optional = $false
        before = @'
d=()=>j4(n,l),t[0]=l,t[1]=n,t[2]=d
'@
        after = @'
d=()=>xeidaEditorItems(n,l),t[0]=l,t[1]=n,t[2]=d
'@
    }

    @{
        name = 'refresh both rails after toolbar changes'
        optional = $false
        before = @'
M.current!==R4()?(O(j4(n,l)),M.current=R4()):(0,bd.Z)(c.current,l[Z.kToolbarsPanel])||(O(j4(n,l)),c.current=l[Z.kToolbarsPanel])
'@
        after = @'
M.current!==R4()?(O(xeidaEditorItems(n,l)),M.current=R4()):(0,bd.Z)(c.current,l[Z.kToolbarsPanel])||(O(xeidaEditorItems(n,l)),c.current=l[Z.kToolbarsPanel])
'@
    }

    @{
        name = 'refresh the sidebar catalog'
        optional = $false
        before = @'
S=()=>{const e=function(){O(j4(n,l))};return Oi.ZP.addListener(e)
'@
        after = @'
S=()=>{const e=function(){O(xeidaEditorItems(n,l))};return Oi.ZP.addListener(e)
'@
    }

    @{
        name = 'commit native reorder on both panel rails'
        optional = $false
        before = @'
p(e);const s=q4.get(n)||[];
'@
        after = @'
const s=q4.get(n)||[];if(xeidaOptions.xeidaCommit){p(i?xeidaOptions.xeidaCommit(e,s):e);return}p(e);
'@
    }

    @{
        name = 'apply the native checkbox to the correct rail'
        optional = $false
        before = @'
a=Oi.ZP.getIsVisible(n,i.type);zs.ZP.isWebPanel(i.type)
'@
        after = @'
a=Oi.ZP.getIsVisible(n,i.type);if(xeidaOptions.xeidaCommit){O(o,!0);return}zs.ZP.isWebPanel(i.type)
'@
    }

    @{
        name = 'move items across the rail divider'
        optional = $false
        before = @'
if(-1===i||-1===s)return n;const o=n.slice(),a=o.splice(i,1);return o.splice(s,0,...a),o
'@
        after = @'
if(-1===i||-1===s||n[s]?.xeidaDivider==="active")return n;const available=n.findIndex(item=>item.xeidaDivider==="available");if(available>=0&&(s===available||(i>available)!==(s>available)))return n;const o=n.slice(),a=o.splice(i,1);return o.splice(s,0,...a),o
'@
    }

    @{
        name = 'keep keyboard moves within assigned panels'
        optional = $false
        before = @'
s=C[i+("up"===t?-1:1)]?.id;if(s){
'@
        after = @'
s=C[i+("up"===t?-1:1)]?.id;if(s&&!u.some(item=>item.id===s&&["available","active"].includes(item.xeidaDivider))){
'@
    }

    @{
        name = 'reset both rails through the native editor'
        optional = $false
        before = @'
J=function(){ee.Z.showResetToolbarConfirmation(n,e=>{e&&((0,Nw.Np)(n,Z.kToolbarsPanel)
'@
        after = @'
J=function(){ee.Z.showResetToolbarConfirmation(n,e=>{e&&(xeidaOptions.xeidaReset?.(),(0,Nw.Np)(n,Z.kToolbarsPanel)
'@
    }

    @{
        name = 'keep the native address field'
        optional = $false
        before = @'
placeholder:(0,k.Z)("Add your own URL")
'@
        after = @'
placeholder:(0,k.Z)("Add your own URL"),xeidaAdd:xeidaOptions.xeidaAdd
'@
    }

    @{
        name = 'place headings beside existing native rows'
        optional = $false
        before = @'
const{posY:s}=i;return(0,ms.jsx)(P4,{item:t,index:n,
'@
        after = @'
const{posY:s}=i;if(t.xeidaDivider)return(0,ms.jsx)("div",{className:"xeida-native-sidebar-divider",role:"separator","aria-label":t.title,"data-divider":t.xeidaDivider,style:{transform:`translate3d(0, ${s}px, 0)`},children:t.title});return(0,ms.jsx)(P4,{item:t,index:n,xeidaFirstRow:n===C.findIndex(row=>!row.xeidaDivider),
'@
    }

    @{
        name = 'preserve keyboard focus on the first editable row'
        optional = $false
        before = @'
const A=0===e.index?0:-1;let O,v,y,S,w,z,C,T,x,_;
'@
        after = @'
const A=(e.xeidaFirstRow??0===e.index)?0:-1;let O,v,y,S,w,z,C,T,x,_;
'@
    }

    @{
        name = 'insert a separator next to its own rail entry'
        optional = $false
        before = @'
deleteItem:q,addSpacer:B,resetPanel:ne,onDragStart:Q,
'@
        after = @'
deleteItem:q,addSpacer:type=>B(type,u.findIndex(item=>item.id===t.id)),resetPanel:ne,onDragStart:Q,
'@
    }

    @{
        name = 'native panel move menu'
        optional = $false
        before = @'
buttonMenu=()=>this.menu(!1);customizePanelButtonMenu=()=>this.menu(!0);renderToolbarButton=
'@
        after = @'
buttonMenu=async()=>{const items=await this.menu(!1);const move=this.props.xeidaPanelMenu?.(this.props.name);return move&&Array.isArray(items)?[...items,move]:items};customizePanelButtonMenu=()=>this.menu(!0);renderToolbarButton=
'@
    }

    @{
        name = 'native active icon on each side'
        optional = $false
        before = @'
const p=this.state.openPanel===this.props.name,h=vs()("panel-clickoutside-ignore"
'@
        after = @'
const p=(this.props.xeidaRail==="extra"?this.props.xeidaActiveId:this.state.openPanel)===this.props.name,h=vs()("panel-clickoutside-ignore"
'@
    }

    @{
        name = 'native button accessibility target'
        optional = $false
        before = @'
roles:"tab",ariaControls:"ui-region-panel",onClick:this.handleUp,onMiddleClick:this.handleClick
'@
        after = @'
roles:"tab",ariaControls:this.props.xeidaRail==="extra"?"xeida-secondary-panel-content":"ui-region-panel",onClick:this.handleUp,onMiddleClick:this.handleClick
'@
    }

    @{
        name = 'route the native toggle action'
        optional = $false
        before = @'
toggleContent(e,t){switch(t){case"webpanel 1"
'@
        after = @'
toggleContent(e,t){if(globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(e)?.xeidaRoute(t,"toggle"))return;switch(t){case"webpanel 1"
'@
    }

    @{
        name = 'route web panel keyboard shortcuts'
        optional = $true
        before = @'
n>=1&&n<=i.length&&r.Z.dispatch({actionType:"PANEL_TOGGLE_CONTENT",winId:e,panelId:i[n-1]})
'@
        after = @'
n>=1&&n<=i.length&&!(globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(e)?.xeidaRoute(i[n-1],"toggle"))&&r.Z.dispatch({actionType:"PANEL_TOGGLE_CONTENT",winId:e,panelId:i[n-1]})
'@
    }

    @{
        name = 'route native programmatic open'
        optional = $false
        before = @'
showContent(e,t,n={selectId:"",reason:""}){const{setFocus:
'@
        after = @'
showContent(e,t,n={selectId:"",reason:""}){if(globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(e)?.xeidaRoute(t,"open"))return;const{setFocus:
'@
    }

    @{
        name = 'route extension API open without toggling'
        optional = $false
        before = @'
&&(l.ZP.getIsVisible(t,n)||a.Z.toggleContent(t,n))},async toggleSidePanel
'@
        after = @'
&&(globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(t)?.xeidaRoute(n,"open")||l.ZP.getIsVisible(t,n)||a.Z.toggleContent(t,n))},async toggleSidePanel
'@
    }

    @{
        name = 'route native extension close'
        optional = $false
        before = @'
hideSidePanel(e,t){const n=y.getExtPanelIdFromExtensionId(t);l.ZP.getSelected
'@
        after = @'
hideSidePanel(e,t){const n=y.getExtPanelIdFromExtensionId(t);if(globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(e)?.xeidaRoute(n,"close"))return;l.ZP.getSelected
'@
    }

    @{
        name = 'native extra pane close button'
        optional = $false
        before = @'
onClick:()=>Ai.Z.closePanel(this.winId),title:(0,k.Z)("Close Panel"),children:Swe
'@
        after = @'
onClick:()=>this.props.xeidaOnClose?this.props.xeidaOnClose():Ai.Z.closePanel(this.winId),title:(0,k.Z)("Close Panel"),children:Swe
'@
    }

    @{
        name = 'second dock portal'
        optional = $false
        before = @'
!c&&!p&&this.renderSlidebar()]})}}const bze
'@
        after = @'
!c&&!p&&this.renderSlidebar(),this.xeidaRenderSecond(s)]})}}const bze
'@
    }

    @{
        name = 'keep a floating native panel open when using the second dock'
        optional = $true
        before = @'
handleBlur=e=>{if(!e.relatedTarget)return;const{Element:t}=this.context;this.blockNextBlur
'@
        after = @'
handleBlur=e=>{if(!e.relatedTarget||e.relatedTarget.closest?.(".xeida-second-dock"))return;const{Element:t}=this.context;this.blockNextBlur
'@
    }

    @{
        name = 'left slot'
        optional = $false
        before = @'
(0,ms.jsx)("div",{ref:this.refWebpageView,id:"webview-container"
'@
        after = @'
(0,ms.jsx)("div",{className:"xeida-second-host",id:"xeida-second-host-left"},"xeida-dock-left"),(0,ms.jsx)("div",{ref:this.refWebpageView,id:"webview-container"
'@
    }

    @{
        name = 'right slot'
        optional = $false
        before = @'
(0,ms.jsx)(Vet,{cycleFocus:e[Z.kWebpagesFocusTrap]})}),(p.statusBar
'@
        after = @'
(0,ms.jsx)(Vet,{cycleFocus:e[Z.kWebpagesFocusTrap]})}),(0,ms.jsx)("div",{className:"xeida-second-host",id:"xeida-second-host-right"},"xeida-dock-right"),(p.statusBar
'@
    }

    @{
        name = 'extra toolbar label'
        optional = $false
        before = @'
"aria-labelledby":"webpanel-title",children:
'@
        after = @'
"aria-labelledby":this.props.xeidaSecondary?"xeida-secondary-title-"+this.props.webPanel.id:"webpanel-title",children:
'@
    }

    @{
        name = 'extra toolbar heading'
        optional = $false
        before = @'
id:"webpanel-title",children:i
'@
        after = @'
id:this.props.xeidaSecondary?"xeida-secondary-title-"+this.props.webPanel.id:"webpanel-title",children:i
'@
    }
)
$extensionRules = @(
    @{
        name = 'context menu on the second rail'
        optional = $false
        before = @'
className: "xeida-second-switch slim-scrollbar", onKeyDown: this.xeidaNativeRailKeys
'@
        after = @'
className: "xeida-second-switch slim-scrollbar", onKeyDown: this.xeidaNativeRailKeys,
    onContextMenuCapture: event => xeidaSecondRailContextMenu(this, event)
'@
    }

    @{
        name = 'keep the second rail inside the window'
        optional = $false
        before = @'
}, as.createElement("style", null, 
'@
        after = @'
}, as.createElement("style", null, ".xeida-second-host:not(:empty) {\n  flex: 0 1 auto;\n  min-inline-size: 37px;\n}\n\n#main > .inner:has(> .xeida-second-host:not(:empty)) > #webview-container {\n  min-inline-size: 0;\n}\n\n.xeida-second-dock > .xeida-second-body {\n  flex: 0 1 min(var(--xeida-panel-width), 60vw);\n  inline-size: auto;\n}\n" + 
'@
    }

    @{
        name = 'native extension order bridge'
        optional = $false
        before = @'
/* XEIDA_DUAL_PANELS_PATCH */
class gze extends as.PureComponent{
'@
        after = @'
/* XEIDA_DUAL_PANELS_EXTENSION_ORDER_V1 */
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

/* XEIDA_DUAL_PANELS_PATCH */
class gze extends as.PureComponent{
'@
    }

    @{
        name = 'expand extension rows below their group'
        optional = $false
        before = @'
t[21]=n,t[22]=z}else z=t[22];const C=z;let T;
'@
        after = @'
t[21]=n,t[22]=z}else z=t[22];const C=z,xeidaEditor=xeidaUseExtensionEditor(C.some(row=>row.type==="Extensions"),n),xeidaRows=xeidaEditor.entries.length?C.flatMap(row=>row.type==="Extensions"?[row,...xeidaEditor.entries.map(entry=>({...entry,xeidaParent:row.id}))]:[row]):C;let T;
'@
    }

    @{
        name = 'native panel drag targets with extension rows expanded'
        optional = $false
        before = @'
a=Math.max(0,Math.min(C.length-1,Math.floor(o/30))),l=C[a]?.id;
'@
        after = @'
a=Math.max(0,Math.min(xeidaRows.length-1,Math.floor(o/30))),l=xeidaRows[a]?.xeidaParent??xeidaRows[a]?.id;
'@
    }

    @{
        name = 'size the editor for expanded rows'
        optional = $false
        before = @'
const me=30*(C.length+1);
'@
        after = @'
const me=30*(xeidaRows.length+1);
'@
    }

    @{
        name = 'place expanded rows in the original editor'
        optional = $false
        before = @'
const be=C.map((t,n)=>(0,ms.jsx)(WP,
'@
        after = @'
const be=xeidaRows.map((t,n)=>(0,ms.jsx)(WP,
'@
    }

    @{
        name = 'render extension reorder handles'
        optional = $false
        before = @'
const{posY:s}=i;if(t.xeidaDivider)
'@
        after = @'
const{posY:s}=i;if(t.xeidaParent)return xeidaEditor.row(t,s);if(t.xeidaDivider)
'@
    }

    @{
        name = 'wire the native extension row expander'
        optional = $false
        before = @'
xeidaFirstRow:n===C.findIndex(row=>!row.xeidaDivider),
'@
        after = @'
xeidaFirstRow:t.id===C.find(row=>!row.xeidaDivider)?.id,xeidaExtensionToggle:t.type==="Extensions"?xeidaEditor.arrow:null,
'@
    }

    @{
        name = 'reserve the extension toggle render slot'
        optional = $false
        before = @'
const P4=function(e){const t=(0,rs.c)(51)
'@
        after = @'
const P4=function(e){const t=(0,rs.c)(52)
'@
    }

    @{
        name = 'update the extension toggle state'
        optional = $false
        before = @'
t[48]!==y||t[49]!==S?(_=(0,ms.jsxs)("div",{ref:f,className:M
'@
        after = @'
t[48]!==y||t[49]!==S||t[51]!==e.xeidaExtensionToggle?(_=(0,ms.jsxs)("div",{ref:f,className:M
'@
    }

    @{
        name = 'show the expand arrow next to the checkbox'
        optional = $false
        before = @'
children:[O,v,y,S,C,T,x]}),t[36]=s
'@
        after = @'
children:[O,v,y,S,C,T,e.xeidaExtensionToggle,x]}),t[51]=e.xeidaExtensionToggle,t[36]=s
'@
    }

    @{
        name = 'style the reorder controls'
        optional = $false
        before = @'
ref:r,style:ge,children:[be,fe]
'@
        after = @'
ref:r,style:ge,children:[be,fe,xeidaEditor.status,(0,ms.jsx)("style",{children:".xeida-extension-editor-expand,\n.xeida-extension-editor-handle {\n  display: inline-grid;\n  place-items: center;\n  flex: 0 0 22px;\n  block-size: 22px;\n  padding: 0;\n  background: transparent;\n  border: 0;\n  color: inherit;\n}\n\n.xeida-extension-editor-expand { margin-inline-start: -4px; }\n.xeida-extension-editor-handle { cursor: grab; touch-action: none; user-select: none; }\n.xeida-extension-editor-handle:active { cursor: grabbing; }\n.xeida-extension-editor-row {\n  position: absolute;\n  inset-inline: 8px;\n  display: flex;\n  align-items: center;\n  gap: 6px;\n  height: 30px;\n  padding-inline: 12px 4px;\n  border-inline-start: 1px solid var(--colorBorder);\n}\n.xeida-extension-editor-row:hover,\n.xeida-extension-editor-row:focus-within { background: var(--colorBgDarker); }\n.xeida-extension-editor-row[data-xeida-drop=\"before\"] { box-shadow: inset 0 2px var(--colorHighlightBg); }\n.xeida-extension-editor-row[data-xeida-drop=\"after\"] { box-shadow: inset 0 -2px var(--colorHighlightBg); }\n.xeida-extension-editor-row img { width: 16px; height: 16px; }\n.xeida-extension-editor-name {\n  flex: 1;\n  min-width: 0;\n  text-overflow: ellipsis;\n  white-space: nowrap;\n  overflow: hidden;\n}\n.xeida-extension-editor-status {\n  position: absolute;\n  width: 1px;\n  height: 1px;\n  overflow: hidden;\n  clip-path: inset(50%);\n  white-space: nowrap;\n}\n\n"})]
'@
    }
)
$widthRules = @(
    @{
        name = 'let the second panel resize into the available page space'
        optional = $false
        before = @'
this.setState({ xeidaWidth: Math.max(175, Math.min(Math.round(width), Math.round(this.context.innerWidth * 0.6))) });
'@
        after = @'
const document = this.context.document;
  const bodyWidth = document.getElementById("xeida-secondary-panel-content").getBoundingClientRect().width;
  const pageWidth = document.getElementById("webview-container")?.getBoundingClientRect().width ?? 0;
  this.setState({ xeidaWidth: Math.max(175, Math.min(Math.round(width), Math.floor(bodyWidth + pageWidth))) });
'@
    }

    @{
        name = 'let the original panel resize into the available page space in Both mode'
        optional = $false
        before = @'
limitPanelWidth=e=>(0,ix.Z)(e,zs.Ej,.618*this.context.innerWidth);
'@
        after = @'
/* XEIDA_DUAL_PANELS_WIDTH_V1 */
limitPanelWidth = width => {
  const { document, innerWidth } = this.context;
  if (!this.state.xeidaBoth) return (0, ix.Z)(width, zs.Ej, .618 * innerWidth);
  const panel = document.getElementById("panels-container");
  const page = document.getElementById("webview-container");
  const dockedWidth = panel?.classList.contains("overlay") ? 0 : panel?.getBoundingClientRect().width ?? 0;
  const available = page ? dockedWidth + page.getBoundingClientRect().width : innerWidth;
  return (0, ix.Z)(width, zs.Ej, Math.max(zs.Ej, Math.floor(available)));
};
'@
    }

    @{
        name = 'remove the original panel''s percentage caps in Both mode'
        optional = $false
        before = @'
style:{width:`min(${Math.round(y)}px, 65vw)`,"--duration":g+"ms","--controlsWidth":l+"px",
'@
        after = @'
style:{width:this.state.xeidaBoth?Math.round(y)+"px":`min(${Math.round(y)}px, 65vw)`,maxWidth:this.state.xeidaBoth?"calc(100% - 37px)":void 0,"--duration":g+"ms","--controlsWidth":l+"px",
'@
    }

    @{
        name = 'use the selected width as the second dock''s preferred size'
        optional = $false
        before = @'
flex: 0 0 min(var(--xeida-panel-width), 60vw);
  inline-size: min(var(--xeida-panel-width), 60vw);
'@
        after = @'
flex: 0 0 auto;
  inline-size: var(--xeida-panel-width);
'@
    }

    @{
        name = 'let the second panel shrink when the window needs room'
        optional = $false
        before = @'
flex: 0 1 min(var(--xeida-panel-width), 60vw);\n  inline-size: auto;
'@
        after = @'
flex: 0 1 auto;\n  inline-size: var(--xeida-panel-width);
'@
    }
)
$autoHideRules = @(
    @{
        name = 'track Both mode in the native window''s auto-hide layout'
        optional = $false
        before = @'
class ztt extends as.PureComponent{
'@
        after = @'
class ztt extends as.PureComponent{
  /* XEIDA_DUAL_PANELS_AUTO_HIDE_V1 */
  xeidaWatchAutoHidePanels() {
    const storage = this.context.document.defaultView.chrome.storage;
    const key = "xeida.panels.both";
    let active = true;
    let changed = false;
    const onChanged = (changes, area) => {
      if (area !== "local" || !Object.hasOwn(changes, key)) return;
      changed = true;
      this.setState({ xeidaBoth: changes[key].newValue === true });
    };
    storage.onChanged.addListener(onChanged);
    void storage.local.get(key).then(prefs => {
      if (active && !changed) this.setState({ xeidaBoth: prefs[key] === true });
    }, () => {});
    return () => { active = false; storage.onChanged.removeListener(onChanged); };
  }

  xeidaAutoHideHostReady = node => {
    if (node) globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]?.get(this.context.vivaldiWindowId)?.forceUpdate();
  };

  xeidaAutoHideHost(side) {
    return as.createElement("div", {
      id: "xeida-auto-hide-host-" + side,
      className: "xeida-second-host xeida-auto-hide-host",
      ref: this.xeidaAutoHideHostReady
    });
  }

'@
    }

    @{
        name = 'initialize the auto-hide layout'
        optional = $false
        before = @'
isMailPage:l,triggeredSide:void 0},this._updateKeyUIMode()
'@
        after = @'
isMailPage:l,triggeredSide:void 0,xeidaBoth:false},this._updateKeyUIMode()
'@
    }

    @{
        name = 'listen for Both mode changes'
        optional = $false
        before = @'
async componentDidMount(){const{selectWindow:e,vivaldiWindowId:t,screen:n}=this.context;
'@
        after = @'
async componentDidMount(){this.xeidaStopWatchingAutoHidePanels=this.xeidaWatchAutoHidePanels();const{selectWindow:e,vivaldiWindowId:t,screen:n}=this.context;
'@
    }

    @{
        name = 'stop listening when the window closes'
        optional = $false
        before = @'
componentWillUnmount(){this.vpnObserver.stop(),this.homeButtonPolicyObserver.stop()
'@
        after = @'
componentWillUnmount(){this.xeidaStopWatchingAutoHidePanels?.();this.vpnObserver.stop(),this.homeButtonPolicyObserver.stop()
'@
    }

    @{
        name = 'use Vivaldi''s Panel and fullscreen auto-hide decisions'
        optional = $false
        before = @'
f=e.panel&&"left"===r,M=e.panel&&"right"===r,
'@
        after = @'
f=e.panel&&"left"===r,M=e.panel&&"right"===r,xeidaLeft=M&&this.state.xeidaBoth,xeidaRight=f&&this.state.xeidaBoth,
'@
    }

    @{
        name = 'enable the native right edge wrapper for the second rail'
        optional = $false
        before = @'
isEnabled:m||M,hasTabBar:m,
'@
        after = @'
isEnabled:m||M||xeidaRight,xeidaSecondPanel:xeidaRight,hasTabBar:m,
'@
    }

    @{
        name = 'enable the native left edge wrapper for the second rail'
        optional = $false
        before = @'
isEnabled:b||f,hasTabBar:b,
'@
        after = @'
isEnabled:b||f||xeidaLeft,xeidaSecondPanel:xeidaLeft,hasTabBar:b,
'@
    }

    @{
        name = 'mount the second rail on the native right edge'
        optional = $false
        before = @'
M&&(0,ms.jsx)(bze,{position:r,
'@
        after = @'
xeidaRight&&this.xeidaAutoHideHost("right"),M&&(0,ms.jsx)(bze,{position:r,xeidaAutoHide:true,
'@
    }

    @{
        name = 'mount the second rail on the native left edge'
        optional = $false
        before = @'
f&&(0,ms.jsx)(bze,{position:r,
'@
        after = @'
xeidaLeft&&this.xeidaAutoHideHost("left"),f&&(0,ms.jsx)(bze,{position:r,xeidaAutoHide:true,
'@
    }

    @{
        name = 'select the docked or auto-hidden host'
        optional = $false
        before = @'
const host = this.context.document.getElementById("xeida-second-host-" + side);
'@
        after = @'
const autoHide = this.props.xeidaAutoHide;
  const host = this.context.document.getElementById((autoHide ? "xeida-auto-hide-host-" : "xeida-second-host-") + side);
'@
    }

    @{
        name = 'give toolbars and popups the correct edge context'
        optional = $false
        before = @'
return QG.createPortal(dock, host);
'@
        after = @'
return QG.createPortal(autoHide ? as.createElement(nx.Provider, { value: { position: side } }, dock) : dock, host);
'@
    }

    @{
        name = 'expose the native wrapper focus handlers to the portal'
        optional = $false
        before = @'
as.useEffect(V,H),t[69]!==n||t[70]!==l||t[71]!==e.position||t[72]!==r?
'@
        after = @'
as.useEffect(V,H),as.useLayoutEffect(() => {
    const node = a.current?.nodeRef.current;
    if (!node || !e.xeidaSecondPanel) return;
    // A portal's React focus events follow its source tree, so forward them to its physical wrapper.
    node.xeidaPanelFocus = { focus: y, blur: z };
    return () => { delete node.xeidaPanelFocus; };
  }, [e.xeidaSecondPanel, y, z]),t[69]!==n||t[70]!==l||t[71]!==e.position||t[72]!==r?
'@
    }

    @{
        name = 'keep keyboard focus on the correct edge'
        optional = $false
        before = @'
const dock = as.createElement("aside", {
'@
        after = @'
const forwardFocus = (type, event) => {
    event.stopPropagation();
    host.closest(".auto-hide-wrapper")?.xeidaPanelFocus?.[type](event);
  };
  const dock = as.createElement("aside", {
    onFocus: autoHide ? event => forwardFocus("focus", event) : undefined,
    onBlur: autoHide ? event => forwardFocus("blur", event) : undefined,
'@
    }

    @{
        name = 'keep the wrapper visible while customizing the second rail'
        optional = $false
        before = @'
#browser > .button-popup, #browser > .extension-popup, #panels-container > .CustomizePanelPopup
'@
        after = @'
#browser > .button-popup, #browser > .extension-popup, #panels-container > .CustomizePanelPopup, .auto-hide-wrapper.show .xeida-second-dock > .CustomizePanelPopup
'@
    }

    @{
        name = 'fit the floating rail to the window and honor reduced motion'
        optional = $false
        before = @'
}, as.createElement("style", null, 
'@
        after = @'
}, as.createElement("style", null, "\n.auto-hide-wrapper:has(> .xeida-auto-hide-host) { max-inline-size: calc(100vw - 12px); }\n#browser.fullscreen.inner .xeida-second-host { display: none; }\n@media (prefers-reduced-motion: reduce) {\n  .auto-hide-wrapper:has(> .xeida-auto-hide-host) { transition-property: none; }\n}\n" + 
'@
    }
)

# Installer menu
try {
    if (!$ApplicationDirectory) {
        $candidates = @(
            (Join-Path $env:LOCALAPPDATA 'Vivaldi\Application'),
            (Join-Path $env:ProgramFiles 'Vivaldi\Application')
        )
        if (${env:ProgramFiles(x86)}) { $candidates += Join-Path ${env:ProgramFiles(x86)} 'Vivaldi\Application' }
        $roots = @($candidates | Where-Object { Test-Path -LiteralPath (Join-Path $_ 'vivaldi.exe') } | Select-Object -Unique)
        if ($roots.Count -eq 1) { $ApplicationDirectory = $roots[0] }
        elseif ($interactive) {
            $roots | ForEach-Object { Write-Host $_ }
            $ApplicationDirectory = (Read-Host 'Enter the folder containing vivaldi.exe').Trim('"')
            if (!$ApplicationDirectory) { return }
        } else { throw 'Specify -ApplicationDirectory to choose your Vivaldi installation.' }
    }
    $app = (Resolve-Path -LiteralPath $ApplicationDirectory).Path
    if (!$interactive) {
        Invoke-VivaldiSetup $app $Action
        return
    }
    Write-Host 'Vivaldi Dual Panels v1.1.2'
    Write-Host $app
    while ($true) {
        Write-Host '[I] Install or reapply, [R] restore original, [Enter] close'
        $answer = (Read-Host).Trim()
        if (!$answer) { return }
        if ($answer -notin @('I', 'R')) {
            Write-Host 'Choose I, R, or Enter.' -ForegroundColor Yellow
            continue
        }
        $choice = if ($answer -eq 'I') { 'Install' } else { 'Restore' }
        try { Invoke-VivaldiSetup $app $choice }
        catch { Write-Host $_.Exception.Message -ForegroundColor Red }
    }
} catch {
    Write-Host $_.Exception.Message -ForegroundColor Red
    exit 1
}
