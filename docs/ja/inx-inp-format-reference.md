# INX / INP 形式リファレンス

このドキュメントは、Inochi Creator の `.inx` と Inochi2D ランタイム向け `.inp` を、モデル制作・リグ追加・ランタイム実装の観点から参照しやすくまとめたものです。

公式仕様:

- INP Specification: https://docs.inochi2d.com/ja/latest/spec/inp/
- Payload Specification: https://docs.inochi2d.com/en/latest/spec/payload/

実装参照:

- Inochi Creator: `source/creator/package.d`, `source/creator/io/inpexport.d`
- Inox2D parser: `<inox2d>/inox2d/src/formats/inp.rs`
- Inox2D payload parser: `<inox2d>/inox2d/src/formats/payload.rs`

## 位置づけ

`.inx` は Inochi Creator の編集プロジェクト、`.inp` は Inochi2D ランタイムや Inochi Session で使う配布・実行用パペットです。

実装上、どちらも基本的には同じ INP バイナリコンテナとして読めます。拡張子の意味は運用上の違いが大きく、`.inx` は編集状態を保持するプロジェクト、`.inp` はエクスポート時にテクスチャやノード構造が整理された実行向けファイルです。

## コンテナ構造

INX / INP は、先頭に固定ヘッダを持ち、その後に JSON payload、texture section、任意の vendor extension section が続きます。

すべての長さ値は Big Endian です。

| 順序 | 長さ | 内容 | 説明 |
| --- | ---: | --- | --- |
| 1 | 8 bytes | `TRNSRTS\0` | magic bytes |
| 2 | 4 bytes | JSON payload length | payload の byte 長 |
| 3 | 可変 | JSON payload | モデル、ノード、パラメータ、リグ定義 |
| 4 | 8 bytes | `TEX_SECT` | texture section header |
| 5 | 4 bytes | texture count | texture 数 |
| 6 | 可変 | texture blobs | 各 texture の長さ、encoding、実データ |
| 7 | 8 bytes | `EXT_SECT` | 任意。vendor extension section header |
| 8 | 4 bytes | extension count | vendor payload 数 |
| 9 | 可変 | extension blobs | アプリ固有データ |

texture blob は次の形です。

| 順序 | 長さ | 内容 |
| --- | ---: | --- |
| 1 | 4 bytes | texture payload length |
| 2 | 1 byte | texture encoding |
| 3 | 可変 | texture data |

texture encoding:

| ID | 形式 |
| ---: | --- |
| 0 | PNG |
| 1 | TGA |
| 2 | BC7 |

## JSON payload の全体構造

payload は UTF-8 JSON です。主要なトップレベルキーは次の通りです。

```json
{
  "meta": {},
  "physics": {},
  "nodes": {},
  "param": []
}
```

実際のファイルには、Creator や将来の仕様に応じて追加キーが入る可能性があります。ランタイムや変換ツールは、未知キーをむやみに削除しない方が安全です。

## `meta`

モデルのメタ情報です。

代表的なフィールド:

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `name` | string or null | モデル名 |
| `version` | string | モデル仕様バージョン |
| `rigger` | string or null | リガー |
| `artist` | string or null | アーティスト |
| `rights` | object | 使用権情報 |
| `copyright` | string or null | 著作権表記 |
| `licenseURL` | string or null | ライセンス URL |
| `contact` | string or null | 連絡先 |
| `reference` | string or null | 参照 URL など |
| `thumbnailId` | number | サムネイル texture ID |
| `preservePixels` | boolean | pixel 表現を保持するか |

## `physics`

パペット全体の物理設定です。

代表的なフィールド:

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `pixelsPerMeter` | number | 物理演算のスケール |
| `gravity` | number | 重力 |

各 `SimplePhysics` ノード側にも個別の物理設定があります。

## `nodes`

ノードツリーです。`nodes` は root node で、各 node は `children` を持てます。

代表的な共通フィールド:

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `uuid` | number | node UUID |
| `name` | string | node 名 |
| `type` | string | `Node`, `Part`, `Composite`, `SimplePhysics` など |
| `enabled` | boolean | 有効状態 |
| `transform` | object | 平行移動、回転、スケールなど |
| `children` | array | 子ノード |

### `Node`

汎用ノードです。親子階層、transform、z sort の単位として使います。

### `Part`

描画されるメッシュ付きパーツです。画像レイヤーに相当します。

代表的なフィールド:

| フィールド | 説明 |
| --- | --- |
| `mesh` | 頂点、UV、index、origin |
| `blend_mode` | `Normal`, `Multiply`, `Screen`, `ClipToLower` など |
| `opacity` | 描画 opacity |
| `tint` | multiply tint |
| `screenTint` | screen tint |
| `masks` | mask 設定 |
| `texture` / texture 関連 | 参照 texture |

`mesh` の代表フィールド:

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `verts` | number[] | x, y が交互に並ぶ頂点配列 |
| `uvs` | number[] | u, v が交互に並ぶ UV 配列 |
| `indices` | number[] | 三角形 index |
| `origin` | number[2] | origin |

