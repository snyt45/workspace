export const meta = {
  name: 'pr',
  description: 'PR の説明を、差分から事実を集めて pr の型で書き（中身は write-doc に任せる）、同じ中身を1枚にした comark の md も作る',
  whenToUse: 'PR の説明を書く・書き直すとき。呼ぶ側は、リポジトリの場所と比べる先のブランチを渡す。テストの結果や今の本文は、持っていれば渡す。返り値の onePage（md のパス）を PR の Artifacts に付ける手順は write-doc スキルの pr-artifact.md',
  phases: [
    { title: 'Write Doc', detail: 'pr の型の骨組みと、差分から集める事実の一覧を write-doc に渡す' },
    { title: 'One Pager', detail: '仕上がった説明だけから、カード・表・図の comark の md を1枚書く（調べ直さない）' },
  ],
}

async function writePullRequestDescription() {
  requireValidRequest()

  phase('Write Doc')
  const description = await writeDescription()

  phase('One Pager')
  const { path: onePage } = await writeOnePager(description)

  return { ...description, onePage }
}

function requireValidRequest() {
  if (!request.repo) throw new Error('args.repo（差分を読むリポジトリの場所）が要ります')
  if (!onePagePath.startsWith('/') || !onePagePath.endsWith('.md')) throw new Error(`args.onePage は .md の絶対パスにしてください: ${onePagePath}`)
}

function writeDescription() {
  return workflow('write-doc', {
    brief: request.brief || 'GitHub の PR の説明文。読み手はこの PR をレビューするエンジニア。1 分で、何のための変更で、どこまで動き、何を見ればよいかを掴み、レビューの観点を決める。',
    type: 'pr',
    context: [request.context, PR_WRITING_RULES].filter(Boolean).join('\n'),
    maxChars: request.maxChars || 8000,
    sources: [`${request.repo} の git diff ${baseBranch}...HEAD と、そのファイルの中身`],
    sections: request.sections || DEFAULT_SECTIONS,
    current: request.current,
    facts: request.facts,
    models: request.models,
  })
}

function defaultOnePagePath(repo) {
  return `/tmp/pr-${repo.replace(/\/+$/, '').split('/').pop()}.md`
}

function writeOnePager(description) {
  return agent(
    `~/.claude/skills/write-doc/prompts/one-pager.md を読み、そのとおりにする。

今回の値:
- 書く場所: ${onePagePath}
- PR の説明:
---
${description.markdown}
---`,
    { label: 'writeOnePager', phase: 'One Pager', schema: { type: 'object', properties: { path: { type: 'string' } }, required: ['path'] }, ...(request.models?.onePage ? { model: request.models.onePage } : {}) },
  )
}

const request = args || {}
const baseBranch = request.base || 'main'
const onePagePath = request.onePage || defaultOnePagePath(request.repo || '')
const PR_WRITING_RULES = '- まだ push していない変更は書かない\n- 経緯は書かない。今の差分が何をするかだけ\n- 見出しは ##'

const DEFAULT_SECTIONS = [
  {
    id: 'A', title: '背景と範囲',
    decide: '何を足し、どこまで動き、今の挙動は変わるかを最初の 2 文で言い、なぜ要るかと、この PR でやっていないことを並べる',
    shape: '文 ＋ 箇条書き（やっていないこと）。見出しは「このPRの背景」「このPRでやっていないこと」',
    from: ['## このPRの背景', '## このPRでやっていないこと'],
    needs: ['この差分で足したもの・変えたもの（ファイルの役割で）', '今の挙動が変わるか、変わらないならその理由', 'この差分に無いが、関係して後でやること（TODO、未実装の分岐、テーブルだけのもの）'],
  },
  {
    id: 'B', title: 'やったこと',
    decide: '何を、どう変えたかを、番号 3 つまでで言い、仕組みが要るなら流れの図と 1 つの例で見せる',
    shape: '番号 3 つまで ＋ 言葉の表（似た言葉が混ざるとき）＋ 構造か流れの図 ＋ 1 つの例の表',
    from: ['## このPRでやったこと'],
    needs: ['変えた所ごとの、前と後の動き', '新しく足した言葉・クラス・テーブルの役割', '流れ（リクエスト、データの変わり方）があるなら、その順と分かれ道'],
  },
  {
    id: 'C', title: '形を決めた判断と影響',
    decide: '形を決めた判断の理由と、今の挙動・データ・ほかの所への影響',
    shape: '判断の表（問い / 答え / 採らなかった案と理由）＋ 影響の箇条書き。見出しは「形を決めた判断」「影響」',
    from: ['## 形を決めた判断', '## 後方互換性', '## 影響'],
    needs: ['コードのコメントや設計の文書に残っている判断と、その理由', 'データの変更（migration）と、今あるデータへの影響', '触っていない所（今の挙動を残している所）'],
  },
  {
    id: 'D', title: '確かめ方',
    decide: '走らせたテストと結果、レビューする人が自分で確かめる手順',
    shape: 'コードブロック（実行したコマンド）＋ 結果 1 文 ＋ 手順の番号。見出しは「確かめ方」',
    from: ['## 確かめ方'],
    needs: ['この差分に関係する spec のファイルと、何を確かめているか', 'レビューする人が手元で確かめやすい手順'],
  },
]

return writePullRequestDescription()
