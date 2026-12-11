# 形の検査器（shape_check）の試作

Edit・Write の直後に動く hook の試作。関数の行数・入れ子の深さ・位置で並ぶ引数の数を数え、上限を新しく超えた関数を comment_check と同じ形で差し戻す。settings.json にはまだ登録していない。

- 数える部品は ast-grep に任せた。言語は対応表の1項目で足せる（TSX は1行、新しい文法は8行ほどのノード名の一覧）
- 冷読の指摘 29 件のうち、形の検査器で捕まえられるのは 3 件（うち1件は sh で対象外）。11 件は別の静的検査、15 件は読み手でないと捕まえられない
- 上限は 行数 20・入れ子の深さ 3・位置で並ぶ引数 3。今の dotfiles で超えるのは 370 個中 3 個

## 部品

| 部品 | 場所 | すること |
|---|---|---|
| 数える部品（言語ごと） | `claude/.claude/hooks/shape_check/shapes.rb` | ファイル → 関数ごとの 名前・行・行数・入れ子の深さ・位置で並ぶ引数。言語は `Shapes::LANGUAGES` の項目。単独でも `shapes.rb <file>...` で TSV を出す |
| 決まり（言語に依らない） | `shape_check.rb` の `LIMITS` | 上限3つと、それぞれの直し方の一言 |
| 差し戻す出口 | `shape_check.rb` の `send_back` | comment_check と同じ `{"systemMessage", "decision": "block", "reason"}` |

差し戻すのは、編集の後に上限を超えていて、編集の前には超えていなかった関数か、前より数が増えた関数だけ。前から超えている関数に触れない編集は通す（toypo の既存コードで毎回止まらないように）。Edit の前の中身は、今のファイルの `new_string` を `old_string` に戻して作る。

## ast-grep にしたか

した。理由は2つ。

1. 言語を足す作業が「ノードの種類の名前を並べる」だけになった。数え方（範囲の包含で入れ子と引数の持ち主を決める）は言語に依らず1か所にある。Ruby・TypeScript・TSX の項目はこの形:

   ```ruby
   TYPESCRIPT.with(grammar: "tsx", suffixes: %w[.tsx])   # TSX はこの1行
   ```

   新しい文法（たとえば Python）は `functions`・`assigned_to`・`positional`・`nesting` に tree-sitter のノード名を書く 8 行ほど。「1行」とまでは言えないが、コードは書かない。
2. 数が正しいことを Prism と突き合わせて確かめた。Prism で同じ物を数える使い捨てのスクリプトを書き、両方の出力を比べた。dotfiles の Ruby 370 関数は全項目一致。toypo-api の 4329 関数は、行・行数・引数が全部一致し、深さが1個だけ違った（`application_record.rb:12`、`class_eval` に渡すヒアドキュメントの中の `def`。ast-grep が文字列の中を入れ子に数えた）。

代わりに払うもの:

- ast-grep が要る。`mise use -g ast-grep@0.51` で入れた（`mise/.config/mise/config.toml` に1行足した）。hook は PATH の `ast-grep` を呼び、見つからなければ `shape_check: ...` を出して exit 1（差し戻さない）
- 1回の hook でファイル全体を2回（前と後）数える。476 行のファイルで 0.04 秒

数え方の決め（言語をまたいで同じにした所）:

- 入れ子に数えるのは、制御の構文と、関数の中の関数（Ruby のブロック、TS のコールバック）。`elsif`・`else if`・後ろに付けた `if` は深くしない
- 位置で並ぶ引数は、必須と省略可だけ。`*rest`・`...rest`・キーワード・ブロックは数えない。TS の分割代入 `{ a, b }: P` は1つ
- 名前の無い TS の関数は、代入先（`const g = () =>`、クラスの欄、オブジェクトのキー）の名前で呼ぶ。どれでもなければ `(anonymous)`

## 冷読の指摘 29 件の仕分け

