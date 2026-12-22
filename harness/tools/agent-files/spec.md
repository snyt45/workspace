# agent-files

AI が見せたファイルの履歴を持ち、一覧から選んで開く道具。
`agent-files add <ファイル> <題>` で履歴に足し、開くパスを表示する。`agent-files` だけを打つと、履歴を新しい順に fzf で出し、選んだファイルを開く。
履歴は `$XDG_STATE_HOME/reads.tsv`、写したファイルは同じ場所の `reads/` に置く。履歴の1行は、日時・名前・題・開くパス・元のパスの5つで、タブで区切る。
`tr '\t' '|'` は、そのタブを `|` に変えて見せる。

写しを作るのは、次のとき。`/tmp` の下のファイル（再起動で消える）、comark の Markdown、共通の CSS を読む HTML。
共通の CSS は、同じ道具の `agent-files.css`。HTML に `<link href="agent-files.css">` と書くと、読む人の画面でそろった見た目になる。
herdr-app は、AI が動く端末の画面を並べる別のアプリ。その中の端末は、環境変数 `HC_TERMINAL_ID` を持つ。

例の読み方: `$` の行が打ったコマンド、続く行が画面に出た物。`(exit 1)` はコマンドが失敗で終わったこと。何も出ない `grep` は、探した物が無かったこと。
一覧は fzf で出る。1行目が見出し、`/ ` に続く字が人が打った絞り込み（`/ (Esc)` は何も選ばずに閉じたこと）、`>` が選んでいる行、`── 題 ──` の下が選んでいる行のプレビュー、最後が操作の案内。
例の `nvim` と `open` は本物ではなく、受け取った引数を画面に出すだけ。
`/home` は `$XDG_STATE_HOME` の親にあたる、例の中だけの作業フォルダで、`/home/work` から打ち始める。`/tmp/work` は、例の中だけの `/tmp` の下のフォルダ。
題は、Markdown は最初の `# ` の見出し、HTML は title、無ければファイル名。`from-reply` は、先頭の `- ` と前後のバッククォートを外した行を見る。
`agent-files from-reply` は、Stop hook が受け取る JSON を標準入力から受け取る。`\n` は返事の改行。
`HC_TERMINAL_ID=T-own` で打つと、hc は名前 `wren` を返す。`T-unnamed` は名前の無い端末、ほかの値は hc が失敗する端末。
例の中の node は外へ通信できず、通信しようとした先が `/home/requests` に1行ずつ残る。
時計は 2026-12-18 12:00:00 から始まり、add か from-reply を1回動かすごとに1秒進む。

状態の `履歴` の行は、日時・名前・題・ファイルを並べ、履歴に1行足す。`旧履歴` の行は、元のパスの列が無い古い形の1行。
`/home/work` には、`plan-a.txt`・`plan-b.txt`・`shot.png`・`run.log`・`paper.pdf`・`note.md`・`page.html` がある。

## add でファイルを渡すと、agent-files は、日時・名前・題・パスの1行を履歴に足し、開くパスを表示する

```console
$ agent-files add --from wren plan-a.txt 案A
/home/work/plan-a.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|案A|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 同じファイルをもう一度 add すると、agent-files は、古い行を消して新しい側に置く

```console
$ agent-files add plan-a.txt 1回目
/home/work/plan-a.txt
$ agent-files add plan-b.txt B
/home/work/plan-b.txt
$ agent-files add plan-a.txt 2回目
/home/work/plan-a.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|B|/home/work/plan-b.txt|/home/work/plan-b.txt
2026-12-18 12:00|-|2回目|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 元のパスの列が無い古い行があるとき、agent-files は、同じファイルの add で1行にまとめる

古い形の行が1つある場合

```状態
旧履歴  2026-12-01 09:00  -  古い  work/plan-a.txt
```

```console
$ agent-files add plan-a.txt 新しい
/home/work/plan-a.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|新しい|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 題にタブや改行があるとき、agent-files は、空白に変えて1行に保つ

```console
$ agent-files add plan-a.txt $'題\tの\n続き'
/home/work/plan-a.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|題 の 続き|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## /tmp の下のファイルを add すると、agent-files は、写しを作り、元が消えても読めるようにする

