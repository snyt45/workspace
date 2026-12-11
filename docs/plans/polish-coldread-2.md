# 冷読 2（2026-12-12）

## 総評

- 毎日の操作は `docs/wt.md` の「毎日の手順」8行だけでできる。`wt --help`・`hc-bg --help`・`portless-switch --help` も、打って確かめた範囲ではコードの動きと合っていた。
- 道具の本体（wt・hc-bg・portless-switch）は、上から `main` → `cmd_` → 小さなメソッドの順で読める。持ち主が自分で直せると感じられる大きさになっている。
- 止まる所は「道具どうしの書き方のずれ」と「.wt.sh の約束と、実物の .wt.sh のずれ」に集まっている。どちらも小さく直せる。
- テストは、`it` の文と sandbox の動詞（`hc_knows`・`running`・`fzf_picks`・`menu_shown_for`）だけで仕様が読める。ただし偽のコマンド（`fake_command`）の決まりを知らないと、期待値がどこから来たか分からない所が残る。

## 止まった所（重い順）

### 1. 偽のコマンドの決まりが見えない（高）

- 場所: `scripts/test/support/sandbox.rb:28-44`・`:78-81`。使う側は `wt_recipe_sandbox.rb:14-15`・`bin_tool_sandbox.rb:8-13`・`herdr_mods_sandbox.rb:25-26`・`portless_proxy_sandbox.rb:10-17`
- 止まった理由（確かめた事実）:
  - `FAKE_COMMAND` は文字列で書いた Ruby で、`words.pop until ... replies.key?(words.join(" "))` によって「引数の先頭が一番長く一致した返事」を返す。この決まりは名前にも出ていないので、`hc_lists` の `"ls --json"` や `hc_knows` の `"get t2"` がなぜ当たるのか、テストを読むだけでは分からない。
  - `then_ruby:` で後ろに足す Ruby は、`FAKE_COMMAND` の中のローカル変数 `folder` を使っている（`bin_tool_sandbox.rb:10`）。値が裏から渡っている。
  - 偽物のふるまいを切り替える手段が、目印のファイルになっている（`herdr-is-up`・`open-starts-herdr`・`registered`・`bootstrap-fails`）。どのファイルが何を意味するかは、文字列の中の Ruby を読まないと分からない。
  - `wt_recipe_sandbox.rb:14` の偽の `wt free-port` は渡された数をそのまま返す。このため `wt_recipes_test.rb:43` の「ポートは wt free-port で 20000・21000・22000 から選ぶ」は、実際には「.wt.sh がその数を渡している」ことしか確かめていない。テストの文と中身がずれている。
  - hooks の support は `require_relative "../../../../scripts/test/support/sandbox"`（`claude/.claude/hooks/support/*.rb:2`）で、4段上の別パッケージから `Sandbox` を持ってくる。
- 直す案（小さく）: `FAKE_COMMAND` の中の一致の仕方を `def reply_for(argv)` のような名前つきのメソッドにする。`then_ruby` が使う `folder` は `then_ruby` を書く側に引数として見える形にする（例: `fake_command(..., then_ruby:)` の中で `calls_file` を使う決まりにそろえる）。`wt_recipes_test.rb:43` の `it` の文を「.wt.sh は 20000・21000・22000 を wt free-port に渡す」に直す。
- 重さ: 高

### 2. .wt.sh の約束と、実物の .wt.sh が合っていない（高）

- 場所: `bin/bin/wt:24-27`（`wt --help` の .wt.sh の節）と `wt/work/*/.wt.sh:1-3`、`wt/work/toypo-api/.wt.sh:3`・`:21`・`:55`
- 止まった理由（確かめた事実）:
  - `wt --help` は「値は `$(...)` で取って wt_setup の中で名前を付ける。ほかの関数は wt_setup の変数を読まない」と言う。しかし3つの .wt.sh はどれも `work_name=$(wt name)` と `app=...` を関数の外（ファイルの先頭）に置き、toypo-api の `wt_teardown` は先頭の `compose_project` を読んでいる。約束に「ファイルの先頭の変数」の話が無いので、持ち主は「これは約束違反か」で止まる。
  - toypo-api では、同じ compose のプロジェクト名を2つの道で渡している。起動は `.env` に書いた `COMPOSE_PROJECT_NAME`（`:21`）、停止は `docker compose -p "$compose_project"`（`:55`）。
  - `docs/wt.md:48` は「.wt.sh の約束は `wt --help` が正本」と言うが、その正本は英語で、10行の中に6つの決まりが続けて詰まっている（`bin/bin/wt:20-27`）。
