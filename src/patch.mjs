import { createHash } from "node:crypto";
import { readFile, writeFile } from "node:fs/promises";
import { basename, dirname, resolve } from "node:path";
import { Script } from "node:vm";

const expectedHash = "16769aa2c79fcf2c11a4dee383c1cb1fcbaaec48c445ac37468f48476f71864c";
const testableHashes = new Set([expectedHash, "45cc24e6da21dd79b3e587404303bcf2552c1d1205f58217c268c6ef69fd69c7"]);
const digest = value => createHash("sha256").update(value).digest("hex");
const registry = 'globalThis[Symbol.for("xeida.vivaldi.native-split-panels")]';
const bothSetting = `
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
`;

function replaceText(source, oldText, newText, name) {
  const start = source.indexOf(oldText);
  if (start < 0 || source.indexOf(oldText, start + oldText.length) >= 0) {
    throw new Error("Vivaldi source does not match exactly at " + name);
  }
  return source.slice(0, start) + newText + source.slice(start + oldText.length);
}

function hostAt(side) {
  return '(0,ms.jsx)("div",{className:"xeida-second-host",id:"xeida-second-host-' + side + '"},"xeida-dock-' + side + '")';
}

const optional = new Set([
  "route web panel keyboard shortcuts",
  "keep a floating native panel open when using the second dock",
  "extension context menu opens the panel manager"
]);

