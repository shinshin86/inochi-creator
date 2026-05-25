# Inochi Creator CLI

このブランチでは、GUIを起動せずに `.inx` モデルを検査・検証・再保存するためのヘッドレスCLIを追加しています。

## 目的

- GUI操作に依存せず、モデルファイルを読み込めるか確認する
- `.inx` を読み込んで別ファイルへ再保存し、保存処理の破損を検出する
- 今後、リグ追加やモデル検査を自動化するための入口にする

通常起動時のGUI挙動は変更しません。`--cli` または `--headless` を指定した場合だけCLIモードで動作します。

`.inx` に含まれるテクスチャを復元するため、現時点ではCLIモードでも内部的に非表示のSDL/OpenGLコンテキストを作成します。画面操作は行いませんが、macOSのサンドボックスやCI環境では、GUIコンテキストを作成できる実行環境が必要です。

## コマンド

```sh
inochi-creator --cli help
inochi-creator --cli inspect path/to/model.inx
inochi-creator --cli validate path/to/model.inx
inochi-creator --cli parameters path/to/model.inx
inochi-creator --cli nodes path/to/model.inx
inochi-creator --cli nodes path/to/model.inx name-filter
inochi-creator --cli bindings path/to/model.inx
inochi-creator --cli bindings path/to/model.inx parameter-filter
inochi-creator --cli rig-check path/to/model.inx
inochi-creator --cli compare path/to/before.inx path/to/after.inx
inochi-creator --cli apply-rig-recipe path/to/input.inx path/to/recipe.json path/to/output.inx
inochi-creator --cli apply-rig-recipe path/to/input.inx path/to/recipe.json path/to/output.inx --dry-run
inochi-creator --cli roundtrip path/to/input.inx path/to/output.inx
```

### inspect

モデルを読み込み、ノード数・パーツ数・パラメータ数・アニメーション数などの構造情報をJSON形式で出力します。

```sh
inochi-creator --cli inspect path/to/model.inx
```

### validate

モデルを読み込み、読み込みに失敗した場合は非ゼロ終了します。CIやスクリプトからのモデル検査に使います。

```sh
inochi-creator --cli validate path/to/model.inx
```

### parameters

モデル内のパラメータ名、UUID、1D/2D、範囲、キーポイント数をJSON形式で出力します。モーション変換や補助リグ追加の前に、モデルが持つ制御点を確認する用途です。

```sh
inochi-creator --cli parameters path/to/model.inx
```

### nodes

モデル内のノード名、UUID、種類、子ノード数、値バインディングに使える基本ターゲットをJSON形式で出力します。第2引数に文字列を渡すと、ノード名で絞り込みます。

```sh
inochi-creator --cli nodes path/to/model.inx
inochi-creator --cli nodes path/to/model.inx arm
```

### bindings

モデル内の各パラメータが、どのノードのどのターゲットにバインドされているかをJSON形式で出力します。第2引数に文字列を渡すと、パラメータ名で絞り込みます。

```sh
inochi-creator --cli bindings path/to/model.inx
inochi-creator --cli bindings path/to/model.inx arm
```

補助リグ用のレシピを作る前に、既存パラメータが触っているノードとターゲットを確認する用途です。

### rig-check

頭、体、口、目、腕、手、髪、服、下半身、尻尾など、モーション品質に関係しやすいカテゴリのパラメータが存在するかを簡易検査します。

```sh
inochi-creator --cli rig-check path/to/model.inx
```

この検査は名前ベースのヒューリスティックです。モデルによって命名規則が異なるため、結果は「追加調査の入口」として扱います。

### compare

2つの `.inx` を読み込み、ノード数・パーツ数・パラメータ数・アニメーション数・テクスチャ数の差分を出力します。CreatorやCLIでモデルを更新した後、想定外の構造変化がないか確認する用途です。

```sh
inochi-creator --cli compare path/to/before.inx path/to/after.inx
```

### apply-rig-recipe

JSONレシピを使って、既存ノードに対する単純な1D補助パラメータと値バインディングを追加します。GUIで直接保存する前に、再現可能な形でリグ追加を試すための実験的なコマンドです。

```sh
inochi-creator --cli apply-rig-recipe path/to/input.inx path/to/recipe.json path/to/output.inx
inochi-creator --cli apply-rig-recipe path/to/input.inx path/to/recipe.json path/to/output.inx --dry-run
```

`--dry-run` を付けると、モデルの書き出しは行わず、作成・再利用されるパラメータとバインディング数だけを出力します。元ファイルは上書きしません。

`name`、`min`、`max`、`axisPoints`、`bindings`、各バインディングの `node`、`target`、`keypoint`、`value` は必須です。指定したノードやターゲットが存在しない場合、非ゼロ終了します。

レシピ例:

```json
{
  "parameters": [
    {
      "name": "Motion:: Left Arm Wave",
      "min": -1.0,
      "max": 1.0,
      "axisPoints": [0.0, 0.5, 1.0],
      "bindings": [
        {
          "node": "Arm:: Left",
          "target": "transform.r.z",
          "keypoint": 2,
          "value": -0.25
        }
      ]
    }
  ]
}
```

現時点では、`parameters` 直下の1Dパラメータ追加と、ノードの数値ターゲットに対する `ValueParameterBinding` の追加に限定しています。複雑なメッシュ変形、テクスチャ追加、パーツ差し替えは対象外です。

### roundtrip

モデルを読み込み、別の `.inx` として書き出します。元ファイルを直接上書きしない運用を推奨します。

```sh
inochi-creator --cli roundtrip path/to/input.inx path/to/output.inx
```

## 今後の拡張方針

- モデル内のパラメータ・ノード・バインディングの詳細検査
- レシピファイルを使った安全な補助リグ追加の対象拡大
- モーション用リグが揃っているかを確認する検査コマンド
- 保存前後の構造差分チェック