```console
$ echo '# 1版' > /tmp/work/report.txt
$ agent-files add /tmp/work/report.txt 報告
/home/state/reads/20261218-120000-000-report.txt
$ rm /tmp/work/report.txt
$ cat $XDG_STATE_HOME/reads/*
# 1版
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|報告|/home/state/reads/20261218-120000-000-report.txt|/tmp/work/report.txt
```

## /tmp の下のファイルを足し直すと、agent-files は、古い写しを消して新しい写しを残す

```console
$ echo '# 1版' > /tmp/work/report.txt
$ agent-files add /tmp/work/report.txt 1回目
/home/state/reads/20261218-120000-000-report.txt
$ echo '# 2版' > /tmp/work/report.txt
$ agent-files add /tmp/work/report.txt 2回目
/home/state/reads/20261218-120001-000-report.txt
$ ls $XDG_STATE_HOME/reads
20261218-120001-000-report.txt
$ cat $XDG_STATE_HOME/reads/*
# 2版
```

## 同じ名前の別のファイルを add しても、agent-files は、写しを上書きしない

```console
$ mkdir /tmp/work/other
$ echo '# 1版' > /tmp/work/report.txt
$ echo '# 別' > /tmp/work/other/report.txt
$ agent-files add /tmp/work/report.txt A
/home/state/reads/20261218-120000-000-report.txt
$ agent-files add /tmp/work/other/report.txt B
/home/state/reads/20261218-120001-000-report.txt
$ cat $XDG_STATE_HOME/reads/*
# 1版
# 別
```

## 共通の CSS を読む HTML を add すると、agent-files は、CSS を中に入れた1枚の写しにする

```console
$ echo '<link rel="stylesheet" href="agent-files.css"><p>a</p>' > a.html
$ echo "<link href='agent-files.css'><p>b</p>" > b.html
$ echo '<link rel=stylesheet href=agent-files.css><p>c</p>' > c.html
$ agent-files add a.html A
/home/state/reads/20261218-120000-000-a.html
$ agent-files add b.html B
/home/state/reads/20261218-120001-000-b.html
$ agent-files add c.html C
/home/state/reads/20261218-120002-000-c.html
$ cat $XDG_STATE_HOME/reads/* | grep -oE 'agent-files\.css|color-scheme: light dark|<p>.</p>'
color-scheme: light dark
<p>a</p>
color-scheme: light dark
<p>b</p>
color-scheme: light dark
<p>c</p>
```

## 共通の CSS を読まない /tmp の HTML を add すると、agent-files は、手を加えずに写す

```console
$ echo '<link href="style.css"><p>x</p>' > /tmp/work/page.html
$ echo 'p {}' > /tmp/work/style.css
$ agent-files add /tmp/work/page.html ページ
/home/state/reads/20261218-120000-000-page.html
$ ls $XDG_STATE_HOME/reads
20261218-120000-000-page.html
$ cat $XDG_STATE_HOME/reads/*
<link href="style.css"><p>x</p>
```

## comark の Markdown を add すると、agent-files は、図と部品を描いた、外のファイルを読まない1枚の HTML を写す

```console
$ printf '# 見本\n\n本文の1行。\n\n::card-group\n:::card{title="カード"}\n中身\n:::\n::\n\n```mermaid\nflowchart LR\n  A --> B\n```\n' > page.md
$ agent-files add page.md 見本
/home/state/reads/20261218-120000-000-page.html
$ cat $XDG_STATE_HOME/reads/* | grep -oE '<title>[^<]*</title>|<svg|color-scheme: light dark' | sort -u
<svg
<title>見本</title>
color-scheme: light dark
$ cat $XDG_STATE_HOME/reads/* | grep -oE ' (href|src)="[^#"]*"'
(exit 1)
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|見本|/home/state/reads/20261218-120000-000-page.html|/home/work/page.md
```