export function patchBundle(source, dock, css, changes = []) {
  if (!testableHashes.has(digest(source))) {
    throw new Error("Expected an original Windows Vivaldi bundle from a supported build. No files written.");
  }
  const replaceOnce = (text, before, after, name) => {
    const changed = replaceText(text, before, after, name);
    changes.push({ before, after, name, optional: optional.has(name) });
    return changed;
  };
  const style = "`" + css.replaceAll("\\", "\\\\").replaceAll("`", "\\`").replaceAll("${", "\\${") + "`";
  const methods = replaceText(dock, "XEIDA_CSS_TOKEN", style, "style token");
  let result = replaceOnce(source, 'class gze extends as.PureComponent{', bothSetting + '\n/* XEIDA_DUAL_PANELS_PATCH */\nclass gze extends as.PureComponent{' + methods, "native panel component");
  result = replaceOnce(result, 'children:[M,(0,ms.jsx)(T$.C,{text:(0,k.Z)("Right Side"),children:Wwe})]})]',
    'children:[M,(0,ms.jsx)(T$.C,{text:(0,k.Z)("Right Side"),children:Wwe})]}),(0,ms.jsx)(xeidaBothPanelsSetting,{})]', "Both setting below Panel Position");
  const start = 'const ADe={key:"panelPosition"';
  const end = 'ODe={key:"TabBarPosition"';
  const modernSettingsStart = result.indexOf(start);
  const modernSettingsEnd = result.indexOf(end, modernSettingsStart);
  if (modernSettingsStart < 0 || modernSettingsEnd < 0) throw new Error("Missing current Panel Position settings");
  const before = 'children:[u,p]}';
  const after = 'children:[u,p,(0,ms.jsx)(xeidaBothPanelsSetting,{})]}';
  const name = "Both setting in the current Settings layout";
  const modernSettings = replaceText(result.slice(modernSettingsStart, modernSettingsEnd), before, after, name);
  changes.push({ before, after, name, start, end });
  result = result.slice(0, modernSettingsStart) + modernSettings + result.slice(modernSettingsEnd);
  result = replaceOnce(result, 'showEditor:!1,...i}}componentDidMount(){const{selectWindow:e}=this.context;',
    'showEditor:!1,...i,xeidaBoth:!1,xeidaSecondEditor:!1,xeidaSecondId:"",xeidaOrder:[],xeidaWidth:360}}componentDidMount(){this.xeidaMountNativeRails();const{selectWindow:e}=this.context;', "panel startup");
  result = replaceOnce(result, 'componentWillUnmount(){this.context.addEventListener("resize",this.onWindowResize,!1),Oi.ZP.removeListener(this._onPanelStoreChange)',
    'componentWillUnmount(){this.xeidaUnmountNativeRails();this.context.removeEventListener("resize",this.onWindowResize,!1),Oi.ZP.removeListener(this._onPanelStoreChange)', "panel teardown");
  result = replaceOnce(result,
    'children:this.state.webPanels.map(e=>!this.props.prefValues[Z.kPanelsLazyLoad]',
    'children:this.state.webPanels.filter(e=>!this.xeidaIsExtra(e.id)).map(e=>!this.props.prefValues[Z.kPanelsLazyLoad]',
    "single native view per panel");
  result = replaceOnce(result,
    'this.state.regPanels.map(e=>{const t=e.id,n=dze[t];if(n)return"PanelNotes"===t&&ss.Z.isEnabled("VivaldiNewNoteEditor")&&(n.panel=ESe),(0,ms.jsx)(WB,{level:"tabs",children:(0,ms.jsx)(n.panel,{keyAccess:this.props.prefValues[Z.kKeyboardTabToAll],title:n.title,panelId:t,open:this.isPanelOpen(t),onOpenDialog:this.onDialogOpen,showCloseButton:this.shouldShowCloseButton(t),focusContent:"layout"!==this.state.changeReason})},"panel-"+t)}).filter(Boolean)',
    'this.state.regPanels.filter(e=>!this.xeidaIsExtra(e.id)).map(e=>this.xeidaRenderOfficialPanel(e.id,this.isPanelOpen(e.id))).filter(Boolean)',
    "native built-in panels on either rail");
  result = replaceOnce(result, 'className:"toolbar-panel",menuOrigin:"left"===s?',
    'className:"toolbar-panel",xeidaFilter:this.state.xeidaBoth?this.xeidaMainFilter:undefined,xeidaPanelOrder:this.state.xeidaOrder,xeidaPanelMenu:this.xeidaMenuFor,xeidaOnDrop:this.xeidaToolbarDrop,menuOrigin:"left"===s?', "main native rail");
  result = replaceOnce(result,
    'this.state.buttons.forEach((e,t)=>{const{name:n,selectedWidth:i,selectedHeight:s}=e,o=this._toolbarOverflowEnabled',
    'let xeidaItems=this.state.buttons;if(this.props.xeidaRequiredButtons){const missing=this.props.xeidaRequiredButtons.filter(id=>!xeidaItems.some(item=>item.name===id));xeidaItems=[...this._buttonInitialisation(missing),...xeidaItems];const ranks=new Map(this.props.xeidaOrder?.map((id,index)=>[id,index]));if(ranks.size)xeidaItems.sort((a,b)=>(ranks.get(a.name)??Infinity)-(ranks.get(b.name)??Infinity))}xeidaItems.forEach((e,t)=>{const{name:n,selectedWidth:i,selectedHeight:s}=e;if(this.props.xeidaFilter&&!this.props.xeidaFilter(n))return;const o=!this.props.xeidaFilter&&this._toolbarOverflowEnabled',
    "split the native toolbar registry");
  result = replaceOnce(result, 'e.stopPropagation(),DR=!0;let s=this.state.buttons.map(e=>e.name).slice();',
    'e.stopPropagation();const xeidaTarget=e.target.closest?.(".toolbar-extensions")?"Extensions":BR(e.target)?.name,xeidaExtra=this.props.xeidaRail==="extra",xeidaFromPanel=e.dataTransfer.getData(ER)===Z.kToolbarsPanel;if(this.props.xeidaOnDrop?.(xeidaExtra,i,xeidaTarget,n==="bottom",xeidaFromPanel?Number.parseInt(e.dataTransfer.getData(NR),10):undefined)||xeidaExtra){DR=xeidaExtra&&!xeidaFromPanel&&!this.state.editMode;return}DR=!0;let s=this.state.buttons.map(e=>e.name).slice();',
    "native toolbar drops between panel rails");
  result = replaceOnce(result, 'getButtonMenu=async(e,t)=>{if(ie.ZP.isGuest())return[];let n=[];',
    'getButtonMenu=async(e,t)=>{if(ie.ZP.isGuest())return[];const xeidaMove=this.props.xeidaPanelMenu?.(e);let n=xeidaMove?[xeidaMove]:[];',
    "offer panel moves in the toolbar context menu");
  result = replaceOnce(result, 'removeButtonByName=(e,t)=>{if(!e)return;const n=this.findButtonIndex',
    'removeButtonByName=(e,t)=>{if(!e||this.props.xeidaRemove?.(e))return;const n=this.findButtonIndex', "remove from the selected toolbar");
  result = replaceOnce(result, 'handler:()=>ps.Z.onCommand(this.context.vivaldiWindowId,"COMMAND_CUSTOMIZE_PANELS"),...(0,io.Z)("Customize Panels")',
    'handler:()=>this.props.xeidaCustomize?this.props.xeidaCustomize():ps.Z.onCommand(this.context.vivaldiWindowId,"COMMAND_CUSTOMIZE_PANELS"),...(0,io.Z)("Customize Panels")', "native context menu opens the selected sidebar editor");
  result = replaceOnce(result, 'handler:this.reset,...(0,io.Z)("Reset Toolbar to Default")}]),n};onToolbarContextMenu=',
    'handler:this.props.xeidaReset??this.reset,...(0,io.Z)("Reset Toolbar to Default")}]),n};onToolbarContextMenu=', "reset the selected toolbar");
  result = replaceOnce(result,
    'sendButtonLayoutData:this._updateDimensions,isHidden:o,buttons:this.state.buttons}',
    'sendButtonLayoutData:this._updateDimensions,isHidden:o,buttons:this.state.buttons,xeidaPanelMenu:this.props.xeidaPanelMenu,xeidaRail:this.props.xeidaRail,xeidaActiveId:this.props.xeidaActiveId,xeidaOpenManager:this.props.xeidaOpenManager,xeidaCustomize:this.props.xeidaCustomize}',
    "native toolbar button props");
  result = replaceOnce(result,
    'preview:n,sendButtonLayoutData:g,isHidden:b};if(t.startsWith("COMMAND_"))',
    'preview:n,sendButtonLayoutData:g,isHidden:b,xeidaPanelMenu:this.props.xeidaPanelMenu,xeidaRail:this.props.xeidaRail,xeidaActiveId:this.props.xeidaActiveId,xeidaOpenManager:this.props.xeidaOpenManager,xeidaCustomize:this.props.xeidaCustomize};const xeidaStructure=xeidaRailStructureType(t);if(xeidaStructure&&this.props.xeidaRail==="extra")return(0,ms.jsx)(BW,{...f,index:e,inEditor:h,xeidaStructure});if(t==="COMMAND_SHOW_EXTENSIONS"&&this.props.xeidaRail==="extra")return(0,ms.jsx)(Ds.ZP,{...f,image:Pe.v9y[f.size],tooltip:(0,k.Z)("Manage Extensions"),onClick:this.props.xeidaOpenManager});if(t.startsWith("COMMAND_"))',
    "native panel button delegation");
  result = replaceOnce(result, 'getImage=()=>{switch(this.props.name){case"PanelWidthSpacer"',
    'getImage=()=>{switch(this.props.xeidaStructure??this.props.name){case"PanelWidthSpacer"', "reuse the native spacer icons");
  result = replaceOnce(result, 'if("Divider"===this.props.name)return(0,ms.jsx)(Ds.ZP,',
    'const xeidaType=this.props.xeidaStructure??this.props.name;if("Divider"===xeidaType)return(0,ms.jsx)(Ds.ZP,', "render independent separators with the native component");
  result = replaceOnce(result, '"toolbar-spacer-flexible":"FlexibleSpacer"===this.props.name,"toolbar-spacer":"Spacer"===this.props.name',
    '"toolbar-spacer-flexible":"FlexibleSpacer"===xeidaType,"toolbar-spacer":"Spacer"===xeidaType', "reuse the native spacer layout");
  result = replaceOnce(result, '{handler:()=>d.Z.showExtensions(this.context.vivaldiWindowId),...(0,_.Z)("Manage Extensions")}',
    '{handler:()=>this.props.xeidaOpenManager?this.props.xeidaOpenManager():d.Z.showExtensions(this.context.vivaldiWindowId),...(0,_.Z)("Manage Extensions")}', "extension context menu opens the panel manager");
  result = replaceOnce(result, '{...m,id:"customizepanel",menu:this.customizePanelButtonMenu,keyAccess:-1}',
    '{...m,id:"customizepanel",menu:this.customizePanelButtonMenu,keyAccess:-1,xeidaCustomize:this.props.xeidaCustomize}', "secondary native add button");
  result = replaceOnce(result, 'const s=i;let o,a;return t[2]===Symbol.for("react.memo_cache_sentinel")?(o=(0,k.Z)("Customize Panel")',
    'const s=e.xeidaCustomize??i;let o,a;return t[2]===Symbol.for("react.memo_cache_sentinel")?(o=(0,k.Z)("Customize Panel")', "route each native add button to its editor");
  result = replaceOnce(result, 'this.state.showEditor&&(0,ms.jsx)(H4,{onClose:this.#jn})',
    'this.state.showEditor&&(this.state.xeidaBoth?this.xeidaRenderSidebarEditor(!1):(0,ms.jsx)(H4,{onClose:this.#jn}))', "open the shared sidebar editor");
  result = replaceOnce(result, '"COMMAND_CUSTOMIZE_PANELS"===t&&this.setState({showEditor:!0})',
    '"COMMAND_CUSTOMIZE_PANELS"===t&&this.setState({showEditor:!0,xeidaSecondEditor:!1})', "switch the editor to the original rail");
  result = replaceOnce(result, 's=(0,pn.q9)(s),IC.Z.addByUrl(n.vivaldiWindowId,s,!0),r("")',
    's=(0,pn.q9)(s),e.xeidaAdd?e.xeidaAdd(s):IC.Z.addByUrl(n.vivaldiWindowId,s,!0),r("")', "add the address to the selected sidebar");
  result = replaceOnce(result, 'const H4=function(e){const t=(0,rs.c)(73)',
    'const H4=function(e){const xeidaOptions=e,xeidaEditorItems=(n,l)=>{const items=j4(n,l);return xeidaOptions.xeidaItems?xeidaOptions.xeidaItems(items):items};const t=(0,rs.c)(73)',
    "keep the native sidebar editor");
  result = replaceOnce(result, 'd=()=>j4(n,l),t[0]=l,t[1]=n,t[2]=d',
    'd=()=>xeidaEditorItems(n,l),t[0]=l,t[1]=n,t[2]=d', "show both rails in the native sidebar list");
  result = replaceOnce(result, 'M.current!==R4()?(O(j4(n,l)),M.current=R4()):(0,bd.Z)(c.current,l[Z.kToolbarsPanel])||(O(j4(n,l)),c.current=l[Z.kToolbarsPanel])',
    'M.current!==R4()?(O(xeidaEditorItems(n,l)),M.current=R4()):(0,bd.Z)(c.current,l[Z.kToolbarsPanel])||(O(xeidaEditorItems(n,l)),c.current=l[Z.kToolbarsPanel])',
    "refresh both rails after toolbar changes");
  result = replaceOnce(result, 'S=()=>{const e=function(){O(j4(n,l))};return Oi.ZP.addListener(e)',
    'S=()=>{const e=function(){O(xeidaEditorItems(n,l))};return Oi.ZP.addListener(e)', "refresh the sidebar catalog");
  result = replaceOnce(result, 'p(e);const s=q4.get(n)||[];',
    'const s=q4.get(n)||[];if(xeidaOptions.xeidaCommit){p(i?xeidaOptions.xeidaCommit(e,s):e);return}p(e);', "commit native reorder on both panel rails");
  result = replaceOnce(result, 'a=Oi.ZP.getIsVisible(n,i.type);zs.ZP.isWebPanel(i.type)',
    'a=Oi.ZP.getIsVisible(n,i.type);if(xeidaOptions.xeidaCommit){O(o,!0);return}zs.ZP.isWebPanel(i.type)', "apply the native checkbox to the correct rail");
  result = replaceOnce(result, 'if(-1===i||-1===s)return n;const o=n.slice(),a=o.splice(i,1);return o.splice(s,0,...a),o',
    'if(-1===i||-1===s||n[s]?.xeidaDivider==="active")return n;const available=n.findIndex(item=>item.xeidaDivider==="available");if(available>=0&&(s===available||(i>available)!==(s>available)))return n;const o=n.slice(),a=o.splice(i,1);return o.splice(s,0,...a),o', "move items across the rail divider");
  result = replaceOnce(result, 's=C[i+("up"===t?-1:1)]?.id;if(s){',
    's=C[i+("up"===t?-1:1)]?.id;if(s&&!u.some(item=>item.id===s&&["available","active"].includes(item.xeidaDivider))){', "keep keyboard moves within assigned panels");
  result = replaceOnce(result, 'J=function(){ee.Z.showResetToolbarConfirmation(n,e=>{e&&((0,Nw.Np)(n,Z.kToolbarsPanel)',
    'J=function(){ee.Z.showResetToolbarConfirmation(n,e=>{e&&(xeidaOptions.xeidaReset?.(),(0,Nw.Np)(n,Z.kToolbarsPanel)', "reset both rails through the native editor");
  result = replaceOnce(result, 'placeholder:(0,k.Z)("Add your own URL")',
    'placeholder:(0,k.Z)("Add your own URL"),xeidaAdd:xeidaOptions.xeidaAdd', "keep the native address field");
  result = replaceOnce(result, 'const{posY:s}=i;return(0,ms.jsx)(P4,{item:t,index:n,',
    'const{posY:s}=i;if(t.xeidaDivider)return(0,ms.jsx)("div",{className:"xeida-native-sidebar-divider",role:"separator","aria-label":t.title,"data-divider":t.xeidaDivider,style:{transform:`translate3d(0, ${s}px, 0)`},children:t.title});return(0,ms.jsx)(P4,{item:t,index:n,xeidaFirstRow:n===C.findIndex(row=>!row.xeidaDivider),', "place headings beside existing native rows");
  result = replaceOnce(result, 'const A=0===e.index?0:-1;let O,v,y,S,w,z,C,T,x,_;',
    'const A=(e.xeidaFirstRow??0===e.index)?0:-1;let O,v,y,S,w,z,C,T,x,_;', "preserve keyboard focus on the first editable row");
  result = replaceOnce(result, 'deleteItem:q,addSpacer:B,resetPanel:ne,onDragStart:Q,',
    'deleteItem:q,addSpacer:type=>B(type,u.findIndex(item=>item.id===t.id)),resetPanel:ne,onDragStart:Q,', "insert a separator next to its own rail entry");
  result = replaceOnce(result,
    'buttonMenu=()=>this.menu(!1);customizePanelButtonMenu=()=>this.menu(!0);renderToolbarButton=',
    'buttonMenu=async()=>{const items=await this.menu(!1);const move=this.props.xeidaPanelMenu?.(this.props.name);return move&&Array.isArray(items)?[...items,move]:items};customizePanelButtonMenu=()=>this.menu(!0);renderToolbarButton=',
    "native panel move menu");
  result = replaceOnce(result, 'const p=this.state.openPanel===this.props.name,h=vs()("panel-clickoutside-ignore"',
    'const p=(this.props.xeidaRail==="extra"?this.props.xeidaActiveId:this.state.openPanel)===this.props.name,h=vs()("panel-clickoutside-ignore"',
    "native active icon on each side");
  result = replaceOnce(result,
    'roles:"tab",ariaControls:"ui-region-panel",onClick:this.handleUp,onMiddleClick:this.handleClick',
    'roles:"tab",ariaControls:this.props.xeidaRail==="extra"?"xeida-secondary-panel-content":"ui-region-panel",onClick:this.handleUp,onMiddleClick:this.handleClick',
    "native button accessibility target");
  result = replaceOnce(result, 'toggleContent(e,t){switch(t){case"webpanel 1"',
    'toggleContent(e,t){if(' + registry + '?.get(e)?.xeidaRoute(t,"toggle"))return;switch(t){case"webpanel 1"',
    "route the native toggle action");
  result = replaceOnce(result,
    'n>=1&&n<=i.length&&r.Z.dispatch({actionType:"PANEL_TOGGLE_CONTENT",winId:e,panelId:i[n-1]})',
    'n>=1&&n<=i.length&&!(' + registry + '?.get(e)?.xeidaRoute(i[n-1],"toggle"))&&r.Z.dispatch({actionType:"PANEL_TOGGLE_CONTENT",winId:e,panelId:i[n-1]})',
    "route web panel keyboard shortcuts");
  result = replaceOnce(result, 'showContent(e,t,n={selectId:"",reason:""}){const{setFocus:',
    'showContent(e,t,n={selectId:"",reason:""}){if(' + registry + '?.get(e)?.xeidaRoute(t,"open"))return;const{setFocus:', "route native programmatic open");
  result = replaceOnce(result, '&&(l.ZP.getIsVisible(t,n)||a.Z.toggleContent(t,n))},async toggleSidePanel',
    '&&(' + registry + '?.get(t)?.xeidaRoute(n,"open")||l.ZP.getIsVisible(t,n)||a.Z.toggleContent(t,n))},async toggleSidePanel', "route extension API open without toggling");
  result = replaceOnce(result, 'hideSidePanel(e,t){const n=y.getExtPanelIdFromExtensionId(t);l.ZP.getSelected',
    'hideSidePanel(e,t){const n=y.getExtPanelIdFromExtensionId(t);if(' + registry + '?.get(e)?.xeidaRoute(n,"close"))return;l.ZP.getSelected', "route native extension close");
  result = replaceOnce(result, 'onClick:()=>Ai.Z.closePanel(this.winId),title:(0,k.Z)("Close Panel"),children:Swe',
    'onClick:()=>this.props.xeidaOnClose?this.props.xeidaOnClose():Ai.Z.closePanel(this.winId),title:(0,k.Z)("Close Panel"),children:Swe', "native extra pane close button");
  result = replaceOnce(result,
    '!c&&!p&&this.renderSlidebar()]})}}const bze',
    '!c&&!p&&this.renderSlidebar(),this.xeidaRenderSecond(s)]})}}const bze', "second dock portal");
  result = replaceOnce(result,
    'handleBlur=e=>{if(!e.relatedTarget)return;const{Element:t}=this.context;this.blockNextBlur',
    'handleBlur=e=>{if(!e.relatedTarget||e.relatedTarget.closest?.(".xeida-second-dock"))return;const{Element:t}=this.context;this.blockNextBlur',
    "keep a floating native panel open when using the second dock");
  result = replaceOnce(result, '(0,ms.jsx)("div",{ref:this.refWebpageView,id:"webview-container"',
    hostAt("left") + ',(0,ms.jsx)("div",{ref:this.refWebpageView,id:"webview-container"', "left slot");
  result = replaceOnce(result,
    '(0,ms.jsx)(Vet,{cycleFocus:e[Z.kWebpagesFocusTrap]})}),(p.statusBar',
    '(0,ms.jsx)(Vet,{cycleFocus:e[Z.kWebpagesFocusTrap]})}),' + hostAt("right") + ',(p.statusBar', "right slot");
  result = replaceOnce(result, '"aria-labelledby":"webpanel-title",children:',
    '"aria-labelledby":this.props.xeidaSecondary?"xeida-secondary-title-"+this.props.webPanel.id:"webpanel-title",children:', "extra toolbar label");
  result = replaceOnce(result, 'id:"webpanel-title",children:i',
    'id:this.props.xeidaSecondary?"xeida-secondary-title-"+this.props.webPanel.id:"webpanel-title",children:i', "extra toolbar heading");
  new Script(result, { filename: "bundle.js" });
  return result;
}

