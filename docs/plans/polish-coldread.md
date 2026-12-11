# 初見で読んだ記録（polish-coldread）

## 総評

- 道具の本体（wt・hc-bg・portless-switch・ide）は1本ずつなら上から読める。wt は「USAGE → main → cmd_ → クラス」の順で、持ち主が自分で直せる形になっている
- 止まるのは、道具を「並べて」読んだとき。骨組み・help の出し方・表示の言語が道具ごとに違い、1本読むたびに作法を覚え直すことになる
- いちばん重いのはテストの support。補助のクラスが scripts と hooks で計 17 個あり、名前の系統が3つ（World・Sandbox・FakeCommands）、後片づけのメソッド名が3つ、偽コマンドの作り方が5つある。テストを読む前に support の語彙を覚える必要がある
- 毎日の手順は wt.md だけで回せる。ただし `wt cd` は `wt --help` に無く、`wt path` は docs に無い
- 直す量は小さい物が多い。高の2件（support の統一と、道具の骨組みをそろえること）を先に片づければ、残りは1件ずつ直せる

確かめ方: 全ファイルを上から読み、`bin/bin/<道具> --help`（引数なし・誤った引数も）を実際に打ち、`/usr/bin/ruby scripts/run_tests.rb` → `20 files, 0 failed`。以下、【事実】は打って・読んで確かめた事、【推測】は持ち主の読み方についての見立て。

---

## 高

### 1. テストの support の語彙が多すぎる

- 場所: `scripts/test/support/*.rb`（11 ファイル）、`claude/.claude/hooks/support/*.rb`（6 ファイル）
- 止まった理由【事実】
  - クラス名の系統が3つ: `BinToolWorld`・`LinkWorld`・`HerdrModsWorld`・`RunTestsWorld`・`LaunchctlWorld` ／ `Sandbox`・`WtSandbox`・`WtRecipeSandbox`・`HcBgSandbox`・`PortlessSwitchSandbox` ／ `FakeCommands`。World と Sandbox の違いは名前からは分からない
  - 後片づけの名前が3つ: `cleanup`（Sandbox・各 World）、`remove`（FakeCommands・HcBgSandbox・PortlessSwitchSandbox・hooks の各 Sandbox）、`clean_up`（WtSandbox・WtRecipeSandbox）
  - 実行結果の Struct が4つ: `Sandbox::Run`（`exit_code`・`output` あり）、`FakeCommands::Result`（status が数）、`WtSandbox::Result`（status が Process::Status、`json` あり）、`WtRecipeSandbox::Result`、ほかに `HookRunner::Result`。同じ「status」が、数のときと Process::Status のときがある（`hc_bg_test.rb` は `.status` が 1、`wt_test.rb` は `.status.exitstatus`）
  - git の名前の定数が2つ: `Sandbox::GIT_IDENTITY` と `WtSandbox::GIT_ENV`（中身は同じ）
  - 偽コマンドの作り方が5つ: `Sandbox#fake_command`（sh）、`WtSandbox#command`（sh）、`WtRecipeSandbox#write_command`（sh）、`BinToolWorld::RECORDING`（Ruby、引数を `.calls` に記録）、`FakeCommands::FAKE`（Ruby、`.json` の返事表を読む）。RECORDING と FAKE は「引数を `<名前>.calls` に1行 JSON で書く」部分が同じ文で2回ある
  - `WtSandbox`・`WtRecipeSandbox`・`FakeCommands` は `Sandbox` を使わず、tmpdir の作成と削除を自分で書いている
- 直す案（小さく）: `Sandbox` を1つの土台にする（`root`・`write`・`fake_command`・`run`・`git`・`cleanup`、結果は1つの `Run`）。各ツールの support は「そのツールの言葉の動詞」（`hc_knows`・`running` など）だけを足す。名前は `<道具>Sandbox` にそろえ、World をやめる。1回で全部でなく、まず後片づけの名前と Result を1つにする所から
- 重さ: 高（持ち主の「テストが読みにくい」に直接当たる）

### 2. 道具ごとに骨組み・help・表示の言語が違う

- 場所: `bin/bin/*`、`scripts/*.rb`、`claude/.claude/hooks/*/*.rb`
- 止まった理由【事実】（打って確かめた）