「形」は形の検査器、「静的」は別の静的検査（テスト・lint・参照の検査）、「読み手」は読み手でないと捕まえられない物。

| # | 指摘（短く） | 層 | 捕まえる物差し・道具 |
|---|---|---|---|
| 1-1 | テストの support の語彙が多い | 読み手 | — |
| 1-2 | 道具ごとに骨組み・help・言語が違う | 静的 | 全部の道具を `--help`・誤った引数で叩くテスト |
| 1-3 | `wt cd` が help に無い | 静的 | docs のコマンドと help の突き合わせ |
| 1-4 | `.wt.sh` が3つの形、値が裏で渡る | 読み手 | — |
| 1-5 | `.wt.sh` の約束が3か所 | 読み手 | （同じ文の重複検出で一部） |
| 1-6 | 名前の変換が wt と hc-bg に重複 | 読み手 | — |
| 1-7 | comment_check の main が持つ物が多い（50-70 行） | **形** | 行数 21 > 20 |
| 1-8 | 変数とメソッドが同じ名前、URL の出どころ2つ | 静的 | 同名の lint（URL の方は読み手） |
| 1-9 | `hc_run` が位置の引数4つ | **形** | 位置で並ぶ引数 4 > 3 |
| 1-10 | herdr_mods の二重否定 | 読み手 | — |
| 1-11 | 同じ usage の文が2回 | 静的 | 同じ文字列の重複検出 |
| 1-12 | sh の `$0`・`$1` で止まる | 読み手 | — |
| 1-13 | 関数が無くても「running wt_setup」 | 読み手 | — |
| 1-14 | `main` だけ `cmd_` を通らない | 読み手 | — |
| 1-15 | `.wt.sh` の呼び方をテストで書き直している | 読み手 | — |
| 1-16 | テストの `@sandbox` を補助の中で代入 | 静的 | テストでインスタンス変数を禁じる lint |
| 1-17 | `@s` という名前 | 静的 | 名前の短さの lint |
| 1-18 | 例が mise.toml に無いタスク | 静的 | 参照先の存在の検査 |
| 1-19 | PURPOSE の例と実物の出力が違う | 静的 | help の例をテストで照合 |
| 1-20 | README の語とコードの名前が違う | 静的 | 参照先の存在の検査 |
| 1-21 | wt.md の表に `lma` が無い | 読み手 | — |
| 1-22 | mise の description が長い | 静的 | 1行の長さの上限 |
| 1-23 | test_nvim_keys.py の実行方法が古い | 読み手 | — |
| 1-24 | system.sh が相対パス | 読み手 | — |
| 2-1 | 偽のコマンドの決まりが見えない | 読み手 | — |
| 2-2 | `.wt.sh` の約束と実物のずれ | 読み手 | — |
| 2-3 | 使い方・失敗の出し方が道具ごとに違う | 静的 | 1-2 と同じテスト |
| 2-4 | Ruby が2つ | 読み手 | — |
| 2-5 | Rails の起動が1つのコマンドに詰まっている | **形** | 1つの文の行数（sh は対応表に無く、今は対象外） |

形 3（うち1件は対象外）、静的 11、読み手 15。冷読で止まった所の多くは「ファイルどうし・道具どうしのずれ」で、1つの関数の形からは見えない。

## 上限と理由

| 物差し | 上限（ここまで通す） | 理由 |
|---|---|---|
| 行数 | 20 | 1-7 の main は 21 行で読み手が止まった。よかった所に挙がった wt の `cmd_` は 5〜8 行。2回の冷読を通った今の dotfiles は 99% が 18 行以下 |
| 位置で並ぶ引数 | 3 | 1-9 の `hc_run` は 4 つで止まった。引数 3 つの関数は dotfiles に 17 個あるが、指摘されていない |
| 入れ子の深さ | 3 | 指摘は無い。今の dotfiles の最大が 3 なので、そこから悪くしないための線 |

