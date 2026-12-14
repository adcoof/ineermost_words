/* 心语 · 账号中心（零依赖） */
(function () {
  'use strict';

  var API = '/api/v1';
  var TOKEN_KEY = 'ineermostwords_token';
  var token = '';
  try { token = localStorage.getItem(TOKEN_KEY) || ''; } catch (e) { token = ''; }
  var currentUser = null;
  var currentSurvey = null;
  var downloadIntent = null;
  var surveyPending = false;

  getDownloadIntent();
  function getDownloadIntent() {
    try {
      var params = new URLSearchParams(location.search);
      if (params.get('next') !== 'download') return;
      var source = params.get('source');
      if (source !== 'github' && source !== 'gitee') source = 'gitee';
      downloadIntent = source;
      var hint = document.getElementById('download-hint');
      if (hint) hint.hidden = false;
    } catch (e) {}
  }

  function $(id) { return document.getElementById(id); }
  function qs(sel, root) { return (root || document).querySelector(sel); }

  function setError(id, message) {
    var el = $(id);
    if (!el) return;
    if (message) {
      el.textContent = message;
      el.hidden = false;
    } else {
      el.textContent = '';
      el.hidden = true;
    }
  }

  var toastTimer = null;
  function toast(message, isError) {
    var el = $('toast');
    el.textContent = message;
    el.classList.toggle('is-error', !!isError);
    el.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { el.hidden = true; }, 2800);
  }

  function api(path, opts) {
    opts = opts || {};
    var headers = { 'Accept': 'application/json' };
    if (opts.auth && token) headers['Authorization'] = 'Bearer ' + token;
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
          var msg = (data && (data.message || (data.error && data.error.message))) || ('请求失败（' + res.status + '）');
          var err = new Error(msg);
          err.status = res.status;
          throw err;
        }
        // 用户系统接口返回 {code, message, data} 包装；问卷/下载等裸 JSON 直接返回
        if (data && typeof data === 'object' && Object.prototype.hasOwnProperty.call(data, 'code')) {
          if (data.code !== 200) {
            var e2 = new Error(data.message || '请求失败');
            e2.status = res.status;
            throw e2;
          }
          return data.data;
        }
        return data;
      });
    });
  }

  function saveToken(newToken) {
    token = newToken || '';
    try {
      if (token) localStorage.setItem(TOKEN_KEY, token);
      else localStorage.removeItem(TOKEN_KEY);
    } catch (e) {}
  }

  function countdownButton(btn) {
    var original = btn.getAttribute('data-label') || btn.textContent;
    btn.setAttribute('data-label', original);
    var left = 60;
    btn.disabled = true;
    btn.textContent = left + 's';
    var timer = setInterval(function () {
      left -= 1;
      if (left <= 0) {
        clearInterval(timer);
        btn.disabled = false;
        btn.textContent = original;
      } else {
        btn.textContent = left + 's';
      }
    }, 1000);
  }

  function validEmail(email) {
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
  }

  // ---------- 视图切换 ----------
  function showAuth() {
    $('profile-view').hidden = true;
    $('auth-view').hidden = false;
    setError('login-error', '');
    setError('register-error', '');
  }

  function showProfile() {
    $('auth-view').hidden = true;
    $('profile-view').hidden = false;
    renderUser();
  }

  function renderUser() {
    var u = currentUser;
    if (!u) return;
    var nickname = u.nickname || u.username || '用户';
    $('profile-nickname').textContent = nickname;
    $('profile-sub').textContent = '@' + u.username + ' · ID #' + u.id +
      ' · ' + (u.email || '未绑定邮箱') + (u.emailVerified ? '（已验证）' : '');
    var avatar = $('profile-avatar');
    avatar.textContent = '';
    avatar.style.backgroundImage = '';
    var url = safeHttpUrl(u.avatar);
    if (url) {
      avatar.style.backgroundImage = 'url("' + url.replace(/"/g, '%22') + '")';
    } else {
      avatar.textContent = nickname.slice(0, 1).toUpperCase();
    }

    var pf = $('profile-form');
    pf.nickname.value = u.nickname || '';
    pf.gender.value = String(u.gender || 0);
    pf.age.value = u.age ? String(u.age) : '';
    pf.avatar.value = u.avatar || '';
    pf.description.value = u.description || '';
    $('email-sub').textContent = '当前绑定：' + (u.email || '未绑定') + (u.emailVerified ? '（已验证）' : '');
    $('email-form').reset();
    $('password-form').reset();
    setError('profile-error', '');
    setError('email-error', '');
    setError('password-error', '');
  }

  function safeHttpUrl(value) {
    if (!value || typeof value !== 'string') return '';
    try {
      var parsed = new URL(value);
      if (parsed.protocol === 'http:' || parsed.protocol === 'https:') return parsed.href;
    } catch (e) {}
    return '';
  }

  // ---------- 登录 / 注册 Tab ----------
  function setAuthTab(tab) {
    var isLogin = tab === 'login';
    $('tab-login').classList.toggle('is-active', isLogin);
    $('tab-login').setAttribute('aria-selected', isLogin ? 'true' : 'false');
    $('tab-register').classList.toggle('is-active', !isLogin);
    $('tab-register').setAttribute('aria-selected', !isLogin ? 'true' : 'false');
    $('login-form').hidden = !isLogin;
    $('register-form').hidden = isLogin;
    setError('login-error', '');
    setError('register-error', '');
  }
  $('tab-login').addEventListener('click', function () { setAuthTab('login'); });
  $('tab-register').addEventListener('click', function () { setAuthTab('register'); });
  $('to-login').addEventListener('click', function () { setAuthTab('login'); });

  // ---------- 登录 ----------
  $('login-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('login-error', '');
    var form = e.target;
    var username = form.username.value.trim();
    var password = form.password.value;
    if (!username || !password) {
      setError('login-error', '请输入用户名和密码');
      return;
    }
    var btn = $('login-submit');
    btn.disabled = true;
    btn.textContent = '登录中…';
    api('/auth/login', { method: 'POST', body: { username: username, password: password } })
      .then(function (data) {
        saveToken(data.token);
        currentUser = data.user;
        form.reset();
        toast('登录成功');
        showProfile();
        afterAuthAction();
      })
      .catch(function (err) {
        setError('login-error', err.message || '登录失败');
      })
      .finally(function () {
        btn.disabled = false;
        btn.textContent = '登录';
      });
  });

  // ---------- 注册 ----------
  $('register-send-code').addEventListener('click', function () {
    var btn = this;
    var email = $('register-form').email.value.trim();
    if (!validEmail(email)) {
      setError('register-error', '请输入正确的邮箱地址');
      return;
    }
    setError('register-error', '');
    btn.disabled = true;
    api('/auth/send-code', { method: 'POST', body: { email: email } })
      .then(function () {
        toast('验证码已发送到 ' + email + '，请注意查收');
        countdownButton(btn);
      })
      .catch(function (err) {
        btn.disabled = false;
        setError('register-error', err.message || '发送验证码失败');
      });
  });

  $('register-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('register-error', '');
    var form = e.target;
    var username = form.username.value.trim();
    var email = form.email.value.trim();
    var code = form.code.value.trim();
    var password = form.password.value;
    var confirm = form.confirm.value;
    if (!username || !email || !code || !password) {
      setError('register-error', '请填写所有字段');
      return;
    }
    if (code.length !== 6) {
      setError('register-error', '请输入 6 位验证码');
      return;
    }
    if (password.length < 6) {
      setError('register-error', '密码长度不能少于 6 位');
      return;
    }
    if (password !== confirm) {
      setError('register-error', '两次输入的密码不一致');
      return;
    }
    var btn = $('register-submit');
    btn.disabled = true;
    btn.textContent = '注册中…';
    api('/auth/register', {
      method: 'POST',
      body: { username: username, password: password, email: email, code: code }
    }).then(function (data) {
      saveToken(data.token);
      currentUser = data.user;
      form.reset();
      toast('注册成功，欢迎加入心语');
      showProfile();
      afterAuthAction();
    }).catch(function (err) {
      setError('register-error', err.message || '注册失败');
    }).finally(function () {
      btn.disabled = false;
      btn.textContent = '注册';
    });
  });

  // ---------- 找回密码 ----------
  function openReset() {
    $('reset-form').reset();
    setError('reset-error', '');
    $('reset-modal').hidden = false;
    $('reset-form').email.focus();
  }
  function closeReset() { $('reset-modal').hidden = true; }
  $('open-reset').addEventListener('click', openReset);
  $('reset-cancel').addEventListener('click', closeReset);
  $('reset-modal').addEventListener('click', function (e) {
    if (e.target === this) closeReset();
  });
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Escape' && !$('reset-modal').hidden) closeReset();
  });

  $('reset-send-code').addEventListener('click', function () {
    var btn = this;
    var email = $('reset-form').email.value.trim();
    if (!validEmail(email)) {
      setError('reset-error', '请输入正确的邮箱地址');
      return;
    }
    setError('reset-error', '');
    btn.disabled = true;
    api('/auth/reset-code', { method: 'POST', body: { email: email } })
      .then(function () {
        toast('验证码已发送，请注意查收');
        countdownButton(btn);
      })
      .catch(function (err) {
        btn.disabled = false;
        setError('reset-error', err.message || '发送失败');
      });
  });

  $('reset-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('reset-error', '');
    var form = e.target;
    var email = form.email.value.trim();
    var code = form.code.value.trim();
    var newPassword = form.newPassword.value;
    if (!email || !code || !newPassword) {
      setError('reset-error', '请填写所有字段');
      return;
    }
    if (newPassword.length < 6) {
      setError('reset-error', '新密码至少 6 位');
      return;
    }
    var btn = $('reset-submit');
    btn.disabled = true;
    btn.textContent = '提交中…';
    api('/auth/reset-password', {
      method: 'POST',
      body: { email: email, code: code, newPassword: newPassword }
    }).then(function () {
      closeReset();
      toast('密码已重置，请用新密码登录');
      $('login-form').username.value = email;
      $('login-form').password.value = '';
      setAuthTab('login');
    }).catch(function (err) {
      setError('reset-error', err.message || '重置失败');
    }).finally(function () {
      btn.disabled = false;
      btn.textContent = '重设密码';
    });
  });

  // ---------- 个人资料 ----------
  $('profile-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('profile-error', '');
    var form = e.target;
    var nickname = form.nickname.value.trim();
    var ageRaw = form.age.value.trim();
    var body = {
      nickname: nickname,
      gender: Number(form.gender.value),
      age: ageRaw === '' ? 0 : Number(ageRaw),
      avatar: form.avatar.value.trim(),
      description: form.description.value
    };
    if (!nickname) {
      setError('profile-error', '昵称不能为空');
      return;
    }
    if (!Number.isInteger(body.age) || body.age < 0 || body.age > 120) {
      setError('profile-error', '年龄需在 0-120 之间');
      return;
    }
    var btn = $('profile-submit');
    btn.disabled = true;
    api('/user/profile', { method: 'PUT', auth: true, body: body })
      .then(function (user) {
        currentUser = user;
        renderUser();
        toast('资料已保存');
      })
      .catch(function (err) {
        if (err.status === 401) { handleUnauthorized(); return; }
        setError('profile-error', err.message || '保存失败');
      })
      .finally(function () { btn.disabled = false; });
  });

  // ---------- 绑定/更换邮箱 ----------
  $('email-send-code').addEventListener('click', function () {
    var btn = this;
    var email = $('email-form').email.value.trim();
    if (!validEmail(email)) {
      setError('email-error', '请输入正确的邮箱地址');
      return;
    }
    setError('email-error', '');
    btn.disabled = true;
    api('/user/email-code', { method: 'POST', auth: true, body: { email: email } })
      .then(function () {
        toast('验证码已发送到 ' + email);
        countdownButton(btn);
      })
      .catch(function (err) {
        if (err.status === 401) { handleUnauthorized(); return; }
        btn.disabled = false;
        setError('email-error', err.message || '发送失败');
      });
  });

  $('email-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('email-error', '');
    var form = e.target;
    var email = form.email.value.trim();
    var code = form.code.value.trim();
    var password = form.password.value;
    if (!validEmail(email) || !code || !password) {
      setError('email-error', '请填写完整的邮箱、验证码和当前密码');
      return;
    }
    var btn = $('email-submit');
    btn.disabled = true;
    api('/user/email', { method: 'POST', auth: true, body: { email: email, code: code, password: password } })
      .then(function (user) {
        currentUser = user;
        renderUser();
        toast('邮箱已更换');
      })
      .catch(function (err) {
        if (err.status === 401) { handleUnauthorized(); return; }
        setError('email-error', err.message || '更换失败');
      })
      .finally(function () { btn.disabled = false; });
  });

  // ---------- 修改密码 ----------
  $('password-send-code').addEventListener('click', function () {
    var btn = this;
    if (!currentUser || !currentUser.email) {
      setError('password-error', '当前账号还没有绑定邮箱');
      return;
    }
    setError('password-error', '');
    btn.disabled = true;
    api('/auth/reset-code', { method: 'POST', body: { email: currentUser.email } })
      .then(function () {
        toast('验证码已发送到 ' + currentUser.email);
        countdownButton(btn);
      })
      .catch(function (err) {
        btn.disabled = false;
        setError('password-error', err.message || '发送失败');
      });
  });

  $('password-form').addEventListener('submit', function (e) {
    e.preventDefault();
    setError('password-error', '');
    var form = e.target;
    var oldPassword = form.oldPassword.value;
    var emailCode = form.emailCode.value.trim();
    var newPassword = form.newPassword.value;
    var confirmPassword = form.confirmPassword.value;
    if (!oldPassword || !emailCode || !newPassword) {
      setError('password-error', '请填写所有字段');
      return;
    }
    if (newPassword.length < 6) {
      setError('password-error', '新密码至少 6 位');
      return;
    }
    if (newPassword !== confirmPassword) {
      setError('password-error', '两次输入的新密码不一致');
      return;
    }
    var btn = $('password-submit');
    btn.disabled = true;
    api('/user/password', {
      method: 'PUT', auth: true,
      body: { oldPassword: oldPassword, emailCode: emailCode, newPassword: newPassword }
    }).then(function () {
      form.reset();
      toast('密码已修改，请牢记新密码');
    }).catch(function (err) {
      if (err.status === 401) { handleUnauthorized(); return; }
      setError('password-error', err.message || '修改失败');
    }).finally(function () { btn.disabled = false; });
  });

  // ---------- 退出 / 失效 ----------
  function handleUnauthorized() {
    saveToken('');
    currentUser = null;
    showAuth();
    setAuthTab('login');
    toast('登录已过期，请重新登录', true);
  }

  $('logout-btn').addEventListener('click', function () {
    saveToken('');
    currentUser = null;
    currentSurvey = null;
    closeSurvey();
    showAuth();
    setAuthTab('login');
    toast('已退出登录');
  });

  // ---------- 登录后动作：下载门禁 / 用户问卷 ----------
  function afterAuthAction() {
    if (downloadIntent) {
      var source = downloadIntent;
      downloadIntent = null;
      startDownload(source);
      return;
    }
    maybeShowSurvey();
  }

  function startDownload(source) {
    api('/download/' + source, { auth: true }).then(function (data) {
      var url = data && data.url;
      if (!url) throw new Error('下载地址为空');
      toast('正在前往下载…');
      window.location.href = url;
    }).catch(function (err) {
      if (err && err.status === 401) { handleUnauthorized(); return; }
      toast((err && err.message) || '获取下载地址失败', true);
      maybeShowSurvey();
    });
  }

  function closeSurvey() {
    $('survey-modal').hidden = true;
  }

  function maybeShowSurvey() {
    if (!token || !currentUser || surveyPending) return;
    surveyPending = true;
    api('/survey/active', { auth: true }).then(function (data) {
      var survey = data && data.survey;
      if (!survey || survey.submitted) return;
      openSurveyModal(survey);
    }).catch(function () {}).finally(function () {
      surveyPending = false;
    });
  }

  function openSurveyModal(survey) {
    currentSurvey = survey;
    $('survey-title').textContent = survey.title || '用户问卷';
    $('survey-desc').textContent = survey.description || '';
    setError('survey-error', '');
    var wrap = $('survey-questions');
    wrap.textContent = '';
    (survey.questions || []).forEach(function (q, idx) {
      var box = document.createElement('div');
      box.className = 'survey-q';
      box.dataset.qid = q.id;
      box.dataset.qtype = q.type;
      var title = document.createElement('div');
      title.className = 'survey-q-title';
      title.textContent = (idx + 1) + '. ' + q.title;
      if (q.required) {
        var req = document.createElement('span');
        req.className = 'req';
        req.textContent = '*';
        title.appendChild(req);
      }
      box.appendChild(title);

      if (q.type === 'single' || q.type === 'multi' || q.type === 'rating') {
        var optionsWrap = document.createElement('div');
        optionsWrap.className = q.type === 'rating' ? 'survey-rating' : 'survey-options';
        var options = q.type === 'rating'
          ? (function () {
              var arr = [];
              for (var v = q.min || 1; v <= (q.max || 5); v++) arr.push(String(v) + ' 分');
              return arr.map(function (label, i) { return { value: i + (q.min || 1), label: label }; });
            })()
          : (q.options || []).map(function (o) { return { value: o, label: o }; });
        options.forEach(function (opt) {
          var label = document.createElement('label');
          label.className = 'survey-option';
          var input = document.createElement('input');
          input.type = q.type === 'multi' ? 'checkbox' : 'radio';
          input.name = 'q_' + q.id;
          input.value = String(opt.value);
          label.appendChild(input);
          var span = document.createElement('span');
          span.textContent = opt.label;
          label.appendChild(span);
          optionsWrap.appendChild(label);
        });
        box.appendChild(optionsWrap);
      } else {
        var area = document.createElement('textarea');
        area.className = 'input';
        area.maxLength = q.max_length || 500;
        area.rows = 3;
        area.placeholder = '请输入你的回答';
        area.name = 'q_' + q.id;
        box.appendChild(area);
      }
      wrap.appendChild(box);
    });
    $('survey-modal').hidden = false;
  }

  function collectSurveyAnswers() {
    var answers = {};
    var questions = (currentSurvey && currentSurvey.questions) || [];
    for (var i = 0; i < questions.length; i++) {
      var q = questions[i];
      var box = document.querySelector('#survey-questions .survey-q[data-qid="' + q.id + '"]');
      if (!box) continue;
      var value;
      if (q.type === 'single' || q.type === 'rating') {
        var checked = box.querySelector('input:checked');
        value = checked ? checked.value : null;
        if (q.type === 'rating' && value != null) value = Number(value);
      } else if (q.type === 'multi') {
        value = Array.prototype.map.call(box.querySelectorAll('input:checked'), function (el) { return el.value; });
        if (!value.length) value = null;
      } else {
        var area = box.querySelector('textarea');
        value = area ? area.value.trim() : '';
        if (!value) value = null;
      }
      if (value == null) {
        if (q.required) throw new Error('请完成必答题：' + q.title);
        continue;
      }
      answers[q.id] = value;
    }
    return answers;
  }

  $('survey-close').addEventListener('click', closeSurvey);
  $('survey-later').addEventListener('click', closeSurvey);
  $('survey-modal').addEventListener('click', function (e) {
    if (e.target === this) closeSurvey();
  });
  $('survey-form').addEventListener('submit', function (e) {
    e.preventDefault();
    if (!currentSurvey) return;
    setError('survey-error', '');
    var answers;
    try {
      answers = collectSurveyAnswers();
    } catch (err) {
      setError('survey-error', err.message);
      return;
    }
    var btn = $('survey-submit');
    btn.disabled = true;
    btn.textContent = '提交中…';
    api('/survey/response', {
      method: 'POST', auth: true,
      body: { survey_id: currentSurvey.id, answers: answers }
    }).then(function () {
      toast('问卷已提交，感谢你的反馈');
      currentSurvey = null;
      closeSurvey();
    }).catch(function (err) {
      if (err && err.status === 409) {
        toast('你已经提交过这份问卷');
        currentSurvey = null;
        closeSurvey();
        return;
      }
      if (err && err.status === 401) { handleUnauthorized(); return; }
      setError('survey-error', (err && err.message) || '提交失败，请稍后重试');
    }).finally(function () {
      btn.disabled = false;
      btn.textContent = '提交问卷';
    });
  });

  // ---------- 启动 ----------
  if (token) {
    api('/user/info', { auth: true }).then(function (user) {
      currentUser = user;
      showProfile();
      afterAuthAction();
    }).catch(function (err) {
      saveToken('');
      currentUser = null;
      showAuth();
      if (err && err.status === 401) {
        // 令牌失效，静默回登录页
      }
    });
  } else {
    showAuth();
  }
})();