function patchExtensionEditor(source, code, css, dockLayout, rules) {
  const apply = (before, after, name) => {
    source = replaceText(source, before, after, name);
    rules.push({ before, after, name });
  };
  const rail = 'className: "xeida-second-switch slim-scrollbar", onKeyDown: this.xeidaNativeRailKeys';
  apply(rail, rail + ',\n    onContextMenuCapture: event => xeidaSecondRailContextMenu(this, event)', "context menu on the second rail");
  const dockStyle = '}, as.createElement("style", null, ';
  apply(dockStyle, dockStyle + JSON.stringify(dockLayout) + ' + ', "keep the second rail inside the window");
  const marker = '/* XEIDA_DUAL_PANELS_PATCH */\nclass gze extends as.PureComponent{';
  apply(marker, '/* XEIDA_DUAL_PANELS_EXTENSION_ORDER_V1 */\n' + code + '\n' + marker, "native extension order bridge");
  const rows = 't[21]=n,t[22]=z}else z=t[22];const C=z;let T;';
  apply(rows, rows.replace('const C=z;', 'const C=z,xeidaEditor=xeidaUseExtensionEditor(C.some(row=>row.type==="Extensions"),n),xeidaRows=xeidaEditor.entries.length?C.flatMap(row=>row.type==="Extensions"?[row,...xeidaEditor.entries.map(entry=>({...entry,xeidaParent:row.id}))]:[row]):C;'), "expand extension rows below their group");
  const hit = 'a=Math.max(0,Math.min(C.length-1,Math.floor(o/30))),l=C[a]?.id;';
  apply(hit, 'a=Math.max(0,Math.min(xeidaRows.length-1,Math.floor(o/30))),l=xeidaRows[a]?.xeidaParent??xeidaRows[a]?.id;', "native panel drag targets with extension rows expanded");
  apply('const me=30*(C.length+1);', 'const me=30*(xeidaRows.length+1);', "size the editor for expanded rows");
  apply('const be=C.map((t,n)=>(0,ms.jsx)(WP,', 'const be=xeidaRows.map((t,n)=>(0,ms.jsx)(WP,', "place expanded rows in the original editor");
  apply('const{posY:s}=i;if(t.xeidaDivider)', 'const{posY:s}=i;if(t.xeidaParent)return xeidaEditor.row(t,s);if(t.xeidaDivider)', "render extension reorder handles");
  apply('xeidaFirstRow:n===C.findIndex(row=>!row.xeidaDivider),', 'xeidaFirstRow:t.id===C.find(row=>!row.xeidaDivider)?.id,xeidaExtensionToggle:t.type==="Extensions"?xeidaEditor.arrow:null,', "wire the native extension row expander");
  apply('const P4=function(e){const t=(0,rs.c)(51)', 'const P4=function(e){const t=(0,rs.c)(52)', "reserve the extension toggle render slot");
  apply('t[48]!==y||t[49]!==S?(_=(0,ms.jsxs)("div",{ref:f,className:M', 't[48]!==y||t[49]!==S||t[51]!==e.xeidaExtensionToggle?(_=(0,ms.jsxs)("div",{ref:f,className:M', "update the extension toggle state");
  apply('children:[O,v,y,S,C,T,x]}),t[36]=s', 'children:[O,v,y,S,C,T,e.xeidaExtensionToggle,x]}),t[51]=e.xeidaExtensionToggle,t[36]=s', "show the expand arrow next to the checkbox");
  apply('ref:r,style:ge,children:[be,fe]', 'ref:r,style:ge,children:[be,fe,xeidaEditor.status,(0,ms.jsx)("style",{children:' + JSON.stringify(css) + '})]', "style the reorder controls");
  new Script(source, { filename: "bundle.js" });
  return source;
}

