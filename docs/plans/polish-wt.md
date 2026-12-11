# wt を磨く（記録）

## 診断

いま頭に置く物（`bin/bin/wt` は sh 252 行、関数 30 個）

- 状態がグローバル変数（`worktree_path`・`worktree_branch`・`main_checkout`・`log`・`progress_pid`）で、どの関数がどれを読むか名前から当たらない
- 文字列処理が上に漏れている: worktree の一覧（awk）、wt-info から JSON（jq の `capture`）、フォルダ名（sed）、URL 向けの名前（tr）
- `run_recipe` は `set -e` の癖を避けるための sh の入れ子
- `.wt.sh` に計算がある: toypo-api の空きポート探し（while と算術、`wt ls | jq`）、LMA の `cd apps/core-spa … cd ../..`
- `wt.zsh` の `wt rm` は「中にいたら main へ cd して、失敗したら戻る」を手で書いている
- `.wt.sh` の約束（関数名・どこで動くか・ログ・`wt-info:`）が使い方に無い
- 出す URL が開いて使えない（toypo4store-web は作業名つきの URL だとログインできない）

目標の物（Ruby、上から 使い方 → コマンド → 物 → 配管）

| 物 | 知っていること | 知らないこと |
|---|---|---|
| `Repository` | main のフォルダ、worktree の一覧、ブランチの有無、新しい worktree の置き場所 | `.wt.sh` の中身、表示 |
| `Worktree` | フォルダ・ブランチ、wt-info とログの場所、未コミットの変更 | ほかの worktree |
| `Recipe` | `.wt.sh` の関数を worktree の中で動かし、出力をログへ | 関数の中身 |
| `ProgressLine` | 端末なら、ログの最後の行を毎秒描く | ログの意味 |

入口: `new`・`rm`・`ls`・`path`、`.wt.sh` から `copy-from-main`・`main`・`name`・`free-port`

小さな段

1. `.wt.sh` を直す（URL、hc-bg の新しい入口、ポートの計算を `wt free-port` へ、LMA の cd）
2. `bin/bin/wt` を Ruby に書き直す（Python のテストを通したまま）
3. テストを minitest に移す（`scripts/test/wt_test.rb`、配管は `scripts/test/support/wt_*.rb`）
4. `wt.zsh` の `rm` を短くする
5. `docs/wt.md`、cheatsheet の行

## やったこと

- d096574 `bin/bin/wt` を Ruby（/usr/bin/ruby 2.6、標準ライブラリだけ）に書き直す。使い方に `.wt.sh` の約束と `free-port` を足す
- ac363ca `.wt.sh` 3本: toypo4store-web・toypo-api は `url=http://<app>.localhost` と `switch=portless-switch <app>` を出す。hc-bg の新しい入口（`wait <名前> <URL>`、`restart <名前>`）に合わせる。toypo-api の空きポート探しを `wt free-port` へ、LMA の `cd … cd ../..` をサブシェルへ。テストを minitest へ（`scripts/test/wt_test.rb`・`wt_recipes_test.rb`、配管は `support/wt_sandbox.rb`・`wt_recipe_sandbox.rb`）。`scripts/test_wt.py` は消す。`wt.zsh` の `rm` を「中にいて消えたら main へ cd」の3行にする
- 910d603 `docs/wt.md`（48行）と cheatsheet の wt の2行
- bf66aed 読み手の目（新しいエージェント、20件）で止まった所のうち、hc-bg と `wt cd` の一覧以外を直した: git の呼び方を `git_output(フォルダ, ...)`・`run_git(フォルダ, ...)` にそろえる、`take_option`・`take_flag`、条件の中の副作用を変数に受ける、フォルダ名と URL 用の名前を `Worktree` に寄せる（`folder_name_for`・`url_name`）、`.wt.sh` を `WT_RECIPE`・`WT_FUNCTION` で動かす、ログが無ければ空として読む、toypo-api の値を `wt_setup` の中で受ける、`wt.zsh` から jq の `.branch` を消し関数に名前を付ける、テストは `let`・`touch`・`HcBgCall`
- e99523a リードの指摘: `cmd_new`・`cmd_rm` を手順だけにする（`choose_place_for` → `create`、`recipe.set_up`・`tear_down`、失敗の文は `setup_failed` などに名前）。`.wt.sh` へは位置引数で渡し、テストの偽物も環境変数を使わない
- 941d5cd `docs/wt.md` を使う人の順（毎日の手順と `wt ls` の値 → 道具ごとの地図 → `.wt.sh` の約束、56行）に並べ直す

