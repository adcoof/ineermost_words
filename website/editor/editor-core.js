/* 心语 · 角色卡编辑器核心逻辑（纯函数，零依赖；浏览器与 Node 测试共用）。
 *
 * 与 App 侧 SillyTavernImporter / CharacterCardExporter 对齐：
 * - 支持 ST V1/V2/V3 JSON 与 PNG（chara / ccv3 tEXt 块，iTXt 未压缩也支持）；
 * - 未识别根字段 / data 字段 / 第三方 extensions / 世界书未映射字段往返保留；
 * - 心语扩展档案读写 extensions.xinyu.profile；回复设置读写 extensions.xinyu.reply。
 */
(function (root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory();
  } else {
    root.EditorCore = factory();
  }
})(typeof globalThis !== "undefined" ? globalThis : this, function () {
  "use strict";

  var KNOWN_DATA_KEYS = new Set([
    "name", "description", "personality", "scenario",
    "first_mes", "first_message", "mes_example", "example_dialogue",
    "creator_notes", "system_prompt", "post_history_instructions",
    "alternate_greetings", "alternateGreetings", "character_book",
    "tags", "creator", "character_version", "extensions", "nickname",
    "spec", "spec_version",
  ]);
  var KNOWN_ROOT_KEYS = new Set(["spec", "spec_version", "data"]);
  var PNG_SIGNATURE = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];

  var REPLY_SEGMENTS_MIN = 1;
  var REPLY_SEGMENTS_MAX = 8;
  var REPLY_SEGMENTS_DEFAULT = 4;
  var REPLY_CHARS_MIN = 20;
  var REPLY_CHARS_MAX = 500;
  var REPLY_CHARS_DEFAULT = 80;
  var REPLY_CHARS_PRESETS = [30, 80, 150];

  function isMap(v) {
    return v !== null && typeof v === "object" && !Array.isArray(v);
  }

  function clone(v) {
    if (v === undefined) return undefined;
    return JSON.parse(JSON.stringify(v));
  }

  function asMap(v) {
    return isMap(v) ? clone(v) : {};
  }

  function readStr(v, fallback) {
    if (fallback === undefined) fallback = "";
    if (v === null || v === undefined) return fallback;
    if (typeof v === "string") return v.trim();
    if (typeof v === "number" || typeof v === "boolean") return String(v);
    if (Array.isArray(v)) {
      var parts = [];
      for (var i = 0; i < v.length; i++) {
        if (typeof v[i] === "string" && v[i].trim()) parts.push(v[i].trim());
      }
      return parts.length ? parts.join("\n") : fallback;
    }
    return fallback;
  }

  function strList(v) {
    if (typeof v === "string") {
      return v.split(/[,，]/).map(function (s) { return s.trim(); }).filter(Boolean);
    }
    if (!Array.isArray(v)) return [];
    return v.filter(function (x) { return typeof x === "string" && x.trim(); })
      .map(function (x) { return x.trim(); });
  }

  function tagsOf(v) {
    if (Array.isArray(v)) return strList(v);
    if (typeof v === "string") return strList(v);
    return [];
  }

  function clampReplySegments(v) {
    v = Math.round(Number(v));
    if (!isFinite(v)) return REPLY_SEGMENTS_DEFAULT;
    return Math.max(REPLY_SEGMENTS_MIN, Math.min(REPLY_SEGMENTS_MAX, v));
  }

  function clampReplyChars(v) {
    v = Math.round(Number(v));
    if (!isFinite(v)) return REPLY_CHARS_DEFAULT;
    return Math.max(REPLY_CHARS_MIN, Math.min(REPLY_CHARS_MAX, v));
  }

  function parseReplyField(raw, label, min, max, warnings) {
    if (raw === null || raw === undefined) return null;
    if (typeof raw !== "number" || !Number.isInteger(raw)) {
      warnings.push("心语回复设置 " + label + " 无效，已忽略");
      return null;
    }
    var clamped = Math.max(min, Math.min(max, raw));
    if (clamped !== raw) {
      warnings.push("心语回复设置 " + label + " 超出范围，已调整为 " + clamped);
    }
    return clamped;
  }

  // ---------- 角色卡解析 ----------

  function normalizedProfile(rawProfile) {
    var profile = isMap(rawProfile) ? clone(rawProfile) : {};
    if (!isMap(profile.basic)) profile.basic = {};
    if (!isMap(profile.appearance)) profile.appearance = {};
    if (!isMap(profile.background)) profile.background = {};
    if (!isMap(profile.relationships)) profile.relationships = {};
    if (!isMap(profile.language)) profile.language = {};
    if (!isMap(profile.interaction)) profile.interaction = {};
    if (!isMap(profile.creator)) profile.creator = {};
    if (!isMap(profile.runConfig)) profile.runConfig = {};
    return profile;
  }

  function parseCardObject(root, keyword) {
    if (!isMap(root)) throw new Error("角色卡 JSON 顶层必须是对象");
    var warnings = [];
    var hasWrapper = isMap(root.data);
    var data = hasWrapper ? clone(root.data) : clone(root);

    var spec = typeof root.spec === "string" ? root.spec : "";
    var format;
    if (spec === "chara_card_v3") format = "v3";
    else if (spec === "chara_card_v2") format = "v2";
    else if (keyword === "ccv3") format = "v3";
    else if (hasWrapper) format = "v2";
    else format = "v1";
    if (spec && spec !== "chara_card_v2" && spec !== "chara_card_v3") {
      warnings.push("未知 spec「" + spec + "」，按 " + format.toUpperCase() + " 解析");
    }

    var stExtensionsRaw = data.extensions;
    var stExtensions = isMap(stExtensionsRaw) ? clone(stExtensionsRaw) : {};
    var dataUnknown = {};
    Object.keys(data).forEach(function (k) {
      if (!KNOWN_DATA_KEYS.has(k)) dataUnknown[k] = clone(data[k]);
    });
    if (stExtensionsRaw !== undefined && stExtensionsRaw !== null && !isMap(stExtensionsRaw)) {
      dataUnknown.extensions = clone(stExtensionsRaw);
    }
    var rootUnknown = {};
    if (hasWrapper) {
      Object.keys(root).forEach(function (k) {
        if (!KNOWN_ROOT_KEYS.has(k)) rootUnknown[k] = clone(root[k]);
      });
    }

    var xinyuRaw = stExtensions.xinyu;
    var xinyu = isMap(xinyuRaw) ? clone(xinyuRaw) : {};
    delete stExtensions.xinyu;
    var xinyuExtra = {};
    Object.keys(xinyu).forEach(function (k) {
      if (k !== "format" && k !== "profile" && k !== "source" && k !== "reply") {
        xinyuExtra[k] = clone(xinyu[k]);
      }
    });
    var xinyuSource = typeof xinyu.source === "string" ? xinyu.source : "";

    var profile = normalizedProfile(xinyu.profile);
    if (typeof data.nickname === "string" && data.nickname.trim()) {
      profile.basic.nickname = data.nickname.trim();
    }
    if (typeof data.creator === "string" && data.creator.trim()) {
      profile.creator.author = data.creator.trim();
    }
    if (typeof data.character_version === "string" && data.character_version.trim()) {
      profile.creator.version = data.character_version.trim();
    }
    var mappedTags = tagsOf(data.tags);
    if (mappedTags.length) profile.creator.tags = mappedTags;
    if (typeof data.creator_notes === "string" && data.creator_notes.trim()) {
      profile.creator.notes = data.creator_notes.trim();
    }
    if (typeof data.system_prompt === "string" && data.system_prompt.trim()) {
      profile.runConfig.systemPrompt = data.system_prompt.trim();
    }
    if (typeof data.post_history_instructions === "string" && data.post_history_instructions.trim()) {
      profile.runConfig.postHistoryInstructions = data.post_history_instructions.trim();
    }

    var reply = { maxSegments: null, maxChars: null };
    if (isMap(xinyu.reply)) {
      reply.maxSegments = parseReplyField(
        xinyu.reply.maxSegments, "每轮条数", REPLY_SEGMENTS_MIN, REPLY_SEGMENTS_MAX, warnings
      );
      reply.maxChars = parseReplyField(
        xinyu.reply.maxChars, "每条长度", REPLY_CHARS_MIN, REPLY_CHARS_MAX, warnings
      );
    } else if (xinyu.reply !== undefined && xinyu.reply !== null) {
      warnings.push("心语回复设置格式不正确，已忽略");
    }

    var loreMeta = {};
    var loreEntries = [];
    var book = data.character_book;
    if (isMap(book)) {
      Object.keys(book).forEach(function (k) {
        if (k !== "entries") loreMeta[k] = clone(book[k]);
      });
      if (Array.isArray(book.entries)) {
        book.entries.forEach(function (raw) {
          if (!isMap(raw)) return;
          var entry = clone(raw);
          var keys = strList(entry.keys !== undefined ? entry.keys : entry.key);
          var content = readStr(entry.content);
          var positionRaw = entry.position;
          var position = (positionRaw === 1 || positionRaw === "after" || positionRaw === "after_char")
            ? "after" : "before";
          var order = entry.insertion_order !== undefined ? entry.insertion_order : entry.priority;
          var priority = typeof order === "number" ? Math.trunc(order) : 0;
          var depth = typeof entry.depth === "number" ? Math.trunc(entry.depth) : 0;
          var enabled = typeof entry.enabled === "boolean" ? entry.enabled : true;
          loreEntries.push({
            keys: keys,
            content: content,
            position: position,
            depth: depth,
            priority: priority,
            enabled: enabled,
            source: entry,
          });
        });
      } else if (book.entries !== undefined && !Array.isArray(book.entries)) {
        dataUnknown.character_book = clone(book);
        loreMeta = {};
      }
    } else if (book !== undefined && book !== null) {
      dataUnknown.character_book = clone(book);
    }

    return {
      model: {
        format: format,
        name: readStr(data.name, "未命名角色") || "未命名角色",
        description: readStr(data.description),
        personality: readStr(data.personality),
        scenario: readStr(data.scenario),
        firstMessage: readStr(data.first_mes !== undefined ? data.first_mes : data.first_message),
        exampleDialogue: readStr(data.mes_example !== undefined ? data.mes_example : data.example_dialogue),
        alternateGreetings: strList(
          data.alternate_greetings !== undefined ? data.alternate_greetings : data.alternateGreetings
        ),
        profile: profile,
        reply: reply,
        loreMeta: loreMeta,
        loreEntries: loreEntries,
        stExtensions: stExtensions,
        xinyuExtra: xinyuExtra,
        xinyuSource: xinyuSource,
        dataUnknown: dataUnknown,
        rootUnknown: rootUnknown,
      },
      warnings: warnings,
    };
  }

  function parseCardJsonText(text) {
    var cleaned = String(text || "");
    if (cleaned.charCodeAt(0) === 0xfeff) cleaned = cleaned.slice(1);
    var root;
    try {
      root = JSON.parse(cleaned);
    } catch (e) {
      throw new Error("角色卡 JSON 解析失败：" + e.message);
    }
    return parseCardObject(root);
  }

  function blankModel(name) {
    return {
      format: "v3",
      name: name || "未命名角色",
      description: "",
      personality: "",
      scenario: "",
      firstMessage: "",
      exampleDialogue: "",
      alternateGreetings: [],
      profile: normalizedProfile({}),
      reply: { maxSegments: null, maxChars: null },
      loreMeta: {},
      loreEntries: [],
      stExtensions: {},
      xinyuExtra: {},
      xinyuSource: "",
      dataUnknown: {},
      rootUnknown: {},
    };
  }

  // ---------- 角色卡导出 ----------

  function compactProfile(profile) {
    var clean = {};
    var src = isMap(profile) ? profile : {};
    var knownSections = ["basic", "appearance", "background", "relationships", "language", "interaction", "creator", "runConfig"];
    Object.keys(src).forEach(function (k) {
      if (k !== "v" && !knownSections.includes(k)) clean[k] = clone(src[k]);
    });
    clean.v = 1;
    knownSections.forEach(function (section) {
      var value = src[section];
      if (!isMap(value)) return;
      var compact = {};
      Object.keys(value).forEach(function (field) {
        var v = value[field];
        if (field === "tags") {
          var tags = strList(v);
          if (tags.length) compact.tags = tags;
          return;
        }
        if (typeof v === "string") {
          if (v.trim()) compact[field] = v;
        } else if (v !== undefined && v !== null) {
          compact[field] = clone(v);
        }
      });
      if (Object.keys(compact).length) clean[section] = compact;
    });
    return clean;
  }

  function profileValue(profile, section, field) {
    if (!isMap(profile) || !isMap(profile[section])) return "";
    var v = profile[section][field];
    if (v === null || v === undefined) return "";
    if (typeof v === "string") return v;
    return String(v);
  }

  function setProfileValue(profile, section, field, value) {
    if (!isMap(profile)) return;
    if (!isMap(profile[section])) profile[section] = {};
    profile[section][field] = value;
  }

  function buildExtensions(model) {
    var ext = isMap(model.stExtensions) ? clone(model.stExtensions) : {};
    var xinyu = { format: 1 };
    if (isMap(model.xinyuExtra)) {
      Object.keys(model.xinyuExtra).forEach(function (k) { xinyu[k] = clone(model.xinyuExtra[k]); });
    }
    xinyu.format = 1;
    xinyu.profile = compactProfile(model.profile);
    xinyu.source = model.xinyuSource || model.source || "manual";
    var reply = model.reply || {};
    var replyOut = {};
    if (reply.maxSegments !== null && reply.maxSegments !== undefined) {
      replyOut.maxSegments = clampReplySegments(reply.maxSegments);
    }
    if (reply.maxChars !== null && reply.maxChars !== undefined) {
      replyOut.maxChars = clampReplyChars(reply.maxChars);
    }
    if (Object.keys(replyOut).length) xinyu.reply = replyOut;
    ext.xinyu = xinyu;
    return ext;
  }

  function exportLoreEntry(entry) {
    var out = isMap(entry.source) ? clone(entry.source) : {};
    out.keys = strList(entry.keys);
    out.content = entry.content || "";
    out.enabled = entry.enabled !== false;
    out.position = entry.position === "after" ? "after_char" : "before_char";
    out.insertion_order = Number(entry.priority) || 0;
    out.depth = Number(entry.depth) || 0;
    return out;
  }

  function buildCardObject(model, format) {
    var isV3 = format !== "v2" && format !== "v1";
    var profile = model.profile || {};
    var creator = isMap(profile.creator) ? profile.creator : {};
    var runConfig = isMap(profile.runConfig) ? profile.runConfig : {};
    var data = {
      name: model.name || "未命名角色",
      description: model.description || "",
      personality: model.personality || "",
      scenario: model.scenario || "",
      first_mes: model.firstMessage || "",
      mes_example: model.exampleDialogue || "",
      creator_notes: profileValue(profile, "creator", "notes"),
      system_prompt: profileValue(profile, "runConfig", "systemPrompt"),
      post_history_instructions: profileValue(profile, "runConfig", "postHistoryInstructions"),
      alternate_greetings: Array.isArray(model.alternateGreetings) ? model.alternateGreetings.slice() : [],
      tags: strList(creator.tags),
      creator: profileValue(profile, "creator", "author"),
      character_version: profileValue(profile, "creator", "version"),
      extensions: buildExtensions(model),
    };
    if (isV3) {
      var nickname = profileValue(profile, "basic", "nickname");
      if (nickname.trim()) data.nickname = nickname.trim();
    }
    var hasLore = Object.keys(model.loreMeta || {}).length || (model.loreEntries || []).length;
    if (hasLore) {
      var book = isMap(model.loreMeta) ? clone(model.loreMeta) : {};
      book.entries = (model.loreEntries || []).map(exportLoreEntry);
      data.character_book = book;
    }
    if (isMap(model.dataUnknown)) {
      Object.keys(model.dataUnknown).forEach(function (k) {
        if (!Object.prototype.hasOwnProperty.call(data, k)) data[k] = clone(model.dataUnknown[k]);
      });
    }
    var root = {
      spec: isV3 ? "chara_card_v3" : "chara_card_v2",
      spec_version: isV3 ? "3.0" : "2.0",
      data: data,
    };
    if (isMap(model.rootUnknown)) {
      Object.keys(model.rootUnknown).forEach(function (k) {
        if (!Object.prototype.hasOwnProperty.call(root, k)) root[k] = clone(model.rootUnknown[k]);
      });
    }
    return root;
  }

  function buildCardJson(model, format) {
    return JSON.stringify(buildCardObject(model, format), null, 2) + "\n";
  }

  // ---------- 二进制 / base64 / UTF-8 ----------

  function utf8ToBytes(str) {
    if (typeof TextEncoder !== "undefined") return new TextEncoder().encode(str);
    return Uint8Array.from(Buffer.from(str, "utf8"));
  }

  function bytesToUtf8(bytes) {
    if (typeof TextDecoder !== "undefined") return new TextDecoder("utf-8").decode(bytes);
    return Buffer.from(bytes).toString("utf8");
  }

  function bytesToBase64(bytes) {
    if (typeof btoa === "function") {
      var binary = "";
      var chunk = 0x8000;
      for (var i = 0; i < bytes.length; i += chunk) {
        binary += String.fromCharCode.apply(null, bytes.subarray(i, i + chunk));
      }
      return btoa(binary);
    }
    return Buffer.from(bytes).toString("base64");
  }

  function base64ToBytes(text) {
    var cleaned = String(text || "").replace(/\s+/g, "");
    if (typeof atob === "function") {
      var bin = atob(cleaned);
      var out = new Uint8Array(bin.length);
      for (var i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
      return out;
    }
    return Uint8Array.from(Buffer.from(cleaned, "base64"));
  }

  function bytesToLatin1(bytes) {
    var out = "";
    for (var i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
    return out;
  }

  function isPngBytes(bytes) {
    if (!bytes || bytes.length < 8) return false;
    for (var i = 0; i < 8; i++) {
      if (bytes[i] !== PNG_SIGNATURE[i]) return false;
    }
    return true;
  }

  function readUint32(bytes, offset) {
    return ((bytes[offset] << 24) >>> 0) + ((bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]);
  }

  function uint32Bytes(value) {
    return new Uint8Array([
      (value >>> 24) & 0xff, (value >>> 16) & 0xff, (value >>> 8) & 0xff, value & 0xff,
    ]);
  }

  function readPngTextChunks(bytes) {
    if (!isPngBytes(bytes)) throw new Error("不是合法的 PNG 文件");
    var chunks = [];
    var offset = 8;
    while (offset + 8 <= bytes.length) {
      var length = readUint32(bytes, offset);
      var typeStart = offset + 4;
      var dataStart = typeStart + 4;
      var dataEnd = dataStart + length;
      if (dataEnd + 4 > bytes.length) throw new Error("PNG 数据块越界");
      var type = String.fromCharCode(bytes[typeStart], bytes[typeStart + 1], bytes[typeStart + 2], bytes[typeStart + 3]);
      if (type === "tEXt") {
        var data = bytes.subarray(dataStart, dataEnd);
        var nul = data.indexOf(0);
        if (nul > 0) {
          chunks.push({
            keyword: bytesToLatin1(data.subarray(0, nul)),
            text: bytesToLatin1(data.subarray(nul + 1)),
          });
        }
      } else if (type === "iTXt") {
        var itxt = bytes.subarray(dataStart, dataEnd);
        var nul2 = itxt.indexOf(0);
        if (nul2 > 0) {
          var keyword = bytesToLatin1(itxt.subarray(0, nul2));
          var pos = nul2 + 3; // keyword\0 compressionFlag compressionMethod
          var langEnd = itxt.indexOf(0, pos);
          if (langEnd >= 0) {
            var transEnd = itxt.indexOf(0, langEnd + 1);
            if (transEnd >= 0) {
              var compressionFlag = itxt[nul2 + 1];
              if (compressionFlag === 0) {
                chunks.push({ keyword: keyword, text: bytesToUtf8(itxt.subarray(transEnd + 1)) });
              }
            }
          }
        }
      }
      if (type === "IEND") break;
      offset = dataEnd + 4;
    }
    return chunks;
  }

  var crcTable = (function () {
    var table = new Uint32Array(256);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
      table[n] = c >>> 0;
    }
    return table;
  })();

  function pngCrc32(bytes) {
    var crc = 0xffffffff;
    for (var i = 0; i < bytes.length; i++) {
      crc = crcTable[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
    }
    return (crc ^ 0xffffffff) >>> 0;
  }

  function encodeTextChunk(keyword, text) {
    var keywordBytes = Uint8Array.from(keyword, function (c) { return c.charCodeAt(0) & 0xff; });
    var textBytes = Uint8Array.from(String(text), function (c) { return c.charCodeAt(0) & 0xff; });
    var data = new Uint8Array(keywordBytes.length + 1 + textBytes.length);
    data.set(keywordBytes, 0);
    data[keywordBytes.length] = 0;
    data.set(textBytes, keywordBytes.length + 1);
    var type = Uint8Array.from("tEXt", function (c) { return c.charCodeAt(0); });
    var body = new Uint8Array(4 + data.length);
    body.set(type, 0);
    body.set(data, 4);
    var crc = pngCrc32(body);
    var out = new Uint8Array(4 + body.length + 4);
    out.set(uint32Bytes(data.length), 0);
    out.set(body, 4);
    out.set(uint32Bytes(crc), 4 + body.length);
    return out;
  }

  function concatBytes(parts) {
    var total = 0;
    parts.forEach(function (p) { total += p.length; });
    var out = new Uint8Array(total);
    var offset = 0;
    parts.forEach(function (p) { out.set(p, offset); offset += p.length; });
    return out;
  }

  function insertPngTextChunks(pngBytes, chunks) {
    if (!isPngBytes(pngBytes)) throw new Error("不是合法的 PNG 文件");
    var replaceKeys = new Set(chunks.map(function (c) { return c.keyword; }));
    var outParts = [pngBytes.subarray(0, 8)];
    var offset = 8;
    while (offset + 8 <= pngBytes.length) {
      var length = readUint32(pngBytes, offset);
      var typeStart = offset + 4;
      var dataStart = typeStart + 4;
      var dataEnd = dataStart + length;
      if (dataEnd + 4 > pngBytes.length) throw new Error("PNG 数据块越界");
      var type = String.fromCharCode(
        pngBytes[typeStart], pngBytes[typeStart + 1], pngBytes[typeStart + 2], pngBytes[typeStart + 3]
      );
      if (type === "tEXt") {
        var data = pngBytes.subarray(dataStart, dataEnd);
        var nul = data.indexOf(0);
        if (nul > 0) {
          var kw = bytesToLatin1(data.subarray(0, nul));
          if (replaceKeys.has(kw)) {
            offset = dataEnd + 4;
            continue;
          }
        }
      }
      if (type === "IEND") {
        chunks.forEach(function (c) { outParts.push(encodeTextChunk(c.keyword, c.text)); });
        outParts.push(pngBytes.subarray(offset));
        return concatBytes(outParts);
      }
      outParts.push(pngBytes.subarray(offset, dataEnd + 4));
      offset = dataEnd + 4;
    }
    throw new Error("PNG 缺少 IEND 块");
  }

  function extractCardFromPng(bytes) {
    var chunks = readPngTextChunks(bytes);
    var ccv3 = null;
    var chara = null;
    chunks.forEach(function (c) {
      if (c.keyword !== "chara" && c.keyword !== "ccv3") return;
      if (c.keyword === "ccv3" && ccv3 === null) ccv3 = c.text;
      if (c.keyword === "chara" && chara === null) chara = c.text;
    });
    var candidates = [];
    if (ccv3 !== null) candidates.push({ keyword: "ccv3", text: ccv3 });
    if (chara !== null) candidates.push({ keyword: "chara", text: chara });
    if (!candidates.length) throw new Error("PNG 中未找到 chara/ccv3 角色数据（tEXt 块）");
    var lastError = null;
    for (var i = 0; i < candidates.length; i++) {
      try {
        var jsonText = bytesToUtf8(base64ToBytes(candidates[i].text));
        return { keyword: candidates[i].keyword, jsonText: jsonText };
      } catch (e) {
        lastError = e;
      }
    }
    throw new Error("角色卡数据解析失败：" + (lastError ? lastError.message : ""));
  }

  function parseCardBytes(bytes) {
    var data = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
    if (isPngBytes(data)) {
      var extracted = extractCardFromPng(data);
      var parsedPng = parseCardJsonText(extracted.jsonText);
      parsedPng.avatarBytes = data;
      parsedPng.keyword = extracted.keyword;
      return parsedPng;
    }
    var parsed = parseCardJsonText(bytesToUtf8(data));
    parsed.avatarBytes = null;
    return parsed;
  }

  function exportPngCard(pngBytes, model) {
    var v2 = buildCardJson(model, "v2");
    var v3 = buildCardJson(model, "v3");
    return insertPngTextChunks(pngBytes, [
      { keyword: "chara", text: bytesToBase64(utf8ToBytes(v2)) },
      { keyword: "ccv3", text: bytesToBase64(utf8ToBytes(v3)) },
    ]);
  }

  function safeFileName(name) {
    var safe = String(name || "").trim().replace(/[\\/:*?"<>|\s]+/g, "_").replace(/_+/g, "_");
    safe = safe.replace(/^_+|_+$/g, "");
    if (!safe) safe = "character";
    if (safe.length > 40) safe = safe.slice(0, 40);
    return safe;
  }

  function bytesToDataUrl(bytes, mime) {
    return "data:" + (mime || "image/png") + ";base64," + bytesToBase64(bytes);
  }

  function dataUrlToBytes(dataUrl) {
    var text = String(dataUrl || "");
    var idx = text.indexOf(",");
    if (idx < 0) throw new Error("图片数据格式不正确");
    return base64ToBytes(text.slice(idx + 1));
  }

  return {
    REPLY_SEGMENTS_MIN: REPLY_SEGMENTS_MIN,
    REPLY_SEGMENTS_MAX: REPLY_SEGMENTS_MAX,
    REPLY_SEGMENTS_DEFAULT: REPLY_SEGMENTS_DEFAULT,
    REPLY_CHARS_MIN: REPLY_CHARS_MIN,
    REPLY_CHARS_MAX: REPLY_CHARS_MAX,
    REPLY_CHARS_DEFAULT: REPLY_CHARS_DEFAULT,
    REPLY_CHARS_PRESETS: REPLY_CHARS_PRESETS,
    clampReplySegments: clampReplySegments,
    clampReplyChars: clampReplyChars,
    parseCardObject: parseCardObject,
    parseCardJsonText: parseCardJsonText,
    parseCardBytes: parseCardBytes,
    blankModel: blankModel,
    buildCardObject: buildCardObject,
    buildCardJson: buildCardJson,
    compactProfile: compactProfile,
    profileValue: profileValue,
    setProfileValue: setProfileValue,
    isPngBytes: isPngBytes,
    readPngTextChunks: readPngTextChunks,
    insertPngTextChunks: insertPngTextChunks,
    extractCardFromPng: extractCardFromPng,
    exportPngCard: exportPngCard,
    pngCrc32: pngCrc32,
    bytesToBase64: bytesToBase64,
    base64ToBytes: base64ToBytes,
    utf8ToBytes: utf8ToBytes,
    bytesToUtf8: bytesToUtf8,
    bytesToDataUrl: bytesToDataUrl,
    dataUrlToBytes: dataUrlToBytes,
    safeFileName: safeFileName,
  };
});