function patchPanelWidths(source, rules = []) {
  const apply = (before, after, name) => {
    source = replaceText(source, before, after, name);
    rules.push({ before, after, name });
  };
  apply(
    'this.setState({ xeidaWidth: Math.max(175, Math.min(Math.round(width), Math.round(this.context.innerWidth * 0.6))) });',
    `const document = this.context.document;
  const bodyWidth = document.getElementById("xeida-secondary-panel-content").getBoundingClientRect().width;
  const pageWidth = document.getElementById("webview-container")?.getBoundingClientRect().width ?? 0;
  this.setState({ xeidaWidth: Math.max(175, Math.min(Math.round(width), Math.floor(bodyWidth + pageWidth))) });`,
    "let the second panel resize into the available page space"
  );
  apply(
    'limitPanelWidth=e=>(0,ix.Z)(e,zs.Ej,.618*this.context.innerWidth);',
    `/* XEIDA_DUAL_PANELS_WIDTH_V1 */
limitPanelWidth = width => {
  const { document, innerWidth } = this.context;
  if (!this.state.xeidaBoth) return (0, ix.Z)(width, zs.Ej, .618 * innerWidth);
  const panel = document.getElementById("panels-container");
  const page = document.getElementById("webview-container");
  const dockedWidth = panel?.classList.contains("overlay") ? 0 : panel?.getBoundingClientRect().width ?? 0;
  const available = page ? dockedWidth + page.getBoundingClientRect().width : innerWidth;
  return (0, ix.Z)(width, zs.Ej, Math.max(zs.Ej, Math.floor(available)));
};`,
    "let the original panel resize into the available page space in Both mode"
  );
  apply(
    'style:{width:`min(${Math.round(y)}px, 65vw)`,"--duration":g+"ms","--controlsWidth":l+"px",',
    'style:{width:this.state.xeidaBoth?Math.round(y)+"px":`min(${Math.round(y)}px, 65vw)`,maxWidth:this.state.xeidaBoth?"calc(100% - 37px)":void 0,"--duration":g+"ms","--controlsWidth":l+"px",',
    "remove the original panel's percentage caps in Both mode"
  );
  apply(
    'flex: 0 0 min(var(--xeida-panel-width), 60vw);\n  inline-size: min(var(--xeida-panel-width), 60vw);',
    'flex: 0 0 auto;\n  inline-size: var(--xeida-panel-width);',
    "use the selected width as the second dock's preferred size"
  );
  apply(
    'flex: 0 1 min(var(--xeida-panel-width), 60vw);\\n  inline-size: auto;',
    'flex: 0 1 auto;\\n  inline-size: var(--xeida-panel-width);',
    "let the second panel shrink when the window needs room"
  );
  new Script(source, { filename: "bundle.js" });
  return source;
}