## 確かめたこと

- `mise run test` → `13 files, 0 failed`（wt_test 35件・wt_recipes_test 6件を含む）
- toypo4store-web で `command wt new wtcheck-store` → JSON に `url=http://web.toypo.localhost`・`switch=portless-switch web.toypo`・`restart=hc-bg restart wtcheck-store-store`。`http://wtcheck-store.web.toypo.localhost` は 200。`hc-bg restart wtcheck-store-store` で起動し直せた。`command wt rm wtcheck-store` → worktree・ブランチ・hc の端末・portless の経路が全部消えた
- herdr の space を開けないよう、確かめは zsh の関数でなく `command wt` で行った。ペインは開いていない
- toypo-api の本物: `command wt new wtcheck-api` → JSON に url・switch・rails・sidekiq・restart・local=http://localhost:22000・db=localhost:20000・redis=localhost:21000。`http://localhost:22000/` と `http://wtcheck-api.api.toypo.localhost/` は 301（Rails が応答）。20000・21000 は nc で開いている。`hc-bg restart wtcheck-api-rails` の後 `hc-bg wait` も通った。`command wt rm wtcheck-api` の後、コンテナ・ボリューム・hc の端末・portless の経路・ブランチ・フォルダは 0 件、22000 は閉じた。portless-switch と持ち主の feat-a には触っていない
- toypo-api で `wt free-port 20000/21000/22000` → 20000・21000・22000（今は wt-info にポートを持つ worktree が無い）

## 決めたこと

- ポートは3つ別々に `wt free-port` で選ぶ（前は同じ差分でそろえていた）。ほかの worktree が使うポートは wt-info の `localhost:<port>` から読む。toypo-api は db・redis・local を wt-info に出しているので、3つとも飛ばせる
- LMA の `url` は作業名つきのまま（API へは vite の proxy を通るので CORS にかからない。直すことの対象は store と API だけ）
- `wt --help`（と `-h`・`help`）は使い方を stdout に出して 0 で終える。引数の誤りは今までどおり stderr と 1
- herdr の space の開け閉めは `wt.zsh` に残す（Ruby に移すと、エージェントの `wt new` でも space が開く）
- `wt cd` の候補一覧と補完の `sed` は残す（1行で、wt に入口を足すほどではない）

## 残したこと
(1) `wt cd` の候補と補完の `git worktree list | sed` は残す（wt に一覧の入口を足すかは持ち主が決める）。(2) LMA の `cd apps/core-spa` はサブシェルのまま（hc-bg にフォルダを渡す入口を足すかは bg の領域）。(3) toypo-api のコンテナを待つ `until` は残す（compose に healthcheck が無く、`up --wait` が使えない）。(4) `wt new -b`（値なし）は、全体の使い方を出して 1 で終える（前は1行の使い方）

## 二巡目（大きさを仕事に比例させる）

| 道具 | 元（sh） | 一巡目 | 今 |
|---|---|---|---|
| `bin/bin/wt` | 252 | 376 | 345（1.37倍） |

畳んだ物: `UsageError`（知らないコマンドは `abort(USAGE)`、`-b` だけは1行の使い方に戻る）、`cmd_help`、`ProgressLine`（状態の無いクラス → `Recipe` の中のメソッド）、`git_worktree_list`・`accepts_connection?`（1回しか呼ばれない）、`Repository`・`Worktree` の `initialize` と `attr_reader`（`Struct` に）、`current_worktree` の一覧の探し直し。USAGE と `cmd_` は変えていない。
元より増えた分: USAGE に `.wt.sh` の約束（8行、直すことの1つ）、`free-port`（`.wt.sh` から移した計算）、失敗の文に付けた名前（リードの指摘）。

