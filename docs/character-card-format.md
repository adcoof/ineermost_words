# 角色卡格式契约（App / 网页编辑器 / 服务端共用）

本文档描述心语（ineermostwords）角色卡导入/导出、网页端编辑器与服务端云端校验共同遵守的 JSON 结构。修改任何一方时必须同步本文件与夹具（`website/editor/fixtures/`、Dart 测试夹具）。

## 1. 包装结构

| 格式 | 结构 |
| --- | --- |
| SillyTavern V1（扁平） | 字段直接位于根对象 |
| SillyTavern V2 | `{"spec":"chara_card_v2","spec_version":"2.0","data":{...}}` |
| SillyTavern V3 | `{"spec":"chara_card_v3","spec_version":"3.0","data":{...}}` |
| PNG 角色卡 | PNG 的 `tEXt` 块：`chara`=UTF-8 JSON → base64；`ccv3`=UTF-8 JSON → base64。读取优先 `ccv3` 再回退 `chara`；导出同时写入两者并替换旧同名块 |

## 2. 核心字段（`data`）

| ST 字段 | 心语含义 |
| --- | --- |
| `name` | 角色名字 |
| `description` | 角色描述（人设） |
| `personality` | 性格 |
| `scenario` | 场景 |
| `first_mes` / `first_message` | 开场白 |
| `mes_example` / `example_dialogue` | 对话示例 |
| `alternate_greetings` / `alternateGreetings` | 备用开场白数组 |
| `creator` | 作者（映射 `profile.creator.author`） |
| `character_version` | 角色版本（映射 `profile.creator.version`） |
| `creator_notes` | 创作者备注（映射 `profile.creator.notes`） |
| `tags` | 标签数组（字符串时按逗号拆分） |
| `system_prompt` | 卡内系统提示（映射 `profile.runConfig.systemPrompt`） |
| `post_history_instructions` | 历史后置指令（映射 `profile.runConfig.postHistoryInstructions`） |
| `nickname` | 昵称（映射 `profile.basic.nickname`；导出 V3 时写入 `data.nickname`，V2 不写） |
| `extensions` | 第三方扩展对象；`xinyu` 为心语自有扩展 |
| `character_book` | 世界书：`{...bookMeta, entries:[...]}` |

### 未识别字段保留

- 根级未识别字段（除 `spec`/`spec_version`/`data`）→ 导出时 `putIfAbsent` 合并回根。
- `data` 级未识别字段（见上表之外，Dart `_knownDataKeys`）→ 导出时仅当目标键不存在时合并。
- 第三方 `extensions`（除 `xinyu` 外）原样保留。
- 世界书条目：保留原始对象全部字段；导出时覆盖 `keys / content / enabled / position / insertion_order / depth`。

## 3. `extensions.xinyu` 心语扩展

```json
{
  "format": 1,
  "profile": { "v": 1, "basic": {}, "appearance": {}, "background": {}, "relationships": {}, "language": {}, "interaction": {}, "creator": {}, "runConfig": {}, "...未知扩展键": "原样保留" },
  "source": "manual | st_v1 | st_v2 | st_v3 | builtin",
  "reply": { "maxSegments": 2, "maxChars": 120 }
}
```

### 3.1 `profile` 分区（`extensions.xinyu.profile`）

| 分区 | 字段 |
| --- | --- |
| `basic` | `nickname, age, gender, race, identity` |
| `appearance` | `summary, hair, eyes, outfit, height, body, features` |
| `background` | `origin, experiences, keyEvents, secrets, goals` |
| `relationships` | `userRelation, initialCloseness, direction, others` |
| `language` | `tone, habits, verbalTics, commonPhrases, taboos` |
| `interaction` | `replyLength, initiative, emotionExpression, behaviorTendency` |
| `creator` | `author, version, tags[], notes, copyright` |
| `runConfig` | `systemPrompt, postHistoryInstructions` |

- 导入时以 `extensions.xinyu.profile` 为底，再用 ST 标准字段的非空值覆盖对应字段（昵称/作者/版本/标签/备注/系统提示/后置指令）。
- 导出时已知分区去除空字符串字段与空分区，保留 `v: 1` 与未知顶层键。
- 解码时未知顶层键保留在 `extra`，避免往返丢失未来新增分区。

### 3.2 `reply`（角色单独回复配置）

- 可选对象；缺省或字段为 `null` 表示该维度跟随全局默认。
- `maxSegments`：整数 1–8；`maxChars`：整数 20–500。
- 导入：非法类型忽略并告警；越界数值夹取到范围并告警。
- 导出：仅写入非空维度；两维都为空时省略 `reply` 键。
- 服务端：校验 `extensions.xinyu.reply`（或 `data.extensions.xinyu.reply`）取值，非法返回 400。

## 4. 世界书条目（`character_book.entries[]`）

| 导出字段 | 说明 |
| --- | --- |
| `keys` | 关键词数组（导入兼容 `key`） |
| `content` | 注入内容 |
| `enabled` | 是否启用（布尔） |
| `position` | `before_char` / `after_char`（导入兼容 `before/after` 与 0/1） |
| `insertion_order` | 优先级（导入兼容 `priority`，取整） |
| `depth` | 深度（取整） |

## 5. 云端角色卡 API 校验（server/app.py）

- `name`：1–100 字符；`format`：`v1/v2/v3/png`（默认 `v3`）。
- `card`：JSON 对象，UTF-8 序列化默认 ≤512KB。
- `avatarBase64`：合法 PNG（签名 + IHDR + IEND，尺寸 1–8192，默认 ≤2MB），支持 `data:image/png;base64,` 前缀。
- 每用户最多 50 张、立绘合计 ≤20MB（环境变量可覆盖）。