function patchPanelAutoHide(source, rules) {
  const apply = (before, after, name) => {
    source = replaceText(source, before, after, name);
    rules.push({ before, after, name });
  };

  const mainWindow = 'class ztt extends as.PureComponent{';
  apply(mainWindow, mainWindow + `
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
    if (node) ${registry}?.get(this.context.vivaldiWindowId)?.forceUpdate();
  };

  xeidaAutoHideHost(side) {
    return as.createElement("div", {
      id: "xeida-auto-hide-host-" + side,
      className: "xeida-second-host xeida-auto-hide-host",
      ref: this.xeidaAutoHideHostReady
    });
  }
`, "track Both mode in the native window's auto-hide layout");
  apply('isMailPage:l,triggeredSide:void 0},this._updateKeyUIMode()',
    'isMailPage:l,triggeredSide:void 0,xeidaBoth:false},this._updateKeyUIMode()', "initialize the auto-hide layout");
  apply('async componentDidMount(){const{selectWindow:e,vivaldiWindowId:t,screen:n}=this.context;',
    'async componentDidMount(){this.xeidaStopWatchingAutoHidePanels=this.xeidaWatchAutoHidePanels();const{selectWindow:e,vivaldiWindowId:t,screen:n}=this.context;', "listen for Both mode changes");
  apply('componentWillUnmount(){this.vpnObserver.stop(),this.homeButtonPolicyObserver.stop()',
    'componentWillUnmount(){this.xeidaStopWatchingAutoHidePanels?.();this.vpnObserver.stop(),this.homeButtonPolicyObserver.stop()', "stop listening when the window closes");

  const flags = 'f=e.panel&&"left"===r,M=e.panel&&"right"===r,';
  apply(flags, flags + 'xeidaLeft=M&&this.state.xeidaBoth,xeidaRight=f&&this.state.xeidaBoth,', "use Vivaldi's Panel and fullscreen auto-hide decisions");
  apply('isEnabled:m||M,hasTabBar:m,', 'isEnabled:m||M||xeidaRight,xeidaSecondPanel:xeidaRight,hasTabBar:m,', "enable the native right edge wrapper for the second rail");
  apply('isEnabled:b||f,hasTabBar:b,', 'isEnabled:b||f||xeidaLeft,xeidaSecondPanel:xeidaLeft,hasTabBar:b,', "enable the native left edge wrapper for the second rail");
  apply('M&&(0,ms.jsx)(bze,{position:r,', 'xeidaRight&&this.xeidaAutoHideHost("right"),M&&(0,ms.jsx)(bze,{position:r,xeidaAutoHide:true,', "mount the second rail on the native right edge");
  apply('f&&(0,ms.jsx)(bze,{position:r,', 'xeidaLeft&&this.xeidaAutoHideHost("left"),f&&(0,ms.jsx)(bze,{position:r,xeidaAutoHide:true,', "mount the second rail on the native left edge");

  const host = 'const host = this.context.document.getElementById("xeida-second-host-" + side);';
  apply(host, `const autoHide = this.props.xeidaAutoHide;
  const host = this.context.document.getElementById((autoHide ? "xeida-auto-hide-host-" : "xeida-second-host-") + side);`, "select the docked or auto-hidden host");
  const portal = 'return QG.createPortal(dock, host);';
  apply(portal, 'return QG.createPortal(autoHide ? as.createElement(nx.Provider, { value: { position: side } }, dock) : dock, host);', "give toolbars and popups the correct edge context");

  const hooks = 'as.useEffect(V,H),t[69]!==n||t[70]!==l||t[71]!==e.position||t[72]!==r?';
  apply(hooks, `as.useEffect(V,H),as.useLayoutEffect(() => {
    const node = a.current?.nodeRef.current;
    if (!node || !e.xeidaSecondPanel) return;
    // A portal's React focus events follow its source tree, so forward them to its physical wrapper.
    node.xeidaPanelFocus = { focus: y, blur: z };
    return () => { delete node.xeidaPanelFocus; };
  }, [e.xeidaSecondPanel, y, z]),t[69]!==n||t[70]!==l||t[71]!==e.position||t[72]!==r?`, "expose the native wrapper focus handlers to the portal");
  const dock = 'const dock = as.createElement("aside", {';
  apply(dock, `const forwardFocus = (type, event) => {
    event.stopPropagation();
    host.closest(".auto-hide-wrapper")?.xeidaPanelFocus?.[type](event);
  };
  ${dock}
    onFocus: autoHide ? event => forwardFocus("focus", event) : undefined,
    onBlur: autoHide ? event => forwardFocus("blur", event) : undefined,`, "keep keyboard focus on the correct edge");
  const popup = '#browser > .button-popup, #browser > .extension-popup, #panels-container > .CustomizePanelPopup';
  apply(popup, popup + ', .auto-hide-wrapper.show .xeida-second-dock > .CustomizePanelPopup', "keep the wrapper visible while customizing the second rail");

  const dockStyle = '}, as.createElement("style", null, ';
  const autoHideStyle = `
.auto-hide-wrapper:has(> .xeida-auto-hide-host) { max-inline-size: calc(100vw - 12px); }
#browser.fullscreen.inner .xeida-second-host { display: none; }
@media (prefers-reduced-motion: reduce) {
  .auto-hide-wrapper:has(> .xeida-auto-hide-host) { transition-property: none; }
}
`;
  apply(dockStyle, dockStyle + JSON.stringify(autoHideStyle) + ' + ', "fit the floating rail to the window and honor reduced motion");
  new Script(source, { filename: "bundle.js" });
  return source;
}

