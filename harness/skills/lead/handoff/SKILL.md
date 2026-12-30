---
name: handoff
description: 同じリポジトリのリードを、新しいリードに替えて引き継ぐ。
---

# handoff

リードは、同じリポジトリのリードを、新しいリードに替えて引き継ぐ。

## リードが引き継ぎを書くとき

- session-chronicler の「状態を書く」を呼ぶ。渡す中身は、その入口に書かれた物
- 次の引き継ぎでも要る注意に気づいたら、引き継ぎ文に書かず、リードの決まりかコマンドの `--help` を直す行を計画の一覧に足す

## リードが新しいリードを立てるとき

- `claude --permission-mode auto --model opus` で立てる。リードの環境の `$CLAUDE_GO` が `1` のときと、cxgo に替えるときは `cxgo --permission-mode auto --model opus` で立てる
- dotfiles のリードは、どの起動の命令にも `--strict-mcp-config --no-chrome` を足す。外部サービスと Chrome につながずに立つ
- 鍵は新しいリードが Keychain から読む（herdr が立てる端末には環境変数が引き継がれない）
- 引き継ぎ文は、`~/.cache/lead-handoff/<日付>-<時刻>-<新しいリードの名前>.txt` に書く（例: `20261229-2156-helga.txt`）
- 最初の指示は、`/lead <引き継ぎ文の絶対パス> を読んで引き継いでください` の1行だけにする。`/lead` の後ろの文は会話に2回入るので、引き継ぎ文を直に書かない
- 引き継ぎ文の初めに、次を書く
  - 頼まれている作業があればすぐ始め、無ければ待つこと
  - 自分の連絡先と、始める前に「引き継いだ」と自分へ1行返すこと
- 引き継ぎ文の残りに書くのは、次の5つだけ。無い物は書かない
  - 計画の一覧の読む節の名前
  - 次の作業のファイル
  - タスクファイルの場所
  - 受けていて、まだ終わっていない依頼
  - 計画の一覧と git に無い注意
- 済んだ作業、コミットの中身、決めたことは書かない。新しいリードは、計画の一覧と git で分かる

## リードが herdr の中（`$HC_TERMINAL_ID` があるとき）で引き継ぐとき

- 新しいリードに替わるときは、自分の space に `herdr-app do tab.new --space "$(hc get "$HC_TERMINAL_ID" --json | jq -r '.labels."herdr.space"')" --folder <リポジトリの main の作業場所>` で立てる（`--space` が無いと、フォーカスのある space にタブができる。`--folder` が無いと、フォーカスのある端末のフォルダで立つ）。`/clear` は使わない
- 起動の命令は `--argv '["claude","--permission-mode","auto","--model","opus"]'` の形、最初の指示は `--task '<文>'` で渡す。返り値の `terminal` が、新しいリードの番号（連絡先）になる
- 名前は `~/.claude/skills/lead/scripts/pick_name.rb lead` で引き、ペインの名前と `name` のラベルの両方に付ける。何も返らなければ、付けない
  - 新しいリードのペインの id は、`herdr-app ls | jq -r '.spaces[].tabs[].terminals[] | select(.terminal=="<番号>") | .pane'` で知る
- 自分を閉じる前に、自分のタブのほかのペインを見て、何も動いていないシェルだけを閉じる。残すと、引き継ぎのたびに `lead` のタブが増える
  - 何も動いていないシェルは、`ps -o args= -t "$(ps -o tty= -p <pid> | tr -d ' ')"` に `/bin/zsh -l` しか出ない物。`<pid>` は端末の pid。裏の作業や Ctrl+Z で止めた nvim も、ここに出る
  - nvim などが動いているペインは閉じない。ユーザーが使っていることがある
- 自分を閉じるときは、最後のコマンドとして `herdr-app do pane.close` で自分のペインを閉じる。最後のペインなら、タブも一緒に消える

## 全リードを一度に cxgo に替えるとき

- 各 space の `lead` タブにある claude-code の端末は、次で見つける
  - `herdr-app ls | jq -r '.spaces[].tabs[] | select(.name=="lead") | .terminals[] | select(.app=="claude-code") | .terminal'`
- 自分以外の各リードに `hc send <端末> "ユーザーの指示で一括で cxgo に切り替える。handoff スキルの「リードが新しいリードを立てるとき」に従って、cxgo で新しいリードを立てて引き継ぎ、自分を閉じて"` と送る
- 自分がまだ claude なら、自分も「リードが新しいリードを立てるとき」の手順で cxgo のリードに替わる
- 作業者は、新しいリードが `start-worker` で立て直す

## 引き継ぐ手順

1. 引き継ぎを書く。受けている依頼があれば、同じタスクファイルに入れる
2. 新しいリードを立てる
3. 返事を待つ。5分待っても無ければ、新しいリードの画面を見る。返事が来るまで、自分を閉じない
4. 返事が来たら、残っている作業者に、新しいリードの名前と連絡先を伝える。替わる途中で届いた報告は、新しいリードへ回す。作業者が止まった知らせの送り先は、次のコマンドで替える
   - `hc ls --json --label lead=<自分の番号> | jq -r '.terminals[].address' | xargs -I{} hc label {} lead=<新しいリードの番号>`
5. 最後に自分を閉じる
