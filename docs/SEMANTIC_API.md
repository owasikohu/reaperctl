# Semantic API PoC

Python標準ライブラリとREAPER標準Luaのみを使います。`inspect`、`query`、`edit`は固定の`semantic.lua`を既存のファイルIPCへ送信します。任意Luaの`exec`も従来どおり使用できます。

## CLIと応答

```bash
python3 reaperctl.py inspect [--fx]
python3 reaperctl.py query request.json
python3 reaperctl.py edit request.json
# ファイルの代わりに標準入力
printf '%s\n' '{"kind":"tracks","limit":20}' | python3 reaperctl.py query -
```

すべてのコマンドで従来の`--timeout`、`--ipc-dir`を使用できます。JSONの未知フィールド、重複キー、不正な型、非有限数値は拒否します。名前による検索・対象解決は行いません。

成功時は`{"id":"…","ok":true,"result":{…}}`、失敗時は`{"ok":false,"error":{"code":"…","message":"…"}}`です。IPC送信前のエラーには`id`がありません。入力エラーには`path`、編集の操作別エラーには0始まりの`operation_index`を付けます。終了コードは成功0、エラー1、CLI引数エラー2、timeout 124、中断130です。従来の`exec`の応答形式は変更しません。

主なエラーコード:

| code | 次に行うこと |
|---|---|
| `invalid_request` | `path`の型・フィールド・値を修正 |
| `not_found` / `ambiguous_target` | GUIDを再取得し、重複を解消 |
| `stale_state` | inspect/queryをやり直し、意図した編集を再検討 |
| `invalid_argument` | ノートindex、移調後pitch、アイテム内の時刻、パラメータindexを修正 |
| `unsupported_target` | ループ・共有プールなど、非対応の対象を確認 |
| `api_failure` / `edit_failed` | 詳細と`partial`を確認し、状態を再取得 |
| `timeout` / `interrupted` / `transport_error` | 実行済みか不明。状態を確認し、自動再送しない |

## inspect

`result`の例:

```json
{
  "snapshot":{"project_id":"<opaque session identifier>","revision":12},
  "name":"Song.rpp","bpm":120,"time_signature":[4,4],
  "tracks":[{"guid":"{TRACK-GUID}","name":"Bass","kind":"midi"}],
  "selected_tracks":["{TRACK-GUID}"],
  "selected_items":[{"guid":"{ITEM-GUID}","track_guid":"{TRACK-GUID}","take_guid":"{TAKE-GUID}","midi":true,"start":0,"length":8,"selected":true}],
  "time_selection":{"start":0,"end":8}
}
```

BPM・拍子はプロジェクト時刻0の値です。テンポマップ全体は返しません。トラック種類はアクティブテイクから判定した`empty` / `midi` / `audio` / `mixed`、フォルダ親は`folder`です。音源FXの有無からMIDI専用トラックとは判定しません。

`--fx`で各トラックに`fx:[{guid,name,parameter_count,enabled}]`を追加します。通常はノート・FXパラメータを返しません。inspectは全通常トラックと選択アイテムを返すため、大規模プロジェクトのページ取得にはqueryを使います。マスタートラックは一覧・選択・編集の対象外です。

## query

すべての種類で`offset`（既定0、最大1,000,000）と`limit`（既定100、1〜1000）を指定できます。応答は`{snapshot,rows,offset,limit,has_more,next_offset?}`。空の`rows`もJSON配列です。`has_more`がtrueなら同じ条件で`next_offset`を指定します。ページ間でsnapshotが変わったら最初から取得し直してください。

| kind | 対象フィールド | rows |
|---|---|---|
| `tracks` | 任意の`track_guid`。省略で全通常トラック | GUID、名前、種類、線形volume、item_count、fx_count、selected |
| `items` | 任意の`track_guid`。省略で全アイテム | GUID、track_guid、アクティブtake_guid、midi、start、length、selected |
| `notes` | `item_guid`と任意の`take_guid`、または`selection:true` | index、item_guid、take_guid、start、end、pitch、velocity、channel、selected、muted |
| `fx` | 必須`track_guid` | GUID、名前、parameter_count、enabled |
| `parameters` | 必須`track_guid`、`fx_guid` | 0始まりindex、名前、正規化value |

```json
{"kind":"notes","item_guid":"{ITEM-GUID}","start":0,"end":4,"limit":64}
```

```json
{"kind":"notes","selection":true,"limit":64}
```

ノートの時刻は**プロジェクト先頭からの秒**、範囲は`[start,end)`です。範囲に重なるノート（note.start < endかつnote.end > start）を返します。`start`と`end`は同時指定です。takeを省略するとアクティブテイクを使います。`selection:true`ではREAPERの時間選択に重なる全トラックのMIDIアイテムのアクティブテイクを読みます。トラック・アイテムの選択状態による絞り込みはしません。空の時間選択はエラーです。`selection`とitem/take/明示範囲は併用できません。

ノートはソース内のイベントです。ループの繰り返しを展開せず、アイテム外のソースノートも明示範囲がなければ返すため、鳴っているノートの一覧とは異なります。並び順はプロジェクトのアイテム順、各テイク内のREAPERノートindex順です。queryは読み取りのみです。

## edit