function formatInstallerRules(changes) {
  const quoted = value => "'" + value.replaceAll("'", "''") + "'";
  const block = value => {
    if (/^\s*'@/m.test(value)) throw new Error("Cannot write an installer here-string");
    return "@'\n" + value + "\n'@";
  };
  return changes.map(rule => [
    "    @{",
    "        name = " + quoted(rule.name),
    "        optional = " + (rule.optional ? "$true" : "$false"),
    ...(rule.start ? ["        start = " + quoted(rule.start), "        end = " + quoted(rule.end)] : []),
    "        before = " + block(rule.before),
    "        after = " + block(rule.after),
    "    }"
  ].join("\n")).join("\n\n");
}

async function main() {
  const args = process.argv.slice(2);
  const widthOnly = args[0] === "--upgrade-width";
  const [input, output, installerPath, extra] = widthOnly ? args.slice(1) : args;
  if (!input || !output || extra || (widthOnly && installerPath)) {
    throw new Error("Usage: node patch.mjs [--upgrade-width] <input bundle.js> <new output.js> [installer.ps1]");
  }
  if (resolve(input).toLowerCase() === resolve(output).toLowerCase()
      || (basename(output) === "bundle.js" && /[\\/]AppData[\\/]/i.test(dirname(resolve(output))))) {
    throw new Error("Write a separate test bundle. Do not patch the installed browser in place.");
  }
  if (widthOnly) {
    const source = await readFile(input, "utf8");
    const patched = patchPanelWidths(source);
    await writeFile(output, patched, { flag: "wx" });
    process.stdout.write("Width-updated Vivaldi bundle SHA-256: " + digest(patched) + "\n");
    return;
  }
  const [source, dock, css, extensionCode, extensionCss, dockLayout] = await Promise.all([
    readFile(input, "utf8"),
    readFile(new URL("./dock.js", import.meta.url), "utf8"),
    readFile(new URL("./dock.css", import.meta.url), "utf8"),
    readFile(new URL("./extension-order.js", import.meta.url), "utf8"),
    readFile(new URL("./extension-order.css", import.meta.url), "utf8"),
    readFile(new URL("./dock-layout.css", import.meta.url), "utf8")
  ]);
  const changes = [];
  const extensionRules = [];
  const widthRules = [];
  const autoHideRules = [];
  const withEditor = patchExtensionEditor(patchBundle(source, dock, css, changes), extensionCode, extensionCss, dockLayout, extensionRules);
  const withWidths = patchPanelWidths(withEditor, widthRules);
  const patched = patchPanelAutoHide(withWidths, autoHideRules);
  await writeFile(output, patched, { flag: "wx" });
  if (installerPath) {
    const template = await readFile(new URL("./install-template.ps1", import.meta.url), "utf8");
    const withHash = replaceText(template, "__TESTED_ORIGINAL_HASH__", expectedHash, "tested release hash");
    const withPanels = replaceText(withHash, "__PATCH_RULES__", formatInstallerRules(changes), "readable patch rules");
    const withExtensions = replaceText(withPanels, "__EXTENSION_RULES__", formatInstallerRules(extensionRules), "readable extension rules");
    const withWidthRules = replaceText(withExtensions, "__WIDTH_RULES__", formatInstallerRules(widthRules), "readable width rules");
    const installer = replaceText(withWidthRules, "__AUTO_HIDE_RULES__", formatInstallerRules(autoHideRules), "readable auto-hide rules");
    await writeFile(installerPath, "\uFEFF" + installer, { flag: "wx" });
  }
  process.stdout.write("Patched Vivaldi bundle SHA-256: " + digest(patched) + "\n");
}

await main().catch(error => {
  process.stderr.write(error.message + "\n");
  process.exitCode = 1;
});
