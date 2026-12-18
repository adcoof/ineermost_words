const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");
const core = require("./editor-core.js");

const FIXTURE = path.join(__dirname, "fixtures", "sample_v3.json");
const TINY_PNG_B64 =
  "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";

function loadFixtureModel() {
  const text = fs.readFileSync(FIXTURE, "utf8");
  return core.parseCardJsonText(text);
}

test("解析 V3 心语测试卡：核心字段、扩展档案、回复设置与世界书", () => {
  const { model, warnings } = loadFixtureModel();
  assert.equal(model.format, "v3");
  assert.equal(model.name, "心语测试");
  assert.equal(model.firstMessage, "……你来干什么？");
  assert.deepEqual(model.alternateGreetings, ["备用开场白一", "备用开场白二"]);
  assert.deepEqual(model.profile.basic, { nickname: "小雨", age: "17" });
  assert.equal(model.profile.appearance.hair, "银白长发");
  assert.deepEqual(model.profile.creator.tags, ["校园", "测试"]);
  assert.equal(model.profile.runConfig.systemPrompt, "保持冷淡");
  assert.deepEqual(model.reply, { maxSegments: 2, maxChars: 120 });
  assert.equal(model.xinyuSource, "st_v3");
  assert.equal(model.dataUnknown.unknown_field, "keep-data");
  assert.equal(model.rootUnknown.extra_root, "keep-root");
  assert.equal(model.loreMeta.name, "世界观");
  assert.equal(model.loreEntries.length, 1);
  assert.deepEqual(model.loreEntries[0].keys, ["天台"]);
  assert.equal(model.loreEntries[0].position, "after");
  assert.equal(model.loreEntries[0].priority, 5);
  assert.equal(model.loreEntries[0].depth, 2);
  assert.equal(model.loreEntries[0].source.secondary_keys[0], "夜");
  assert.deepEqual(warnings, []);
});

test("V3 往返：未知字段、第三方扩展、xinyu 额外字段、世界书原文保留", () => {
  const { model } = loadFixtureModel();
  const out = JSON.parse(core.buildCardJson(model, "v3"));
  assert.equal(out.spec, "chara_card_v3");
  assert.equal(out.extra_root, "keep-root");
  assert.equal(out.data.unknown_field, "keep-data");
  assert.equal(out.data.nickname, "小雨");
  assert.deepEqual(out.data.extensions.third_party, { foo: "bar" });
  assert.equal(out.data.extensions.xinyu.format, 1);
  assert.equal(out.data.extensions.xinyu.source, "st_v3");
  assert.equal(out.data.extensions.xinyu.customXinyu, true);
  assert.deepEqual(out.data.extensions.xinyu.profile.customSection, { a: 1 });
  assert.deepEqual(out.data.extensions.xinyu.reply, { maxSegments: 2, maxChars: 120 });
  assert.equal(out.data.character_book.name, "世界观");
  const entry = out.data.character_book.entries[0];
  assert.deepEqual(entry.keys, ["天台"]);
  assert.deepEqual(entry.secondary_keys, ["夜"]);
  assert.equal(entry.position, "after_char");
  assert.equal(entry.insertion_order, 5);
  assert.deepEqual(entry.extensions, { x: 1 });

  // 再解析一次不丢失。
  const reparsed = core.parseCardJsonText(JSON.stringify(out)).model;
  assert.equal(reparsed.name, "心语测试");
  assert.equal(reparsed.reply.maxChars, 120);
  assert.equal(reparsed.loreEntries[0].content, "天台的风很大");
  assert.equal(reparsed.profile.appearance.hair, "银白长发");
});

test("V2 导出规范与字段覆盖：V2 不写顶层 nickname", () => {
  const { model } = loadFixtureModel();
  const v2 = JSON.parse(core.buildCardJson(model, "v2"));
  assert.equal(v2.spec, "chara_card_v2");
  assert.equal(v2.spec_version, "2.0");
  assert.equal(v2.data.nickname, undefined);
  assert.equal(v2.data.extensions.xinyu.profile.basic.nickname, "小雨");
  assert.equal(v2.data.system_prompt, "保持冷淡");
});