### `Composite`

子ノードを合成して描画するノードです。通常の Part と同様に drawable として opacity、blend、mask を持ちますが、texture mesh ではなく子描画の合成結果を扱います。

### `SimplePhysics`

揺れもの用の物理ノードです。

代表的なフィールド:

| フィールド | 説明 |
| --- | --- |
| `param` | 出力先 parameter UUID |
| `model_type` | `Pendulum`, `SpringPendulum` など |
| `map_mode` | `AngleLength`, `LengthAngle`, `XY`, `YX` |
| `gravity` | 重力 |
| `length` | 振り子長 |
| `frequency` | 周波数 |
| `angle_damping` | 角度 damping |
| `length_damping` | 長さ damping |
| `output_scale` | 出力倍率 |
| `local_only` | local transform のみを見るか |

## `param`

パラメータ配列です。モデルのリグは、ほぼこの `param` と各 parameter の `bindings` で決まります。

代表的な parameter 形:

```json
{
  "uuid": 3905961782,
  "name": "Hand:: Left:: Wave",
  "is_vec2": false,
  "min": [-1, 0],
  "max": [1, 1],
  "defaults": [0, 0],
  "axis_points": [[0, 0.5, 1], [0]],
  "bindings": []
}
```

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `uuid` | number | parameter UUID |
| `name` | string | parameter 名 |
| `is_vec2` | boolean | 2D parameter か |
| `min` | number[2] | 実値の最小 |
| `max` | number[2] | 実値の最大 |
| `defaults` | number[2] | デフォルト値 |
| `axis_points` | number[][] | 正規化済み keypoint 位置 |
| `bindings` | array | node への変形 binding |

### 1D parameter

`is_vec2: false` で、Y axis は通常 `[0]` です。

0..1 の例:

```json
"min": [0, 0],
"max": [1, 1],
"defaults": [0, 0],
"axis_points": [[0, 1], [0]]
```

-1..1 の例:

```json
"min": [-1, 0],
"max": [1, 1],
"defaults": [0, 0],
"axis_points": [[0, 0.5, 1], [0]]
```

`axis_points` は実値ではなく、0..1 に正規化された位置です。`min=-1`, `max=1` の中央 0 は `axis_points[0]` 上では `0.5` になります。

### 2D parameter

`is_vec2: true` で、X/Y 両方に axis point を持ちます。

例:

```json
"min": [-1, -1],
"max": [1, 1],
"defaults": [0, 0],
"axis_points": [[0, 0.5, 1], [0, 0.5, 1]]
```

顔向き、視線、口形状などに使われます。

## `bindings`

parameter が node に与える変形です。

代表的な binding:

```json
{
  "node": 3356846138,
  "param_name": "transform.r.z",
  "values": [[-0.045], [0], [0.045]],
  "isSet": [[true], [true], [true]],
  "interpolate_mode": "Linear"
}
```

| フィールド | 型 | 説明 |
| --- | --- | --- |
| `node` | number | 対象 node UUID |
| `param_name` | string | 変形対象 |
| `values` | matrix | keypoint ごとの値 |
| `isSet` | boolean matrix | 値が設定済みか |
| `interpolate_mode` | string | `Linear`, `Nearest` など |

### `values` と `isSet` の寸法

`values` と `isSet` は `axis_points` と同じ寸法にする必要があります。

1D で `axis_points: [[0, 0.5, 1], [0]]` の場合、3 x 1 の matrix になります。

```json
"values": [[-5], [0], [5]],
"isSet": [[true], [true], [true]]
```

2D で X 3 点、Y 3 点なら 3 x 3 の matrix になります。

### 主な `param_name`

Inox2D が現在処理している代表例です。

| `param_name` | 内容 |
| --- | --- |
| `zSort` | 描画順 |
| `transform.t.x` | X 移動 |
| `transform.t.y` | Y 移動 |
| `transform.s.x` | X scale |
| `transform.s.y` | Y scale |
| `transform.r.x` | X rotation |
| `transform.r.y` | Y rotation |
| `transform.r.z` | Z rotation |
| `deform` | mesh 頂点変形 |
| `opacity` | drawable opacity |

## transform binding と deform binding

後付けで安全に扱いやすいのは transform binding です。

transform binding:

- node の移動、回転、スケール、zSort、opacity を変える。
- 値は float。
- 既存メッシュや texture を壊しにくい。
- 手振り、肩揺れ、視線、眉の上下などに向く。

deform binding:

- `Part` の mesh 頂点 offset を keypoint ごとに保存する。
- 対象 mesh の vertex 数と `deform` 配列の寸法が一致している必要がある。
- 口形状、目の開閉、顔向きの立体感などに必要。
- 後付け自動編集は破綻リスクが高い。

口、鼻、顔輪郭、目の大きな変形は deform binding に依存しやすいため、スクリプトで安易に追加しない方が安全です。

## `.inx` と `.inp` の違い

実装上は同じ INP コンテナとして扱えますが、運用上は違います。

