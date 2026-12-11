# hooks を磨く

## 診断

### いま頭に置く物と絡まり

- 5本が3つの言語（sh・Python・Python）に分かれ、置き方も2通り（フォルダの中と hooks の直下）。名前も `obsidian-link`・`quiz-grade` と `comment_check`・`reply_check` で揃っていない
- `comment_check.py` は `str | None` の注釈を使い、hook を走らせる `/usr/bin/python3`（3.9）では起動時に落ちていた（`mise run test` でも落ちていた）
- `guard_bash.sh` は jq と grep -E の正規表現で語の境目を組む。`obsidian-link.sh` は jq で JSON を組む
- テストがあるのは3本（Python）。`quiz-grade.py`・`obsidian-link.sh` にはテストが無い

### 目標の物

| hook | 物 | 知っていること | 知らないこと |
|---|---|---|---|
| guard_bash | `ProductionWords`・`CommandLine` | 本番の語のファイルの書き方 / コマンド名と引数の境目 | 何を止めるか（main の手順が持つ） |
| comment_check | `Change`・`CommentSyntax`・`Comment`・`Record` | 足された行 / 拡張子と shebang ごとのコメント記号 / 理由・例の印 / 一度問うた行 | 返事の文言 |
| reply_check | `ReplyLine`・`Transcript`・`Run`・`Verdict` | 返答の1行の主張と根拠 / 会話の記録の Bash の実行 | 返事の文言 |
| quiz_grade | `Grade` | 1問の正誤と解説 | hook の入出力 |
| obsidian_link | （手順だけ） | vault の場所 | |

全部 `/usr/bin/ruby`、各フォルダに `<名前>.rb` と `<名前>_test.rb`、配管は `hooks/support/`。

### 段

1. Ruby 版とテストを、古い物の隣に並べて置く（登録はまだ古い物）
2. 新旧に同じ入力を渡して比べる
3. 登録の切り替えと古い物の削除を1コミットで
4. 読み手の目で読む

## やったこと

- f4e0f75 Ruby 版を並べて置く（5本と minitest、support）。comment_check と reply_check は新しいエージェントに書かせ、読んで Python に合わせるための細工（改行の種類、一時フォルダの探し方、JSON の区切りの空白）を外した
- 9ec309c settings.json の登録を `/usr/bin/ruby ~/.claude/hooks/<名前>/<名前>.rb` に切り替え、古い sh・Python とテストを git rm。design-principles・teach の SKILL.md と production-words.sample の名前も合わせた。`scripts/link.rb` で新しいリンクを張り、古いリンク8本を PRUNE

- 91e3b59・0e0d836・988eeed 読み手の目（新しいエージェントに Rails の開発者として読ませた、24か所）で直す: comment_check は記録に書くことを名前で言い Edit と Write の読み方を分ける、reply_check は主張の語を分け壊れた入力で会話を止めず理由を日本語に、guard_bash は語のファイルが無い時を手順に分ける、quiz_grade は自由回答を名前で言う、テストは名前の付いた assert と1つの振る舞いずつの it
- edb7e9c 二巡目（大きさは仕事に比例させる）: 状態の無いクラス・1つだけのモジュール・値の入れ物の Struct を畳み、guard_bash と obsidian_link は上から下への手順に

| hook | 元 | 一巡目 | 今 |
|---|---|---|---|
| guard_bash | 49（sh） | 93 | 47 |
| comment_check | 126（Python） | 239 | 154 |
| reply_check | 104（Python） | 178 | 108 |
| quiz_grade | 59（Python） | 80 | 80 |
| obsidian_link | 18（sh） | 34 | 23 |

全部 1.5倍以内。増えた分は、どれも `--help` で出す使い方（元はファイルの先頭のコメント）と、comment_check の Edit と Write で読み方を分ける所

## 確かめたこと

- テスト: comment_check 17件、guard_bash 17件、reply_check 22件、quiz_grade 7件、obsidian_link 3件、すべて通る。`mise run test` → `20 files, 0 failed`
- 新旧の比較: guard_bash は過去の会話の Bash のコマンド 2137件（二巡目の後にも 2463件）で終了コードと stderr が全部一致。comment_check は12通り、reply_check は本物の会話の記録3本で74通り、quiz_grade 6通り、obsidian_link 5通りで、出力の JSON の中身が一致
- 登録先のパス（`~/.claude/hooks/...`）から、本物の production-words で: ふつうのコマンドは通り、`terraform apply` と本番の語は exit 2 で止まる

## 決めたこと

- 出力の JSON は `JSON.generate`（区切りの空白が詰まる）。Claude Code は JSON として読むので、古い Python の `", "` には合わせない
- comment_check の一度問うた行の記録は `Dir.tmpdir` の下（古い Python の gettempdir の探し方には合わせない。セッションごとの記録なので、切り替えの前後で1回問い直すだけ）
- hook は `--help` で PURPOSE を出す。名前は全部 `<名前>/<名前>.rb` の形に揃えた（`obsidian-link.sh` → `obsidian_link/obsidian_link.rb`、`quiz-grade.py` → `quiz_grade/quiz_grade.rb`）
- 失敗しても会話を止めない: comment_check・quiz_grade・reply_check は例外を stderr に1行出して exit 0（reply_check は元は落ちていた）、obsidian_link は読めない入力で何もしない。guard_bash は止める時だけ exit 2

## 残したこと

- 持ち主に見える文（systemMessage・reason・stderr）は before-polish-2026-12-12 と同じに戻した（reply_check の reason の1行目 No evidence for lines that say you checked:、quiz_grade の stderr の quiz-grade:）。新旧の比較で残る違いは、壊れた入力で落ちない所と、返答や編集に U+2028・\v などの Unicode の行区切りがある時だけ（行の分け方を \r\n・\n・\r に絞ったため）

- quiz_grade は 59→80 行（--help の使い方と、自由回答を言う free_answer?）。1.5倍以内なので骨組みを残した
- hooks の support は 5本で 255 行。テストの it と確かめる中身を変えない範囲で、二巡目では reply_check の分だけ削った
