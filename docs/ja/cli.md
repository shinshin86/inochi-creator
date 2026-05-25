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

### roundtrip

モデルを読み込み、別の `.inx` として書き出します。元ファイルを直接上書きしない運用を推奨します。

```sh
inochi-creator --cli roundtrip path/to/input.inx path/to/output.inx
```

## 今後の拡張方針

- モデル内のパラメータ・ノード・バインディングの詳細検査
- レシピファイルを使った安全な補助リグ追加
- モーション用リグが揃っているかを確認する検査コマンド
- 保存前後の構造差分チェック