直前のinspect/queryの`result.snapshot`をそのまま`expected`に渡します。`project_id`は同じREAPERセッションのアクティブプロジェクトを識別する不透明値（プロジェクトポインタとマスターGUID）、`revision`は`GetProjectStateChangeCount`です。プロジェクトの切り替えやGUI編集、別要求による変更があれば編集前に拒否します。保存して後日再利用するトークンではありません。

```json
{
  "expected":{"project_id":"<inspect/queryからコピー>","revision":12},
  "operations":[
    {"op":"track.rename","track_guid":"{TRACK-GUID}","name":"Bass"},
    {"op":"track.volume","track_guid":"{TRACK-GUID}","volume":0.5},
    {"op":"notes.transpose","item_guid":"{ITEM-GUID}","take_guid":"{TAKE-GUID}","indices":[0,1],"semitones":12}
  ]
}
```

| op | 必須フィールド | 意味 |
|---|---|---|
| `track.add` | `name` | 末尾に通常トラックを追加。結果に新しい`track_guid` |
| `track.rename` | `track_guid,name` | 名前変更 |
| `track.volume` | `track_guid,volume` | 線形gain、0〜4（0=無音、1=0 dB） |
| `notes.add` | `item_guid,take_guid,notes` | 既存MIDIアイテムへ追加 |
| `notes.delete` | `item_guid,take_guid,indices` | 指定ノートindexだけ削除 |
| `notes.transpose` | `item_guid,take_guid,indices,semitones` | 指定ノートだけ整数半音で移調 |
| `fx.parameter` | `track_guid,fx_guid,parameter,value` | 0始まりparameterを正規化value（0〜1）へ変更 |

`notes.add`の`notes`要素は`{"start":0,"end":0.5,"pitch":60,"velocity":100,"channel":0}`。channelは0〜15、既定0。pitchは0〜127、velocityは1〜127です。新規ノートは非選択・非ミュートです。時刻はプロジェクト上の秒で、ノート全体がアイテム内に収まる必要があります。移調・削除は他のプロパティを保持します。CC等は編集しません。トラック名は同名を許容しますが、GUIDが重複する対象は拒否します。

1バッチ1〜100操作、バッチ全体でノート指定は最大1000個。**同じtakeへのノート操作は1バッチにつき1つ**です。ノートindexは取得時点のものを使用し、編集後は再queryしてください。追加トラックは次の要求から返されたGUIDで編集します。バッチ内で名前から参照する仕組みはありません。

全操作のGUID・引数・ノートindex・移調後pitch・FXパラメータの存在を検証した後、状態を再確認し、同期実行を開始します。REAPERのUI callback中で処理するためGUI操作は間に入りません。ただしrevisionはREAPERが通知した変更に基づく競合検出であり、プラグイン内部や外部ファイル等の全変化を検知するロックではありません。

### Undoと途中失敗

成功応答は`{snapshot,applied_count,results}`。resultsは操作順です。編集は1つの`Undo_BeginBlock2` / `Undo_EndBlock2`でまとめ、終了時にMIDIをsortして画面を更新します。

- 事前検証に失敗したら書き込みもUndoブロック作成もしません。操作別エラーには`applied_count:0, partial:false`を返します。
- 実行中のAPI失敗では以降の操作を停止し、sortとUndo終了・画面更新を試みます。**自動ロールバックはしません**。
- その場合は`partial:true, applied_count, operation_index, results, cleanup_errors, recovery`を返します。`applied_count`は完了した操作数で、失敗した操作内の一部変更は含みません。失敗操作も変更済みの可能性があります。
- cleanupのみ失敗した場合は`operation_index`を返しません。プロセス強制終了やtimeoutではこの後処理や応答自体が保証されません。
- 失敗・timeout後は再取得して状態を確認し、必要ならREAPERのUndoを使います。自動再送は二重編集につながります。

### PoCの制限

FXは通常トラックの最上位FXチェーンのみ。マスター、入力FX、テイクFX、コンテナ内FXは対象外。コンテナ自体のパラメータ編集も拒否します。FXの追加・削除はexecを使用してください。

MIDI編集はアクティブなインプロジェクトMIDIテイクのみ。Loop sourceがON、ファイルに紐づくMIDI、共有プールを含むアイテムは拒否します。先にGUIでLoop sourceをOFFにし、必要ならunpoolしてください。プール検出はアイテムstate chunkの`POOLEDEVTS`識別子を全アイテムで照合します。chunk取得失敗でも編集せず、非アクティブテイクに共有プールがある場合も保守的に拒否します。実機での確認項目は[テスト手順](SEMANTIC_TESTING.md)を参照してください。

## 実装境界

`semantic.py`は仕様検証・Lua生成・Semantic応答処理を担当し、`call(command,data,transport)`へ渡す通信関数を差し替えられます。`reaperctl.execute_source`はファイルIPCのみを担当します。`semantic.lua`は固定処理であり、要求中の文字列はUTF-8各byteを固定3桁のLua decimal escapeに変換して渡すため、引用符・改行・Lua断片はコードになりません。bridge側ではSemantic用の明示的な空配列マーカーのみ追加しました。従来の`return {}`はobjectのままです。

ReaScriptの呼び出し形式・戻り値は[公式API資料](https://www.reaper.fm/sdk/reascript/reascripthelp.html)を参照しています。