## 当てた結果

対象: dotfiles の Ruby（git の管理下の `*.rb` と、Ruby の shebang の道具。テストを含む）、toypo-api の `app/`・`lib/`、toypo-web の `src/`（`.ts`・`.tsx`）。toypo は読むだけ。

分布（中央値 / 90% / 99% / 最大）:

| | 関数 | 行数 | 入れ子の深さ | 位置で並ぶ引数 |
|---|---|---|---|---|
| dotfiles（Ruby） | 370 | 4 / 9 / 18 / 28 | 0 / 1 / 2 / 3 | 1 / 2 / 3 / 4 |
| toypo-api（Ruby） | 4329 | 6 / 22 / 61 / 146 | 0 / 1 / 3 / 5 | 0 / 1 / 3 / 7 |
| toypo-web（TS・TSX） | 419 | 5 / 46 / 144 / 254 | 0 / 2 / 4 / 4 | 1 / 1 / 4 / 5 |

上限を超えた関数の数:

| | 行数 > 20 | 深さ > 3 | 引数 > 3 | どれか（割合） |
|---|---|---|---|---|
| dotfiles | 1 | 0 | 2 | 3（0.8%） |
| toypo-api | 532 | 19 | 40 | 551（12.7%） |
| toypo-web | 84 | 5 | 7 | 89（21.2%） |

例:

| | 関数 | 行数 | 深さ | 引数 |
|---|---|---|---|---|
| dotfiles | `essence/scripts/lint.rb:53` `check` | 28 | 3 | 2 |
| dotfiles | `bin/bin/portless-switch:32` `pick` | 6 | 0 | 4 |
| dotfiles | `test/support/comment_check_sandbox.rb:20` `hook` | 6 | 0 | 4 |
| toypo-api | `app/jobs/toshiba_tec_pos_integration_job.rb:34` `do_process` | 143 | 5 | 5 |
| toypo-api | `app/controllers/api/v2/staff/data_controller.rb:7` `index` | 146 | 1 | 0 |
| toypo-api | `app/models/menu/csv.rb:73` `initialize` | 9 | 0 | 7 |
| toypo-web | `src/views/Coupon/CouponDetailPage.tsx:23` `CouponDetailPage` | 254 | 3 | 0 |
| toypo-web | `src/lib/hooks.ts:92` `useApi` | 137 | 4 | 1 |
| toypo-web | `src/providers/UserProvider.tsx:55` `(anonymous)` | 23 | 1 | 5 |

toypo-web の行数の多くは React の部品で、JSX の行が関数の行数に入っている。

## 試し方

```sh
mise run test                                              # shapes_test.rb・shape_check_test.rb を含む
claude/.claude/hooks/shape_check/shapes.rb bin/bin/hc-bg   # 関数ごとの TSV
claude/.claude/hooks/shape_check/shape_check.rb --help
```

## 決めてほしいこと

1. hook を settings.json の PostToolUse（`Edit|Write`）に登録するか。登録すると、toypo で作業する時も効く（前から超えている関数は、悪くしない限り止めない）
2. TSX の部品の行数をどう扱うか。言語に依らない上限のままだと、toypo-web では新しい部品の多くが 20 行を超える。案は (a) そのまま、(b) JSX を行数から外す、(c) 言語ごとに上限を持つ。(c) は「決まりは言語に依らない」から外れる
3. comment_check の「理由:」のような、1回目だけ差し戻して2回目は通す逃げ道を付けるか。今は付けていない（直すまで止まる）
4. dotfiles の今の 3 件（`lint.rb` の `check`、`portless-switch` の `pick`、`comment_check_sandbox.rb` の `hook`）を直すか
5. 静的の 11 件（help を全部の道具で叩くテスト、参照先の存在の検査など）を次に作るか。冷読の指摘を減らす効果は、形の検査器より大きい
