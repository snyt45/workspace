# 朝の続きの記録（polish-2）

計画は `docs/plans/2026-12-12-polish-2.md`。順番は 11 → 12 → 10。

## 11 テストの置き場

テストと support を、リポジトリの直下の `test/` へ移した。

```
test/
├── bin/       wt・hc_bg・portless_switch・ide・obs・git_pickers（git-bc と git-fixup）
├── scripts/   link・herdr_mods・portless_proxy・run_tests
├── hooks/     comment_check・guard_bash・obsidian_link・quiz_grade・reply_check
├── wt/        wt_recipes（wt/work/*/.wt.sh）
└── support/   sandbox.rb と、道具ごとの <道具>_sandbox.rb（hook の分も同じ所に）
```

決めたこと:
- 道具の場所は `Sandbox::DOTFILES`（リポジトリの直下）から書く。`File.expand_path("../../..", __dir__)` の数え方を各 support に持たない
- hook の support も `test/support/` に置く（土台の `sandbox.rb` と同じ所。`../../../../scripts/test/support/sandbox` のような上り下りが消える）
- `test/` は `link.rb` の対象外（`NOT_PACKAGES`）。テストを1つ足した
- Python のテスト（`test_statusline_usage.py`・doc の `test_*_check.py`・`test_nvim_keys.py`）は、12 で Ruby にするときに `test/` へ移す
