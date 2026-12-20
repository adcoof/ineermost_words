/* 心语 · 后台管理（零依赖；布局与用户管理借鉴 youdazi Admin） */
(function () {
  'use strict';

  var API = '/api/v1';
  var TOKEN_KEY = 'ineermostwords_token';
  var token = '';
  try { token = localStorage.getItem(TOKEN_KEY) || ''; } catch (e) { token = ''; }

  var state = {
    adminUser: null,
    tab: 'overview',
    days: 7,
    metric: 'active_installs',
    trendTableOpen: false,
    overview: null,
    users: [],
    usersTotal: 0,
    usersPage: 1,
    usersSize: 10,
    userKeyword: '',
    detailUserId: null,
    surveys: [],
    surveyId: null,
    surveySummary: null,
    surveyResponses: null,
    announcements: []
  };

  function $(id) { return document.getElementById(id); }

  function h(tag, attrs) {
    var node = document.createElement(tag);
    attrs = attrs || {};
    Object.keys(attrs).forEach(function (k) {
      var v = attrs[k];
      if (v === false || v == null) return;
      if (k === 'class') node.className = v;
      else if (k === 'text') node.textContent = v;
      else if (k.indexOf('on') === 0 && typeof v === 'function') node.addEventListener(k.slice(2), v);
      else if (k === 'dataset') Object.keys(v).forEach(function (dk) { node.dataset[dk] = v[dk]; });
      else if (v === true) node.setAttribute(k, '');
      else node.setAttribute(k, String(v));
    });
    for (var i = 2; i < arguments.length; i++) appendChild(node, arguments[i]);
    return node;
  }

  function appendChild(node, child) {
    if (child == null || child === false) return;
    if (Array.isArray(child)) { child.forEach(function (c) { appendChild(node, c); }); return; }
    if (typeof child === 'string' || typeof child === 'number') {
      node.appendChild(document.createTextNode(String(child)));
    } else {
      node.appendChild(child);
    }
  }

  var SVG_NS = 'http://www.w3.org/2000/svg';
  function s(tag, attrs) {
    var node = document.createElementNS(SVG_NS, tag);
    attrs = attrs || {};
    Object.keys(attrs).forEach(function (k) {
      if (attrs[k] != null) node.setAttribute(k, String(attrs[k]));
    });
    for (var i = 2; i < arguments.length; i++) appendChild(node, arguments[i]);
    return node;
  }

  function pad2(n) { return n < 10 ? '0' + n : String(n); }

  function fmtDateTime(ts) {
    if (!ts) return '—';
    var d = new Date(ts * 1000);
    return d.getFullYear() + '-' + pad2(d.getMonth() + 1) + '-' + pad2(d.getDate()) +
      ' ' + pad2(d.getHours()) + ':' + pad2(d.getMinutes());
  }

  function fmtDuration(seconds) {
    seconds = Number(seconds) || 0;
    if (seconds < 60) return Math.round(seconds) + ' 秒';
    if (seconds < 3600) return (seconds / 60).toFixed(1) + ' 分钟';
    return (seconds / 3600).toFixed(1) + ' 小时';
  }

  function fmtNumber(n) {
    n = Number(n) || 0;
    if (n >= 10000) return (n / 1000).toFixed(1) + 'K';
    return n.toLocaleString('zh-CN');
  }

  function fmtAxis(v) {
    if (v >= 10000) return (v / 1000).toFixed(v % 1000 === 0 ? 0 : 1) + 'K';
    if (Number.isInteger(v)) return String(v);
    return v.toFixed(1);
  }

  function safeHttpUrl(value) {
    if (!value || typeof value !== 'string') return '';
    try {
      var parsed = new URL(value);
      if (parsed.protocol === 'http:' || parsed.protocol === 'https:') return parsed.href;
    } catch (e) {}
    return '';
  }

  function applyAvatar(el, user, textSize) {
    el.textContent = '';
    el.style.backgroundImage = '';
    var url = safeHttpUrl(user.avatar);
    if (url) {
      el.style.backgroundImage = 'url("' + url.replace(/"/g, '%22') + '")';
    } else {
      var name = user.nickname || user.username || '?';
      el.textContent = name.slice(0, 1).toUpperCase();
      if (textSize) el.style.fontSize = textSize;
    }
  }

  // ---------- 提示 ----------
  var toastTimer = null;
  function toast(msg, isError) {
    var el = $('toast');
    el.textContent = msg;
    el.classList.toggle('is-error', !!isError);
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.hidden = true; }, 2800);
  }

  var tipEl = $('viz-tooltip');
  function showTip(content, x, y) {
    tipEl.textContent = '';
    if (typeof content === 'string') {
      tipEl.appendChild(h('div', { class: 'tt-value', text: content }));
    } else {
      content.forEach(function (n) { tipEl.appendChild(n); });
    }
    tipEl.hidden = false;
    var rect = tipEl.getBoundingClientRect();
    var left = x + 14;
    var top = y - rect.height - 10;
    if (left + rect.width > window.innerWidth - 8) left = x - rect.width - 14;
    if (left < 8) left = 8;
    if (top < 8) top = y + 16;
    tipEl.style.left = left + 'px';
    tipEl.style.top = top + 'px';
  }
  function hideTip() { tipEl.hidden = true; }
  function tipFromTarget(target) {
    var text = target.getAttribute('data-tooltip');
    if (!text) return;
    var r = target.getBoundingClientRect();
    showTip(text, r.left + Math.min(r.width, 160) / 2, r.top);
  }

  // ---------- API / 登录态 ----------
  function saveToken(val) {
    token = val || '';
    try {
      if (token) localStorage.setItem(TOKEN_KEY, token);
      else localStorage.removeItem(TOKEN_KEY);
    } catch (e) {}
  }

  function api(path, opts) {
    opts = opts || {};
    var headers = { 'Accept': 'application/json' };
    if (token && opts.auth !== false) headers['Authorization'] = 'Bearer ' + token;
    if (opts.body !== undefined) headers['Content-Type'] = 'application/json';
    return fetch(API + path, {
      method: opts.method || 'GET',
      headers: headers,
      body: opts.body !== undefined ? JSON.stringify(opts.body) : undefined
    }).then(function (res) {
      return res.text().then(function (text) {
        var data = null;
        try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
        if (!res.ok) {
          var message = '请求失败（' + res.status + '）';
          if (data && data.error) {
            message = typeof data.error === 'string' ? data.error : (data.error.message || message);
          } else if (data && data.message) {
            message = data.message;
          }
          var err = new Error(message);
          err.status = res.status;
          throw err;
        }
        // 用户系统接口（/auth/*、/user/*）返回 {code, message, data} 包装
        if (data && data.code === 200 && Object.prototype.hasOwnProperty.call(data, 'data')) {
          return data.data;
        }
        return data;
      });
    });
  }

  function showLogin(message) {
    $('app-view').hidden = true;
    $('login-view').hidden = false;
    var errEl = $('login-error');
    if (message) {
      errEl.textContent = message;
      errEl.hidden = false;
    } else {
      errEl.hidden = true;
    }
    var input = $('login-username');
    if (input) input.focus();
  }

  function handleError(err) {
    if (err && err.status === 401) {
      saveToken('');
      state.adminUser = null;
      showLogin(err.message || '请先登录');
      return;
    }
    toast((err && err.message) || '操作失败', true);
  }

  function isAdminRole(role) { return role === 1 || role === 2; }
  function roleText(role) {
    return role === 1 ? '一级管理员' : role === 2 ? '管理员' : '普通用户';
  }
  function roleClass(role) {
    return role === 1 ? 'ad-pill-role1' : role === 2 ? 'ad-pill-role2' : 'ad-pill-role0';
  }

  function showApp() {
    $('login-view').hidden = true;
    $('app-view').hidden = false;
    var u = state.adminUser || {};
    $('sidebar-nickname').textContent = u.nickname || u.username || '管理员';
    $('sidebar-role').textContent = roleText(u.role);
    applyAvatar($('sidebar-avatar'), u);
    switchTab(state.tab);
  }

  $('login-form').addEventListener('submit', function (e) {
    e.preventDefault();
    var errEl = $('login-error');
    errEl.hidden = true;
    var username = $('login-username').value.trim();
    var password = $('login-password').value;
    if (!username || !password) {
      errEl.textContent = '请输入用户名和密码';
      errEl.hidden = false;
      return;
    }
    var btn = $('login-btn');
    btn.disabled = true;
    btn.textContent = '登录中…';
    saveToken('');
    api('/auth/login', { method: 'POST', body: { username: username, password: password }, auth: false })
      .then(function (data) {
        if (!data || !data.user || !isAdminRole(data.user.role)) {
          throw new Error('该账号不是管理员，无权访问后台');
        }
        saveToken(data.token);
        state.adminUser = data.user;
        $('login-form').reset();
        state.tab = 'overview';
        showApp();
      })
      .catch(function (err) {
        saveToken('');
        errEl.textContent = (err && err.message) || '登录失败';
        errEl.hidden = false;
      })
      .finally(function () {
        btn.disabled = false;
        btn.textContent = '登录后台';
      });
  });

  $('logout-btn').addEventListener('click', function () {
    saveToken('');
    state.adminUser = null;
    state.overview = null;
    showLogin('');
  });

  // ---------- Tab ----------
  var tabLoaders = {
    overview: function () { return loadOverview(); },
    users: function () { return loadUsers(); },
    survey: function () { return loadSurveys(); },
    announce: function () { return loadAnnouncements(); }
  };

  function switchTab(tab) {
    state.tab = tab;
    Array.prototype.forEach.call(document.querySelectorAll('.nav-item'), function (btn) {
      var active = btn.dataset.tab === tab;
      btn.classList.toggle('is-active', active);
      btn.setAttribute('aria-selected', active ? 'true' : 'false');
    });
    Array.prototype.forEach.call(document.querySelectorAll('.tab-panel'), function (panel) {
      panel.hidden = panel.id !== 'tab-' + tab;
    });
    hideTip();
    var loader = tabLoaders[tab];
    if (loader) loader();
  }

  Array.prototype.forEach.call(document.querySelectorAll('.nav-item'), function (btn) {
    btn.addEventListener('click', function () { switchTab(btn.dataset.tab); });
  });

  // ---------- 顶部统计卡片 ----------
  function renderTopStats() {
    var data = state.overview;
    if (!data) return;
    var t = data.totals;
    var rangeNote = '近 ' + data.range_days + ' 天';
    var cards = [
      { icon: '👥', label: '总用户', value: fmtNumber(t.users), sub: '累计注册' },
      { icon: '✨', label: '新增用户', value: fmtNumber(t.new_users), sub: rangeNote },
      { icon: '📱', label: '独立安装', value: fmtNumber(t.installs), sub: '累计上报' },
      { icon: '⚡', label: '活跃安装', value: fmtNumber(t.active_installs), sub: rangeNote },
      { icon: '⏱️', label: '人均使用时长', value: fmtDuration(t.avg_duration_seconds || 0), sub: rangeNote },
      { icon: '📝', label: '问卷回复', value: fmtNumber(t.survey_responses), sub: rangeNote }
    ];
    var grid = $('top-stats');
    grid.textContent = '';
    cards.forEach(function (c) {
      grid.appendChild(h('div', { class: 'stat-card' },
        h('div', { class: 'stat-icon', text: c.icon }),
        h('div', { class: 'stat-info' },
          h('h3', { text: c.value }),
          h('p', { text: c.label + ' · ' + c.sub })
        )
      ));
    });
  }

  // ---------- 概览 / 图表 ----------
  function loadOverview(manual) {
    if (manual) $('refresh-btn').disabled = true;
    return api('/admin/overview?days=' + state.days).then(function (data) {
      state.overview = data;
      renderTopStats();
      renderOverview();
    }).catch(handleError).finally(function () {
      if (manual) $('refresh-btn').disabled = false;
    });
  }

  function renderOverview() {
    var data = state.overview;
    if (!data) return;
    $('overview-updated').textContent = '更新于 ' + fmtDateTime(data.generated_at);
    renderTrendChart();
    renderTrendTable();
    renderRegionChart();
  }

  var REGION_COLORS = [
    '#8e7cff', '#4dc9ff', '#ff7bac', '#5ce0b0', '#ffb86b', '#b57bff',
    '#6be3ff', '#ff8f6b', '#9be36b', '#e36bb5', '#73c6ff', '#ffd36b'
  ];

  function renderRegionChart() {
    var container = $('region-chart');
    var legend = $('region-legend');
    if (!container || !legend) return;
    container.textContent = '';
    legend.textContent = '';
    var data = state.overview;
    var regions = ((data && data.regions) || []).filter(function (r) {
      return r && Number(r.count) > 0;
    });
    var total = 0;
    regions.forEach(function (r) { total += Number(r.count) || 0; });
    if (!regions.length || !total) {
      container.appendChild(h('div', { class: 'chart-empty', text: '暂无地区数据' }));
      $('region-subtitle').textContent = '按近 ' + ((data && data.range_days) || state.days) + ' 天活跃安装最近一次 IP 归属省份统计';
      return;
    }
    $('region-subtitle').textContent = '按近 ' + data.range_days + ' 天活跃安装最近一次 IP 归属省份统计 · 共 ' + fmtNumber(total) + ' 台';
    var size = 220;
    var cx = 110, cy = 110, rOuter = 92, rInner = 56;
    var svg = s('svg', {
      viewBox: '0 0 ' + size + ' ' + size,
      width: size, height: size, role: 'img',
      'aria-label': '用户地区来源饼状图，共 ' + regions.length + ' 个地区'
    });
    var angle = -Math.PI / 2;
    regions.forEach(function (item, idx) {
      var value = Number(item.count) || 0;
      var frac = value / total;
      var start = angle;
      var end = angle + frac * Math.PI * 2;
      var color = REGION_COLORS[idx % REGION_COLORS.length];
      var pct = (frac * 100).toFixed(1).replace(/\.0$/, '');
      var tip = item.province + '：' + fmtNumber(value) + ' 台（' + pct + '%）';
      var d;
      if (regions.length === 1 || frac >= 0.9999) {
        d = 'M ' + cx + ' ' + (cy - rOuter) +
          ' A ' + rOuter + ' ' + rOuter + ' 0 1 1 ' + (cx - 0.01) + ' ' + (cy - rOuter) +
          ' L ' + (cx - 0.01) + ' ' + (cy - rInner) +
          ' A ' + rInner + ' ' + rInner + ' 0 1 0 ' + cx + ' ' + (cy - rInner) + ' Z';
      } else {
        var large = frac > 0.5 ? 1 : 0;
        var x1 = cx + rOuter * Math.cos(start), y1 = cy + rOuter * Math.sin(start);
        var x2 = cx + rOuter * Math.cos(end), y2 = cy + rOuter * Math.sin(end);
        var x3 = cx + rInner * Math.cos(end), y3 = cy + rInner * Math.sin(end);
        var x4 = cx + rInner * Math.cos(start), y4 = cy + rInner * Math.sin(start);
        d = 'M ' + x1 + ' ' + y1 +
          ' A ' + rOuter + ' ' + rOuter + ' 0 ' + large + ' 1 ' + x2 + ' ' + y2 +
          ' L ' + x3 + ' ' + y3 +
          ' A ' + rInner + ' ' + rInner + ' 0 ' + large + ' 0 ' + x4 + ' ' + y4 + ' Z';
      }
      var path = s('path', {
        d: d, fill: color, class: 'region-slice',
        tabindex: '0', 'aria-label': tip
      });
      path.addEventListener('pointermove', function (ev) { showTip(tip, ev.clientX, ev.clientY); });
      path.addEventListener('pointerleave', hideTip);
      path.addEventListener('focus', function () {
        var rect = path.getBoundingClientRect();
        showTip(tip, rect.left + rect.width / 2, rect.top);
      });
      path.addEventListener('blur', hideTip);
      svg.appendChild(path);
      angle = end;

      var swatch = h('span', { class: 'region-swatch' });
      swatch.style.background = color;
      legend.appendChild(h('div', { class: 'region-legend-item' },
        swatch,
        h('span', { class: 'region-legend-name', text: item.province }),
        h('span', { class: 'region-legend-value', text: fmtNumber(value) + ' 台 · ' + pct + '%' })
      ));
    });
    var totalText = s('text', { x: cx, y: cy - 2, 'text-anchor': 'middle', class: 'region-total' });
    totalText.textContent = fmtNumber(total);
    svg.appendChild(totalText);
    var totalLabel = s('text', { x: cx, y: cy + 16, 'text-anchor': 'middle', class: 'region-total-label' });
    totalLabel.textContent = '活跃安装';
    svg.appendChild(totalLabel);
    container.appendChild(svg);
  }

  var METRICS = {
    active_installs: {
      label: '活跃安装', unit: '台',
      value: function (row) { return row.active_installs; },
      tip: function (row) { return fmtNumber(row.active_installs) + ' 台'; }
    },
    new_users: {
      label: '新增用户', unit: '人',
      value: function (row) { return row.new_users; },
      tip: function (row) { return fmtNumber(row.new_users) + ' 人'; }
    },
    sessions: {
      label: '会话数', unit: '次',
      value: function (row) { return row.sessions; },
      tip: function (row) { return fmtNumber(row.sessions) + ' 次'; }
    },
    duration_seconds: {
      label: '人均使用时长', unit: '分钟',
      value: function (row) { return Math.round((row.avg_duration_seconds || 0) / 60 * 10) / 10; },
      tip: function (row) { return fmtDuration(row.avg_duration_seconds || 0) + ' / 人'; }
    }
  };

  var currentChart = null;

  function renderTrendChart() {
    var data = state.overview;
    var container = $('trend-chart');
    if (!container) return;
    container.textContent = '';
    if (!data || !data.daily || !data.daily.length) {
      container.appendChild(h('div', { class: 'chart-empty', text: '暂无数据' }));
      currentChart = null;
      return;
    }
    var metric = METRICS[state.metric] || METRICS.active_installs;
    $('chart-subtitle').textContent = '每日' + metric.label + ' · 按北京时间统计';

    var rows = data.daily;
    var labels = rows.map(function (r) { return r.date; });
    var values = rows.map(function (r) { return Number(metric.value(r)) || 0; });
    var width = Math.max(container.clientWidth || 640, 300);
    var height = 280;
    var m = { top: 18, right: 52, bottom: 30, left: 48 };
    var innerW = Math.max(width - m.left - m.right, 40);
    var innerH = height - m.top - m.bottom;

    var maxVal = Math.max.apply(null, values.concat([0]));
    var ticks = niceTicks(maxVal, 4, state.metric !== 'duration_seconds');
    var yMax = ticks[ticks.length - 1] || 1;

    function xPos(i) {
      if (values.length === 1) return m.left + innerW / 2;
      return m.left + (i / (values.length - 1)) * innerW;
    }
    function yPos(v) { return m.top + innerH - (v / yMax) * innerH; }

    var svg = s('svg', {
      viewBox: '0 0 ' + width + ' ' + height,
      width: width,
      height: height,
      role: 'img',
      tabindex: '0',
      'aria-label': '每日' + metric.label + '趋势图，共 ' + values.length + ' 天，最高 ' + fmtAxis(maxVal) + ' ' + metric.unit + '。使用左右方向键查看每日数值。'
    });

    ticks.forEach(function (tick) {
      var y = yPos(tick);
      svg.appendChild(s('line', { x1: m.left, y1: y, x2: m.left + innerW, y2: y, class: 'grid-line' }));
      var txt = s('text', { x: m.left - 8, y: y + 4, 'text-anchor': 'end', class: 'axis-text' });
      txt.textContent = fmtAxis(tick);
      svg.appendChild(txt);
    });
    svg.appendChild(s('line', {
      x1: m.left, y1: m.top + innerH, x2: m.left + innerW, y2: m.top + innerH, class: 'axis-line'
    }));

    var n = labels.length;
    var step = Math.max(1, Math.ceil(n / 6));
    var shown = {};
    for (var i = 0; i < n; i += step) shown[i] = true;
    shown[n - 1] = true;
    var keys = Object.keys(shown).map(Number).sort(function (a, b) { return a - b; });
    if (keys.length >= 3) {
      var lastGap = keys[keys.length - 1] - keys[keys.length - 2];
      if (lastGap < step * 0.6) keys.splice(keys.length - 2, 1);
    }
    keys.forEach(function (idx) {
      var label = labels[idx].slice(5);
      var x = xPos(idx);
      var anchor = 'middle';
      if (x < m.left + 14) anchor = 'start';
      if (x > m.left + innerW - 14) anchor = 'end';
      var txt = s('text', { x: x, y: height - 8, 'text-anchor': anchor, class: 'axis-text' });
      txt.textContent = label;
      svg.appendChild(txt);
    });

    var linePts = values.map(function (v, idx) { return xPos(idx) + ',' + yPos(v); });
    var areaD = 'M ' + xPos(0) + ',' + (m.top + innerH) + ' L ' +
      linePts.map(function (p) { return p.replace(',', ' '); }).join(' L ') +
      ' L ' + xPos(n - 1) + ',' + (m.top + innerH) + ' Z';
    svg.appendChild(s('path', { d: areaD, class: 'series-area' }));
    svg.appendChild(s('path', { d: 'M ' + linePts.map(function (p) { return p.replace(',', ' '); }).join(' L '), class: 'series-line' }));

    var lastX = xPos(n - 1);
    var lastY = yPos(values[n - 1]);
    svg.appendChild(s('circle', { cx: lastX, cy: lastY, r: 4, class: 'series-dot' }));
    var endTxt = s('text', {
      x: lastX + 9, y: lastY + 4, class: 'end-label',
      'text-anchor': lastX + 46 > width - 4 ? 'end' : 'start'
    });
    if (lastX + 46 > width - 4) endTxt.setAttribute('x', lastX - 9);
    endTxt.textContent = fmtAxis(values[n - 1]);
    svg.appendChild(endTxt);

    var cross = s('line', { y1: m.top, y2: m.top + innerH, class: 'crosshair', visibility: 'hidden' });
    var hoverDot = s('circle', { r: 5, class: 'series-dot', visibility: 'hidden' });
    svg.appendChild(cross);
    svg.appendChild(hoverDot);
    var overlay = s('rect', {
      x: m.left, y: m.top, width: innerW, height: innerH, fill: 'transparent', 'pointer-events': 'all'
    });
    svg.appendChild(overlay);

    var activeIdx = -1;
    function showAt(idx, clientX, clientY) {
      if (idx < 0 || idx >= n) return;
      activeIdx = idx;
      var x = xPos(idx);
      var y = yPos(values[idx]);
      cross.setAttribute('x1', x);
      cross.setAttribute('x2', x);
      cross.setAttribute('visibility', 'visible');
      hoverDot.setAttribute('cx', x);
      hoverDot.setAttribute('cy', y);
      hoverDot.setAttribute('visibility', 'visible');
      var content = [
        h('div', { class: 'tt-value' }, h('span', { class: 'tt-key' }), metric.tip(rows[idx])),
        h('div', { class: 'tt-label', text: labels[idx] + ' · ' + metric.label })
      ];
      if (clientX == null) {
        var r = svg.getBoundingClientRect();
        clientX = r.left + (x / width) * r.width;
        clientY = r.top + (y / height) * r.height;
      }
      showTip(content, clientX, clientY);
    }
    function hideActive() {
      activeIdx = -1;
      cross.setAttribute('visibility', 'hidden');
      hoverDot.setAttribute('visibility', 'hidden');
      hideTip();
    }

    overlay.addEventListener('pointermove', function (ev) {
      var rect = svg.getBoundingClientRect();
      var px = (ev.clientX - rect.left) / rect.width * width;
      var ratio = n === 1 ? 0 : (px - m.left) / innerW;
      var idx = Math.round(ratio * (n - 1));
      idx = Math.max(0, Math.min(n - 1, idx));
      showAt(idx, ev.clientX, ev.clientY);
    });
    overlay.addEventListener('pointerleave', hideActive);
    svg.addEventListener('focus', function () { showAt(activeIdx >= 0 ? activeIdx : n - 1); });
    svg.addEventListener('blur', hideActive);
    svg.addEventListener('keydown', function (ev) {
      if (ev.key === 'ArrowLeft' || ev.key === 'ArrowRight') {
        ev.preventDefault();
        var next = activeIdx < 0 ? n - 1 : activeIdx + (ev.key === 'ArrowRight' ? 1 : -1);
        next = Math.max(0, Math.min(n - 1, next));
        showAt(next);
      } else if (ev.key === 'Escape') {
        hideActive();
      }
    });

    container.appendChild(svg);
    currentChart = { rerender: renderTrendChart };
  }

  function niceTicks(maxVal, count, integerOnly) {
    if (!(maxVal > 0)) return [0, 1];
    var rough = maxVal / count;
    var mag = Math.pow(10, Math.floor(Math.log10(rough)));
    var candidates = [1, 2, 2.5, 5, 10];
    var step = 10 * mag;
    for (var i = 0; i < candidates.length; i++) {
      if (candidates[i] * mag >= rough) { step = candidates[i] * mag; break; }
    }
    if (integerOnly) step = Math.max(1, Math.ceil(step));
    else if (step <= 0) step = 1;
    var top = Math.ceil(maxVal / step) * step;
    var ticks = [];
    for (var v = 0; v <= top + step * 0.001 && ticks.length < 12; v += step) {
      ticks.push(Math.round(v * 100) / 100);
    }
    if (ticks.length < 2) ticks = [0, 1];
    return ticks;
  }

  function renderTrendTable() {
    var data = state.overview;
    var table = $('trend-table');
    if (!table) return;
    table.textContent = '';
    var thead = h('thead', {}, h('tr', {},
      h('th', { text: '日期' }),
      h('th', { class: 'num', text: '活跃安装' }),
      h('th', { class: 'num', text: '新增用户' }),
      h('th', { class: 'num', text: '会话数' }),
      h('th', { class: 'num', text: '人均使用时长' }),
      h('th', { class: 'num', text: '问卷回复' })
    ));
    var tbody = h('tbody', {});
    (data.daily || []).forEach(function (row) {
      tbody.appendChild(h('tr', {},
        h('td', { text: row.date }),
        h('td', { class: 'num', text: row.active_installs }),
        h('td', { class: 'num', text: row.new_users }),
        h('td', { class: 'num', text: row.sessions }),
        h('td', { class: 'num', text: fmtDuration(row.avg_duration_seconds || 0) }),
        h('td', { class: 'num', text: row.survey_responses })
      ));
    });
    table.appendChild(thead);
    table.appendChild(tbody);
  }

  Array.prototype.forEach.call(document.querySelectorAll('.seg[data-days]'), function (btn) {
    btn.addEventListener('click', function () {
      if (state.days === Number(btn.dataset.days)) return;
      state.days = Number(btn.dataset.days);
      Array.prototype.forEach.call(document.querySelectorAll('.seg[data-days]'), function (b) {
        b.classList.toggle('is-active', b === btn);
      });
      loadOverview();
    });
  });

  Array.prototype.forEach.call(document.querySelectorAll('.seg[data-metric]'), function (btn) {
    btn.addEventListener('click', function () {
      state.metric = btn.dataset.metric;
      Array.prototype.forEach.call(document.querySelectorAll('.seg[data-metric]'), function (b) {
        b.classList.toggle('is-active', b === btn);
      });
      hideTip();
      renderTrendChart();
    });
  });

  $('trend-table-toggle').addEventListener('click', function () {
    state.trendTableOpen = !state.trendTableOpen;
    $('trend-table-wrap').hidden = !state.trendTableOpen;
    this.setAttribute('aria-expanded', state.trendTableOpen ? 'true' : 'false');
    this.textContent = state.trendTableOpen ? '收起数据表' : '数据表';
  });

  $('refresh-btn').addEventListener('click', function () { loadOverview(true); });

  var resizeTimer = null;
  window.addEventListener('resize', function () {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(function () {
      if (state.tab === 'overview' && currentChart && !$('tab-overview').hidden) {
        hideTip();
        renderTrendChart();
      }
    }, 180);
  });

  // ---------- 用户管理（youdazi 风格） ----------
  function loadUsers() {
    var q = '?page=' + state.usersPage + '&size=' + state.usersSize +
      (state.userKeyword ? '&keyword=' + encodeURIComponent(state.userKeyword) : '');
    return api('/admin/users' + q).then(function (data) {
      state.users = data.records || [];
      state.usersTotal = data.total || 0;
      state.usersPage = data.current || state.usersPage;
      renderUsers();
    }).catch(handleError);
  }

  function statusBadges(u) {
    var pills = [];
    if (u.banned) pills.push(h('span', { class: 'ad-pill ad-pill-banned', text: '已封禁' }));
    if (u.mutedUntil && u.mutedUntil * 1000 > Date.now()) pills.push(h('span', { class: 'ad-pill ad-pill-muted', text: '禁言中' }));
    if (!pills.length) pills.push(h('span', { class: 'ad-pill ad-pill-on', text: '正常' }));
    return pills;
  }

  function renderUsers() {
    var wrap = $('users-table-wrap');
    wrap.textContent = '';
    $('users-sub').textContent = '共 ' + state.usersTotal + ' 个用户';
    var totalPages = Math.max(1, Math.ceil(state.usersTotal / state.usersSize));
    $('users-page').textContent = '第 ' + state.usersPage + ' / ' + totalPages + ' 页 · 共 ' + state.usersTotal + ' 条';
    $('users-prev').disabled = state.usersPage <= 1;
    $('users-next').disabled = state.usersPage >= totalPages;

    var table = h('table', { class: 'data-table' });
    table.appendChild(h('thead', {}, h('tr', {},
      h('th', { text: 'ID' }),
      h('th', { text: '用户' }),
      h('th', { text: '昵称' }),
      h('th', { text: '邮箱' }),
      h('th', { text: '角色' }),
      h('th', { text: '状态' }),
      h('th', { text: '注册时间' }),
      h('th', { text: '最后登录' }),
      h('th', { text: '操作' })
    )));
    var tbody = h('tbody', {});
    if (!state.users.length) {
      tbody.appendChild(h('tr', { class: 'empty-row' }, h('td', { colspan: '9', text: '暂无匹配用户' })));
    }
    var me = state.adminUser || {};
    state.users.forEach(function (u) {
      var avatar = h('span', { class: 'user-avatar-sm' });
      applyAvatar(avatar, u, '13px');
      var isSelf = me.id === u.id;
      var isLevel1 = u.role === 1;
      var actions = h('div', { class: 'actions-cell' });
      actions.appendChild(h('button', {
        class: 'action-btn primary', type: 'button', text: '详情',
        onclick: function () { openUserDetail(u.id); }
      }));
      actions.appendChild(h('button', {
        class: 'action-btn', type: 'button', text: u.banned ? '解封' : '封禁',
        onclick: function () { userAction(u, u.banned ? 'unban' : 'ban', this); }
      }));
      var muted = u.mutedUntil && u.mutedUntil * 1000 > Date.now();
      actions.appendChild(h('button', {
        class: 'action-btn', type: 'button', text: muted ? '解除禁言' : '禁言',
        onclick: function () { userAction(u, muted ? 'unmute' : 'mute', this); }
      }));
      if (u.role === 0) {
        actions.appendChild(h('button', {
          class: 'action-btn', type: 'button', text: '设为管理',
          onclick: function () { userAction(u, 'set-admin', this); }
        }));
      } else if (u.role === 2) {
        actions.appendChild(h('button', {
          class: 'action-btn', type: 'button', text: '取消管理',
          onclick: function () { userAction(u, 'remove-admin', this); }
        }));
      }
      if (!isLevel1 && !isSelf) {
        actions.appendChild(h('button', {
          class: 'action-btn danger', type: 'button', text: '删除',
          onclick: function () { userAction(u, 'delete', this, true); }
        }));
      } else {
        actions.appendChild(h('button', {
          class: 'action-btn danger', type: 'button', text: '删除', disabled: true,
          title: isSelf ? '不能删除自己' : '不能删除一级管理员'
        }));
      }
      tbody.appendChild(h('tr', {},
        h('td', { class: 'num', text: '#' + u.id }),
        h('td', {}, h('div', { class: 'user-cell' }, avatar, h('span', { text: u.username }))),
        h('td', { text: u.nickname || '—' }),
        h('td', { text: u.email || '—' }),
        h('td', {}, h('span', { class: 'ad-pill ' + roleClass(u.role), text: roleText(u.role) })),
        h('td', {}, statusBadges(u)),
        h('td', { text: fmtDateTime(u.createdAt) }),
        h('td', { text: fmtDateTime(u.lastActiveAt) }),
        h('td', {}, actions)
      ));
    });
    table.appendChild(tbody);
    wrap.appendChild(table);
  }

  function userAction(u, action, btn, needConfirm) {
    if (needConfirm && !window.confirm('确定删除用户「' + (u.nickname || u.username) + '」吗？此操作不可恢复。')) return;
    if (btn) btn.disabled = true;
    var path = '/admin/users/' + u.id + '/' + action + (action === 'mute' ? '?hours=24' : '');
    api(path, { method: 'POST' }).then(function (data) {
      toast((data && data.message) || '操作成功');
      return loadUsers().then(function () {
        loadOverview();
        if (action === 'delete') {
          closeUserDetail();
        } else if (!$('user-detail-modal').hidden && state.detailUserId) {
          openUserDetail(state.detailUserId);
        }
      });
    }).catch(function (err) {
      if (btn) btn.disabled = false;
      handleError(err);
    });
  }

  var userSearchTimer = null;
  function doUserSearch() {
    state.userKeyword = $('user-search').value.trim();
    state.usersPage = 1;
    loadUsers();
  }
  $('user-search-btn').addEventListener('click', doUserSearch);
  $('user-reset-btn').addEventListener('click', function () {
    $('user-search').value = '';
    doUserSearch();
  });
  $('user-search').addEventListener('keyup', function (e) {
    if (e.key === 'Enter') doUserSearch();
  });
  $('users-prev').addEventListener('click', function () {
    if (state.usersPage <= 1) return;
    state.usersPage -= 1;
    loadUsers();
  });
  $('users-next').addEventListener('click', function () {
    var totalPages = Math.max(1, Math.ceil(state.usersTotal / state.usersSize));
    if (state.usersPage >= totalPages) return;
    state.usersPage += 1;
    loadUsers();
  });

  function openUserDetail(userId) {
    state.detailUserId = userId;
    Promise.all([
      api('/admin/users/' + userId),
      api('/admin/users/' + userId + '/usage?days=14').catch(function () { return null; })
    ]).then(function (results) {
      renderUserDetail(results[0], results[1]);
      $('user-detail-modal').hidden = false;
    }).catch(handleError);
  }

  function closeUserDetail() {
    $('user-detail-modal').hidden = true;
    state.detailUserId = null;
  }
  $('user-detail-close').addEventListener('click', closeUserDetail);
  $('user-detail-modal').addEventListener('click', function (e) {
    if (e.target === this) closeUserDetail();
  });
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape' && !$('user-detail-modal').hidden) closeUserDetail();
  });

  function renderUserDetail(u, usage) {
    var body = $('user-detail-body');
    body.textContent = '';
    var avatar = h('div', { class: 'detail-avatar' });
    applyAvatar(avatar, u, '24px');
    var hero = h('div', { class: 'detail-hero' },
      avatar,
      h('div', { class: 'detail-hero-info' },
        h('h3', {},
          h('span', { text: u.nickname || u.username }),
          h('span', { class: 'ad-pill ' + roleClass(u.role), text: roleText(u.role) }),
          statusBadges(u)
        ),
        h('p', { text: '@' + u.username + ' · ID ' + u.id + (u.email ? ' · ' + u.email : '') })
      )
    );
    var genderText = u.gender === 1 ? '男' : u.gender === 2 ? '女' : '保密';
    var items = [
      ['用户名', u.username || '—'],
      ['昵称', u.nickname || '—'],
      ['邮箱', u.email || '—'],
      ['邮箱验证', u.emailVerified ? '已验证' : '未验证'],
      ['性别', genderText],
      ['年龄', u.age ? String(u.age) : '保密'],
      ['注册时间', fmtDateTime(u.createdAt)],
      ['最近登录', fmtDateTime(u.lastActiveAt)],
      ['禁言截止', u.mutedUntil ? fmtDateTime(u.mutedUntil) : '—'],
      ['个人简介', u.description || '—']
    ];
    var grid = h('div', { class: 'info-grid' });
    items.forEach(function (pair) {
      grid.appendChild(h('div', { class: 'info-item' + (pair[0] === '个人简介' ? ' wide' : '') },
        h('span', { text: pair[0] }),
        h('p', { text: pair[1] })
      ));
    });
    var muted = u.mutedUntil && u.mutedUntil * 1000 > Date.now();
    var me = state.adminUser || {};
    var isSelf = me.id === u.id;
    var actions = h('div', { class: 'detail-actions' },
      h('button', { class: 'action-btn', type: 'button', text: u.banned ? '解封' : '封禁',
        onclick: function () { userAction(u, u.banned ? 'unban' : 'ban', this); } }),
      h('button', { class: 'action-btn', type: 'button', text: muted ? '解除禁言' : '禁言 24h',
        onclick: function () { userAction(u, muted ? 'unmute' : 'mute', this); } })
    );
    if (u.role === 0) {
      actions.appendChild(h('button', { class: 'action-btn', type: 'button', text: '设为管理员',
        onclick: function () { userAction(u, 'set-admin', this); } }));
    } else if (u.role === 2) {
      actions.appendChild(h('button', { class: 'action-btn', type: 'button', text: '取消管理员',
        onclick: function () { userAction(u, 'remove-admin', this); } }));
    }
    actions.appendChild(h('button', {
      class: 'action-btn danger', type: 'button', text: '删除用户',
      disabled: u.role === 1 || isSelf,
      title: u.role === 1 ? '不能删除一级管理员' : (isSelf ? '不能删除自己' : ''),
      onclick: function () { userAction(u, 'delete', this, true); }
    }));
    body.appendChild(hero);
    body.appendChild(grid);
    body.appendChild(renderUserUsage(usage));
    body.appendChild(actions);
  }

  function renderUserUsage(usage) {
    var section = h('div', { class: 'usage-section' });
    section.appendChild(h('h3', { class: 'detail-section-title', text: '使用情况' }));
    if (!usage || !usage.summary) {
      section.appendChild(h('p', { class: 'acc-muted small', text: '使用数据加载失败' }));
      return section;
    }
    var s = usage.summary;
    if (!s.sessions) {
      section.appendChild(h('p', {
        class: 'acc-muted small',
        text: '该用户暂无使用记录（登录 App 并保持使用后会产生心跳统计）。'
      }));
      return section;
    }
    var tiles = [
      ['累计使用时长', fmtDuration(s.duration_seconds)],
      ['会话次数', fmtNumber(s.sessions) + ' 次'],
      ['平均每次', fmtDuration(s.avg_session_seconds)],
      ['活跃天数', fmtNumber(s.active_days) + ' 天'],
      ['最近使用', fmtDateTime(s.last_used_at)],
      ['最近 IP', s.last_ip || '—'],
      ['最近 IP 省份', s.last_ip_province || '—']
    ];
    var statGrid = h('div', { class: 'usage-stat-grid' });
    tiles.forEach(function (t) {
      statGrid.appendChild(h('div', { class: 'usage-stat' },
        h('span', { class: 'usage-stat-label', text: t[0] }),
        h('strong', { class: 'usage-stat-value', text: t[1] })
      ));
    });
    section.appendChild(statGrid);

    var daily = usage.daily || [];
    var maxDur = 0;
    daily.forEach(function (d) { if (d.duration_seconds > maxDur) maxDur = d.duration_seconds; });
    var chart = h('div', { class: 'usage-chart' });
    chart.appendChild(h('div', { class: 'usage-chart-head' },
      h('span', { class: 'usage-chart-title', text: '近 ' + usage.range_days + ' 天使用时长' }),
      h('span', {
        class: 'acc-muted small',
        text: '合计 ' + fmtDuration(s.range_duration_seconds) + ' · ' + s.range_sessions + ' 次会话'
      })
    ));
    var bars = h('div', { class: 'usage-bars' });
    daily.forEach(function (d, idx) {
      var pct = maxDur > 0 ? Math.max(d.duration_seconds / maxDur * 100, d.duration_seconds > 0 ? 3 : 0) : 0;
      var tip = d.date + '：' + fmtDuration(d.duration_seconds) + ' · ' + d.sessions + ' 次';
      var fill = h('div', { class: 'usage-bar-fill' });
      fill.style.height = pct + '%';
      var showDay = idx === 0 || idx === daily.length - 1 || idx % Math.max(1, Math.ceil(daily.length / 5)) === 0;
      bars.appendChild(h('div', {
        class: 'usage-bar-col', tabindex: '0', 'data-tooltip': tip, 'aria-label': tip
      },
        h('div', { class: 'usage-bar-track' }, fill),
        h('span', { class: 'usage-bar-day', text: showDay ? d.date.slice(5) : '' })
      ));
    });
    chart.appendChild(bars);
    section.appendChild(chart);

    if (usage.versions && usage.versions.length) {
      var verLine = usage.versions.map(function (v) {
        return v.version + ' × ' + v.sessions + '（' + fmtDuration(v.duration_seconds) + '）';
      }).join(' · ');
      section.appendChild(h('p', { class: 'usage-version-line', text: '版本分布：' + verLine }));
    }

    var recent = usage.recent_sessions || [];
    if (recent.length) {
      var table = h('table', { class: 'data-table usage-table' });
      table.appendChild(h('thead', {}, h('tr', {},
        h('th', { text: '开始时间' }),
        h('th', { text: '最后活跃' }),
        h('th', { text: '时长' }),
        h('th', { text: '版本 / 平台' }),
        h('th', { text: 'IP' }),
        h('th', { text: 'IP 省份' })
      )));
      var tbody = h('tbody', {});
      recent.slice(0, 10).forEach(function (r) {
        tbody.appendChild(h('tr', {},
          h('td', { text: fmtDateTime(r.started_at) }),
          h('td', { text: fmtDateTime(r.last_seen_at) }),
          h('td', { text: fmtDuration(r.duration_seconds) }),
          h('td', { text: (r.app_version || '未知') + ' · ' + (r.platform || '—') }),
          h('td', { text: r.ip || '—' }),
          h('td', { text: r.ip_province || '—' })
        ));
      });
      table.appendChild(tbody);
      section.appendChild(h('p', { class: 'usage-table-title', text: '最近使用记录' + (recent.length > 10 ? '（显示最近 10 条）' : '') }));
      section.appendChild(h('div', { class: 'table-wrap' }, table));
    }
    return section;
  }

  // ---------- 问卷 ----------
  function loadSurveys() {
    return api('/admin/surveys').then(function (data) {
      state.surveys = data.surveys || [];
      renderSurveySelect();
      if (!state.surveys.length) {
        state.surveyId = null;
        $('survey-summary').textContent = '';
        $('survey-summary').appendChild(h('div', { class: 'survey-empty', text: '暂无问卷' }));
        $('survey-responses-wrap').textContent = '';
        $('survey-status').textContent = '';
        $('survey-toggle-active').hidden = true;
        $('survey-export').hidden = true;
        return;
      }
      var exists = state.surveys.some(function (srv) { return srv.id === state.surveyId; });
      if (!exists) state.surveyId = state.surveys[0].id;
      $('survey-select').value = String(state.surveyId);
      return loadSurveyDetail();
    }).catch(handleError);
  }

  function renderSurveySelect() {
    var sel = $('survey-select');
    sel.textContent = '';
    state.surveys.forEach(function (srv) {
      sel.appendChild(h('option', { value: String(srv.id), text: '#' + srv.id + ' ' + srv.title }));
    });
  }

  function currentSurvey() {
    return state.surveys.filter(function (srv) { return srv.id === state.surveyId; })[0] || null;
  }

  function loadSurveyDetail() {
    var id = state.surveyId;
    if (id == null) return Promise.resolve();
    $('survey-summary').classList.add('loading');
    return Promise.all([
      api('/admin/surveys/' + id + '/summary'),
      api('/admin/surveys/' + id + '/responses?limit=1000')
    ]).then(function (results) {
      state.surveySummary = results[0];
      state.surveyResponses = results[1];
      renderSurvey();
    }).catch(handleError).finally(function () {
      $('survey-summary').classList.remove('loading');
    });
  }

  function typeLabel(type) {
    return { single: '单选', multi: '多选', text: '文本', rating: '评分' }[type] || type;
  }

  function renderBars(counts, total, isRating) {
    var entries = Object.keys(counts || {}).map(function (k) { return { key: k, value: Number(counts[k]) || 0 }; });
    if (isRating) entries.sort(function (a, b) { return Number(a.key) - Number(b.key); });
    var max = 0;
    entries.forEach(function (e) { if (e.value > max) max = e.value; });
    var topMarked = false;
    var list = h('div', { class: 'bar-list' });
    entries.forEach(function (e) {
      var pct = total > 0 ? Math.round(e.value / total * 1000) / 10 : 0;
      var label = isRating ? e.key + ' 分' : e.key;
      var tipText = label + '：' + e.value + ' 票（' + pct + '%）';
      var isTop = !isRating && !topMarked && max > 0 && e.value === max;
      if (isTop) topMarked = true;
      var fill = h('div', { class: 'bar-fill' });
      if (max > 0 && e.value > 0) fill.style.width = Math.max((e.value / max) * 100, 1.5) + '%';
      var rail = h('div', { class: 'bar-rail' }, fill);
      var labelWrap = h('div', { class: 'bar-label' },
        h('span', { text: label }),
        isTop ? h('span', { class: 'bar-top-tag', text: '最多' }) : null
      );
      list.appendChild(h('div', {
        class: 'bar-row' + (isTop ? ' is-top' : ''), tabindex: '0', 'aria-label': tipText, 'data-tooltip': tipText
      },
        labelWrap,
        h('div', { class: 'bar-track' },
          rail,
          h('span', { class: 'bar-value', text: String(e.value) }),
          h('span', { class: 'bar-percent', text: pct + '%' })
        )
      ));
    });
    return list;
  }

  function surveyInsight(q) {
    if (q.type === 'single' || q.type === 'multi') {
      var counts = q.counts || {};
      var topKey = null;
      var topVal = -1;
      Object.keys(counts).forEach(function (k) {
        var v = Number(counts[k]) || 0;
        if (v > topVal) { topVal = v; topKey = k; }
      });
      if (topKey === null || topVal <= 0) {
        return { label: q.title, value: '暂无回答', sub: q.answered + ' 人作答' };
      }
      var pct = q.answered > 0 ? Math.round(topVal / q.answered * 1000) / 10 : 0;
      return {
        label: q.title,
        value: topKey,
        sub: (q.type === 'multi' ? '最受欢迎 · ' : '最多选择 · ') + topVal + ' 票（' + pct + '%）'
      };
    }
    if (q.type === 'rating') {
      return {
        label: q.title,
        value: q.average != null ? String(q.average) : '—',
        sub: q.answered + ' 人评分'
      };
    }
    return {
      label: q.title,
      value: q.answered + ' 条',
      sub: '文字回答'
    };
  }

  function collectTextAnswers(questionId) {
    var out = [];
    var resp = state.surveyResponses && state.surveyResponses.responses;
    if (resp && resp.length) {
      resp.forEach(function (r) {
        var v = r.answers && r.answers[questionId];
        if (typeof v === 'string' && v.trim()) {
          out.push({
            text: v.trim(),
            time: r.created_at,
            who: r.user_id ? ('用户 #' + r.user_id) : '匿名'
          });
        }
      });
      return out;
    }
    var q = state.surveySummary.questions.filter(function (x) { return x.id === questionId; })[0];
    (q && q.sample ? q.sample : []).forEach(function (t) { out.push({ text: t }); });
    return out;
  }

  function renderSurvey() {
    var survey = currentSurvey();
    var summary = state.surveySummary;
    if (!survey || !summary) return;

    var status = $('survey-status');
    status.textContent = survey.active ? '进行中' : '已关闭';
    status.className = 'ad-pill ' + (survey.active ? 'ad-pill-on' : 'ad-pill-off');
    var toggleBtn = $('survey-toggle-active');
    toggleBtn.hidden = false;
    toggleBtn.textContent = survey.active ? '关闭问卷' : '开启问卷';
    $('survey-export').hidden = false;

    var responses = (state.surveyResponses && state.surveyResponses.responses) || [];
    var loggedCount = 0;
    var anonCount = 0;
    var latestTs = null;
    responses.forEach(function (r) {
      if (r.user_id) loggedCount += 1; else anonCount += 1;
      if (!latestTs || r.created_at > latestTs) latestTs = r.created_at;
    });
    var wrap = $('survey-summary');
    wrap.textContent = '';
    var overview = h('div', { class: 'admin-card survey-overview-card' },
      h('div', { class: 'card-head' },
        h('div', {},
          h('h2', { text: summary.title }),
          h('p', { class: 'card-sub', text: '创建于 ' + fmtDateTime(survey.created_at) + ' · 共 ' + summary.questions.length + ' 题' })
        )
      ),
      survey.description ? h('p', { class: 'acc-muted survey-desc', text: survey.description }) : null
    );
    var statGrid = h('div', { class: 'survey-stat-grid' });
    [
      ['总回复', fmtNumber(summary.total_responses), '份'],
      ['登录用户', fmtNumber(loggedCount), '份'],
      ['匿名提交', fmtNumber(anonCount), '份'],
      ['最近提交', latestTs ? fmtDateTime(latestTs) : '—', '']
    ].forEach(function (st) {
      statGrid.appendChild(h('div', { class: 'survey-stat' },
        h('span', { class: 'survey-stat-label', text: st[0] }),
        h('strong', { class: 'survey-stat-value' },
          h('span', { text: st[1] }),
          st[2] ? h('small', { text: ' ' + st[2] }) : null
        )
      ));
    });
    overview.appendChild(statGrid);
    if (summary.total_responses > 0) {
      var insights = h('div', { class: 'insight-grid' });
      summary.questions.forEach(function (q) {
        var ins = surveyInsight(q);
        insights.appendChild(h('div', { class: 'insight-card' },
          h('span', { class: 'insight-label', text: ins.label }),
          h('strong', { class: 'insight-value', text: ins.value }),
          h('span', { class: 'insight-sub', text: ins.sub })
        ));
      });
      overview.appendChild(insights);
    } else {
      wrap.appendChild(h('div', { class: 'survey-empty', text: '还没有人提交问卷。' }));
    }
    wrap.appendChild(overview);

    if (summary.questions.length) {
      summary.questions.forEach(function (q, idx) {
        var card = h('div', { class: 'admin-card question-card' });
        var answeredPct = summary.total_responses > 0
          ? Math.round(q.answered / summary.total_responses * 1000) / 10 : 0;
        card.appendChild(h('div', { class: 'q-head' },
          h('span', { class: 'q-index', text: idx + 1 }),
          h('span', { class: 'q-title', text: q.title }),
          h('span', { class: 'q-ad-pill', text: typeLabel(q.type) }),
          h('span', { class: 'q-meta', text: '已答 ' + q.answered + ' / ' + summary.total_responses + '（' + answeredPct + '%）' })
        ));
        if (q.type === 'single' || q.type === 'multi') {
          if (q.type === 'multi') {
            card.appendChild(h('p', { class: 'q-note', text: '多选题，百分比按作答人数计算。' }));
          }
          card.appendChild(renderBars(q.counts, q.answered, false));
        } else if (q.type === 'rating') {
          if (q.average != null) {
            card.appendChild(h('div', { class: 'rating-avg' },
              h('strong', { text: String(q.average) }),
              h('span', { class: 'acc-muted small', text: '平均分 · ' + q.answered + ' 人评分' })
            ));
          }
          card.appendChild(renderBars(q.counts, q.answered, true));
        } else {
          var texts = collectTextAnswers(q.id);
          if (!texts.length) {
            card.appendChild(h('div', { class: 'acc-muted small', text: '暂无文字回答' }));
          } else {
            var list = h('ul', { class: 'text-answers' });
            texts.forEach(function (item) {
              list.appendChild(h('li', {},
                h('div', { class: 'text-answer-body', text: item.text }),
                item.time ? h('div', { class: 'acc-muted small', style: 'margin-top:6px', text: fmtDateTime(item.time) + (item.who ? ' · ' + item.who : '') }) : null
              ));
            });
            card.appendChild(list);
          }
        }
        wrap.appendChild(card);
      });
    }

    renderSurveyResponses();
  }

  function renderSurveyResponses() {
    var survey = currentSurvey();
    var data = state.surveyResponses;
    var wrap = $('survey-responses-wrap');
    wrap.textContent = '';
    $('survey-responses-sub').textContent = data ? ('共 ' + data.total + ' 条' + (data.total > data.responses.length ? '，当前显示最近 ' + data.responses.length + ' 条' : '') + ' · 最新提交在前') : '';
    var responses = (data && data.responses) || [];
    if (!responses.length) {
      wrap.appendChild(h('div', { class: 'survey-empty', text: '暂无回复' }));
      return;
    }
    var questions = survey && survey.questions ? survey.questions : [];
    var list = h('div', { class: 'response-list' });
    responses.forEach(function (r) {
      var identity = r.user_id
        ? ('用户 #' + r.user_id)
        : ('匿名用户 · ' + (r.install_id ? r.install_id.slice(0, 12) : '—'));
      var head = h('div', { class: 'response-head' },
        h('span', { class: 'response-avatar', text: r.user_id ? 'U' : '匿' }),
        h('div', { class: 'response-meta' },
          h('strong', { text: identity }),
          h('span', { class: 'acc-muted small', text: fmtDateTime(r.created_at) + ' · IP ' + (r.ip || '—') })
        )
      );
      var answers = h('div', { class: 'response-answers' });
      var answeredCount = 0;
      questions.forEach(function (q) {
        var v = r.answers ? r.answers[q.id] : null;
        if (v == null || v === '' || (Array.isArray(v) && !v.length)) return;
        answeredCount += 1;
        var answerNode;
        if (Array.isArray(v)) {
          answerNode = h('div', { class: 'ra-chips' }, v.map(function (x) {
            return h('span', { class: 'ra-chip', text: String(x) });
          }));
        } else if (q.type === 'rating') {
          answerNode = h('span', { class: 'ra-chip', text: String(v) + ' 分' });
        } else if (q.type === 'text') {
          answerNode = h('span', { class: 'ra-text', text: String(v) });
        } else {
          answerNode = h('span', { class: 'ra-chip', text: String(v) });
        }
        answers.appendChild(h('div', { class: 'response-answer' },
          h('span', { class: 'ra-q', text: q.title }),
          answerNode
        ));
      });
      if (!answeredCount) {
        answers.appendChild(h('span', { class: 'acc-muted small', text: '未作答' }));
      }
      list.appendChild(h('div', { class: 'response-card' }, head, answers));
    });
    wrap.appendChild(list);
  }

  $('survey-select').addEventListener('change', function () {
    state.surveyId = Number(this.value);
    loadSurveyDetail();
  });

  $('survey-toggle-active').addEventListener('click', function () {
    var survey = currentSurvey();
    if (!survey) return;
    var btn = this;
    btn.disabled = true;
    api('/admin/surveys/' + survey.id, { method: 'PATCH', body: { active: !survey.active } })
      .then(function () {
        toast(survey.active ? '问卷已关闭' : '问卷已开启');
        return loadSurveys();
      }).catch(handleError).finally(function () { btn.disabled = false; });
  });

  $('survey-export').addEventListener('click', function () {
    var survey = currentSurvey();
    var data = state.surveyResponses;
    if (!survey || !data) return;
    var questions = survey.questions || [];
    var rows = [['id', '提交时间', '用户ID', '匿名安装ID', 'IP'].concat(
      questions.map(function (q) { return q.title; })
    )];
    data.responses.forEach(function (r) {
      var line = [r.id, fmtDateTime(r.created_at), r.user_id || '', r.install_id || '', r.ip || ''];
      questions.forEach(function (q) {
        var v = r.answers ? r.answers[q.id] : '';
        if (Array.isArray(v)) v = v.join(' | ');
        line.push(v == null ? '' : v);
      });
      rows.push(line);
    });
    var csv = '﻿' + rows.map(function (line) {
      return line.map(function (cell) {
        var str = String(cell == null ? '' : cell);
        if (/[",\n\r]/.test(str)) str = '"' + str.replace(/"/g, '""') + '"';
        return str;
      }).join(',');
    }).join('\r\n');
    var blob = new Blob([csv], { type: 'text/csv;charset=utf-8' });
    var url = URL.createObjectURL(blob);
    var a = h('a', { href: url, download: 'survey-' + survey.id + '-' + new Date().toISOString().slice(0, 10) + '.csv' });
    document.body.appendChild(a);
    a.click();
    document.body.removeChild(a);
    setTimeout(function () { URL.revokeObjectURL(url); }, 1000);
    toast('已导出 ' + data.responses.length + ' 条回复');
  });

  // ---------- 公告 ----------
  function loadAnnouncements() {
    return api('/admin/announcements').then(function (data) {
      state.announcements = data.announcements || [];
      renderAnnouncements();
    }).catch(handleError);
  }

  function announceMeta(a) {
    var parts = [];
    parts.push('发布 ' + fmtDateTime(a.created_at));
    if (a.platform) parts.push('平台 ' + a.platform);
    if (a.min_version || a.max_version) {
      parts.push('版本 ' + (a.min_version || '不限') + ' ~ ' + (a.max_version || '不限'));
    }
    if (a.start_at) parts.push('开始 ' + fmtDateTime(a.start_at));
    if (a.end_at) parts.push('结束 ' + fmtDateTime(a.end_at));
    return parts.join(' · ');
  }

  function levelLabel(level) {
    return { info: '普通', important: '重要', maintenance: '维护' }[level] || level;
  }

  function renderAnnouncements() {
    var list = $('announce-list');
    list.textContent = '';
    if (!state.announcements.length) {
      list.appendChild(h('div', { class: 'survey-empty', text: '还没有公告' }));
      return;
    }
    state.announcements.forEach(function (a) {
      list.appendChild(h('div', { class: 'announce-item' + (a.active ? '' : ' is-off') },
        h('div', { class: 'announce-top' },
          h('span', { class: 'announce-title', text: a.title }),
          h('span', { class: 'ad-pill ad-pill-' + a.level, text: levelLabel(a.level) }),
          h('span', { class: 'ad-pill ' + (a.active ? 'ad-pill-on' : 'ad-pill-off'), text: a.active ? '生效中' : '已下线' }),
          a.pinned ? h('span', { class: 'ad-pill', text: '置顶' }) : null
        ),
        h('div', { class: 'announce-body', text: a.body }),
        h('div', { class: 'announce-meta', text: announceMeta(a) }),
        h('div', { class: 'announce-actions' },
          h('button', {
            class: 'btn btn--ghost btn--sm', type: 'button',
            text: a.active ? '下线' : '上线',
            onclick: function () { toggleAnnouncement(a, this); }
          }),
          h('button', {
            class: 'btn btn--ghost btn--sm', type: 'button', text: '删除',
            onclick: function () { deleteAnnouncement(a, this); }
          })
        )
      ));
    });
  }

  function toggleAnnouncement(a, btn) {
    btn.disabled = true;
    api('/admin/announcements/' + a.id, { method: 'PATCH', body: { active: !a.active } })
      .then(function () {
        toast(a.active ? '公告已下线' : '公告已上线');
        return loadAnnouncements();
      }).catch(handleError).finally(function () { btn.disabled = false; });
  }

  function deleteAnnouncement(a, btn) {
    if (!window.confirm('确定删除公告「' + a.title + '」吗？此操作不可恢复。')) return;
    btn.disabled = true;
    api('/admin/announcements/' + a.id, { method: 'DELETE' }).then(function () {
      toast('公告已删除');
      return loadAnnouncements();
    }).catch(handleError).finally(function () { btn.disabled = false; });
  }

  function datetimeLocalToUnix(value) {
    if (!value) return null;
    var ms = new Date(value).getTime();
    if (!isFinite(ms)) return null;
    return Math.floor(ms / 1000);
  }

  $('announce-form').addEventListener('submit', function (e) {
    e.preventDefault();
    var form = e.target;
    var errEl = $('announce-error');
    errEl.hidden = true;
    var fd = new FormData(form);
    var body = {
      title: String(fd.get('title') || '').trim(),
      body: String(fd.get('body') || '').trim(),
      level: String(fd.get('level') || 'info'),
      pinned: !!form.pinned.checked
    };
    var platform = String(fd.get('platform') || '');
    if (platform) body.platform = platform;
    var minV = String(fd.get('min_version') || '').trim();
    var maxV = String(fd.get('max_version') || '').trim();
    if (minV) body.min_version = minV;
    if (maxV) body.max_version = maxV;
    var startAt = datetimeLocalToUnix(fd.get('start_at'));
    var endAt = datetimeLocalToUnix(fd.get('end_at'));
    if (startAt != null) body.start_at = startAt;
    if (endAt != null) body.end_at = endAt;
    if (!body.title || !body.body) {
      errEl.textContent = '请填写标题和正文';
      errEl.hidden = false;
      return;
    }
    var btn = $('announce-submit');
    btn.disabled = true;
    api('/admin/announcements', { method: 'POST', body: body }).then(function () {
      toast('公告已发布');
      form.reset();
      return loadAnnouncements();
    }).catch(function (err) {
      errEl.textContent = (err && err.message) || '发布失败';
      errEl.hidden = false;
    }).finally(function () { btn.disabled = false; });
  });

  // ---------- 共享 tooltip 事件 ----------
  document.addEventListener('pointermove', function (ev) {
    var target = ev.target && ev.target.closest ? ev.target.closest('[data-tooltip]') : null;
    if (target) tipFromTarget(target);
  });
  document.addEventListener('pointerout', function (ev) {
    var from = ev.target && ev.target.closest ? ev.target.closest('[data-tooltip]') : null;
    if (from && !(ev.relatedTarget && from.contains(ev.relatedTarget))) hideTip();
  });
  document.addEventListener('focusin', function (ev) {
    var target = ev.target && ev.target.closest ? ev.target.closest('[data-tooltip]') : null;
    if (target) tipFromTarget(target);
  });
  document.addEventListener('focusout', function (ev) {
    if (ev.target && ev.target.closest && ev.target.closest('[data-tooltip]')) hideTip();
  });
  window.addEventListener('scroll', hideTip, true);

  // ---------- 启动 ----------
  if (token) {
    api('/user/info').then(function (user) {
      if (!user || !isAdminRole(user.role)) {
        saveToken('');
        showLogin('权限不足，仅管理员可操作');
        return;
      }
      state.adminUser = user;
      showApp();
    }).catch(function (err) {
      saveToken('');
      showLogin(err && err.status === 401 ? '' : ((err && err.message) || ''));
    });
  } else {
    showLogin('');
  }
})();
