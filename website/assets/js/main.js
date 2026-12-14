/* 心语 · ineermost_words — 交互脚本（无依赖） */
(() => {
  "use strict";

  const doc = document;
  const root = doc.documentElement;
  const THEMES = ["violet", "sakura", "azure", "mint", "daylight"];
  const STORE_KEY = "xinyu-theme";

  /* ---------- 主题切换 ---------- */
  const swatches = Array.from(doc.querySelectorAll("[data-theme-set]"));

  function applyTheme(name, { persist = true } = {}) {
    const theme = THEMES.includes(name) ? name : "violet";
    root.dataset.theme = theme;
    swatches.forEach((btn) => {
      const on = btn.dataset.themeSet === theme;
      btn.classList.toggle("is-active", on);
      btn.setAttribute("aria-pressed", String(on));
    });
    const meta = doc.querySelector('meta[name="theme-color"]');
    if (meta) {
      meta.setAttribute(
        "content",
        theme === "daylight" ? "#F6F4FB" : getComputedStyle(root).getPropertyValue("--bg").trim() || "#07060F"
      );
    }
    if (persist) {
      try {
        localStorage.setItem(STORE_KEY, theme);
      } catch {
        /* 隐私模式下忽略 */
      }
    }
  }

  let saved = null;
  try {
    saved = localStorage.getItem(STORE_KEY);
  } catch {
    saved = null;
  }
  applyTheme(saved || "violet", { persist: false });

  swatches.forEach((btn) => {
    btn.addEventListener("click", () => applyTheme(btn.dataset.themeSet));
  });

  /* ---------- 导航 ---------- */
  const nav = doc.getElementById("nav");
  const links = doc.getElementById("navLinks");
  const toggle = doc.getElementById("navToggle");

  const onScroll = () => nav && nav.classList.toggle("is-scrolled", window.scrollY > 10);
  onScroll();
  window.addEventListener("scroll", onScroll, { passive: true });

  function closeMenu() {
    if (!links) return;
    links.classList.remove("is-open");
    toggle?.setAttribute("aria-expanded", "false");
  }

  toggle?.addEventListener("click", () => {
    const open = links.classList.toggle("is-open");
    toggle.setAttribute("aria-expanded", String(open));
  });

  links?.addEventListener("click", (event) => {
    if (event.target.closest("a")) closeMenu();
  });

  doc.addEventListener("keydown", (event) => {
    if (event.key === "Escape") closeMenu();
  });

  /* ---------- 滚动入场 ---------- */
  const revealables = Array.from(doc.querySelectorAll(".reveal"));
  if ("IntersectionObserver" in window) {
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (!entry.isIntersecting) return;
          entry.target.classList.add("is-in");
          io.unobserve(entry.target);
        });
      },
      { rootMargin: "0px 0px -8% 0px", threshold: 0.08 }
    );
    revealables.forEach((el) => io.observe(el));
  } else {
    revealables.forEach((el) => el.classList.add("is-in"));
  }

  /* ---------- 年份 ---------- */
  const year = doc.getElementById("year");
  if (year) year.textContent = String(new Date().getFullYear());

  /* ---------- 安卓设备提示 ---------- */
  const toast = doc.getElementById("toast");
  const isAndroid = /android/i.test(navigator.userAgent);
  let toastTimer = 0;

  function hideToast() {
    if (!toast) return;
    toast.classList.remove("is-on");
    window.clearTimeout(toastTimer);
  }

  if (toast && isAndroid) {
    toastTimer = window.setTimeout(() => toast.classList.add("is-on"), 2600);
    doc.querySelector("[data-toast-close]")?.addEventListener("click", hideToast);
    window.setTimeout(hideToast, 14000);
  }

  /* ---------- 下载前 Star 引导（软提示，不拦下载） ---------- */
  const starModal = doc.getElementById("starModal");
  const STAR_UNTIL_KEY = "xinyu-star-prompt-until";
  const STAR_REMEMBER_MS = 7 * 24 * 60 * 60 * 1000;
  let pendingDownload = null;
  let lastFocus = null;

  function starSnoozed() {
    try {
      return Number(localStorage.getItem(STAR_UNTIL_KEY) || 0) > Date.now();
    } catch {
      return false;
    }
  }

  function snoozeStar() {
    try {
      localStorage.setItem(STAR_UNTIL_KEY, String(Date.now() + STAR_REMEMBER_MS));
    } catch {
      /* 隐私模式下忽略 */
    }
  }

  function rememberStarChoice() {
    const box = doc.getElementById("starRemember");
    if (!box || box.checked) snoozeStar();
  }

  function openStarModal(href) {
    if (!starModal) return;
    pendingDownload = href;
    lastFocus = doc.activeElement;
    starModal.hidden = false;
    doc.body.classList.add("is-locked");
    const hint = starModal.querySelector("[data-star-hint]");
    if (hint) hint.hidden = true;
    starModal.querySelector("[data-star-download]")?.focus({ preventScroll: true });
  }

  function closeStarModal() {
    if (!starModal || starModal.hidden) return;
    rememberStarChoice();
    starModal.hidden = true;
    doc.body.classList.remove("is-locked");
    pendingDownload = null;
    if (lastFocus && typeof lastFocus.focus === "function") {
      lastFocus.focus({ preventScroll: true });
    }
  }

  /* ---------- 下载门禁：网页下载必须先注册/登录 ---------- */
  const SERVER_TOKEN_KEY = "ineermostwords_token";
  const IS_OFFICIAL_HOST =
    location.hostname === "ineermostwords.sigborn.xyz" ||
    location.hostname === "localhost" ||
    location.hostname === "127.0.0.1";
  const API_BASE = IS_OFFICIAL_HOST
    ? "/api/v1"
    : "https://ineermostwords.sigborn.xyz/api/v1";
  const ACCOUNT_URL = IS_OFFICIAL_HOST
    ? "/account/"
    : "https://ineermostwords.sigborn.xyz/account/";

  function downloadToken() {
    try {
      return localStorage.getItem(SERVER_TOKEN_KEY) || "";
    } catch {
      return "";
    }
  }
  function clearDownloadToken() {
    try {
      localStorage.removeItem(SERVER_TOKEN_KEY);
    } catch {
      /* 忽略 */
    }
  }
  function gotoLoginForDownload(source) {
    location.href = `${ACCOUNT_URL}?next=download&source=${encodeURIComponent(source)}`;
  }
  function downloadSourceOf(href) {
    return String(href).includes("github") ? "github" : "gitee";
  }
  async function startDownload(href) {
    const source = downloadSourceOf(href);
    const token = downloadToken();
    if (!token) {
      gotoLoginForDownload(source);
      return;
    }
    try {
      const res = await fetch(`${API_BASE}/download/${source}`, {
        headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
      });
      const data = await res.json().catch(() => null);
      if (!res.ok || !data || data.code !== 200) {
        if (res.status === 401 || res.status === 403) {
          clearDownloadToken();
          gotoLoginForDownload(source);
          return;
        }
        const msg =
          (data && (data.message || (data.error && data.error.message))) ||
          "获取下载地址失败";
        throw new Error(msg);
      }
      const url = (data.data && data.data.url) || data.url;
      if (!url) throw new Error("下载地址为空");
      window.location.href = url;
    } catch (err) {
      window.alert("获取下载地址失败：" + (err && err.message ? err.message : err));
    }
  }

  /* ---------- 管理员账号：首页导航栏显示「管理」按钮 ---------- */
  const navAdminLink = doc.getElementById("navAdminLink");
  if (navAdminLink && downloadToken()) {
    fetch(`${API_BASE}/user/info`, {
      headers: {
        Authorization: `Bearer ${downloadToken()}`,
        Accept: "application/json",
      },
    })
      .then(async (res) => {
        const body = await res.json().catch(() => null);
        if (res.status === 401 || res.status === 403) {
          clearDownloadToken();
          return;
        }
        const user = body && body.data;
        if (res.ok && user && (user.role === 1 || user.role === 2)) {
          navAdminLink.style.display = "";
        }
      })
      .catch(() => {
        /* 未登录或网络失败时保持隐藏 */
      });
  }

  if (starModal) {
    doc.addEventListener("click", (event) => {
      const link = event.target.closest('a[href^="/dl/"]');
      if (!link) return;
      if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
      event.preventDefault();
      const href = link.getAttribute("href");
      const source = downloadSourceOf(href);
      if (!downloadToken()) {
        gotoLoginForDownload(source);
        return;
      }
      if (!starSnoozed()) {
        openStarModal(href);
        return;
      }
      void startDownload(href);
    });

    starModal.querySelectorAll("[data-star-close]").forEach((el) => {
      el.addEventListener("click", closeStarModal);
    });

    starModal.querySelector("[data-star-download]")?.addEventListener("click", () => {
      const href = pendingDownload || "/dl/gitee";
      rememberStarChoice();
      starModal.hidden = true;
      doc.body.classList.remove("is-locked");
      void startDownload(href);
    });

    starModal.querySelectorAll("[data-star-go]").forEach((a) => {
      a.addEventListener("click", () => {
        const hint = starModal.querySelector("[data-star-hint]");
        if (hint) hint.hidden = false;
      });
    });

    doc.addEventListener("keydown", (event) => {
      if (event.key === "Escape" && !starModal.hidden) closeStarModal();
    });
  }

  /* ---------- 锚点平滑滚动兜底（旧浏览器） ---------- */
  if (!("scrollBehavior" in root.style)) {
    doc.querySelectorAll('a[href^="#"]').forEach((a) => {
      a.addEventListener("click", (event) => {
        const id = a.getAttribute("href");
        if (!id || id === "#") return;
        const target = doc.querySelector(id);
        if (!target) return;
        event.preventDefault();
        window.scrollTo({ top: target.getBoundingClientRect().top + window.scrollY - 80 });
      });
    });
  }
})();