## 三巡目（決めたこと9・通しで読んだ記録）

- 633565b `.wt.sh` の約束の正本を `wt --help` に（`wt cd` の行も）。`wt name` は24文字まで。3本の `.wt.sh` は `hc-bg start "$work_name-<役>"`、toypo-api のファイル書きと起動は `wt_setup` の中へ、LMA は `$(cd … && hc-bg start …)`。docs/wt.md と cheatsheet は `--help` を指す1行、`wt path`・`lma` を足す。free-port の usage を1つに。`run_in_shell` に `例:` の1行
- 確かめ: `mise run test` → `20 files, 0 failed`。toypo4store-web で `command wt new wtcheck-n9` → 端末 `wtcheck-n9-store`、`wt rm` の後 `hc ls --all` に wtcheck は 0 件
- 残したこと: `.wt.sh` に関数が無くても「running wt_setup」と出る（低、そのまま）。`main` だけ `cmd_` を通らない（低、そのまま）。テストの `. "$0"; wt_setup` は wt 本体の呼び方と少し違う（関数の有無を見ない）が、関数がある `.wt.sh` だけを読むので残す。高1（support の作り直し）はまだ

## テストの support の作り直し（高1）

- 前: 17 個・名前の系統3つ（`Sandbox`／`BinToolWorld`・`LinkWorld`・`HerdrModsWorld`・`RunTestsWorld`・`LaunchctlWorld`／`FakeCommands`・`HookRunner`、ほかに `WtSandbox`・`WtRecipeSandbox`・`HcBgSandbox`・`PortlessSwitchSandbox`・hooks の5つ）。後片づけは `cleanup`・`remove`・`clean_up`、結果の Struct は4つ、偽のコマンドの作り方は5つ
- 今: 土台 `Sandbox`（`scripts/test/support/sandbox.rb`）1つと、それを継ぐ `<道具>Sandbox` 14 個（BinTool・Link・HerdrMods・RunTests・PortlessProxy・Wt・WtRecipe・HcBg・PortlessSwitch・CommentCheck・GuardBash・ObsidianLink・QuizGrade・ReplyCheck）。後片づけは `cleanup`、結果は `Sandbox::Run`（`exit_code` は数・`stdout`・`stderr`・`output`・`json`）、偽のコマンドは `fake_command(名前, replies:, exit_code:, reads_input:, picks:, then_ruby:)` の1つ（引数と場所を `calls`・`call_folders` で読む）。テストの変数は全部 `sandbox`（`let`）
- 決めたこと: hooks の support も同じ土台を `require_relative "../../../../scripts/test/support/sandbox"` で継ぐ（同じ言葉を2か所に持たない）。テストはリポジトリからだけ走るので、~/.claude 側のリンクからは読まない。テスト用の環境変数（`FZF_PICKS`・`OPEN_STARTS_HERDR`・`BOOTSTRAP_FAILS`・`RUNS_FILE`）は、sandbox の中のファイルに置き換えた。偽のコマンドの「状態」（herdr が起きているか、launchctl に入っているか）は `then_ruby` の数行で書く
- コミット: 129f4e3・2df75c5・3fcb74c・9366913・ee775c7・8ce4e1c。it の文と確かめる中身は変えていない（変えたのは変数名・メソッド名・`status` → `exit_code`）
- 本物: toypo4store-web で `command wt new wtcheck-last` → 直接の URL 200 → `hc-bg restart wtcheck-last-store` → `hc-bg wait` 通過 → `wt rm`。toypo-api で `wtcheck-last-api` → `localhost:22000` 301 → restart と wait 通過 → `wt rm`。残りはコンテナ 0・ボリューム 0・hc の端末 0・portless の経路 0・ブランチ 0・フォルダ 0
- 残したこと: アサーション用のモジュール2つ（`CommentCheckAssertions`・`GuardBashAssertions`）はそのまま。`WtSandbox#wt_on_a_terminal` だけは PTY のため `run` を通さない