- 直す案（小さく）: `wt --help` の節に「wt_setup と wt_teardown の両方で使う値は、ファイルの先頭で名前を付ける」の1行を足し、wt_setup の中だけの値と分ける。toypo-api は起動か停止のどちらかにそろえる（例: 停止も `.env` に任せて `-p` を外す。または起動にも `-p` を付ける）。
- 重さ: 高

### 3. 道具ごとに、使い方の出し方と失敗の出し方が違う（中）

- 場所: `bin/bin/wt:7-8`・`:54`、`bin/bin/hc-bg:6-7`・`:30`、`bin/bin/portless-switch:5-6`・`:15-19`、`bin/bin/obs:4-9`、`bin/bin/git-bc:4-9`、`scripts/link.rb:4-5`、`claude/.claude/hooks/guard_bash/guard_bash.rb:24-27`、`claude/.claude/hooks/quiz_grade/quiz_grade.rb:79`、`claude/.claude/hooks/reply_check/reply_check.rb:69`
- 止まった理由（確かめた事実）:
  - 使い方の1行目が3つの形に分かれている。`wt - ...`・`hc-bg - ...`・`ide - ...` の形、`usage: portless-switch <name>` の後に説明が続く形（link.rb・herdr_mods.rb・run_tests.rb も）、`usage: obs <file>   説明` の1行の形（git-bc・git-fixup も）。
  - 知らない引数のとき、wt は USAGE 全体を stderr に出す（`wt:54`）。ほかは `道具: usage: ...` の1行を出す。wt だけ `help` も受け付ける。
  - 骨組みも2つある。`main` を持つ物（wt・hc-bg・portless-switch・ide・link.rb・quiz_grade・reply_check・comment_check）と、上から流す物（obs・git-bc・git-fixup・guard_bash・obsidian_link）。
  - 名前のずれ: ファイルは `quiz_grade` だが、エラーの頭は `quiz-grade:`（`quiz_grade.rb:79`）。
  - 言語のずれ: 道具の表示は英語、hooks の使い方と Claude への文は日本語。`reply_check.rb:69` は日本語の reason の中に英語の1文（`No evidence for lines that say you checked:`）が混ざる。`scripts/system.sh`・`macos.sh` の表示は日本語で、同じ setup の `link.rb` の表示は英語。
- 直す案（小さく）: 使い方の1行目は `道具 - 一言` にそろえ、知らない引数は `道具: usage: ...` の1行にそろえる（wt の `else abort(USAGE)` を1行に直す）。`quiz-grade:` を `quiz_grade:` に直す。`reply_check.rb:69` の英語を日本語にする。
- 重さ: 中

### 4. Ruby が2つあり、どちらで動くのか読み手が迷う（中）

- 場所: `mise.toml:1-2`（`ruby = "3.3.14"`）、全道具の `#!/usr/bin/ruby`、`scripts/run_tests.rb:37`、`bin/bin/wt:324`・`:334`
- 止まった理由: 確かめた事実として、`/usr/bin/ruby` は 2.6.10 で、道具もテストもこちらで動く。wt のコメントも「Ruby 2.6 の …」と言う。一方で dotfiles の `mise.toml` は ruby 3.3.14 を入れる。何のための 3.3.14 かがどこにも書かれていない。推測では ruby-lsp 用（`claude/.claude/settings.json` に 3.3.14 の語がある）。
- 直す案（小さく）: README の「dotfilesセットアップ」の表か `mise.toml` の task の description に、「道具とテストは macOS の /usr/bin/ruby（2.6）で動く。mise の ruby は ○○ 用」と1行書く。
- 重さ: 中

### 5. toypo-api の Rails の起動が1行に詰まっている（中）

