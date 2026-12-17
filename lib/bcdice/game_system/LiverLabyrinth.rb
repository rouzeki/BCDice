# frozen_string_literal: true

# BCDice本体の名前空間を開始する。
module BCDice
  # BCDice内のゲームシステム群をまとめる名前空間を開始する。
  module GameSystem
    # ライバー＆ラビリンス用DiceBotクラスを定義し、BCDice::GameSystem::Baseを継承する。
    class LiverLabyrinth < Base
      # ゲームシステムの識別子
      # BCDice内部でこのゲームシステムを識別するIDを定義する。
      ID = 'LiverLabyrinth'

      # ゲームシステム名、ユーザー向けに表示されるゲームシステム名を定義する。
      NAME = 'ライバー＆ラビリンス'

      # ゲームシステム名の読みがな、ゲームシステム一覧を五十音順などで並べるための読み仮名を定義する。
      SORT_KEY = 'らいはああんとらひりんす'

      # ダイスボットの使い方、ヘルプ表示に使用する複数行文字列（ヒアドキュメント）を開始する。
      HELP_MESSAGE = <<~INFO_MESSAGE_TEXT
        同人TRPGシステム『ライバー＆ラビリンス』用ダイスボット。
        ・判定コマンド(xLL+y@c$d#f&a^b*c>=z)
          x：能力値
          +y：ダメージ判定時の攻撃力(省略可。省略時は0)
          c：クリティカル値(省略可。省略時は10)
          d：クリティカル時の加算値(省略可。省略時は1)
          f：ファンブル値(省略可。省略時は1。複数指定する場合は括弧内にカンマ区切りで指定。指定した出目を1として扱う)
          &a：成功度への固定加算値(省略可。省略時は0)
          ^b：ダメージに加算する成功度の倍率(省略可。省略時は1)
          *c：判定結果の成功度倍率(省略可。省略時は1)
          z：難易度(4以下のとき5に。11以上は10になり、サイコロの数が減る）
          (例) 6LL@8>=6
               10LL>=5
               4LL+5@10$2>=10
               5LL#2>=6
               6LL@9#(1,4)>=5
               5LL&2>=5
               5LL*2>=5
               5LL+3^2>=5
               5LL&2*3>=5
        ・各種表 ：
            コマンド末尾に数字を入れると複数回の一括実行が可能　例）GETCT4
            コマンド末尾に"="(イコール)と数字を入れると、特定のダイス目の結果の実行が可能　例）CRITICALT=5
          ・クリティカル表(CriticalT)
          ・命中ファンブル表(FumbleT)
          ・致命傷表(FatalT)
          ・休憩表(RestT)
          ・痛恨表(TerribleT)
          ・お宝表(レベル1~4)(GetCT)
          ・お宝表(レベル5~8)(GetRT)
          ・お宝表(レベル9~14)(GetSRT)
          ・お宝表(レベル15~99)(GetURT)
      # HELP_MESSAGEのヒアドキュメントを終了する。
      INFO_MESSAGE_TEXT

      # DiceBotインスタンス生成時に呼ばれる初期化メソッドを定義する。
      def initialize(command)
        # 親クラスBaseのinitializeを呼び、入力コマンドなどBCDice共通の初期化を行う。
        super(command)

        # 端数処理方式を切り上げ（CEIL）に設定する。
        @round_type = RoundType::CEIL
      end

      # このゲームシステム固有のコマンドを評価する入口となるメソッドを定義する。
      def eval_game_system_specific_command(command)
        # puts "受信command=#{command.inspect}"
        # デバッグログに、評価開始と入力コマンドを出力する。
        debug("eval_game_system_specific_command begin string", command)

        # まず判定コマンドとして処理し、該当しなければ各種表コマンドとして処理した結果を返す。
        return check_roll(command) || roll_table_command(command)
      end

      # xLL...>=z形式の通常判定を処理するメソッドを定義する。
      def check_roll(command)
        # ファンブル値の初期値を出目1だけに設定する。
        fumble_values = [1]
        success_values = 0
        damage_times_values = 1
        success_times_values = 1
        
        # 各取り出し
        normalized_command = command.dup
        # Command::Parserは#指定を解釈しないため、先に#部分を取り除く
        # #1または#(1,4)形式のファンブル指定を正規表現で探し、Parserに渡す前に除去する。
        normalized_command.sub!(/#(\d+|\(\d+(?:,\d+)*\))/) do
          # 正規表現で取得した#の後ろのファンブル指定部分を取り出す。
          fumble_spec = Regexp.last_match(1)
          # 取得した文字列を、ファンブル値の整数配列へ変換する処理を開始する。
          fumble_values = fumble_spec
                          # 複数指定で使用される丸括弧を文字列から削除する。
                          .delete("()")
                          # カンマ区切りの文字列を要素ごとに分割する。
                          .split(",")
                          # 分割した各文字列を整数へ変換する。
                          .map(&:to_i)
                          # 同じ値が複数指定されていた場合に重複を取り除く。
                          .uniq
          # command.subの置換結果として空文字を返し、元コマンドから#指定部分を削除する。
          ""
        end

        normalized_command.sub!(/&(\d+)/) do
          # &処理、成功度の固定値加算
          success_values = Regexp.last_match(1).to_i
          ""
        end

        normalized_command.sub!(/\^(\d+)/) do
          # ^処理、ダメージに加算される成功度倍率
          damage_times_values = Regexp.last_match(1).to_i
          ""
        end

        normalized_command.sub!(/\*(\d+)/) do
          # *処理、成功度の倍率
          success_times_values = Regexp.last_match(1).to_i
          ""
        end

        # ファンブル値はD10の出目である1～10のみ許可する
        # ファンブル値にD10の範囲外（1～10以外）があれば、このコマンドを処理対象外としてnilを返す。
        return nil unless fumble_values.all? { |value| (1..10).cover?(value) }

        # LL用Parserを作成し、前置数値・@クリティカル・$追加値・>=比較を使用可能にする。
        parser = Command::Parser.new("LL", round_type: RoundType::CEIL).has_prefix_number.enable_critical.enable_dollar.restrict_cmp_op_to(:>=)
        # #指定を除去したコマンド文字列をParserで解析する。
        parsed = parser.parse(normalized_command)
        # LL判定式として解析できなかった場合はnilを返す。
        return nil if parsed.nil?

        # LLの前にある数値を取得し、振るD10の個数として保存する。
        dice_cnt = parsed.prefix_number
        # +yの修正値（攻撃力）を取得し、省略時は0にする。
        modify = parsed.modify_number || 0
        kougeki = command.match?(/\+\d+/) ? 1 : 0
        # @cのクリティカル値を取得し、省略時は10にする。
        critical_target = parsed.critical || 10
        # $dのクリティカル追加成功度を取得し、省略時は1にする。
        critical_addition = parsed.dollar || 1
        # >=zの目標値（難易度）を取得する。
        target = parsed.target_number

        # 難易度補正などの説明文を格納する配列を用意する。現状はpush行がコメントアウトされているため通常は空のまま。
        correction_messages = []

        # 難易度が5未満かどうか判定する。
        if target < 5
          # 難易度が5未満なら、実際の難易度を5に補正する。
          target = 5
          correction_messages.push("あらゆる難易度は5未満にはならないため、難易度は5になる！")
        # 難易度が11以上の場合の補正処理へ分岐する。
        elsif target >= 11
          # 難易度10を超過した量を計算する。
          over = target - 10
          # 実際に成功判定へ使用する難易度を10に固定する。
          target = 10
          # 難易度10を超過した分だけ振るダイス数を減らす。
          dice_cnt -= over
          correction_messages.push("難易度が11以上のため、超過分だけダイスの数が減少！")
        end

        # 難易度補正後のダイス数が負数になった場合は0個に補正する。
        dice_cnt = 0 if dice_cnt < 0

        # 実際に使用した判定式へ表示するファンブル指定文字列を作り始める。単一指定か複数指定かで書式を分ける。
        fumble_command_text = if fumble_values.length == 1
                                # ファンブル値が1個なら、その値だけを文字列化する。
                                fumble_values.first.to_s
                              # ファンブル値が複数ある場合の表示形式へ分岐する。
                              else
                                # 複数のファンブル値をカンマで連結し、丸括弧で囲む。
                                "(#{fumble_values.join(',')})"
                              end

        # 省略値と補正を反映した、実際に使用する判定式
        # 補正・省略値反映後の実際の判定式を、変更可能な文字列として作成する。
        actual_command = +"#{dice_cnt}LL"
        # 修正値が0以外なら+修正値を実際の判定式へ追加する。
        actual_command += "+#{modify}" unless kougeki == 0
        # クリティカル値を実際の判定式へ追加する。
        actual_command += "@#{critical_target}"
        # クリティカル時の追加成功度を実際の判定式へ追加する。
        actual_command += "$#{critical_addition}" unless critical_addition == 1
        # ファンブル指定を実際の判定式へ追加する。
        actual_command += "##{fumble_command_text}"
        # 成功度の固定値加算を実際の判定式へ追加する。
        actual_command += "&#{success_values}" unless success_values == 0
        # ダメージに加算される成功度倍率を実際の判定式へ追加する。
        actual_command += "^#{damage_times_values}" unless damage_times_values == 1
        # 成功度の倍率を実際の判定式へ追加する。
        actual_command += "*#{success_times_values}" unless success_times_values == 1
        # 補正後の難易度を実際の判定式へ追加する。
        actual_command += ">=#{target}"

        # 出力文字列を、入力された式と実際に使用する式の表示から作り始める。
        text = "#{command}"# (#{actual_command})"
        # 補正説明が存在する場合のみ、出力文字列へ追加する。
        text += " ＞ #{correction_messages.join(' ＞ ')}" unless correction_messages.empty?

        text += " ＞ 【ダイスの数#{dice_cnt}、難易度#{target}、クリティカル値#{critical_target}#{critical_addition > 1 ? '(+' + critical_addition.to_s + ')' : ''}#{fumble_values != [1] ? '、出目1扱い' + fumble_command_text : ''}#{success_values > 0 ? '、成功度+' + success_values.to_s : ''}#{success_times_values > 1 ? '、成功度' + success_times_values.to_s + '倍' : ''}#{kougeki > 0 ? '、攻撃力' + modify.to_s : ''}】"

        # BCDiceの乱数生成器でdice_cnt個のD10を振り、元の出目配列を取得する。
        original_dice_arr = @randomizer.roll_barabara(dice_cnt, 10)

        # 指定された出目を1として扱う
        # 元の各出目を順番に変換し、判定に使用する出目配列を作る。
        dice_arr = original_dice_arr.map do |value|
          # その出目が指定ファンブル値なら1へ置換し、それ以外は元の値を維持する。
          fumble_values.include?(value) ? 1 : value
        end

        # 判定用出目配列から、同じ出目ごとの個数を数える処理を開始する。
        dice_count = dice_arr
                     # 同じ出目の値ごとに配列要素をグループ化する。
                     .group_by(&:itself)
                     # 各グループの配列長を数え、{出目 => 個数}のHashへ変換する。
                     .transform_values(&:length)

        # 表示用の出目集計
        original_dice_count = original_dice_arr
                     .group_by(&:itself)
                     .transform_values(&:length)

        # 成功度の合計を0で初期化する。
        success_cnt = 0
        # クリティカル値以上だったダイスの個数を0で初期化する。
        critical_cnt = 0

        if success_values > 0 && dice_cnt > 0
          # 成功度の固定値加算がある場合は、success_cntへ加算する。
          success_cnt += success_values
        end

        # 出目ごとの値と個数を順番に処理する。
        dice_count.each do |value, count|
          # 一度も出なかった出目は結果表示から除外する。
          next if count == 0

          # 出目が難易度以上かどうか判定する。
          if value >= target
            # 難易度以上の出目1個につき成功度を1加算する。
            success_cnt += count
          end

          # 出目がクリティカル値以上かどうか判定する。
          if value >= critical_target
            # クリティカル値以上のダイス個数×追加成功度を成功度へ加算する。
            success_cnt += count * critical_addition
            # クリティカル値以上だったダイスの個数を加算する。
            critical_cnt += count
          end
        end

        # 出目1～10を順番に確認し、結果表示用の文字列配列を作る。
        dice_count_strs = (1..10).filter_map do |value|
          # 指定した出目の個数を取得し、存在しなければ0とする。
          count = original_dice_count.fetch(value, 0)
          # 一度も出なかった出目は結果表示から除外する。
          next if count == 0

          # 出た目を「[出目]×個数」の形式へ変換する。
          "[#{value}]×#{count}"
        end

        # クリティカル値以上のダイスが3個以上ならクリティカル成立とする。
        has_critical = critical_cnt >= 3
        # ダイスを1個以上振り、その半数（端数切り上げ）以上が1ならファンブル成立とする。
        has_fumble = dice_cnt > 0 && dice_count.fetch(1, 0) >= (dice_cnt.to_f / 2).ceil

        # &と*の補正前の成功度を、結果表示用に保存する。
        base_success_cnt = success_cnt

        if success_times_values > 1
          # 成功度の倍率が1より大きい場合、success_cntに倍率を掛ける。
          success_cnt *= success_times_values
        end

        # 成功度補正の計算過程を表示するための文字列を作る。
        success_formula = if success_values > 0 && success_times_values > 1 && dice_cnt > 0
                            "(#{base_success_cnt - success_values}+#{success_values})×#{success_times_values}=#{success_cnt}"
                          elsif success_values > 0 && dice_cnt > 0
                            "#{base_success_cnt - success_values}+#{success_values}=#{success_cnt}"
                          elsif success_times_values > 1 && dice_cnt > 0
                            "#{base_success_cnt}×#{success_times_values}=#{success_cnt}"
                          else
                            success_cnt.to_s
                          end

        # ファンブルが成立した場合の最終補正を行う。
        if has_fumble
          # ファンブルの場合、クリティカルは無視される
          # ファンブル時はクリティカル成立状態を取り消す。
          has_critical = false
          # ファンブル時は、それまで計算した成功度を0にする。
          success_cnt = 0
        end

        # 成功度が1以上なら成功、0なら失敗として真偽値を保存する。
        result = success_cnt > 0

        # 出目集計、成功度、成功/失敗、クリティカル/ファンブル表示を最終出力文字列へ追加する。
        success_display = if has_fumble
                            success_cnt.to_s
                          elsif success_values > 0 || success_times_values > 1
                            success_formula
                          else
                            success_cnt.to_s
                          end
        text += " ＞ #{dice_count_strs.join(',')} ＞ 成功度#{success_display} ＞ #{result ? '成功' : '失敗'}#{has_critical ? '(クリティカル)' : ''}#{has_fumble ? '(ファンブル)' : ''}"

        # 判定が成功し、かつ修正値（攻撃力）が1以上の場合だけダメージを表示する。
        if result && kougeki > 0
          # 成功度と攻撃力を足した値をダメージとして出力文字列へ追加する。
          text += " ＞ #{((success_cnt) * damage_times_values) + modify}ダメージ"
        end

        # BCDiceへ返すResultオブジェクトを生成し、各結果属性を設定する。
        Result.new.tap do |r|
          # Resultの表示本文に、ここまで組み立てた出力文字列を設定する。
          r.text = text
          # Resultのクリティカルフラグを設定する。
          r.critical = has_critical
          # Resultのファンブルフラグを設定する。
          r.fumble = has_fumble
          # Resultの成功フラグを設定する。
          r.success = result
          # Resultの失敗フラグを、成功フラグの否定値として設定する。
          r.failure = !result
        end
      end

      # クリティカル表・ファンブル表・お宝表などの表コマンドを処理するメソッドを定義する。
      def roll_table_command(command)
        # サタスペのダイスボットを参考に実装
        # 表コマンドを大文字へ統一し、大文字小文字を区別せず処理できるようにする。
        command = command.upcase

        # 表名、繰り返し回数、=、指定出目を正規表現で分解する。
        m = /([A-Z]+)(\d+)?(=)?(\d+)?/.match(command)
        # 正規表現に一致しなければ表コマンドとして処理せずnilを返す。
        return nil unless m

        # 正規表現の1番目のグループから表コマンド名を取得する。
        table_name = m[1]
        # TABLES定数から指定された表オブジェクトを取得する。
        table = TABLES[table_name]
        # 指定された名前の表が登録されていなければnilを返す。
        return nil if table.nil?

        # 表を振る回数の初期値を1回に設定する。
        counts = 1
        # 表名の後ろに数字があれば、その数を一括実行回数として設定する。
        counts = m[2].to_i if m[2]
        # =が指定されているかを取得する。
        operator = m[3]
        # =の後ろにある指定出目を整数化する。指定がない場合はnil.to_iではなく、正規表現結果の挙動上ここでは注意が必要な行。
        value = m[4].to_i

        # 出目直接指定時の値が1未満、または値が11以上ならnilを返す。演算子の優先順位上「value >= 11」はoperatorの有無に関係なく評価される。
        return nil if !operator.nil? && value <= 0 || value >= 11

        # 複数回実行した各表結果の文字列を格納する配列を作る。
        result_texts = []

        # 指定された回数だけ表処理を繰り返す。ループ番号は使用しないため_iとしている。
        counts.times do |_i|
          # =による出目直接指定がある場合の処理へ分岐する。
          if operator == "=" && !value.nil?
            # ダイスを振らず、指定された出目に対応する表の項目を取得する。
            info = table.choice(value)
            # 表名、指定出目、表本文を1行の結果文字列に整形する。
            text = "#{info.table_name}(#{value}) ＞ #{info.body}"
          # 出目直接指定がない通常の表ロールへ分岐する。
          else
            # BCDice共通のroll_tablesを使い、登録されたダイス式に従って表を振る。
            text = roll_tables(table_name, TABLES)
          end
          # 今回の表結果文字列を結果配列へ追加する。
          result_texts.push(text)
        end

        # BCDiceへ返すResultオブジェクトを生成し、各結果属性を設定する。
        Result.new.tap do |r|
          # 複数の表結果を改行で連結し、Result本文へ設定する。
          r.text = result_texts.join("\n")
        end
      end

      ####################
      # 各種表

      # 各種1D10表を、コマンド名をキーとするHashとして定義する。
      TABLES = {
        # CRITICALTコマンドに対応するクリティカル表を定義する。
        "CRITICALT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "クリティカル表",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "視聴者が沸き立つ一撃！閲覧数を1D10点増加させる。",
            "致命的な一撃！最終的に与えるダメージが2倍になる。",
            "肉体を変容させる一撃！ランダムで対象にバステを付与する。",
            "魔力の消費を最小限に抑えることに成功！最終的にこのアクションで消費する《EP》が0になる。",
            "取れ高発生！《トレダカ》を1点増加させる。",
            "相手の動きを阻害することに成功！対象の《行動値》を0にする。",
            "華麗に素材をゲット！《クレジット》を1D10点獲得する。",
            "狙いが的確に決まった！対象のスキル、アプリ、ツールのうちどれか一つ、この戦闘の間、使用不能にする。",
            "意識の外から刈り取る一撃！このアクションに対して、対象は防御判定を行えない。また、スキル、アプリ、ツールによるダメージ減少も無視する。",
            "次の動作への連携が決まる！次に行う自身のアクションのクリティカル値を2点減少させる。",
          ]
        ),
        # FUMBLETコマンドに対応する命中ファンブル表を定義する。
        "FUMBLET" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "命中ファンブル表",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "急にコメントが荒れて攻撃を外してしまう。「炎上」のバステを受ける。",
            "攻撃が自分に命中。1D10点のダメージを受ける（防御判定不可）",
            "アクション中に盛大にすっころぶ。「ストップ」のバステを受ける。",
            "アクションが大失敗。配信の空気が冷える。《トレダカ》が1点減少する。",
            "魔力の消費が爆増！このアクションで消費した《EP》を再度消費する。",
            "タンマツの調子が悪い。「オフライン」のバステを受ける。",
            "敵のカウンターを受ける。1D10点のダメージを受ける（防御判定不可）",
            "うっかり武器を落としてしまう。支援行動で武器を拾うまで、汎用アクション以外のアクションを行うことができない。",
            "仲間との連携に失敗。ランダムな味方一人の《EP》を1D10点減少する。",
            "攻撃は失敗だが、ネタとして大ウケ。《閲覧数》が1D10点増加する。",
          ]
        ),
        # FATALTコマンドに対応する致命傷表を定義する。
        "FATALT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "致命傷表",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "行動不能。ダンジョンに身体を侵食される。異形トロフィーを1つ獲得する。",
            "ドラマチックなやられ方で配信が盛り上がる。《閲覧数》が2D10点増加する。自身は行動不能になる。",
            "お前も道連れだ！自分にダメージを与えた対象に同じダメージを与える。このダメージ減少できない。自身は行動不能になる。",
            "奇跡が起きた！？〔幸運〕で難易度10の判定に成功すると受けたダメージを０にする。",
            "致命傷だがまだ動ける！《EP》を1にする。「スリップ」のバステを受ける。",
            "行動不能。ダンジョンに身体を侵食される。異形トロフィーを1つ獲得する。",
            "行動不能。だが、タンマツにはまだエネルギーが残っている。１ラウンド後、《EP》を1にして戦線に復帰する。",
            "走馬灯が過る！走馬灯に回避のアイデアが！〔反応〕で難易度10の判定に成功すると、受けたダメージを０にする。",
            "死んだかと思ったが、ギリギリのところで持ちこたえる。《EP》を1にする。",
            "行動不能。ダンジョンに身体を侵食される。異形トロフィーを1つ獲得する。",
          ]
        ),
        # RESTTコマンドに対応する休憩表を定義する。
        "RESTT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "休憩表",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "辺りを探索すると、ツールを発見する。誰かがここに残していたのだろうか？お宝表(レベル1~4)を一回振る。",
            "希少な鉱床を発見。【ダンジョン資源(中級)】を一つ獲得。",
            "自身の存在が大きくブレる。任意のアクションを一つ、別のアクションに変更してもよい。",
            "素晴らしい戦術を思いつく。次回のバトルフェイズでの行動値判定で振ることができるダイスが１つ増える。",
            "視聴者の無茶振りについつい応えてしまう。調子に乗りすぎて体力が…。 《EP》が1D10点減少する。《トレダカ》を1点獲得。",
            "何気ない雑談配信。だが危うくリテラシーのない発言をしてしまい…。 〔魅力〕で難易度8の判定を行う。閲覧数が成功度分増加。判定に失敗した場合、「炎上」のバステを受ける。",
            "休憩の合間にネットサーフィン。うわ！なんか変なリンク踏んだ！？〔技術〕で難易度9の判定を行う。失敗した場合、「フリーズ」のバステを受ける。成功した場合、奇跡的に冒険者用の通販サイトに繋がる。買い物を行うことができる。",
            "急にタンマツのアプリのアップデートがはじまる。アップデートが重すぎて他の通信がうまくいかない！？〔幸運〕で難易度9の判定を行う。失敗した場合、「オフライン」のバステを受ける。成功した場合、タンマツのアプデが成功し、〔EP〕が全回復する。",
            "バッチリ熟睡。しっかりとした休憩を取ることができた。〔EP〕が2D10点回復する。",
            "やたら魔力の巡りがいい。絶好調ってやつか！？このセッションの間、すべての主能力が1点増加する。副能力の再計算を行うこと。",
          ]
        ),
        # TERRIBLETコマンドに対応する痛恨表を定義する。
        "TERRIBLET" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "痛恨表",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "脳が揺さぶられた！「ブライン」のバステを付与する。",
            "痛恨の一撃！最終的に与えるダメージが2倍になる。",
            "肉体の動きを阻害する一撃！対象の《行動値》を0にする。",
            "致命的な一撃！ダメージを与える代わりに、対象の《EP》を1にする。",
            "追撃を決められてしまった！ダメージを2D10点追加する。",
            "場外へ吹っ飛ばした！対象を戦場から取り除く。取り除かれた対象は、ラウンド終了時に最後尾に再配置する。",
            "悔しいが見栄えする一撃だ！《閲覧数》が1D10点増加する。",
            "衝撃が貫通する！アクションの対象になっていないキャラ1体を選択し、そのキャラにもダメージを与える。",
            "意識の外から刈り取る一撃！このアクションに対して、対象は防御判定を行えない。また、スキル、アプリ、ツールによるダメージ減少も無視する。",
            "魔力を奪う一撃！与えたダメージと同じ値だけ《EP》が回復する。",
          ]
        ),
        # GETCTコマンドに対応するレベル1～4用お宝表を定義する。
        "GETCT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "お宝表(レベル1~4)",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "【携帯食料】を1つ手に入れた！ ⇒54頁参照",
            "【エアバッグ】を1つ手に入れた！ ⇒53頁参照",
            "【携帯テント】を1つ手に入れた！ ⇒54頁参照",
            "【特効薬】を1つ手に入れた！ ⇒52頁参照",
            "【ダンジョン資源（低級）】を1つ手に入れた！ ⇒55頁参照",
            "【スモークボール】を1つ手に入れた！ ⇒53頁参照",
            "【ポーション】を1つ手に入れた！ ⇒52頁参照",
            "【クイックポーション】を1つ手に入れた！ ⇒52頁参照",
            "【ダンジョン資源（低級）】を1つ手に入れた！ ⇒55頁参照",
            "素晴らしい戦果で配信が盛り上がる！現在の閲覧数が1D10点上昇する。",
          ]
        ),
        # GETRTコマンドに対応するレベル5～8用お宝表を定義する。
        "GETRT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "お宝表(レベル5~8)",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "【携帯保健室】を1つ手に入れた！ ⇒54頁参照",
            "【マショウストーン】を1つ手に入れた！ ⇒55頁参照",
            "【ぬいぐるみ爆弾】を1つ手に入れた！ ⇒54頁参照",
            "【生命の粉塵】を1つ手に入れた！ ⇒52頁参照",
            "【ダンジョン資源（中級）】を1つ手に入れた！ ⇒55頁参照",
            "【パワーポーション】を1つ手に入れた！ ⇒52頁参照",
            "【クリティカッター】を1つ手に入れた！ ⇒53頁参照",
            "【ダンジョン資源（中級）】を1つ手に入れた！ ⇒55頁参照",
            "【ハイポーション】を1つ手に入れた！ ⇒52頁参照",
            "素晴らしい戦果で配信が盛り上がる！現在の閲覧数が2D10点上昇する。",
          ]
        ),
        # GETSRTコマンドに対応するレベル9～14用お宝表を定義する。
        "GETSRT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "お宝表(レベル9~14)",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "【携帯食料】を1つ手に入れた！ ⇒54頁参照",
            "【フウマスリケン】を1つ手に入れた！ ⇒55頁参照",
            "【ダンジョン資源（上級）】を1つ手に入れた！ ⇒55頁参照",
            "【生命の粉塵】を1つ手に入れた！ ⇒52頁参照",
            "【コンティニューコイン】を1つ手に入れた！ ⇒52頁参照",
            "【ダンジョン資源（低級）】を1D10個手に入れた！ ⇒55頁参照",
            "【フィリピンバクチク】を1つ手に入れた！ ⇒55頁参照",
            "【ダンジョン資源（上級）】を1つ手に入れた！ ⇒55頁参照",
            "【携帯病院】を1つ手に入れた！ ⇒54頁参照",
            "素晴らしい戦果で配信が盛り上がる！現在の閲覧数が4D10点上昇する。",
          ]
        ),
        # GETURTコマンドに対応するレベル15～99用お宝表を定義する。
        "GETURT" => DiceTable::Table.new(
          # この表を結果表示するときの表名。
          "お宝表(レベル15~99)",
          # この表で使用するダイス式。1D10を1回振る。
          "1d10",
          # この配列の1番目から10番目までが、それぞれ1D10の出目1～10に対応する。
          [
            "【ダンジョン資源（伝説）】を1つ手に入れた！ ⇒55頁参照",
            "【マショウストーン】を1D10個手に入れた！ ⇒55頁参照",
            "【エリキシル】を1つ手に入れた！ ⇒54頁参照",
            "【ダンジョン資源（伝説）】を1つ手に入れた！ ⇒55頁参照",
            "【盗賊の鍵】を1つ手に入れた！ ⇒53頁参照",
            "【コンティニューコイン】を1つ手に入れた！ ⇒52頁参照",
            "【経験値】を1つ手に入れた！ ⇒55頁参照",
            "【ダイナマイト】を1つ手に入れた！ ⇒55頁参照",
            "【エリキシル】を1つ手に入れた！ ⇒54頁参照",
            "素晴らしい戦果で配信が盛り上がる！現在の閲覧数が8D10点上昇する。",
          ]
        ),
      # TABLESのHash自体を変更不可にして定義を確定する。
      }.freeze

      # 「数字+LL」とTABLESに登録された各表名を、このDiceBotが受け付けるコマンド接頭辞としてBCDiceへ登録する。
      register_prefix('\d+LL', TABLES.keys)
    end
  end
end