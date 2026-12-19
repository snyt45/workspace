# teach

Claude Code が AskUserQuestion で問いを出す直前に、teach が、quiz の形を調べる（`scripts/quiz_form.rb`）。
quiz は、`metadata.source` が `quiz:` で始まる問い。形の決まりは `skills/teach/quiz.md` にあり、teach が見るのは、形だけで決まる物。
形が決まりと違うと、問いは出ず、Claude に直す所が返る。`quiz:` で始まらない問いは、何も出さずに通る。

例の読み方: 「止まる」の行は出ない問い、「通る」の行はそのまま出る問い。「理由」の行は、直前の「止まる」で返る文に含まれる言葉。
問いは `問いの文 | 選択肢 / 選択肢 / ...` の1行、2つ目の問いは次の行（8文字下げる）。最後に `source: 文字列` の行があれば、それが `metadata.source`。無ければ `metadata` が無い問い。

## 形が決まりどおりの quiz だと、teach は、問いを止めずに通す

```hook
通る    Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
通る    Q1 | **A** / **B** / **C** / わからない
        source: quiz:{"Q1":{"answer":"**B**","why":"理由。"}}
通る    Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"C","why":"理由。"},"Q2":{"answer":"A","why":"別の理由。"}}
```

## quiz: で始まらない問いだと、teach は、形を調べずに通す

```hook
通る    好みは | 案1 / 案2
通る    好みは | 案1 / 案2
        source: メモ
通る    Q1 | A / B
        source: 
```

## 問いが2つ以上だと、teach は、問いを止めて1つにするよう返す

```hook
止まる  Q1 | A / B / C / わからない
        Q2 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"A","why":"理由。"},"Q2":{"answer":"A","why":"理由。"}}
理由    問いは1回に1つだけ（いまは2つ）
```

## 選択肢が4つでないか、最後が わからない でないと、teach は、問いを止める

```hook
止まる  Q1 | A / B / わからない
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
理由    選択肢は4つで、最後を「わからない」にする（いまは3つ
止まる  Q1 | A / B / C / D
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
理由    最後は「D」
止まる  Q1 | わからない / A / B / C
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
理由    最後は「C」
```

## quiz: の後が JSON として読めないと、teach は、問いを止める

```hook
止まる  Q1 | A / B / C / わからない
        source: quiz:answer=A
理由    JSON として読めない
止まる  Q1 | A / B / C / わからない
        source: quiz:["A"]
理由    JSON として読めない
```

## 鍵が問いの文と一字一句同じでないか、answer か why が無いと、teach は、問いを止める

```hook
止まる  Q1 | A / B / C / わからない
        source: quiz:{"Q1 ":{"answer":"A","why":"理由。"}}
理由    問いの文「Q1」と一字一句同じではない
止まる  Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"why":"理由。"}}
理由    鍵に answer が無い
止まる  Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"A"}}
理由    鍵に why が無い
```

## answer が わからない 以外の選択肢の label のどれとも違うと、teach は、問いを止める

```hook
止まる  Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"D","why":"理由。"}}
理由    answer「D」が
止まる  Q1 | A / B / C / わからない
        source: quiz:{"Q1":{"answer":"わからない","why":"理由。"}}
理由    answer「わからない」が
```

## 太字が わからない を除く選択肢の一部にだけあると、teach は、問いを止める

```hook
止まる  Q1 | **A** / B / C / わからない
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
理由    太字は、「わからない」を除く選択肢の全部に付けるか、全部に付けない
止まる  Q1 | A / **B** / **C** / わからない
        source: quiz:{"Q1":{"answer":"A","why":"理由。"}}
```

## 直す所が複数あると、teach は、直す所を全部まとめて返す

```hook
止まる  Q1 | **A** / B / わからない
        source: quiz:{"Q1":{"answer":"D"}}
理由    選択肢は4つで、最後を「わからない」にする
理由    鍵に why が無い
理由    answer「D」が
```