## comark の Markdown を add すると、agent-files は、外へ通信せず、打ったフォルダに何も作らない

```console
$ printf '[資料](https://docs.example.com/a) と @octocat\n\n::card{title="カード" icon="lucide:file-x"}\n中身\n::\n\n::post{url="https://x.com/jack/status/20"}\n::\n' > link.md
$ agent-files add link.md リンク
/home/state/reads/20261218-120000-000-link.html
$ cat /home/requests
$ ls -A
link.md
note.md
page.html
paper.pdf
plan-a.txt
plan-b.txt
run.log
shot.png
```

## comark の Markdown にリンクがあるとき、agent-files は、画像を付けずに、文字と行き先を残す

```console
$ printf '[資料](https://docs.example.com/a) と [人](https://github.com/octocat)\n' > link.md
$ agent-files add link.md リンク
/home/state/reads/20261218-120000-000-link.html
$ cat $XDG_STATE_HOME/reads/* | grep -oE 'href="https:[^"]*"|>(資料|人)<|<img'
href="https://docs.example.com/a"
>資料<
href="https://github.com/octocat"
>人<
```

## comark の Markdown を add すると、agent-files は、開いた時に外を読むことを、写しの中の決まりで禁じる

```console
$ printf '![絵](https://img.example.com/a.png)\n' > image.md
$ agent-files add image.md 絵
/home/state/reads/20261218-120000-000-image.html
$ cat $XDG_STATE_HOME/reads/* | grep -o '<meta http-equiv=.*>'
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src data: blob:; media-src data: blob:; font-src data:; style-src 'unsafe-inline'; script-src 'unsafe-inline'">
```

## 題に HTML の記号があるとき、agent-files は、Markdown の写しの題をエスケープして入れる

```console
$ agent-files add note.md '<b>&'
/home/state/reads/20261218-120000-000-note.html
$ cat $XDG_STATE_HOME/reads/* | grep -o '<title>.*</title>'
<title>&lt;b&gt;&amp;</title>
```

## 一覧に、agent-files は、新しい順に、経過・名前・種類・題を並べる

履歴に、古い案A、5分前の案B、2分前のページがある場合

```状態
履歴  2026-12-01 09:00  wren  案A  work/plan-a.txt
履歴  2026-12-18 11:55  moss  案B  work/plan-b.txt
履歴  2026-12-18 11:58  -  ページ  work/page.html
```

```console
$ agent-files
 when  from  kind  title
/ (Esc)
>    2m  -     html  ページ
     5m  moss  txt   案B
  12/01  wren  txt   案A
── ページ ──
見出し
本文
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
```

## プレビューに、agent-files は、題の見出しを付けて、HTML はタグを除いた文、画像と PDF は開き方、ほかは頭の行を出す

履歴に HTML が1つある場合

```状態
履歴  2026-12-18 11:58  wren  ページ  work/page.html
```

```console
$ agent-files
when  from  kind  title
/ (Esc)
> 2m  wren  html  ページ
── ページ ──
見出し
本文
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
```

履歴に画像が1つある場合

```状態
履歴  2026-12-18 11:58  wren  画像  work/shot.png
```

```console
$ agent-files
when  from  kind  title
/ (Esc)
> 2m  wren  png   画像
── 画像 ──
(image / pdf: Enter to open)
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
```

履歴に文書が1つある場合

```状態
履歴  2026-12-18 11:58  wren  案A  work/plan-a.txt
```

```console
$ agent-files
when  from  kind  title
/ (Esc)
> 2m  wren  txt   案A
── 案A ──
# 案A
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
```

## ペインが100桁より狭いとき、agent-files は、プレビューを隠して始める

履歴に文書が1つある場合

```状態
履歴  2026-12-18 11:58  wren  案A  work/plan-a.txt
```