- 場所: `wt/work/toypo-api/.wt.sh:32-36`
- 止まった理由: 3行の「理由:」の後に、`hc-bg start` ＋ 名前 ＋ `env RAILS_DEVELOPMENT_HOSTS=`（ホスト3つ）＋ `mise exec --` ＋ `portless run` とその3つのオプション ＋ `bin/rails s` が、継続行で1つのコマンドになっている。どの理由がどの部分の話かを、行を行き来して合わせることになる。lma と web は `dev_url` のように値に名前を付けてから使っているので、ここだけ形が違う。
- 直す案（小さく）: `rails_hosts=.api.toypo.localhost,.web.toypo.localhost,.lma.toypo.localhost` を上に出し、3つの理由はその変数の真上に置く。`hc-bg start` の行は `env RAILS_DEVELOPMENT_HOSTS="$rails_hosts"` だけにする。
- 重さ: 中

## 前の記録（polish-coldread.md）の高・中 10 件は今どうなっているか

| # | 前の指摘 | 今 | 根拠（今のファイル） |
|---|---|---|---|
| 1 | support の語彙が多い（World・Sandbox・FakeCommands、後片づけ3つ、Result 4つ） | 直った | 全部 `Sandbox` を継ぎ、`cleanup`・`Run`・`fake_command` は1つずつ。残っている「偽物の決まりが見えない」は今回の1 |
| 2 | 骨組み・help・表示の言語が道具ごとに違う | 残っている（小さくなった） | hc-bg の `--help`、portless-switch の exit 1、hooks の `USAGE` はそろった。使い方の1行目の形、`main` の有無、英語と日本語の混ざり、`quiz-grade:` は残る（今回の3） |
| 3 | `wt cd` が help に無く、`wt path` が docs に無い | 直った | `wt --help` に `wt cd`、`docs/wt.md:15` に `wt path` |
| 4 | `.wt.sh` が3本で3つの形、値が裏で渡る | 別の形になった | 3本とも関数を分けず `wt_setup` に並べる形になった。代わりに、ファイルの先頭の変数と `wt --help` の約束がずれている（今回の2） |
| 5 | `.wt.sh` の約束が3か所 | 直った | wt.md・cheatsheet とも「正本は `wt --help`」と指すだけ |
| 6 | 作業の名前の変換が wt と hc-bg に重複 | 直った | hc-bg は渡された名前をそのまま使い、`.wt.sh` が `"$work_name-rails"` を渡す |
| 7 | comment_check の main に持つ物が多い | 直った | 1行目を先に求めて渡す形になり、組は `Comment`・`Finding`・`Label` の Struct。定数は 14 個ほどで、多さは残る |
| 8 | portless-switch の変数とメソッドの同名、URL の出どころ2つ | 残っている（半分） | 同名は直った（`current_target`・`picked`）。`:27-28` は `picked["url"]`、ほかは `url_of(route)` で、出どころは2つのまま |
| 9 | hc-bg の `hc_run` が位置の引数4つ | 直った | `hc_run(name, command, cwd:, project:)` |
| 10 | herdr_mods.rb の二重否定 | 直った | `install` が `:installed`・`:skipped`・`:already_installed` を返し、案内は `:28` の1回 |

残っているのは2件（2 と 8）。

## 残すべき形

1. **`docs/wt.md` の「毎日の手順」**。作る・向ける・開く・入る・見る・起動し直す・消すが、コマンド1行と短い説明1つずつで並び、その下に `wt ls` の鍵の表がある。朝これだけ読めば操作できる。ほかの道具の docs もこの形にそろえる。
2. **wt の上から下への順と、出口が1つの失敗**。`main` の case → 5〜8 行の `cmd_` → `Repository`・`Worktree`・`Recipe`。失敗は `Failure` を投げ、最後の rescue で `wt: ...` を1行出すだけ。stdout は JSON だけ、段階は stderr という分け方もテストで守られている。
3. **sandbox の動詞で書いたテスト**。`portless_switch_test.rb` は `running(route(...))` → `fzf_picks("a")` → `switch("api")` → `aliases` の順で、`it` の文と合わせて読むと仕様書になる。`hc_bg_test.rb` の `hc_knows`・`hc_lists` も同じ。新しいテストはこの形を手本にする。