| 道具 | 骨組み | `--help` | 引数なし | 誤りの出し方 | 表示の言語 |
|---|---|---|---|---|---|
| wt | `main(args)` ＋ `Failure` 例外 ＋ 最後に rescue | stdout・exit 0 | USAGE・exit 1 | `wt: ...` | 英語（コメントは日本語） |
| hc-bg | `main(args)` ＋ `abort` | **無い**（USAGE・exit 1） | USAGE・exit 1 | `hc-bg: ...` | 英語 |
| portless-switch | `main(args)` ＋ `warn`/`exit 2`/`run_or_exit` | stderr・**exit 2** | stderr・exit 2 | 子の終了コードをそのまま返し、自分の文は出さない | 英語 |
| ide | `main(args)` ＋ `abort` | stdout・exit 0 | fzf | `ide: ...` | USAGE 英語、エラーと fzf の見出しは日本語 |
| obs・git-bc・git-fixup | 上から書いた手順（main なし） | 無い | usage・exit 1 | `obs: usage:` ／ `usage: git bc` | usage 英語、エラー日本語 |
| link.rb・herdr_mods.rb・run_tests.rb | `main`（ARGV を直接読む） | stdout・exit 0 | 実行 | `link.rb: ...` | USAGE 英語、進み具合は日本語（herdr_mods.rb:81 だけ英語） |
| hooks | guard_bash・obsidian_link は手順、ほかは `main` ＋ rescue | `PURPOSE`（ほかは `USAGE`） | — | `【hook guard_bash】` ／ `comment_check:` ／ `quiz-grade:`（フォルダ名は quiz_grade） | 日本語。reply_check.rb:69 だけ英語の文 |

- 【推測】持ち主は1本ごとに「この道具は help を何で出すか、失敗をどう返すか」を読み直すことになる。また日本語と英語が1つの画面に混ざる（例: `ide` の USAGE は英語、`ide foo` のエラーは日本語）
- 直す案（小さく）: 決めを1つ書いて全部をそろえる。例: 「`-h`/`--help` は stdout・exit 0、誤った引数は `<道具>: usage: ...` を stderr・exit 1、表示は日本語（または英語）に統一」。hc-bg に `--help` を足し、portless-switch の exit 2 を 1 にする所から。hooks の `PURPOSE` は `USAGE` にそろえる
- 重さ: 高

---

## 中

### 3. `wt cd` は help に無く、`wt path` は docs に無い

- 場所: `docs/wt.md:3`（「使い方の全部は `wt --help`」）、`bin/bin/wt:7-30`、`zsh/.zshrc.d/wt.zsh:3`
- 止まった理由【事実】: 毎日の手順（wt.md:16）で使う `wt cd` は zsh の関数にしか無く、`wt --help` に出ない。逆に `wt --help` の `wt path` は wt.md・cheatsheet のどちらにも無い。「全部は --help」が成り立っていない
- 直す案: wt の USAGE に「`wt cd [branch]` 移る（zsh の関数。path を使う）」の1行を足す。または wt.md:3 の文を「cd は zsh の関数」と直す
- 重さ: 中

### 4. `.wt.sh` が3本で3つの形。値が裏で渡る所がある

- 場所: `wt/work/toypo-api/.wt.sh:7-11,28-46`、`wt/work/toypo-lma-builder/.wt.sh:9-10,24-27`、`wt/work/toypo4store-web/.wt.sh`
- 止まった理由【事実】
  - toypo-api: `wt_setup` で作った `postgis_port` などを、`write_compose_override`・`append_ports_to_env`・`report_addresses` が引数なしで読む（関数を読んだだけでは値の出どころが分からない）
  - toypo-lma-builder: `start_dev_server` の中で `lma_terminal=` に代入し、`wt_setup` がそれを使う。wt.md の約束「値は `$(...)` で受け、`wt_setup` の中で名前を付ける」に反している。toypo-api の `rails_terminal=$(start_rails)` は約束どおり
  - toypo4store-web: 関数を分けず全部 `wt_setup` の中。21 行で一番読みやすい
- 直す案: lma を `lma_terminal=$(start_dev_server)` にする（api の `start_rails` と同じ形）。api の3つの関数は、ヒアドキュメントを `wt_setup` の中に戻すか、値を引数で渡す
- 重さ: 中

### 5. `.wt.sh` の約束が3か所に書いてある

- 場所: `bin/bin/wt:15-29`（USAGE）、`docs/wt.md:39-47`、`docs/cheatsheet.md` の「`.wt.sh` を置く」行
- 止まった理由【事実】: 同じ約束が3か所にあり、細かさが違う（cheatsheet は「約束は `wt --help`」と言うが、`.git/info/exclude`・`分岐を書かない`・`ログの最後の5行` は wt.md にしか無い）。直すときに3か所を合わせる必要がある
- 直す案: 正本を wt.md にし、USAGE と cheatsheet は「`.wt.sh` の約束は docs/wt.md」の1行にする（または逆に USAGE を正本に）
- 重さ: 中