```console
$ COLUMNS=80 agent-files
when  from  kind  title
/ (Esc)
> 2m  wren  txt   案A
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
$ COLUMNS=120 agent-files
when  from  kind  title
/ (Esc)
> 2m  wren  txt   案A
── 案A ──
# 案A
Enter open   Ctrl+/ preview   Esc cancel
(exit 1)
```

## ファイルが消えているとき、agent-files は、一覧に（消えた）を付け、選ぶと理由を表示して失敗する

履歴に文書が1つある場合

```状態
履歴  2026-12-18 11:58  wren  案A  work/plan-a.txt
```

```console
$ rm plan-a.txt
$ agent-files
when  from  kind  title
/ 案A
> 2m  wren  txt   案A  （消えた）
── 案A ──
head: /home/work/plan-a.txt: No such file or directory
Enter open   Ctrl+/ preview   Esc cancel
agent-files: the file is gone: /home/work/plan-a.txt
(exit 1)
```

## 画像を選ぶと、agent-files は、herdr-app の中ではプレビューを出させ、外では open で開く

履歴に画像が1つある場合

```状態
履歴  2026-12-18 11:58  wren  画像  work/shot.png
```

```console
$ HC_TERMINAL_ID=T-own agent-files
when  from  kind  title
/ 画像
> 2m  wren  png   画像
── 画像 ──
(image / pdf: Enter to open)
Enter open   Ctrl+/ preview   Esc cancel
nvim --headless -R -c lua require('features.preview').toggle() -c qa! /home/work/shot.png
$ agent-files
when  from  kind  title
/ 画像
> 2m  wren  png   画像
── 画像 ──
(image / pdf: Enter to open)
Enter open   Ctrl+/ preview   Esc cancel
open /home/work/shot.png
```

## HTML と PDF を選ぶと、agent-files は、herdr-app の中でも外でも open で開く

履歴に HTML と PDF がある場合

```状態
履歴  2026-12-18 11:57  wren  ページ  work/page.html
履歴  2026-12-18 11:58  wren  論文  work/paper.pdf
```

```console
$ HC_TERMINAL_ID=T-own agent-files
when  from  kind  title
/ ページ
  2m  wren  pdf   論文
> 3m  wren  html  ページ
── ページ ──
見出し
本文
Enter open   Ctrl+/ preview   Esc cancel
open /home/work/page.html
$ agent-files
when  from  kind  title
/ 論文
> 2m  wren  pdf   論文
  3m  wren  html  ページ
── 論文 ──
(image / pdf: Enter to open)
Enter open   Ctrl+/ preview   Esc cancel
open /home/work/paper.pdf
```

## ほかの種類を選ぶと、agent-files は、herdr-app の中でも外でも nvim で読むだけで開く

履歴にログと文書がある場合

```状態
履歴  2026-12-18 11:57  wren  ログ  work/run.log
履歴  2026-12-18 11:58  wren  案B  work/plan-b.txt
```

```console
$ HC_TERMINAL_ID=T-own agent-files
when  from  kind  title
/ ログ
  2m  wren  txt   案B
> 3m  wren  log   ログ
── ログ ──
log
Enter open   Ctrl+/ preview   Esc cancel
nvim -R /home/work/run.log
$ agent-files
when  from  kind  title
/ 案B
> 2m  wren  txt   案B
  3m  wren  log   ログ
── 案B ──
# 案B
Enter open   Ctrl+/ preview   Esc cancel
nvim -R /home/work/plan-b.txt
```

## Markdown を選ぶと、agent-files は、描いた HTML を open で開く

```console
$ agent-files add note.md ノート
/home/state/reads/20261218-120000-000-note.html
$ HC_TERMINAL_ID=T-own agent-files
when  from  kind  title
/ ノート
> 1s  -  md    ノート
── ノート ──
# 本文
Enter open   Ctrl+/ preview   Esc cancel
open /home/state/reads/20261218-120000-000-note.html
```

## 履歴が空のとき、agent-files は、足し方を表示して失敗する

```console
$ agent-files
agent-files: nothing yet (agents add files with agent-files add)
(exit 1)
```