| 項目 | `.inx` | `.inp` |
| --- | --- | --- |
| 用途 | Creator 編集プロジェクト | ランタイム・配布 |
| 保存元 | `File > Save` | `File > Export > Inochi2D Puppet` |
| 編集情報 | 多く残る | 実行向けに整理される |
| texture | 編集状態に近い | atlas 化されることがある |
| parameter group | 残る可能性 | export 時に flatten される |
| 推奨用途 | 制作・改修 | アプリ組み込み |

開発中にスクリプトでリグを追加するなら、元 `.inx` を直接上書きせず、`<model-name>.<purpose>.inx` のような派生ファイルを作る方が安全です。

## 安全に後付けできるもの

比較的安全:

- 既存 node への `transform.t.x/y`
- 既存 node への `transform.r.z`
- 既存 drawable への `opacity`
- 既存 parameter を参照する motion 変換
- 1D scalar parameter の追加

注意して扱うもの:

- 2D parameter の追加
- `zSort`
- `transform.s.x/y`
- composite / mask / blend 周り
- physics parameter の追加

危険:

- 既存 mesh の頂点数変更
- `deform` の自動生成
- 口・鼻・顔全体を巻き込む binding の追加
- texture section の直接編集
- JSON payload length を更新せずにバイナリを書き換えること

## 安全な補助リグ追加の基本手順

スクリプトで後付けする場合の基本手順です。

1. 元ファイルを読む。
2. magic bytes が `TRNSRTS\0` であることを確認する。
3. JSON payload length を読む。
4. payload JSON を parse する。
5. `nodes` を走査し、対象 node path と UUID を解決する。
6. `param` に同名 parameter がないこと、または再利用可能な形であることを確認する。
7. UUID 衝突を避けて parameter を追加する。
8. `bindings` の matrix 寸法を `axis_points` と一致させる。
9. payload JSON を再生成する。
10. 新しい payload length でヘッダを書き直す。
11. texture section 以降の trailing bytes はそのまま保持する。
12. 派生ファイルとして保存する。

この方法は、texture blob を解釈・再圧縮しないため、軽微な transform rig 追加には向いています。

## Live2D motion 変換時の考え方

Live2D と Inochi2D は互換ではありません。Live2D の `motion3.json` をそのまま Inochi2D に適用するのではなく、変換マップを作ります。

例:

| Live2D curve | Inochi2D target |
| --- | --- |
| `ParamAngleX` | `Head:: Yaw-Pitch`.x |
| `ParamAngleY` | `Head:: Yaw-Pitch`.y |
| `ParamBodyAngleX` | body parameter または camera offset |
| `ParamArmLA` | `Arm:: Left:: Move` |
| `ParamHandL` | `Hand:: Left:: Wave` |
| `PartArmA` | `partOpacity|Arm:: Left` など |

Live2D の `ParamMouthForm` / `ParamMouthOpenY` は、Inochi2D 側に安全な mouth parameter があり、対象モデルで close-up 確認が取れている場合だけ割り当てます。口、鼻、顔メッシュは同じ parameter binding に含まれることがあるため、確認できない場合は mouth curve を無効化します。

## 他モデルでリグ追加を依頼する時のテンプレート

他の `.inx` / `.inp` に対して動きを追加する場合、次の情報があると安全に作業できます。

```text
対象モデル:
- ファイルパス:
- 編集用 .inx か、配布用 .inp か:
- 既存のバックアップ:

追加したい動き:
- 例: 待機中に体を揺らす
- 例: Tap で右手を軽く振る
- 例: FlickUp で驚きリアクション

触ってよい領域:
- 腕:
- 手:
- 肩:
- 髪:
- 目:
- 口:

触ってはいけない領域:
- 例: 口、鼻、顔メッシュは変更禁止

参照したいモーション:
- Live2D motion3.json:
- 既存 Inochi2D animation:

期待する確認方法:
- 全身表示:
- 顔アップ:
- 口・鼻崩れなし:
- reaction 後に idle へ戻る:
```

## チェックリスト

INX / INP を編集した後は、最低限次を確認します。

- magic bytes が `TRNSRTS\0` のまま。
- JSON payload length と実 payload 長が一致している。
- `TEX_SECT` が壊れていない。
- 追加 parameter の UUID が既存 node / parameter と衝突していない。
- `bindings.values` と `bindings.isSet` の寸法が `axis_points` と一致している。
- 対象 node UUID が存在する。
- mouth / face / nose の危険 binding を追加していない。
- ランタイムで load error / tick error が出ていない。
- 顔アップで口、鼻、目が崩れていない。
- 全身表示で腕・手・服の前後関係が破綻していない。

## 今後整備するとよいもの

- payload JSON schema。
- Creator 内で安全にリグを追加する CLI / UI。
- `.inx` を payload と textures に dump / repack する公式ツール。
- Live2D motion3 から Inochi2D motion への変換マップ仕様。
- mouth / expression rig の安全ルール。
- runtime ごとのサポート matrix。
