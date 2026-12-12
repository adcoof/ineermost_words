"""从 tool/l10n_en.json 生成 lib/l10n/translations_en.dart。

改英文文案时编辑 JSON，然后运行：python tool/merge_l10n.py
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASE = ROOT / "tool" / "l10n_en.json"
data = json.load(open(BASE, encoding="utf-8"))

lines = [
    "/// 中文 → 英文文案表。",
    "///",
    "/// 键是 UI 中的中文原文；AppText / tr() 在英文模式下按键查表。",
    "/// 带 {name} 的是模板，由 AppLocalizations.trArgs 替换。",
    "///",
    "/// 本文件由 tool/merge_l10n.py 从 tool/l10n_en.json 生成；",
    "/// 请编辑 JSON 后重新运行脚本，不要手改本文件。",
    "library;",
    "",
    "const Map<String, String> kEnglishText = {",
]
for k, v in data.items():
    lines.append(
        f"  {json.dumps(k, ensure_ascii=False)}: "
        f"{json.dumps(v, ensure_ascii=False)},"
    )
lines.append("};")
(ROOT / "lib" / "l10n" / "translations_en.dart").write_text(
    "\n".join(lines) + "\n", encoding="utf-8"
)
print(f"generated {len(data)} entries")