## add の引数が足りないか、知らない操作のとき、agent-files は、理由か使い方の1行を表示して失敗する

```console
$ agent-files add nothing.md 題
agent-files: no such file: /home/work/nothing.md
(exit 1)
$ agent-files add plan-a.txt
agent-files: usage: agent-files | agent-files add [--from <name>] <file> <title> (agent-files --help)
(exit 1)
$ agent-files bogus
agent-files: usage: agent-files | agent-files add [--from <name>] <file> <title> (agent-files --help)
(exit 1)
```

## --help を付けると、agent-files は、使い方を表示する

```console
$ agent-files --help
agent-files - the files agents showed you, newest first; pick one and read it in herdr's preview
usage:
  agent-files                                    pick with fzf (newest first, the file's head on the right);
                                                 Enter opens it: HTML and PDF with open; Markdown and images as a preview
                                                 in this pane's place (q comes back); anything else in nvim, read-only.
                                                 Outside herdr-app: images with open, Markdown in nvim
  agent-files add [--from <name>] <file> <title>
                                                 add a line to the history (the same file moves to the top)
                                                 and print the path that is opened later (the copy, if one is made).
                                                 A comark Markdown file (.md) is drawn to one HTML file (comark-ui parts and
                                                 Mermaid, the CSS inside, no outside file) and the copy is opened later.
                                                 A file under /tmp is copied now and the copy is opened later
                                                 (/tmp is gone after a restart); add it again after changing it.
                                                 HTML that links agent-files.css gets the shared look: it is copied
                                                 (wherever it is) with the CSS put inside as <style>
    --from <name>  who showed it (the agent's name). Left out, it is the name of this herdr-app terminal (hc get), or "-"
  agent-files from-reply                         for the Stop hook: read its JSON on stdin and add the files on their own lines
                                                 (a leading "- " and backquotes around them removed; inside code blocks not read).
                                                 Add a file if the history has no line for it (title: the first "# " heading of
                                                 Markdown, the <title> of HTML, else the file name). If it has one, add it
                                                 again with the same title only when its copy is older than the file.
                                                 Prints nothing. A missing file, a folder, and the copies here are skipped.
                                                 One failure does not stop the rest; it is one line on stderr
The history is $XDG_STATE_HOME/reads.tsv (default ~/.local/state), its copies are in reads/ beside it.
Adding takes a lock (reads.lock beside it) so that agents adding at the same time lose no line and no copy.
It keeps the newest 200 lines.
```

## --from を省くと、agent-files は、herdr-app の端末の名前を、足した人の名前にする

```console
$ HC_TERMINAL_ID=T-own agent-files add plan-a.txt 案A
/home/work/plan-a.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|案A|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 端末に名前が無いか、hc が答えないとき、agent-files は、足した人の名前を - にする

```console
$ HC_TERMINAL_ID=T-unnamed agent-files add plan-a.txt 案A
/home/work/plan-a.txt
$ HC_TERMINAL_ID=T-lost agent-files add plan-b.txt 案B
/home/work/plan-b.txt
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|案A|/home/work/plan-a.txt|/home/work/plan-a.txt
2026-12-18 12:00|-|案B|/home/work/plan-b.txt|/home/work/plan-b.txt
```

## 履歴に無いファイルのパスだけの行が返事にあると、agent-files は、from-reply で、題を決めて足し、何も表示しない

```console
$ printf '%s' '{"last_assistant_message":"/home/work/plan-a.txt\n/home/work/note.md\n/home/work/page.html"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|plan-a.txt|/home/work/plan-a.txt|/home/work/plan-a.txt
2026-12-18 12:00|-|本文|/home/state/reads/20261218-120000-000-note.html|/home/work/note.md
2026-12-18 12:00|-|page.html|/home/work/page.html|/home/work/page.html
```

## 履歴に無い HTML に title があると、agent-files は、from-reply で、title を題にする

```console
$ echo '<title> 設計の  案 </title><p>本文</p>' > titled.html
$ printf '%s' '{"last_assistant_message":"/home/work/titled.html"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|設計の 案|/home/work/titled.html|/home/work/titled.html
```

## HC_TERMINAL_ID があるとき、agent-files は、from-reply で足した人の名前に端末の名前を使う

```console
$ printf '%s' '{"last_assistant_message":"/home/work/plan-a.txt"}' | HC_TERMINAL_ID=T-own agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|plan-a.txt|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 履歴にあって写しが古くなっていないファイルが返事にあると、agent-files は、from-reply で、何もしない

