/* 心语 · 角色卡编辑器 UI（零依赖；所有功能需登录后使用）。 */
(function () {
  "use strict";

  var Core = window.EditorCore;
  var $ = function (sel, root) { return (root || document).querySelector(sel); };
  var $$ = function (sel, root) { return Array.from((root || document).querySelectorAll(sel)); };

  var I18N = {
    zh: {
      appTitle: "心语 · 角色卡编辑器",
      appSubtitle: "登录后即可在浏览器中编辑角色卡",
      login: "登录",
      register: "注册",
      resetPassword: "找回密码",
      usernameOrEmail: "用户名或邮箱",
      username: "用户名",
      password: "密码",
      newPassword: "新密码",
      email: "邮箱",
      emailCode: "邮箱验证码",
      sendCode: "发送验证码",
      registerSubmit: "注册并登录",
      resetSubmit: "重置密码",
      backHome: "返回心语官网",
      privacyNote: "隐私说明：API Key、对话内容、角色记忆等数据只保存在本机 App，不会自动上传；只有你主动上传的角色卡会保存到云端（仅本人可访问，可随时删除）。本地草稿仅保存在当前浏览器，退出登录时会清除。",
      logout: "退出登录",
      localDrafts: "本地草稿",
      cloudCards: "云端角色卡",
      newCard: "新建空白卡",
      importCard: "导入 JSON/PNG",
      dropHint: "也可以把角色卡文件拖到页面任意位置",
      refreshCloud: "刷新云端列表",
      emptyTitle: "选择或导入一张角色卡开始编辑",
      emptySubtitle: "支持 SillyTavern V1/V2/V3 JSON 与 PNG 角色卡；未知字段与第三方扩展会原样保留。",
      saveDraft: "保存草稿",
      uploadCloud: "上传到云端",
      saveCloud: "保存到云端",
      deleteCloud: "删除云端角色卡",
      export: "导出 ▾",
      exportV2: "导出 V2 JSON",
      exportV3: "导出 V3 JSON",
      exportPng: "导出 PNG 角色卡",
      tabBasic: "基础",
      tabProfile: "档案",
      tabAdvanced: "高级",
      tabLore: "世界书",
      tabPreview: "预览",
      networkError: "网络请求失败，请检查网络后重试",
      requestFailed: "请求失败",
      loginExpired: "登录已失效，请重新登录",
      codeSent: "验证码已发送，请查收邮件",
      sendCodeFailed: "发送验证码失败",
      passwordReset: "密码已重置，请使用新密码登录",
      noLocalDrafts: "暂无本地草稿",
      noCloudCards: "暂无云端角色卡",
      loading: "加载中…",
      cloudLoadFailed: "加载云端角色卡失败",
      localDraftsTitle: "本地草稿（仅当前浏览器）",
      cloudCardsTitle: "我的云端角色卡",
      untitled: "未命名角色",
      localDraftMeta: "本地草稿 · 自动保存于当前浏览器",
      cloudMeta: "云端角色卡",
      unsavedChanges: "未保存修改",
      imported: "角色卡已导入",
      importFailed: "导入失败：",
      savedDraft: "草稿已保存",
      saveFailed: "保存失败",
      uploaded: "已上传到云端",
      savedCloud: "已保存到云端",
      deleteDraftConfirm: "删除这份本地草稿？删除后无法恢复。",
      deleteCloudConfirm: "删除这张云端角色卡？云端记录与立绘都会被删除，无法恢复。",
      deletedCloud: "已删除云端角色卡",
      consentTitle: "上传到云端",
      consentBody: "上传后，这张角色卡（人设文本、档案、世界书与立绘）会保存到心语服务器，仅你的账号可以访问，可随时删除。对话、记忆与 API Key 不会上传。",
      consentCheck: "我已知晓并同意将这张角色卡保存到云端",
      upload: "上传",
      cancel: "取消",
      confirm: "确定",
      delete: "删除",
      conflictTitle: "云端版本冲突",
      conflictBody: "这张角色卡在云端已被更新（可能是另一台设备或浏览器修改）。请选择重新加载云端版本，或强制用当前编辑内容覆盖云端。",
      reloadCloud: "重新加载云端版本",
      overwriteCloud: "覆盖云端版本",
      exported: "已导出角色卡文件",
      pngNeedsAvatar: "PNG 角色卡需要先设置立绘",
      invalidImage: "无法解析这个图片文件",
      nameRequired: "请先填写角色名字",
      chooseAvatar: "选择立绘",
      removeAvatar: "移除立绘",
      avatar: "立绘",
      basicInfo: "基础信息",
      name: "角色名字",
      description: "角色描述（外貌、背景等）",
      personality: "性格",
      scenario: "场景背景",
      firstMessage: "开场白（角色先说的话）",
      exampleDialogue: "对话示例",
      tags: "标签",
      tagsPlaceholder: "用逗号分隔，例如：校园, 傲娇, 奇幻",
      alternateGreetings: "备用开场白",
      noAlternateGreetings: "还没有备用开场白",
      addAlternateGreeting: "添加备用开场白",
      profileBasic: "基础身份",
      profileAppearance: "外貌设定",
      profileBackground: "背景故事",
      profileRelationships: "关系设定",
      profileLanguage: "语言风格",
      profileInteraction: "互动方式",
      profileCreator: "创作者信息",
      pNickname: "昵称",
      pAge: "年龄",
      pGender: "性别",
      pRace: "种族",
      pIdentity: "身份",
      pSummary: "概述",
      pHair: "发型",
      pEyes: "瞳色",
      pOutfit: "服饰",
      pHeight: "身高",
      pBody: "体型",
      pFeatures: "外貌特征",
      pOrigin: "出身",
      pExperiences: "成长经历",
      pKeyEvents: "重要事件",
      pSecrets: "秘密",
      pGoals: "目标",
      pUserRelation: "与用户的关系",
      pInitialCloseness: "初始亲密度",
      pDirection: "关系走向",
      pOthers: "其他关系",
      pTone: "语气",
      pHabits: "说话习惯",
      pVerbalTics: "口癖",
      pCommonPhrases: "常用表达",
      pTaboos: "表达禁忌",
      pReplyLength: "回复长度的风格描述",
      pInitiative: "主动性",
      pEmotionExpression: "情绪表达",
      pBehaviorTendency: "行为倾向",
      pAuthor: "作者",
      pVersion: "角色版本",
      pNotes: "创作者备注",
      pCopyright: "版权声明",
      advancedPrompts: "高级提示词",
      systemPrompt: "角色卡系统提示",
      postHistoryInstructions: "历史后置指令",
      replySettings: "回复设置（心语专属）",
      replyHint: "留空表示跟随 App 默认（默认 4 条 / 80 字）；仅影响之后的回复。",
      replySegments: "每轮回复条数（1–8）",
      replyChars: "每条回复长度（20–500）",
      replyFollowDefault: "跟随默认",
      replySegmentsDefault: "条数跟随默认",
      replyCharsDefault: "长度跟随默认",
      importWarnings: "导入提示",
      discardCloudConfirm: "当前云端角色卡有未保存的修改，确定放弃这些修改？",
      preservedData: "第三方 / 未识别数据（只读，导出时原样合并）",
      preservedEmpty: "（无）",
      sourceFormat: "来源格式",
      lore: "世界书",
      loreHint: "关键词命中时才注入提示词；未编辑的原始字段会在导出时保留。",
      loreEmpty: "还没有世界书条目",
      addLoreEntry: "添加世界书条目",
      loreEntry: "条目 {n}",
      deleteEntry: "删除",
      loreKeys: "关键词（逗号分隔）",
      loreContent: "条目内容",
      lorePosition: "插入位置",
      loreBefore: "角色设定之前（before）",
      loreAfter: "角色设定之后（after）",
      loreDepth: "深度",
      lorePriority: "优先级 / 插入顺序",
      loreEnabled: "启用",
      preview: "角色卡预览",
      previewMeta: "心语角色卡预览",
      previewLoreCount: "世界书 {n} 条",
      previewReply: "回复设置：{segments} 条 / {chars} 字",
      previewReplyDefault: "回复设置：跟随默认",
    },
    en: {
      appTitle: "Xinyu · Character Card Editor",
      appSubtitle: "Sign in to edit character cards in your browser",
      login: "Sign In",
      register: "Sign Up",
      resetPassword: "Reset Password",
      usernameOrEmail: "Username or email",
      username: "Username",
      password: "Password",
      newPassword: "New password",
      email: "Email",
      emailCode: "Email code",
      sendCode: "Send Code",
      registerSubmit: "Sign Up & Sign In",
      resetSubmit: "Reset Password",
      backHome: "Back to Xinyu Website",
      privacyNote: "Privacy: API keys, chats, and character memories stay in the app on your device and are never uploaded automatically. Only character cards you explicitly upload are stored in the cloud (visible only to you, deletable at any time). Local drafts stay in this browser and are cleared when you sign out.",
      logout: "Sign Out",
      localDrafts: "Local Drafts",
      cloudCards: "Cloud Cards",
      newCard: "New Blank Card",
      importCard: "Import JSON/PNG",
      dropHint: "You can also drag a character card file anywhere on this page",
      refreshCloud: "Refresh Cloud List",
      emptyTitle: "Select or import a character card to start editing",
      emptySubtitle: "Supports SillyTavern V1/V2/V3 JSON and PNG cards; unknown fields and third-party extensions are preserved.",
      saveDraft: "Save Draft",
      uploadCloud: "Upload to Cloud",
      saveCloud: "Save to Cloud",
      deleteCloud: "Delete Cloud Card",
      export: "Export ▾",
      exportV2: "Export V2 JSON",
      exportV3: "Export V3 JSON",
      exportPng: "Export PNG Card",
      tabBasic: "Basic",
      tabProfile: "Profile",
      tabAdvanced: "Advanced",
      tabLore: "Lorebook",
      tabPreview: "Preview",
      networkError: "Network request failed. Please check your connection.",
      requestFailed: "Request failed",
      loginExpired: "Session expired. Please sign in again.",
      codeSent: "Verification code sent. Please check your email.",
      sendCodeFailed: "Failed to send verification code",
      passwordReset: "Password reset. Please sign in with your new password.",
      noLocalDrafts: "No local drafts",
      noCloudCards: "No cloud cards yet",
      loading: "Loading…",
      cloudLoadFailed: "Failed to load cloud cards",
      localDraftsTitle: "Local Drafts (this browser only)",
      cloudCardsTitle: "My Cloud Cards",
      untitled: "Untitled character",
      localDraftMeta: "Local draft · auto-saved in this browser",
      cloudMeta: "Cloud card",
      unsavedChanges: "unsaved changes",
      imported: "Character card imported",
      importFailed: "Import failed: ",
      savedDraft: "Draft saved",
      saveFailed: "Save failed",
      uploaded: "Uploaded to cloud",
      savedCloud: "Saved to cloud",
      deleteDraftConfirm: "Delete this local draft? This cannot be undone.",
      deleteCloudConfirm: "Delete this cloud card? The cloud record and artwork will be removed permanently.",
      deletedCloud: "Cloud card deleted",
      consentTitle: "Upload to Cloud",
      consentBody: "This character card (persona text, profile, lorebook, and artwork) will be stored on the Xinyu server, visible only to your account and deletable at any time. Chats, memories, and API keys are never uploaded.",
      consentCheck: "I understand and agree to store this character card in the cloud",
      upload: "Upload",
      cancel: "Cancel",
      confirm: "Confirm",
      delete: "Delete",
      conflictTitle: "Cloud Version Conflict",
      conflictBody: "This card was updated in the cloud (possibly by another device or browser). Reload the cloud version, or overwrite it with your current edits.",
      reloadCloud: "Reload Cloud Version",
      overwriteCloud: "Overwrite Cloud Version",
      exported: "Character card exported",
      pngNeedsAvatar: "PNG cards require artwork first",
      invalidImage: "Unable to read this image file",
      nameRequired: "Please enter a character name first",
      chooseAvatar: "Choose Artwork",
      removeAvatar: "Remove Artwork",
      avatar: "Artwork",
      basicInfo: "Basic Info",
      name: "Name",
      description: "Description (appearance, background, etc.)",
      personality: "Personality",
      scenario: "Scenario",
      firstMessage: "First Message",
      exampleDialogue: "Example Dialogue",
      tags: "Tags",
      tagsPlaceholder: "Comma separated, e.g. school, tsundere, fantasy",
      alternateGreetings: "Alternate Greetings",
      noAlternateGreetings: "No alternate greetings yet",
      addAlternateGreeting: "Add Alternate Greeting",
      profileBasic: "Basic Identity",
      profileAppearance: "Appearance",
      profileBackground: "Background",
      profileRelationships: "Relationships",
      profileLanguage: "Language Style",
      profileInteraction: "Interaction",
      profileCreator: "Creator Info",
      pNickname: "Nickname",
      pAge: "Age",
      pGender: "Gender",
      pRace: "Race",
      pIdentity: "Identity",
      pSummary: "Summary",
      pHair: "Hair",
      pEyes: "Eyes",
      pOutfit: "Outfit",
      pHeight: "Height",
      pBody: "Build",
      pFeatures: "Features",
      pOrigin: "Origin",
      pExperiences: "Experiences",
      pKeyEvents: "Key Events",
      pSecrets: "Secrets",
      pGoals: "Goals",
      pUserRelation: "Relation to User",
      pInitialCloseness: "Initial Closeness",
      pDirection: "Relationship Direction",
      pOthers: "Other Relationships",
      pTone: "Tone",
      pHabits: "Speech Habits",
      pVerbalTics: "Verbal Tics",
      pCommonPhrases: "Common Phrases",
      pTaboos: "Taboos",
      pReplyLength: "Reply Length Style Notes",
      pInitiative: "Initiative",
      pEmotionExpression: "Emotion Expression",
      pBehaviorTendency: "Behavior Tendency",
      pAuthor: "Author",
      pVersion: "Character Version",
      pNotes: "Creator Notes",
      pCopyright: "Copyright",
      advancedPrompts: "Advanced Prompts",
      systemPrompt: "Character System Prompt",
      postHistoryInstructions: "Post-History Instructions",
      replySettings: "Reply Settings (Xinyu)",
      replyHint: "Leave empty to follow the app default (4 replies / 80 chars); affects future replies only.",
      replySegments: "Replies per turn (1–8)",
      replyChars: "Reply length (20–500 chars)",
      replyFollowDefault: "Follow default",
      replySegmentsDefault: "Replies: follow default",
      replyCharsDefault: "Length: follow default",
      importWarnings: "Import notices",
      discardCloudConfirm: "This cloud card has unsaved changes. Discard them?",
      preservedData: "Third-party / unknown data (read-only, merged on export)",
      preservedEmpty: "(none)",
      sourceFormat: "Source format",
      lore: "Lorebook",
      loreHint: "Only keyword-matched entries are injected; untouched source fields are preserved on export.",
      loreEmpty: "No lorebook entries yet",
      addLoreEntry: "Add Lore Entry",
      loreEntry: "Entry {n}",
      deleteEntry: "Delete",
      loreKeys: "Keys (comma separated)",
      loreContent: "Content",
      lorePosition: "Position",
      loreBefore: "Before character (before)",
      loreAfter: "After character (after)",
      loreDepth: "Depth",
      lorePriority: "Priority / insertion order",
      loreEnabled: "Enabled",
      preview: "Card Preview",
      previewMeta: "Xinyu Character Card Preview",
      previewLoreCount: "Lorebook: {n} entries",
      previewReply: "Reply settings: {segments} replies / {chars} chars",
      previewReplyDefault: "Reply settings: follow default",
    },
  };

  var lang = "zh";
  try { lang = localStorage.getItem("xinyu-editor-lang") === "en" ? "en" : "zh"; } catch (e) {}

  function t(key, args) {
    var dict = I18N[lang] || I18N.zh;
    var out = Object.prototype.hasOwnProperty.call(dict, key) ? dict[key] : (I18N.zh[key] || key);
    if (args) {
      Object.keys(args).forEach(function (k) {
        out = out.split("{" + k + "}").join(String(args[k]));
      });
    }
    return out;
  }

  var API = window.XINYU_API_BASE || (
    (location.hostname === "ineermostwords.sigborn.xyz" ||
      location.hostname === "www.ineermostwords.sigborn.xyz")
      ? "/api/v1"
      : "https://ineermostwords.sigborn.xyz/api/v1"
  );
  var TOKEN_KEY = "ineermostwords_token";
  var LS_DRAFT_PREFIX = "xinyu-editor-drafts:";

  var token = "";
  try { token = localStorage.getItem(TOKEN_KEY) || ""; } catch (e) { token = ""; }
  var user = null;
  var localDrafts = [];
  var cloudCards = [];
  var cloudLoading = false;
  var currentSidebar = "local";
  var active = null;
  var activeTab = "basic";
  var autosaveTimer = null;
  var toastTimer = null;
  var lastCloudError = "";

  var authGate = $("#authGate");
  var appEl = $("#app");
  var authMessage = $("#authMessage");
  var modal = $("#modal");
  var modalTitle = $("#modalTitle");
  var modalBody = $("#modalBody");
  var modalActions = $("#modalActions");
  var toastEl = $("#toast");
  var editorEl = $("#editor");
  var editorBody = $("#editorBody");
  var editorName = $("#editorName");
  var editorMeta = $("#editorMeta");
  var editorAvatar = $("#editorAvatar");
  var warningsEl = $("#warnings");
  var cardList = $("#cardList");
  var listTitle = $("#listTitle");
  var emptyState = $("#emptyState");
  var avatarInput = document.createElement("input");
  avatarInput.type = "file";
  avatarInput.accept = "image/*";
  avatarInput.hidden = true;
  document.body.appendChild(avatarInput);

  function esc(v) {
    return String(v === null || v === undefined ? "" : v).replace(/[&<>"']/g, function (c) {
      return { "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c];
    });
  }

  function uid() {
    if (window.crypto && window.crypto.randomUUID) return window.crypto.randomUUID();
    return "d" + Date.now().toString(36) + Math.random().toString(36).slice(2, 10);
  }

  function nowLabel(ts) {
    try { return new Date(ts).toLocaleString(); } catch (e) { return ""; }
  }

  function showToast(message, isError) {
    if (!toastEl) return;
    toastEl.textContent = message;
    toastEl.classList.toggle("is-error", !!isError);
    toastEl.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { toastEl.hidden = true; }, 3200);
  }

  function saveToken(value) {
    token = value || "";
    try {
      if (token) localStorage.setItem(TOKEN_KEY, token);
      else localStorage.removeItem(TOKEN_KEY);
    } catch (e) {}
  }

  // ---------- 网络请求 ----------

  async function api(path, opts) {
    opts = opts || {};
    var method = opts.method || "GET";
    var auth = opts.auth !== false;
    var headers = { Accept: "application/json" };
    if (auth && token) headers.Authorization = "Bearer " + token;
    if (opts.body !== undefined) headers["Content-Type"] = "application/json";
    var res;
    try {
      res = await fetch(API + path, {
        method: method,
        headers: headers,
        body: opts.body !== undefined ? JSON.stringify(opts.body) : undefined,
      });
    } catch (e) {
      throw new Error(t("networkError"));
    }
    var data = null;
    try {
      var text = await res.text();
      data = text ? JSON.parse(text) : null;
    } catch (e) { data = null; }
    if (!res.ok) {
      var msg = (data && (data.message || (data.error && data.error.message))) || (t("requestFailed") + " " + res.status);
      var err = new Error(msg);
      err.status = res.status;
      if (res.status === 401 && auth) onUnauthorized();
      throw err;
    }
    if (data && typeof data === "object" && Object.prototype.hasOwnProperty.call(data, "code")) {
      if (data.code !== 200) {
        var e2 = new Error(data.message || t("requestFailed"));
        e2.status = res.status;
        throw e2;
      }
      return data.data;
    }
    return data;
  }

  // ---------- 本地草稿存储（IndexedDB 优先，失败回退 localStorage） ----------

  var IDB_NAME = "xinyu-editor";
  var IDB_STORE = "drafts";

  function openIdb() {
    return new Promise(function (resolve, reject) {
      if (!("indexedDB" in window)) { reject(new Error("no indexedDB")); return; }
      var req = indexedDB.open(IDB_NAME, 1);
      req.onupgradeneeded = function () {
        if (!req.result.objectStoreNames.contains(IDB_STORE)) req.result.createObjectStore(IDB_STORE);
      };
      req.onsuccess = function () { resolve(req.result); };
      req.onerror = function () { reject(req.error || new Error("idb error")); };
    });
  }

  function idbRequest(mode, fn) {
    return openIdb().then(function (db) {
      return new Promise(function (resolve, reject) {
        var tx = db.transaction(IDB_STORE, mode);
        var store = tx.objectStore(IDB_STORE);
        var request = fn(store);
        request.onsuccess = function () { resolve(request.result); };
        request.onerror = function () { reject(request.error); };
        tx.oncomplete = function () { db.close(); };
        tx.onerror = function () { reject(tx.error); };
      });
    });
  }

  function draftStoreKey(userId) { return "drafts:" + userId; }

  function lsDraftKey(userId) { return LS_DRAFT_PREFIX + userId; }

  async function storeReadDrafts(userId) {
    try {
      var val = await idbRequest("readonly", function (store) { return store.get(draftStoreKey(userId)); });
      if (Array.isArray(val)) return val;
    } catch (e) {}
    try {
      var raw = localStorage.getItem(lsDraftKey(userId));
      var parsed = raw ? JSON.parse(raw) : [];
      return Array.isArray(parsed) ? parsed : [];
    } catch (e) { return []; }
  }

  async function storeWriteDrafts(userId, list) {
    var ok = false;
    try {
      await idbRequest("readwrite", function (store) { return store.put(list, draftStoreKey(userId)); });
      ok = true;
    } catch (e) {}
    try {
      localStorage.setItem(lsDraftKey(userId), JSON.stringify(list));
      ok = true;
    } catch (e) {}
    return ok;
  }

  async function storeClearDrafts(userId) {
    try { await idbRequest("readwrite", function (store) { return store.delete(draftStoreKey(userId)); }); } catch (e) {}
    try { localStorage.removeItem(lsDraftKey(userId)); } catch (e) {}
  }

  async function storeClearAllDrafts() {
    try { await idbRequest("readwrite", function (store) { return store.clear(); }); } catch (e) {}
    try {
      for (var i = localStorage.length - 1; i >= 0; i--) {
        var key = localStorage.key(i);
        if (key && key.indexOf(LS_DRAFT_PREFIX) === 0) localStorage.removeItem(key);
      }
    } catch (e) {}
  }

  // ---------- 登录门禁 ----------

  function showAuthMessage(message, isError) {
    if (!authMessage) return;
    if (!message) { authMessage.hidden = true; authMessage.textContent = ""; return; }
    authMessage.textContent = message;
    authMessage.classList.toggle("is-error", !!isError);
    authMessage.hidden = false;
  }

  function setAuthMode(mode) {
    $$("[data-auth-tab]").forEach(function (btn) {
      btn.classList.toggle("is-active", btn.dataset.authTab === mode);
    });
    $("#loginForm").hidden = mode !== "login";
    $("#registerForm").hidden = mode !== "register";
    $("#resetForm").hidden = mode !== "reset";
    showAuthMessage("");
  }

  function showGate() {
    authGate.hidden = false;
    appEl.hidden = true;
  }

  function clearActiveState() {
    active = null;
    activeTab = "basic";
    localDrafts = [];
    cloudCards = [];
    cloudLoading = false;
    renderEditor();
    renderSidebar();
  }

  function onUnauthorized() {
    var uid = user && user.id;
    saveToken("");
    user = null;
    clearActiveState();
    showGate();
    showAuthMessage(t("loginExpired"), true);
    if (uid !== undefined && uid !== null) storeClearDrafts(uid);
    else storeClearAllDrafts();
  }

  async function logout() {
    var uid = user && user.id;
    saveToken("");
    if (uid !== undefined && uid !== null) await storeClearDrafts(uid);
    user = null;
    clearActiveState();
    showGate();
    showAuthMessage("");
  }

  async function handleAuthSuccess(data) {
    saveToken(data.token);
    user = data.user;
    await enterApp();
  }

  function bindAuth() {
    $$("[data-auth-tab]").forEach(function (btn) {
      btn.addEventListener("click", function () { setAuthMode(btn.dataset.authTab); });
    });

    $$("[data-send-code]").forEach(function (btn) {
      btn.addEventListener("click", async function () {
        var form = btn.closest("form");
        var email = (form.querySelector('input[name="email"]').value || "").trim();
        if (!email) { showAuthMessage(t("email"), true); return; }
        var kind = btn.dataset.sendCode;
        btn.disabled = true;
        try {
          await api(kind === "reset" ? "/auth/reset-code" : "/auth/send-code", {
            method: "POST", body: { email: email }, auth: false,
          });
          showAuthMessage(t("codeSent"), false);
          var left = 60;
          var original = t("sendCode");
          btn.textContent = left + "s";
          var timer = setInterval(function () {
            left -= 1;
            if (left <= 0) {
              clearInterval(timer);
              btn.disabled = false;
              btn.textContent = t("sendCode");
            } else {
              btn.textContent = left + "s";
            }
          }, 1000);
        } catch (e) {
          btn.disabled = false;
          btn.textContent = t("sendCode");
          showAuthMessage(e.message || t("sendCodeFailed"), true);
        }
      });
    });

    $("#loginForm").addEventListener("submit", async function (ev) {
      ev.preventDefault();
      var form = ev.currentTarget;
      var username = form.username.value.trim();
      var password = form.password.value;
      showAuthMessage("");
      try {
        var data = await api("/auth/login", { method: "POST", body: { username: username, password: password }, auth: false });
        await handleAuthSuccess(data);
      } catch (e) { showAuthMessage(e.message, true); }
    });

    $("#registerForm").addEventListener("submit", async function (ev) {
      ev.preventDefault();
      var form = ev.currentTarget;
      showAuthMessage("");
      try {
        var data = await api("/auth/register", {
          method: "POST",
          body: {
            username: form.username.value.trim(),
            email: form.email.value.trim(),
            code: form.code.value.trim(),
            password: form.password.value,
          },
          auth: false,
        });
        await handleAuthSuccess(data);
      } catch (e) { showAuthMessage(e.message, true); }
    });

    $("#resetForm").addEventListener("submit", async function (ev) {
      ev.preventDefault();
      var form = ev.currentTarget;
      showAuthMessage("");
      try {
        await api("/auth/reset-password", {
          method: "POST",
          body: {
            email: form.email.value.trim(),
            code: form.code.value.trim(),
            newPassword: form.newPassword.value,
          },
          auth: false,
        });
        form.reset();
        setAuthMode("login");
        showAuthMessage(t("passwordReset"), false);
      } catch (e) { showAuthMessage(e.message, true); }
    });
  }

  async function enterApp() {
    authGate.hidden = true;
    appEl.hidden = false;
    $("#userLabel").textContent = (user && (user.nickname || user.username)) || "";
    localDrafts = await storeReadDrafts(user.id);
    localDrafts.forEach(function (d) {
      if (!d.model) d.model = Core.blankModel(d.name || t("untitled"));
      if (!Array.isArray(d.warnings)) d.warnings = [];
      if (typeof d.avatarDataUrl !== "string") d.avatarDataUrl = "";
    });
    currentSidebar = "local";
    active = null;
    activeTab = "basic";
    setSidebarMode("local");
    renderSidebar();
    renderEditor();
    applyI18n();
  }

  // ---------- 弹窗 ----------

  function showModal(opts) {
    return new Promise(function (resolve) {
      modalTitle.textContent = opts.title || "";
      modalBody.innerHTML = opts.bodyHtml || "";
      modalActions.innerHTML = "";
      function close(value) {
        modal.hidden = true;
        resolve(value);
      }
      (opts.buttons || []).forEach(function (def) {
        var btn = document.createElement("button");
        btn.type = "button";
        btn.className = "btn " + (def.className || "btn-ghost");
        btn.textContent = def.label;
        btn.addEventListener("click", function () {
          if (def.validate && !def.validate()) return;
          close(def.value === undefined ? null : def.value);
        });
        modalActions.appendChild(btn);
      });
      modal.hidden = false;
    });
  }

  function confirmDialog(title, message, confirmLabel, danger) {
    return showModal({
      title: title,
      bodyHtml: "<p>" + esc(message) + "</p>",
      buttons: [
        { label: t("cancel"), className: "btn-ghost", value: false },
        { label: confirmLabel || t("confirm"), className: danger ? "btn-danger" : "btn-primary", value: true },
      ],
    });
  }

  function consentDialog() {
    return showModal({
      title: t("consentTitle"),
      bodyHtml: "<p>" + esc(t("consentBody")) + "</p>" +
        '<label class="check"><input type="checkbox" id="consentCheck"><span>' + esc(t("consentCheck")) + "</span></label>",
      buttons: [
        { label: t("cancel"), className: "btn-ghost", value: false },
        {
          label: t("upload"), className: "btn-primary", value: true,
          validate: function () {
            var cb = document.getElementById("consentCheck");
            if (cb && !cb.checked) { showToast(t("consentCheck"), true); return false; }
            return true;
          },
        },
      ],
    });
  }

  function conflictDialog() {
    return showModal({
      title: t("conflictTitle"),
      bodyHtml: "<p>" + esc(t("conflictBody")) + "</p>",
      buttons: [
        { label: t("cancel"), className: "btn-ghost", value: null },
        { label: t("reloadCloud"), className: "btn-ghost", value: "reload" },
        { label: t("overwriteCloud"), className: "btn-primary", value: "overwrite" },
      ],
    });
  }

  async function ensureConsent() {
    var key = "xinyu-editor-consent:" + (user && user.id);
    try { if (localStorage.getItem(key) === "1") return true; } catch (e) {}
    var ok = await consentDialog();
    if (ok) { try { localStorage.setItem(key, "1"); } catch (e) {} }
    return !!ok;
  }

  // ---------- 列表 / 侧栏 ----------

  function setSidebarMode(mode) {
    currentSidebar = mode;
    $("#tabLocal").classList.toggle("is-active", mode === "local");
    $("#tabCloud").classList.toggle("is-active", mode === "cloud");
    $("#refreshCloudBtn").hidden = mode !== "cloud";
    renderSidebar();
  }

  function avatarMini(dataUrl, name) {
    if (dataUrl) return '<span class="mini-avatar"><img src="' + esc(dataUrl) + '" alt=""></span>';
    var ch = (name || "?").trim().slice(0, 1) || "?";
    return '<span class="mini-avatar">' + esc(ch) + "</span>";
  }

  function renderSidebar() {
    if (!listTitle || !cardList) return;
    if (currentSidebar === "local") {
      listTitle.textContent = t("localDraftsTitle");
      if (!localDrafts.length) {
        cardList.innerHTML = '<p class="drop-hint">' + esc(t("noLocalDrafts")) + "</p>";
        return;
      }
      cardList.innerHTML = localDrafts.map(function (d) {
        var isActive = active && active.sourceType === "local" && active.id === d.id;
        var name = (d.model && d.model.name) || t("untitled");
        return '<div class="card-item' + (isActive ? " is-active" : "") + '" data-open-local="' + esc(d.id) + '">' +
          avatarMini(d.avatarDataUrl, name) +
          '<div class="card-item-main"><div class="card-item-name">' + esc(name) + "</div>" +
          '<div class="card-item-sub">' + esc(nowLabel(d.updatedAt || Date.now())) + "</div></div>" +
          '<button type="button" class="card-item-del" title="' + esc(t("delete")) + '" data-del-local="' + esc(d.id) + '">✕</button>' +
          "</div>";
      }).join("");
      return;
    }
    listTitle.textContent = t("cloudCardsTitle");
    if (cloudLoading) {
      cardList.innerHTML = '<p class="drop-hint">' + esc(t("loading")) + "</p>";
      return;
    }
    if (!cloudCards.length) {
      cardList.innerHTML = '<p class="drop-hint">' + esc(lastCloudError || t("noCloudCards")) + "</p>";
      return;
    }
    cardList.innerHTML = cloudCards.map(function (c) {
      var isActive = active && active.sourceType === "cloud" && active.cloudId === c.id;
      return '<div class="card-item' + (isActive ? " is-active" : "") + '" data-open-cloud="' + esc(c.id) + '">' +
        '<span class="mini-avatar">' + esc((c.name || "?").trim().slice(0, 1) || "?") + "</span>" +
        '<div class="card-item-main"><div class="card-item-name">' + esc(c.name) + "</div>" +
        '<div class="card-item-sub">' + esc((c.format || "").toUpperCase() + " · rev " + c.revision + (c.hasAvatar ? " · 🖼" : "")) + "</div></div>" +
        '<button type="button" class="card-item-del" title="' + esc(t("delete")) + '" data-del-cloud="' + esc(c.id) + '">✕</button>' +
        "</div>";
    }).join("");
  }

  async function refreshCloudCards(showSuccess) {
    cloudLoading = true;
    lastCloudError = "";
    renderSidebar();
    try {
      var data = await api("/characters");
      cloudCards = (data && data.characters) || [];
      lastCloudError = "";
      if (showSuccess) showToast(t("cloudCardsTitle"));
    } catch (e) {
      cloudCards = [];
      lastCloudError = e.message || t("cloudLoadFailed");
      if (e.status !== 401) showToast(e.message || t("cloudLoadFailed"), true);
    } finally {
      cloudLoading = false;
      renderSidebar();
    }
  }

  // ---------- 打开 / 新建 / 导入 ----------

  async function confirmDiscardCloudIfNeeded() {
    if (active && active.sourceType === "cloud" && active.dirty) {
      return confirmDialog(t("unsavedChanges"), t("discardCloudConfirm"), t("confirm"), false);
    }
    return true;
  }

  function openDraft(draft) {
    active = draft;
    activeTab = "basic";
    if (!Array.isArray(active.warnings)) active.warnings = [];
    renderSidebar();
    renderEditor();
  }

  async function openLocalDraft(id) {
    if (!(await confirmDiscardCloudIfNeeded())) return;
    var draft = localDrafts.find(function (d) { return d.id === id; });
    if (draft) openDraft(draft);
  }

  function newLocalDraft() {
    var draft = {
      id: uid(),
      sourceType: "local",
      model: Core.blankModel(""),
      avatarDataUrl: "",
      warnings: [],
      updatedAt: Date.now(),
      dirty: false,
    };
    localDrafts.unshift(draft);
    storeWriteDrafts(user.id, localDrafts);
    setSidebarMode("local");
    openDraft(draft);
  }

  async function importFile(file) {
    if (!file) return;
    try {
      var buf = await file.arrayBuffer();
      var parsed = Core.parseCardBytes(new Uint8Array(buf));
      var avatar = parsed.avatarBytes ? Core.bytesToDataUrl(parsed.avatarBytes, "image/png") : "";
      var draft = {
        id: uid(),
        sourceType: "local",
        model: parsed.model,
        avatarDataUrl: avatar,
        warnings: (parsed.warnings || []).slice(),
        updatedAt: Date.now(),
        dirty: false,
      };
      localDrafts.unshift(draft);
      await storeWriteDrafts(user.id, localDrafts);
      setSidebarMode("local");
      openDraft(draft);
      showToast(t("imported"));
    } catch (e) {
      showToast(t("importFailed") + (e.message || String(e)), true);
    }
  }

  async function openCloudCard(id) {
    if (!(await confirmDiscardCloudIfNeeded())) return;
    try {
      var detail = await api("/characters/" + id);
      var parsed = Core.parseCardObject(detail.card);
      active = {
        id: "cloud:" + detail.id,
        sourceType: "cloud",
        cloudId: detail.id,
        revision: detail.revision,
        cloudFormat: detail.format,
        model: parsed.model,
        avatarDataUrl: detail.avatarBase64 ? "data:image/png;base64," + detail.avatarBase64 : "",
        warnings: parsed.warnings || [],
        updatedAt: Date.now(),
        dirty: false,
      };
      activeTab = "basic";
      renderSidebar();
      renderEditor();
    } catch (e) {
      if (e.status !== 401) showToast(e.message, true);
    }
  }

  async function uploadToCloud() {
    if (!active) return;
    if (!(active.model.name || "").trim()) { showToast(t("nameRequired"), true); return; }
    if (!(await ensureConsent())) return;
    var fmt = active.cloudFormat || (active.model.format === "v2" ? "v2" : "v3");
    var body = {
      name: (active.model.name || "").trim(),
      format: fmt,
      card: Core.buildCardObject(active.model, fmt),
    };
    if (active.avatarDataUrl) {
      body.avatarBase64 = Core.bytesToBase64(Core.dataUrlToBytes(active.avatarDataUrl));
    }
    try {
      var created = await api("/characters", { method: "POST", body: body });
      if (active.sourceType === "local") {
        localDrafts = localDrafts.filter(function (d) { return d.id !== active.id; });
        await storeWriteDrafts(user.id, localDrafts);
      }
      active = {
        id: "cloud:" + created.id,
        sourceType: "cloud",
        cloudId: created.id,
        revision: created.revision,
        cloudFormat: created.format,
        model: active.model,
        avatarDataUrl: created.avatarBase64 ? "data:image/png;base64," + created.avatarBase64 : "",
        warnings: active.warnings || [],
        updatedAt: Date.now(),
        dirty: false,
      };
      setSidebarMode("cloud");
      await refreshCloudCards();
      renderEditor();
      showToast(t("uploaded"));
    } catch (e) {
      if (e.status !== 401) showToast(e.message, true);
    }
  }

  function cloudPayload(revision) {
    var fmt = active.cloudFormat || (active.model.format === "v2" ? "v2" : "v3");
    var payload = {
      revision: revision,
      name: (active.model.name || "").trim(),
      format: fmt,
      card: Core.buildCardObject(active.model, fmt),
    };
    if (active.avatarDataUrl) {
      payload.avatarBase64 = Core.bytesToBase64(Core.dataUrlToBytes(active.avatarDataUrl));
    } else {
      payload.removeAvatar = true;
    }
    return payload;
  }

  async function putCloud(revision) {
    var data = await api("/characters/" + active.cloudId, {
      method: "PUT",
      body: cloudPayload(revision),
    });
    active.revision = data.revision;
    active.cloudFormat = data.format;
    active.updatedAt = Date.now();
    active.dirty = false;
  }

  async function saveCloud() {
    if (!active || active.sourceType !== "cloud") return;
    if (!(active.model.name || "").trim()) { showToast(t("nameRequired"), true); return; }
    try {
      await putCloud(active.revision);
      await refreshCloudCards();
      renderEditor();
      showToast(t("savedCloud"));
    } catch (e) {
      if (e.status === 409) {
        var choice = await conflictDialog();
        if (choice === "reload") {
          await openCloudCard(active.cloudId);
          return;
        }
        if (choice === "overwrite") {
          try {
            var latest = await api("/characters/" + active.cloudId);
            await putCloud(latest.revision);
            await refreshCloudCards();
            renderEditor();
            showToast(t("savedCloud"));
          } catch (e2) {
            if (e2.status !== 401) showToast(e2.message, true);
          }
        }
        return;
      }
      if (e.status !== 401) showToast(e.message, true);
    }
  }

  async function deleteCloudCard(id) {
    var ok = await confirmDialog(t("deleteCloud"), t("deleteCloudConfirm"), t("delete"), true);
    if (!ok) return;
    try {
      await api("/characters/" + id, { method: "DELETE" });
      if (active && active.sourceType === "cloud" && active.cloudId === id) {
        active = null;
        renderEditor();
      }
      if (currentSidebar === "cloud") await refreshCloudCards();
      renderSidebar();
      showToast(t("deletedCloud"));
    } catch (e) {
      if (e.status !== 401) showToast(e.message, true);
    }
  }

  async function deleteLocalDraft(id) {
    var ok = await confirmDialog(t("localDrafts"), t("deleteDraftConfirm"), t("delete"), true);
    if (!ok) return;
    localDrafts = localDrafts.filter(function (d) { return d.id !== id; });
    if (active && active.sourceType === "local" && active.id === id) active = null;
    await storeWriteDrafts(user.id, localDrafts);
    renderSidebar();
    renderEditor();
  }

  // ---------- 编辑与保存 ----------

  function scheduleLocalSave() {
    if (!active || active.sourceType !== "local") return;
    if (autosaveTimer) clearTimeout(autosaveTimer);
    autosaveTimer = setTimeout(async function () {
      if (!active || active.sourceType !== "local" || !user) return;
      var idx = localDrafts.findIndex(function (d) { return d.id === active.id; });
      if (idx >= 0) {
        active.updatedAt = Date.now();
        localDrafts[idx] = active;
        await storeWriteDrafts(user.id, localDrafts);
        if (currentSidebar === "local") renderSidebar();
      }
    }, 450);
  }

  async function saveLocalDraft() {
    if (!active || active.sourceType !== "local" || !user) return;
    var idx = localDrafts.findIndex(function (d) { return d.id === active.id; });
    if (idx >= 0) {
      active.updatedAt = Date.now();
      localDrafts[idx] = active;
      var ok = await storeWriteDrafts(user.id, localDrafts);
      renderSidebar();
      showToast(ok ? t("savedDraft") : t("saveFailed"), !ok);
    }
  }

  function onModelEdited() {
    if (!active) return;
    active.dirty = true;
    active.updatedAt = Date.now();
    if (active.sourceType === "local") scheduleLocalSave();
    updateHeader();
  }

  function updateHeader() {
    if (!active) return;
    var m = active.model;
    editorName.textContent = (m.name || "").trim() || t("untitled");
    if (active.sourceType === "local") {
      editorMeta.textContent = t("localDraftMeta");
    } else {
      editorMeta.textContent = t("cloudMeta") + " #" + active.cloudId + " · rev " + active.revision +
        (active.dirty ? " · " + t("unsavedChanges") : "");
    }
    editorAvatar.innerHTML = avatarHtml();
    var w = warningsEl;
    if (Array.isArray(active.warnings) && active.warnings.length) {
      w.innerHTML = "<strong>" + esc(t("importWarnings")) + "</strong>" +
        "<ul>" + active.warnings.map(function (x) { return "<li>" + esc(x) + "</li>"; }).join("") + "</ul>";
      w.hidden = false;
    } else {
      w.hidden = true;
      w.innerHTML = "";
    }
  }

  function avatarHtml() {
    if (active && active.avatarDataUrl) {
      return '<img src="' + esc(active.avatarDataUrl) + '" alt="">';
    }
    var name = (active && active.model && active.model.name) || "?";
    return esc(name.trim().slice(0, 1) || "?");
  }

  // ---------- 渲染编辑器 ----------

  var PROFILE_SECTIONS = [
    { id: "basic", title: "profileBasic", fields: [
      { k: "nickname", l: "pNickname" }, { k: "age", l: "pAge" }, { k: "gender", l: "pGender" },
      { k: "race", l: "pRace" }, { k: "identity", l: "pIdentity" },
    ]},
    { id: "appearance", title: "profileAppearance", fields: [
      { k: "summary", l: "pSummary", multi: true }, { k: "hair", l: "pHair" }, { k: "eyes", l: "pEyes" },
      { k: "outfit", l: "pOutfit", multi: true }, { k: "height", l: "pHeight" }, { k: "body", l: "pBody" },
      { k: "features", l: "pFeatures", multi: true },
    ]},
    { id: "background", title: "profileBackground", fields: [
      { k: "origin", l: "pOrigin" }, { k: "experiences", l: "pExperiences", multi: true },
      { k: "keyEvents", l: "pKeyEvents", multi: true }, { k: "secrets", l: "pSecrets", multi: true },
      { k: "goals", l: "pGoals", multi: true },
    ]},
    { id: "relationships", title: "profileRelationships", fields: [
      { k: "userRelation", l: "pUserRelation" }, { k: "initialCloseness", l: "pInitialCloseness" },
      { k: "direction", l: "pDirection", multi: true }, { k: "others", l: "pOthers", multi: true },
    ]},
    { id: "language", title: "profileLanguage", fields: [
      { k: "tone", l: "pTone" }, { k: "habits", l: "pHabits", multi: true },
      { k: "verbalTics", l: "pVerbalTics" }, { k: "commonPhrases", l: "pCommonPhrases", multi: true },
      { k: "taboos", l: "pTaboos", multi: true },
    ]},
    { id: "interaction", title: "profileInteraction", fields: [
      { k: "replyLength", l: "pReplyLength" }, { k: "initiative", l: "pInitiative" },
      { k: "emotionExpression", l: "pEmotionExpression", multi: true },
      { k: "behaviorTendency", l: "pBehaviorTendency", multi: true },
    ]},
    { id: "creator", title: "profileCreator", fields: [
      { k: "author", l: "pAuthor" }, { k: "version", l: "pVersion" },
      { k: "notes", l: "pNotes", multi: true }, { k: "copyright", l: "pCopyright" },
    ]},
  ];

  function renderEditor() {
    if (!active) {
      editorEl.hidden = true;
      emptyState.hidden = false;
      return;
    }
    emptyState.hidden = true;
    editorEl.hidden = false;
    $("#saveLocalBtn").hidden = active.sourceType !== "local";
    $("#uploadCloudBtn").hidden = active.sourceType !== "local";
    $("#saveCloudBtn").hidden = active.sourceType !== "cloud";
    $("#deleteCloudBtn").hidden = active.sourceType !== "cloud";
    $$(".editor-tab").forEach(function (btn) {
      btn.classList.toggle("is-active", btn.dataset.editorTab === activeTab);
    });
    updateHeader();
    renderEditorBody();
  }

  function renderEditorBody() {
    if (!active) return;
    var html = "";
    if (activeTab === "basic") html = renderBasicTab();
    else if (activeTab === "profile") html = renderProfileTab();
    else if (activeTab === "advanced") html = renderAdvancedTab();
    else if (activeTab === "lore") html = renderLoreTab();
    else html = renderPreviewTab();
    editorBody.innerHTML = html;
  }

  function renderBasicTab() {
    var m = active.model;
    var tags = (m.profile && m.profile.creator && m.profile.creator.tags) || [];
    return '<div class="panel">' +
      '<div class="card"><h3>' + esc(t("avatar")) + "</h3>" +
      '<div class="avatar-edit"><div class="avatar">' + avatarHtml() + "</div>" +
      '<div class="avatar-edit-actions">' +
      '<button type="button" class="btn btn-ghost" data-action="pick-avatar">' + esc(t("chooseAvatar")) + "</button>" +
      (active.avatarDataUrl ? '<button type="button" class="btn btn-ghost" data-action="remove-avatar">' + esc(t("removeAvatar")) + "</button>" : "") +
      "</div></div></div>" +
      '<div class="card"><h3>' + esc(t("basicInfo")) + '</h3><div class="field-grid">' +
      '<label class="field-label span-2">' + esc(t("name")) + ' *<input data-core="name" maxlength="100" value="' + esc(m.name) + '"></label>' +
      '<label class="field-label span-2">' + esc(t("description")) + '<textarea data-core="description" rows="4">' + esc(m.description) + "</textarea></label>" +
      '<label class="field-label">' + esc(t("personality")) + '<textarea data-core="personality" rows="3">' + esc(m.personality) + "</textarea></label>" +
      '<label class="field-label">' + esc(t("scenario")) + '<textarea data-core="scenario" rows="3">' + esc(m.scenario) + "</textarea></label>" +
      '<label class="field-label span-2">' + esc(t("firstMessage")) + '<textarea data-core="firstMessage" rows="3">' + esc(m.firstMessage) + "</textarea></label>" +
      '<label class="field-label span-2">' + esc(t("exampleDialogue")) + '<textarea data-core="exampleDialogue" rows="3">' + esc(m.exampleDialogue) + "</textarea></label>" +
      '<label class="field-label span-2">' + esc(t("tags")) + '<input data-tags="1" value="' + esc(tags.join(", ")) + '" placeholder="' + esc(t("tagsPlaceholder")) + '"></label>' +
      "</div></div>" +
      '<div class="card"><h3>' + esc(t("alternateGreetings")) + "</h3>" +
      (m.alternateGreetings.length
        ? m.alternateGreetings.map(function (g, i) {
            return '<div class="alt-row"><textarea data-alt-index="' + i + '" rows="2">' + esc(g) + "</textarea>" +
              '<button type="button" class="btn btn-ghost" data-action="remove-alt" data-index="' + i + '">✕</button></div>';
          }).join("")
        : '<p class="card-sub">' + esc(t("noAlternateGreetings")) + "</p>") +
      '<button type="button" class="btn btn-ghost" data-action="add-alt">+ ' + esc(t("addAlternateGreeting")) + "</button></div>" +
      "</div>";
  }

  function renderProfileTab() {
    var m = active.model;
    return '<div class="panel">' + PROFILE_SECTIONS.map(function (section) {
      return '<div class="card"><h3>' + esc(t(section.title)) + '</h3><div class="field-grid">' +
        section.fields.map(function (f) {
          var val = Core.profileValue(m.profile, section.id, f.k);
          var input = f.multi
            ? '<textarea data-section="' + section.id + '" data-field="' + f.k + '" rows="2">' + esc(val) + "</textarea>"
            : '<input data-section="' + section.id + '" data-field="' + f.k + '" value="' + esc(val) + '">';
          return '<label class="field-label' + (f.multi ? " span-2" : "") + '">' + esc(t(f.l)) + input + "</label>";
        }).join("") +
        "</div></div>";
    }).join("") + "</div>";
  }

  function renderAdvancedTab() {
    var m = active.model;
    var seg = m.reply.maxSegments;
    var chars = m.reply.maxChars;
    var preserved = {
      stExtensions: m.stExtensions || {},
      dataUnknown: m.dataUnknown || {},
      rootUnknown: m.rootUnknown || {},
      xinyuExtra: m.xinyuExtra || {},
    };
    var hasExtra = Object.keys(preserved.stExtensions).length || Object.keys(preserved.dataUnknown).length ||
      Object.keys(preserved.rootUnknown).length || Object.keys(preserved.xinyuExtra).length;
    return '<div class="panel">' +
      '<div class="card"><h3>' + esc(t("advancedPrompts")) + '</h3><div class="field-grid">' +
      '<label class="field-label span-2">' + esc(t("systemPrompt")) +
      '<textarea data-section="runConfig" data-field="systemPrompt" rows="4">' + esc(Core.profileValue(m.profile, "runConfig", "systemPrompt")) + "</textarea></label>" +
      '<label class="field-label span-2">' + esc(t("postHistoryInstructions")) +
      '<textarea data-section="runConfig" data-field="postHistoryInstructions" rows="3">' + esc(Core.profileValue(m.profile, "runConfig", "postHistoryInstructions")) + "</textarea></label>" +
      "</div></div>" +
      '<div class="card"><h3>' + esc(t("replySettings")) + '</h3><p class="card-sub">' + esc(t("replyHint")) + "</p>" +
      '<div class="reply-row">' +
      '<label>' + esc(t("replySegments")) + '<input type="number" min="1" max="8" step="1" data-reply="maxSegments" value="' +
      (seg === null || seg === undefined ? "" : seg) + '" placeholder="' + Core.REPLY_SEGMENTS_DEFAULT + '"></label>' +
      '<label>' + esc(t("replyChars")) + '<input type="number" min="20" max="500" step="1" data-reply="maxChars" value="' +
      (chars === null || chars === undefined ? "" : chars) + '" placeholder="' + Core.REPLY_CHARS_DEFAULT + '"></label>' +
      "</div>" +
      '<div class="inline-buttons" style="margin-top:12px">' +
      Core.REPLY_CHARS_PRESETS.map(function (p) {
        return '<button type="button" class="chip-btn' + (chars === p ? " is-active" : "") + '" data-action="reply-preset" data-value="' + p + '">' + p + "</button>";
      }).join("") +
      '<button type="button" class="chip-btn" data-action="reply-clear" data-target="maxSegments">' + esc(t("replySegmentsDefault")) + "</button>" +
      '<button type="button" class="chip-btn" data-action="reply-clear" data-target="maxChars">' + esc(t("replyCharsDefault")) + "</button>" +
      "</div></div>" +
      '<div class="card"><h3>' + esc(t("sourceFormat")) + "</h3><p class=\"card-sub\">" + esc((m.format || "v1").toUpperCase()) + "</p>" +
      '<h3>' + esc(t("preservedData")) + '</h3>' +
      (hasExtra ? '<pre class="code-view">' + esc(JSON.stringify(preserved, null, 2)) + "</pre>" : '<p class="card-sub">' + esc(t("preservedEmpty")) + "</p>") +
      "</div></div>";
  }

  function renderLoreTab() {
    var entries = active.model.loreEntries || [];
    return '<div class="panel"><div class="card"><h3>' + esc(t("lore")) + '</h3><p class="card-sub">' + esc(t("loreHint")) + "</p>" +
      (entries.length ? entries.map(function (entry, i) {
        return '<div class="lore-entry"><div class="lore-entry-head"><strong>' + esc(t("loreEntry", { n: String(i + 1) })) + "</strong>" +
          '<button type="button" class="btn btn-ghost btn-sm" data-action="remove-lore" data-index="' + i + '">' + esc(t("deleteEntry")) + "</button></div>" +
          '<div class="field-grid">' +
          '<label class="field-label span-2">' + esc(t("loreKeys")) +
          '<input data-lore-index="' + i + '" data-lore-field="keys" value="' + esc((entry.keys || []).join(", ")) + '"></label>' +
          '<label class="field-label span-2">' + esc(t("loreContent")) +
          '<textarea data-lore-index="' + i + '" data-lore-field="content" rows="3">' + esc(entry.content || "") + "</textarea></label>" +
          '<label class="field-label">' + esc(t("lorePosition")) +
          '<select data-lore-index="' + i + '" data-lore-field="position">' +
          '<option value="before"' + (entry.position !== "after" ? " selected" : "") + ">" + esc(t("loreBefore")) + "</option>" +
          '<option value="after"' + (entry.position === "after" ? " selected" : "") + ">" + esc(t("loreAfter")) + "</option>" +
          "</select></label>" +
          '<div class="inline-buttons">' +
          '<label class="field-label">' + esc(t("loreDepth")) +
          '<input type="number" step="1" data-lore-index="' + i + '" data-lore-field="depth" value="' + esc(entry.depth || 0) + '"></label>' +
          '<label class="field-label">' + esc(t("lorePriority")) +
          '<input type="number" step="1" data-lore-index="' + i + '" data-lore-field="priority" value="' + esc(entry.priority || 0) + '"></label>' +
          "</div>" +
          '<label class="field-label lore-check span-2"><input type="checkbox" data-lore-index="' + i + '" data-lore-field="enabled"' +
          (entry.enabled !== false ? " checked" : "") + "><span>" + esc(t("loreEnabled")) + "</span></label>" +
          "</div></div>";
      }).join("") : '<p class="card-sub">' + esc(t("loreEmpty")) + "</p>") +
      '<button type="button" class="btn btn-ghost" data-action="add-lore">+ ' + esc(t("addLoreEntry")) + "</button>" +
      "</div></div>";
  }

  function renderPreviewTab() {
    var m = active.model;
    var tags = (m.profile && m.profile.creator && m.profile.creator.tags) || [];
    var sections = [
      { title: "profileBasic", id: "basic", fields: [["nickname", "pNickname"], ["age", "pAge"], ["gender", "pGender"], ["race", "pRace"], ["identity", "pIdentity"]] },
      { title: "profileAppearance", id: "appearance", fields: [["summary", "pSummary"], ["hair", "pHair"], ["eyes", "pEyes"], ["outfit", "pOutfit"], ["height", "pHeight"], ["body", "pBody"], ["features", "pFeatures"]] },
      { title: "profileBackground", id: "background", fields: [["origin", "pOrigin"], ["experiences", "pExperiences"], ["keyEvents", "pKeyEvents"], ["secrets", "pSecrets"], ["goals", "pGoals"]] },
      { title: "profileRelationships", id: "relationships", fields: [["userRelation", "pUserRelation"], ["initialCloseness", "pInitialCloseness"], ["direction", "pDirection"], ["others", "pOthers"]] },
      { title: "profileLanguage", id: "language", fields: [["tone", "pTone"], ["habits", "pHabits"], ["verbalTics", "pVerbalTics"], ["commonPhrases", "pCommonPhrases"], ["taboos", "pTaboos"]] },
      { title: "profileInteraction", id: "interaction", fields: [["replyLength", "pReplyLength"], ["initiative", "pInitiative"], ["emotionExpression", "pEmotionExpression"], ["behaviorTendency", "pBehaviorTendency"]] },
    ];
    var parts = sections.map(function (sec) {
      var lines = sec.fields.map(function (pair) {
        var v = Core.profileValue(m.profile, sec.id, pair[0]).trim();
        return v ? t(pair[1]) + "：" + v : "";
      }).filter(Boolean);
      if (!lines.length) return "";
      return '<div class="preview-section"><h4>' + esc(t(sec.title)) + "</h4><p>" + esc(lines.join("\n")) + "</p></div>";
    }).join("");
    var loreCount = (m.loreEntries || []).length;
    var replyLine = (m.reply.maxSegments === null && m.reply.maxChars === null)
      ? t("previewReplyDefault")
      : t("previewReply", {
          segments: m.reply.maxSegments === null ? Core.REPLY_SEGMENTS_DEFAULT : m.reply.maxSegments,
          chars: m.reply.maxChars === null ? Core.REPLY_CHARS_DEFAULT : m.reply.maxChars,
        });
    var blocks = [
      ["description", m.description],
      ["personality", m.personality],
      ["scenario", m.scenario],
      ["firstMessage", m.firstMessage],
      ["exampleDialogue", m.exampleDialogue],
    ].map(function (pair) {
      if (!pair[1].trim()) return "";
      return '<div class="preview-section"><h4>' + esc(t(pair[0])) + "</h4><p>" + esc(pair[1]) + "</p></div>";
    }).join("");
    return '<div class="panel"><div class="preview-card">' +
      '<div class="avatar">' + avatarHtml() + "</div>" +
      "<h2>" + esc(m.name || t("untitled")) + "</h2>" +
      '<div class="preview-meta">' + esc(t("previewMeta")) + "</div>" +
      (tags.length ? '<div class="preview-tags">' + tags.map(function (x) { return "<span>" + esc(x) + "</span>"; }).join("") + "</div>" : "") +
      blocks + parts +
      '<div class="preview-section"><h4>' + esc(t("lore")) + "</h4><p>" + esc(t("previewLoreCount", { n: String(loreCount) })) + "</p></div>" +
      '<div class="preview-section"><h4>' + esc(t("replySettings")) + "</h4><p>" + esc(replyLine) + "</p></div>" +
      "</div></div>";
  }

  // ---------- 编辑器输入事件 ----------

  function onBodyEvent(ev) {
    if (!active) return;
    var el = ev.target;
    if (!el || !el.dataset) return;
    var m = active.model;
    var changed = false;

    if (el.dataset.core !== undefined) {
      m[el.dataset.core] = el.value;
      changed = true;
    } else if (el.dataset.section !== undefined && el.dataset.field !== undefined) {
      Core.setProfileValue(m.profile, el.dataset.section, el.dataset.field, el.value);
      changed = true;
    } else if (el.dataset.tags !== undefined) {
      if (!m.profile.creator) m.profile.creator = {};
      m.profile.creator.tags = el.value.split(/[,，]/).map(function (s) { return s.trim(); }).filter(Boolean);
      changed = true;
    } else if (el.dataset.altIndex !== undefined) {
      m.alternateGreetings[Number(el.dataset.altIndex)] = el.value;
      changed = true;
    } else if (el.dataset.reply !== undefined) {
      if (ev.type === "change") {
        var key = el.dataset.reply;
        var raw = el.value.trim();
        if (raw === "") {
          m.reply[key] = null;
        } else {
          var n = parseInt(raw, 10);
          if (isNaN(n)) {
            m.reply[key] = null;
            el.value = "";
          } else {
            n = key === "maxSegments" ? Core.clampReplySegments(n) : Core.clampReplyChars(n);
            m.reply[key] = n;
            el.value = String(n);
          }
        }
        changed = true;
      }
    } else if (el.dataset.loreField !== undefined) {
      var entry = (m.loreEntries || [])[Number(el.dataset.loreIndex)];
      if (entry) {
        var field = el.dataset.loreField;
        if (field === "enabled") {
          entry.enabled = !!el.checked;
          changed = true;
        } else if (field === "keys") {
          entry.keys = el.value.split(/[,，]/).map(function (s) { return s.trim(); }).filter(Boolean);
          changed = true;
        } else if (field === "content") {
          entry.content = el.value;
          changed = true;
        } else if (field === "position") {
          entry.position = el.value === "after" ? "after" : "before";
          changed = true;
        } else if (field === "depth" || field === "priority") {
          var num = parseInt(el.value, 10);
          entry[field] = isNaN(num) ? 0 : num;
          changed = true;
        }
      }
    }

    if (changed) onModelEdited();
  }

  async function onBodyClick(ev) {
    var btn = ev.target.closest("[data-action]");
    if (!btn || !active) return;
    var action = btn.dataset.action;
    var m = active.model;

    if (action === "pick-avatar") {
      avatarInput.click();
      return;
    }
    if (action === "remove-avatar") {
      active.avatarDataUrl = "";
      onModelEdited();
      renderEditor();
      return;
    }
    if (action === "add-alt") {
      m.alternateGreetings.push("");
      onModelEdited();
      renderEditorBody();
      return;
    }
    if (action === "remove-alt") {
      m.alternateGreetings.splice(Number(btn.dataset.index), 1);
      onModelEdited();
      renderEditorBody();
      return;
    }
    if (action === "reply-preset") {
      m.reply.maxChars = Number(btn.dataset.value);
      onModelEdited();
      renderEditorBody();
      return;
    }
    if (action === "reply-clear") {
      var target = btn.dataset.target || "maxChars";
      m.reply[target] = null;
      onModelEdited();
      renderEditorBody();
      return;
    }
    if (action === "add-lore") {
      if (!m.loreEntries) m.loreEntries = [];
      m.loreEntries.push({ keys: [], content: "", position: "before", depth: 0, priority: 0, enabled: true, source: {} });
      onModelEdited();
      renderEditorBody();
      return;
    }
    if (action === "remove-lore") {
      m.loreEntries.splice(Number(btn.dataset.index), 1);
      onModelEdited();
      renderEditorBody();
      return;
    }
  }

  avatarInput.addEventListener("change", async function () {
    var file = avatarInput.files && avatarInput.files[0];
    avatarInput.value = "";
    if (!file || !active) return;
    try {
      active.avatarDataUrl = await cropImageToPngDataUrl(file);
      onModelEdited();
      renderEditor();
    } catch (e) {
      showToast(e.message || t("invalidImage"), true);
    }
  });

  function cropImageToPngDataUrl(file) {
    return new Promise(function (resolve, reject) {
      var url = URL.createObjectURL(file);
      var img = new Image();
      img.onload = function () {
        try {
          var side = Math.min(img.width, img.height);
          var size = Math.min(1024, side);
          var canvas = document.createElement("canvas");
          canvas.width = size;
          canvas.height = size;
          var ctx = canvas.getContext("2d");
          var sx = (img.width - side) / 2;
          var sy = (img.height - side) / 2;
          ctx.drawImage(img, sx, sy, side, side, 0, 0, size, size);
          URL.revokeObjectURL(url);
          resolve(canvas.toDataURL("image/png"));
        } catch (e) {
          URL.revokeObjectURL(url);
          reject(e);
        }
      };
      img.onerror = function () {
        URL.revokeObjectURL(url);
        reject(new Error(t("invalidImage")));
      };
      img.src = url;
    });
  }

  // ---------- 导出 ----------

  function downloadBytes(bytes, filename, mime) {
    var blob = new Blob([bytes], { type: mime });
    var url = URL.createObjectURL(blob);
    var a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
  }

  function exportCard(format) {
    if (!active) return;
    var m = active.model;
    var base = Core.safeFileName(m.name || "character");
    if (format === "v2" || format === "v3") {
      var json = Core.buildCardJson(m, format);
      downloadBytes(Core.utf8ToBytes(json), base + "_" + format + ".json", "application/json");
      showToast(t("exported"));
      return;
    }
    if (format === "png") {
      if (!active.avatarDataUrl) { showToast(t("pngNeedsAvatar"), true); return; }
      try {
        var png = Core.exportPngCard(Core.dataUrlToBytes(active.avatarDataUrl), m);
        downloadBytes(png, base + ".png", "image/png");
        showToast(t("exported"));
      } catch (e) {
        showToast(e.message || t("invalidImage"), true);
      }
    }
  }

  // ---------- i18n ----------

  function applyI18n() {
    document.documentElement.lang = lang === "en" ? "en" : "zh-CN";
    $$("[data-i18n]").forEach(function (el) {
      el.textContent = t(el.dataset.i18n);
    });
    var toggle = $("#langToggle");
    if (toggle) toggle.textContent = lang === "en" ? "中文" : "EN";
  }

  // ---------- 绑定静态事件 ----------

  function bindEvents() {
    bindAuth();

    $("#langToggle").addEventListener("click", function () {
      lang = lang === "en" ? "zh" : "en";
      try { localStorage.setItem("xinyu-editor-lang", lang); } catch (e) {}
      applyI18n();
      renderSidebar();
      if (active) renderEditor();
    });

    $("#logoutBtn").addEventListener("click", function () { logout(); });

    $("#tabLocal").addEventListener("click", function () { setSidebarMode("local"); });
    $("#tabCloud").addEventListener("click", function () {
      setSidebarMode("cloud");
      refreshCloudCards();
    });
    $("#newCardBtn").addEventListener("click", function () { newLocalDraft(); });
    $("#importBtn").addEventListener("click", function () { $("#fileInput").click(); });
    $("#fileInput").addEventListener("change", function (ev) {
      var file = ev.target.files && ev.target.files[0];
      ev.target.value = "";
      importFile(file);
    });
    $("#refreshCloudBtn").addEventListener("click", function () { refreshCloudCards(); });

    cardList.addEventListener("click", function (ev) {
      var delLocal = ev.target.closest("[data-del-local]");
      if (delLocal) { ev.stopPropagation(); deleteLocalDraft(delLocal.dataset.delLocal); return; }
      var delCloud = ev.target.closest("[data-del-cloud]");
      if (delCloud) { ev.stopPropagation(); deleteCloudCard(Number(delCloud.dataset.delCloud)); return; }
      var openLocal = ev.target.closest("[data-open-local]");
      if (openLocal) { openLocalDraft(openLocal.dataset.openLocal); return; }
      var openCloud = ev.target.closest("[data-open-cloud]");
      if (openCloud) { openCloudCard(Number(openCloud.dataset.openCloud)); }
    });

    $$(".editor-tab").forEach(function (btn) {
      btn.addEventListener("click", function () {
        if (!active) return;
        activeTab = this.dataset.editorTab;
        $$(".editor-tab").forEach(function (b) { b.classList.toggle("is-active", b === btn); });
        renderEditorBody();
      });
    });

    editorBody.addEventListener("input", onBodyEvent);
    editorBody.addEventListener("change", onBodyEvent);
    editorBody.addEventListener("click", onBodyClick);

    $("#saveLocalBtn").addEventListener("click", function () { saveLocalDraft(); });
    $("#uploadCloudBtn").addEventListener("click", function () { uploadToCloud(); });
    $("#saveCloudBtn").addEventListener("click", function () { saveCloud(); });
    $("#deleteCloudBtn").addEventListener("click", function () {
      if (active && active.sourceType === "cloud") deleteCloudCard(active.cloudId);
    });
    $("#exportMenu").addEventListener("click", function (ev) {
      var btn = ev.target.closest("[data-export]");
      if (btn) exportCard(btn.dataset.export);
    });

    // 拖拽导入
    ["dragover", "drop"].forEach(function (type) {
      document.addEventListener(type, function (ev) {
        ev.preventDefault();
        if (type === "drop" && appEl.hidden === false) {
          var files = ev.dataTransfer && ev.dataTransfer.files;
          if (files && files.length) importFile(files[0]);
        }
      });
    });
  }

  async function init() {
    bindEvents();
    applyI18n();
    setAuthMode("login");
    if (!token) {
      showGate();
      return;
    }
    try {
      user = await api("/user/info", { auth: true });
      await enterApp();
    } catch (e) {
      saveToken("");
      user = null;
      showGate();
    }
  }

  init();
})();
