# Semantic API 実機テスト

自動テストは`python3 -m unittest discover -s tests -v`。Lua 5.4がPATHにない場合は`LUA=/path/to/lua5.4`を指定してください。Pythonの入力検証に加え、実Lua VM・REAPERモック・実bridge・実CLIで状態取得、一括編集、競合、途中失敗を検証します。モックはREAPERのUndoやプラグインの実際の動作までは保証しません。

2026-11-11、Windows REAPER 7.85/x64 + WSLで`exec hello`、`inspect --fx`、`query tracks/notes`、`edit notes.add`（6テイク・計995ノート）と標準音源によるWAVレンダーの成功を確認しました。使用例は`examples/kawaii_future_bass.py`です。

以下のUndo・競合・共有MIDI等を含む一連の実機確認手順は**全項目未完了**です。空のテスト用プロジェクトで、変更後のbridge.luaを読み直して1つだけRunしてください。

1. 通常トラック2つを同名で作り、一方にMIDIアイテム（0〜8秒程度）と数個のノートを用意。標準FX ReaSynthを挿入します。MIDIアイテムのItem propertiesでLoop sourceをOFFにします。
2. `python3 reaperctl.py inspect`を実行。プロジェクト名、時刻0のBPM・拍子、トラックのGUID・種類が画面と一致し、ノートを返さないことを確認。トラック、アイテム、時間範囲を選択し、もう一度inspect。選択が一致することを確認します。
3. `python3 reaperctl.py inspect --fx`でReaSynthのGUIDと概要を確認。次のJSONをファイルへ書き、`python3 reaperctl.py query <ファイル>`で確認します。GUIDは実際の値に置換します。

   ```json
   {"kind":"items","track_guid":"{TRACK-GUID}","limit":1}
   ```

   ```json
   {"kind":"notes","item_guid":"{ITEM-GUID}","limit":1}
   ```

   `has_more`と`next_offset`で次ページを取得し、欠落・重複がないことを確認。`{"kind":"notes","selection":true,"limit":64}`で時間選択に重なるノートのみ返ることも確認します。

4. `{"kind":"parameters","track_guid":"{TRACK-GUID}","fx_guid":"{FX-GUID}","limit":8}`で名前・正規化値を確認します。
5. 最新queryのsnapshotをexpectedへコピーし、以下のJSONを`edit.json`として保存。GUIDとsnapshotを置換し、ノートindexは実在するものを使ってください。

   ```json
   {
     "expected":{"project_id":"<snapshotからコピー>","revision":12},
     "operations":[
       {"op":"track.add","name":"Semantic Test"},
       {"op":"track.rename","track_guid":"{TRACK-GUID}","name":"Bass 日本語 \"test\""},
       {"op":"track.volume","track_guid":"{TRACK-GUID}","volume":0.5},
       {"op":"notes.transpose","item_guid":"{ITEM-GUID}","take_guid":"{TAKE-GUID}","indices":[0],"semitones":12},
       {"op":"fx.parameter","track_guid":"{TRACK-GUID}","fx_guid":"{FX-GUID}","parameter":0,"value":0.5}
     ]
   }
   ```

   `python3 reaperctl.py edit edit.json`のapplied_countが5、対象の変更が画面/queryと一致し、同名の他方のトラックは変わらないことを確認。Undo履歴の`reaperctl semantic edit`を1回Undoして全変更が戻ることを確認します。
6. 最新snapshotを取得し直すたび、別々のeditで`notes.add`と`notes.delete`を試します（[操作仕様](SEMANTIC_API.md#edit)）。追加時刻がアイテム内で、削除対象indexがqueryに一致すること、他のノート・CCが変わらないことを確認します。
7. inspect後にGUIでトラック名を変更してから古いsnapshotでedit。`stale_state`となり変更がないことを確認。別プロジェクトのタブへ切り替えても同様に拒否することを確認します。
8. 最新snapshotを使い、バッチの最後だけ存在しないGUID、ノートindex、範囲外FX parameterにしたeditをそれぞれ実行。`operation_index`と`applied_count:0`が返り、先行するtrack.add等も実行されずUndo履歴も増えないことを確認します。
9. Loop sourceをONにしてMIDI編集が拒否されることを確認。OFFに戻し、MIDIアイテムをpooled copyして再query後に編集し、`unsupported_target`となり両アイテムのノートが変わらないことを確認。unpool後は編集できることを確認します。
10. bridge停止後、`python3 reaperctl.py inspect --timeout 0.1`で構造化timeout・終了コード124になることを確認。従来の`exec examples/hello.lua`も再度実行します。

途中API失敗はモックで意図的に発生させ、完了した操作が残ること、以降は実行しないこと、Undo終了を試みることをテストしています。実機ではプラグインごとの例外を安定して再現できないため、失敗応答・timeout後は必ずinspect/queryし、必要なら手動Undoしてください。上記の実機スモークテスト以外のエラー系・Undoの実機検証は未完了です。