### 6. 作業の名前の形が4つあり、変換が2つの道具に重複している

- 場所: `bin/bin/wt:212-218`（`folder_name_for`・`url_name`）、`bin/bin/hc-bg:75-78`（`terminal_name`）
- 止まった理由【事実】: ブランチ `feat/Foo_bar` → フォルダ `feat-Foo_bar` → URL 名 `feat-foo-bar` → 端末名 `feat-foo-bar-rails`。URL 名と端末名の前半は同じ式（`downcase.gsub(/[^a-z0-9]/, "-")`）が wt と hc-bg に別々にある。herdr の space 名はブランチのまま（wt.zsh:24）
- 【推測】片方だけ直すと、`wt ls` に出る名前と実際の端末名がずれる
- 直す案: `.wt.sh` が `hc-bg start` に名前を渡す形（`hc-bg start "$work_name-rails" ...`）にして、hc-bg の側の変換をやめる。または wt.md に4つの形を1つの表で書く
- 重さ: 中

### 7. comment_check の main に持つ物が多い

- 場所: `claude/.claude/hooks/comment_check/comment_check.rb:50-70`、`:78-85`
- 止まった理由【事実】
  - 55 行: `markers_for(path) { ... }` のブロックは、拡張子が無いときだけ `yield` で呼ばれる。ブロックの中身がいつ動くかは `markers_for` を読まないと分からない
  - 56・61・62・67 行: `[line, body]` と `[lines, message]` の2種類の組（配列）を `.first`・`.last`・`.map(&:first)` で取り出す。どちらが何かを覚えて読む
  - 21-28 行: `LABELS` の値が `[正規表現, 文]` の組で、63 行で `(prefix, question)` に分解される
  - 定数が 15 個（HOOK_LABEL・BANNED_ADVICE・FIX_FIRST・LABELS・TOOL_DIRECTIVE・HASH・SLASH・DASH・MARKERS_BY_SUFFIX・MARKERS_BY_INTERPRETER・SHEBANG・BODY_START・HEAD_CHARS ほか）
- 直す案: 1行目は先に求めて渡す（`first_line = edit? ? first_line_on_disk(path) : first_line(after)`）。組は `Finding = Struct.new(:lines, :message)` と `Comment = Struct.new(:line, :body)` にする
- 重さ: 中

### 8. portless-switch: 変数とメソッドが同じ名前、URL の出どころが2つ

- 場所: `bin/bin/portless-switch:24,26,31,62-64`
- 止まった理由【事実】
  - 24 行 `pointed_at = pointed_at(...)`、31 行 `menu = menu(...)`。Ruby では動くが、同じ名前が左右で別物になり止まる
  - 26 行は `picked["url"]`（portless の返す url）を使い、27 行・43 行などは `url_of(route)`（hostname から組み立てる）を使う。同じ URL の出どころが2つある
- 直す案: `current = pointed_at(...)`、`choices = menu(...)` のように変数の名前を変える。26 行も `url_of(picked)` にそろえる（portless の url と違う場合があるなら、その理由を1行）
- 重さ: 中

### 9. hc-bg の `hc_run` が位置の引数4つ

- 場所: `bin/bin/hc-bg:39,58,108`
- 止まった理由【事実】: `hc_run(name, Dir.pwd, folder, command)` と `hc_run(name, terminal["cwd"], terminal["labels"][LABEL_KEY], terminal["argv"])`。2つ目と3つ目のどちらが「動かす場所」でどちらが「札にするプロジェクト」かは定義を見ないと分からない
- 直す案: `hc_run(name, command, cwd:, project:)` のようにキーワード引数にする
- 重さ: 中

### 10. herdr_mods.rb の「飛ばした物」が二重否定

- 場所: `scripts/herdr_mods.rb:24,28,35-54`
- 止まった理由【事実】: `skipped = mod_lines(list).reject { |line| install(line, app_home) }`。`install` は「入れた・入れ済み」で true、「Herdr が無くて飛ばした」で false、ほかの失敗は abort。reject で false を集めて skipped と呼ぶので、読むのに2回反転させる。また同じ案内（Herdr を開いてから mise run herdr-mods）が 28 行と 52 行の2回出る
- 直す案: `install` が `:installed`・`:skipped` を返すか、`skipped?` を別にする。案内は 28 行の1回だけにする
- 重さ: 中