```console
$ agent-files add --from wren note.md 手で付けた題
/home/state/reads/20261218-120000-000-note.html
$ printf '%s' '{"last_assistant_message":"/home/work/note.md"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|手で付けた題|/home/state/reads/20261218-120000-000-note.html|/home/work/note.md
```

## 履歴にあるファイルが写しより新しいとき、agent-files は、from-reply で、題と名前を保って足し直す

```console
$ agent-files add --from wren note.md 手で付けた題
/home/state/reads/20261218-120000-000-note.html
$ touch -t 203012010000 note.md
$ printf '%s' '{"last_assistant_message":"/home/work/note.md"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|手で付けた題|/home/state/reads/20261218-120001-000-note.html|/home/work/note.md
$ ls $XDG_STATE_HOME/reads
20261218-120001-000-note.html
```

## 履歴にあるファイルが写しを持たないとき、agent-files は、from-reply で、題を変えず足し直さない

```console
$ agent-files add --from wren plan-a.txt 手で付けた題
/home/work/plan-a.txt
$ touch -t 203012010000 plan-a.txt
$ printf '%s' '{"last_assistant_message":"/home/work/plan-a.txt"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|wren|手で付けた題|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 無いファイル、フォルダ、写しが返事にあると、agent-files は、from-reply で、何も足さず何も表示しない

```console
$ printf '%s' '{"last_assistant_message":"/home/work/nothing.md\n/home/work"}' | agent-files from-reply
$ agent-files add note.md 題
/home/state/reads/20261218-120001-000-note.html
$ printf '%s' '{"last_assistant_message":"/home/state/reads/20261218-120001-000-note.html"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|題|/home/state/reads/20261218-120001-000-note.html|/home/work/note.md
```

## 返事に完全な絶対パスだけの行があると、agent-files は、from-reply で、ファイルを履歴に足す

```console
$ printf '%s' '{"last_assistant_message":"結果です。\n/home/work/plan-a.txt\n- /home/work/note.md\n`/home/work/page.html`"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|plan-a.txt|/home/work/plan-a.txt|/home/work/plan-a.txt
2026-12-18 12:00|-|本文|/home/state/reads/20261218-120000-000-note.html|/home/work/note.md
2026-12-18 12:00|-|page.html|/home/work/page.html|/home/work/page.html
```

## 返事の中のコードブロック、文の途中のパス、相対パス、無いファイルを、agent-files は、from-reply で足さない

```console
$ printf '%s' '{"last_assistant_message":"```\n/home/work/plan-a.txt\n```\n見たのは /home/work/plan-b.txt です\nwork/plan-b.txt\n/home/work/nothing.md\n/home/work"}' | agent-files from-reply
$ cat $XDG_STATE_HOME/reads.tsv
```

## 同じパスが返事に2回あっても、agent-files は、from-reply で、1回だけ足す

```console
$ printf '%s' '{"last_assistant_message":"/home/work/plan-a.txt\n/home/work/plan-a.txt"}' | agent-files from-reply
$ tr '\t' '|' < $XDG_STATE_HOME/reads.tsv
2026-12-18 12:00|-|plan-a.txt|/home/work/plan-a.txt|/home/work/plan-a.txt
```

## 返事にパスが無いか、返事が空のとき、agent-files は、from-reply で、何も足さず何も表示しない

```console
$ printf '%s' '{"last_assistant_message":"完了しました。"}' | agent-files from-reply
$ printf '%s' '{}' | agent-files from-reply
$ cat $XDG_STATE_HOME/reads.tsv
```