test("回复设置解析：越界夹取 + 非法类型告警，导出省略空值", () => {
  const raw = JSON.parse(fs.readFileSync(FIXTURE, "utf8"));
  raw.data.extensions.xinyu.reply = { maxSegments: 99, maxChars: "x" };
  const { model, warnings } = core.parseCardObject(raw);
  assert.equal(model.reply.maxSegments, 8);
  assert.equal(model.reply.maxChars, null);
  assert.equal(warnings.filter((w) => w.includes("超出范围")).length, 1);
  assert.equal(warnings.filter((w) => w.includes("无效")).length, 1);
  const out = JSON.parse(core.buildCardJson(model, "v3"));
  assert.deepEqual(out.data.extensions.xinyu.reply, { maxSegments: 8 });
});

test("V1 扁平卡：字段映射、标签字符串拆分与未知字段保留", () => {
  const parsed = core.parseCardJsonText(JSON.stringify({
    name: "扁平卡",
    description: "描述",
    first_mes: "开场",
    tags: "校园，傲娇, 奇幻",
    custom_root_field: { keep: true },
  }));
  assert.equal(parsed.model.format, "v1");
  assert.deepEqual(parsed.model.profile.creator.tags, ["校园", "傲娇", "奇幻"]);
  assert.deepEqual(parsed.model.dataUnknown.custom_root_field, { keep: true });
  const out = JSON.parse(core.buildCardJson(parsed.model, "v3"));
  assert.deepEqual(out.data.custom_root_field, { keep: true });
  assert.deepEqual(out.data.tags, ["校园", "傲娇", "奇幻"]);
});

test("PNG 往返：写入 chara/ccv3 tEXt 并重新解析", () => {
  const png = core.base64ToBytes(TINY_PNG_B64);
  assert.equal(core.isPngBytes(png), true);
  const { model } = loadFixtureModel();
  const outPng = core.exportPngCard(png, model);
  assert.equal(core.isPngBytes(outPng), true);
  const chunks = core.readPngTextChunks(outPng);
  const keywords = chunks.map((c) => c.keyword).sort();
  assert.deepEqual(keywords, ["ccv3", "chara"]);

  const parsed = core.parseCardBytes(outPng);
  assert.equal(parsed.keyword, "ccv3");
  assert.equal(parsed.model.name, "心语测试");
  assert.equal(parsed.model.reply.maxSegments, 2);
  assert.equal(parsed.model.profile.appearance.hair, "银白长发");
  assert.equal(parsed.model.loreEntries[0].content, "天台的风很大");
  assert.deepEqual(Array.from(parsed.avatarBytes), Array.from(outPng));

  // 重复写入不产生重复 chara/ccv3 块。
  const outPng2 = core.exportPngCard(outPng, model);
  const chunks2 = core.readPngTextChunks(outPng2);
  assert.equal(chunks2.filter((c) => c.keyword === "chara").length, 1);
  assert.equal(chunks2.filter((c) => c.keyword === "ccv3").length, 1);
});

test("PNG 解析：无角色数据块报错", () => {
  const png = core.base64ToBytes(TINY_PNG_B64);
  assert.throws(() => core.parseCardBytes(png), /chara\/ccv3/);
});

test("空白模型 + compactProfile：空字段不导出，未知分区保留", () => {
  const model = core.blankModel("新角色");
  model.profile.custom = { keep: "yes" };
  core.setProfileValue(model.profile, "basic", "age", "18");
  const out = JSON.parse(core.buildCardJson(model, "v3"));
  assert.equal(out.data.name, "新角色");
  assert.equal(out.data.alternate_greetings.length, 0);
  assert.deepEqual(out.data.extensions.xinyu.profile, { v: 1, basic: { age: "18" }, custom: { keep: "yes" } });
  assert.equal(out.data.extensions.xinyu.reply, undefined);
  assert.equal(core.profileValue(model.profile, "basic", "age"), "18");
  assert.equal(core.safeFileName(" 星野/雀 * 测试 "), "星野_雀_测试");
});

test("data URL 互转", () => {
  const png = core.base64ToBytes(TINY_PNG_B64);
  const url = core.bytesToDataUrl(png, "image/png");
  assert.ok(url.startsWith("data:image/png;base64,"));
  assert.deepEqual(Array.from(core.dataUrlToBytes(url)), Array.from(png));
});