---

## 低

| 場所 | 止まった理由 | 直す案 |
|---|---|---|
| `bin/bin/wt:101-102` | 同じ usage の文が2回（`only_argument` に渡し、さらに `raise`） | 文を1つの変数にするか、`Integer(...)` の失敗だけを別の文に |
| `bin/bin/wt:286` | `'. "$0"; if command -v "$1" ...'` の `$0`・`$1` が、後ろの `@file, function` だと分かるまで止まる（bash を書かない読み手） | 変数名を `load_recipe_then_call` のままにし、引数を `sh -ec <script> <file> <function>` と並べた例の1行（`例:`）を添える |
| `bin/bin/wt:277-281` | `.wt.sh` があれば、関数が無くても「running wt_setup」と出る【事実: 読んで確認】 | 気にならなければそのまま |
| `bin/bin/wt:44` | `main` だけ `cmd_` を通らず case の中で直に `puts` | `cmd_main` にそろえるか、そのまま |
| `scripts/test/support/wt_recipe_sandbox.rb:27` | wt が `.wt.sh` を呼ぶ方法（`. "$0"; wt_setup`）を、テスト側でもう一度書いている。wt 本体は `command -v` で関数の有無を見るので、すでに少し違う | wt の呼び方を1か所にする（例: テストも本物の `wt new` を通す）か、違いを許すと決めて残す |
| `scripts/test/wt_recipes_test.rb:5-9` | `@sandbox` を `wt_setup_of` の中で代入し、`after` が使う（値が裏で渡る）。ほかのテストは `before`/`let` | `let(:sandbox)` にそろえる |
| hooks のテストと `hc_bg_test.rb`・`portless_switch_test.rb` | `@s` という名前（何の s か分からない）。`GuardBashAssertions` などはテストの `@s` を暗に使う | `@sandbox` にする |
| `claude/.claude/hooks/reply_check/reply_check.rb:40,72`、`reply_check_test.rb:5-6` | 例が `mise run check:wt` で、mise.toml に無いタスク | 例を `mise run test` に |
| `claude/.claude/hooks/reply_check/reply_check.rb:12` | PURPOSE は「check n/n ✓」、実物は `【hook reply_check】check n/n (12ms) ✓` | PURPOSE を実物に合わせる |
| `README.md`（シンボリックリンクの仕組み） | 「`EXCLUDE`（docs scripts）」とあるが、コードの名前は `NOT_PACKAGES`。隠しフォルダも外す事が README に無い | README の語を `NOT_PACKAGES` に合わせ、隠しフォルダを足す（または `link.rb --help` へ寄せて消す） |
| `docs/wt.md:22-29` | `wt ls` の表に toypo-lma-builder の鍵 `lma` が無い | 「`rails`・`sidekiq`（web: `store`、lma: `lma`）」 |
| `mise.toml:25` | herdr-mods の description が中の手順まで説明している（`mise tasks` で1行に収まらない） | 「herdr-app の mod を herdr-mods.txt の版どおりに入れる」まで |
| `scripts/test_nvim_keys.py:2` | 実行方法が `python3 -B -m unittest discover ...` と書かれ、`mise run test` と違う | `mise run test` に |
| `scripts/system.sh:5,14` | `./scripts/...` の相対パスで、mise からしか動かない【推測: 手で打つと止まる】 | `$(dirname "$0")` から組む |

---

## よかった所（残す形）

1. **テストの it がそのまま仕様になっている**。`wt_test.rb` の describe/it だけ並べると「new は JSON を返す」「wt_setup が失敗したら worktree は残す」「ほかに無いコミットを持つブランチは残す」と、道具の決めごとが日本語で読める。hooks のテスト（guard_bash・reply_check）も同じ。support を統一しても、この it の書き方は残す
2. **wt の上から下への順**。USAGE → `main` の case → `cmd_new`/`cmd_rm`（手順が5〜8行）→ `Repository`・`Worktree`・`Recipe`。失敗は `Failure` 1つで、出口は最後の rescue だけ。コメントは外の道具の癖（`理由:`）と出力の例（`例:`）だけで、説明のコメントが無い
3. **小さい道具の小ささ**。`toypo4store-web/.wt.sh`（21 行、上から並べるだけ）、`ide` の `LAYOUTS`（分け方と絵が隣にあり、データを見れば形が分かる）、`guard_bash.rb`（47 行、止める条件が1行ずつ並ぶ）、`link.rb --help` の OK/NG/PRUNE の3行。この大きさと形を他の道具の目安にする
