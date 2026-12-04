#!/bin/sh
# /usr/bin/guest_watch.sh
# cron から定期実行される生存確認・入退室判定スクリプト（UCI対応版）
# オプション: --no-notify (メール通知をスキップし状態遷移のみ実行)

export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

. /lib/functions.sh

LEASES_FILE="/tmp/dhcp.leases"
STATE_DIR="/tmp/guest_state"
LOCK_DIR="/tmp/guest_notify.lock"

NO_NOTIFY=0
[ "$1" = "--no-notify" ] && NO_NOTIFY=1

[ -d "$STATE_DIR" ] || exit 0

# システム言語の検知
SYS_LANG=$(uci get system.@system[0].language 2>/dev/null || echo "")
case "$SYS_LANG" in
    ja)
        SUBJECT_ENTER_JA="【入室通知】{NAME}が遊びに来ました"
        BODY_ENTER_JA="{NAME}のスマートフォンが自宅Wi-Fiに接続しました。\n時刻: {TIME}"
        SUBJECT_EXIT_JA="【退室通知】{NAME}が帰りました"
        BODY_EXIT_JA="{NAME}のスマートフォンが自宅Wi-Fiから切断されました。\n時刻: {TIME}"
        ;;
    *)
        SUBJECT_ENTER_JA=""
        BODY_ENTER_JA=""
        SUBJECT_EXIT_JA=""
        BODY_EXIT_JA=""
        ;;
esac

# UCI設定の読み込み
config_load guest_watch

config_get ENABLED global enabled "1"
[ "$ENABLED" != "1" ] && exit 0

config_get LAN_IFACE global lan_iface "br-lan"
config_get ADMIN_EMAIL global admin_email ""
config_get ENTER_THRESHOLD global enter_threshold "3"
config_get EXIT_THRESHOLD global exit_threshold "3"
config_get COOLDOWN_SEC global cooldown_sec "900"
config_get ARPING_COUNT global arping_count "11"
config_get ARPING_WAIT global arping_wait "10"

config_get SUBJECT_ENTER global subject_enter ""
[ -z "$SUBJECT_ENTER" ] && SUBJECT_ENTER="$SUBJECT_ENTER_JA"
config_get BODY_ENTER global body_enter ""
[ -z "$BODY_ENTER" ] && BODY_ENTER="$BODY_ENTER_JA"
config_get SUBJECT_EXIT global subject_exit ""
[ -z "$SUBJECT_EXIT" ] && SUBJECT_EXIT="$SUBJECT_EXIT_JA"
config_get BODY_EXIT global body_exit ""
[ -z "$BODY_EXIT" ] && BODY_EXIT="$BODY_EXIT_JA"

# 簡易排他ロック（最大5秒待機）
LOCK_RETRY=0
while ! mkdir "$LOCK_DIR" 2>/dev/null; do
    LOCK_RETRY=$((LOCK_RETRY + 1))
    [ "$LOCK_RETRY" -ge 50 ] && exit 1
    sleep 0.1
done
trap 'rmdir "$LOCK_DIR" 2>/dev/null' EXIT

NOW=$(date +%s)
NOW_STR=$(date "+%Y-%m-%d %H:%M")

# メール送信関数
send_mail() {
    local to_addr="$1"
    local subj="$2"
    local body="$3"

    [ "$NO_NOTIFY" -eq 1 ] && return 0
    [ -z "$to_addr" ] && return 0

    {
        echo "To: $to_addr"
        if [ -n "$ADMIN_EMAIL" ] && [ "$ADMIN_EMAIL" != "$to_addr" ]; then
            echo "Bcc: $ADMIN_EMAIL"
        fi
        echo "Subject: $subj"
        echo "Content-Type: text/plain; charset=UTF-8"
        echo ""
        echo "$body"
    } | msmtp -t
}

# /tmp/guest_state 内の状態ファイルを走査（unknown_* は除外）
for STATE_FILE in "$STATE_DIR"/*; do
    [ -f "$STATE_FILE" ] || continue
    BASE_NAME=$(basename "$STATE_FILE")
    case "$BASE_NAME" in
        unknown_*) continue ;;
    esac

    MAC=$(echo "$BASE_NAME" | tr '-' ':')
    CUR_STATUS=$(awk -F':' '{print $1}' "$STATE_FILE")
    CUR_VAL=$(awk -F':' '{print $2}' "$STATE_FILE")

    # 1. COOLDOWN 状態のチェック
    if [ "$CUR_STATUS" = "COOLDOWN" ]; then
        DIFF=$((NOW - CUR_VAL))
        if [ "$DIFF" -ge "$COOLDOWN_SEC" ]; then
            rm -f "$STATE_FILE"
        fi
        continue
    fi

    # 2. UCIから該当MACのゲスト情報（呼び名・通知先メール）を検索
    GUEST_FOUND=0
    GUEST_NAME=""
    GUEST_EMAIL=""

    find_guest_cb() {
        local cfg="$1"
        local g_enabled g_mac

        config_get g_enabled "$cfg" enabled "1"
        [ "$g_enabled" != "1" ] && return

        config_get g_mac "$cfg" mac ""
        g_mac=$(echo "$g_mac" | tr 'A-F' 'a-f')

        if [ "$g_mac" = "$MAC" ]; then
            GUEST_FOUND=1
            config_get GUEST_NAME "$cfg" name ""
            config_get GUEST_EMAIL "$cfg" email ""
        fi
    }
    config_foreach find_guest_cb guest

    # 削除または無効化されていた場合は状態ファイルを消して次へ
    if [ "$GUEST_FOUND" -eq 0 ]; then
        rm -f "$STATE_FILE"
        continue
    fi

    # 3. /tmp/dhcp.leases から現在のIPアドレスを取得
    TARGET_IP=""
    if [ -f "$LEASES_FILE" ]; then
        TARGET_IP=$(awk -v mac="$MAC" 'tolower($2) == mac { print $3; exit }' "$LEASES_FILE")
    fi

    # 4. arping で生存確認（IPが取得できた場合のみ）
    IS_ALIVE=0
    if [ -n "$TARGET_IP" ]; then
        if arping -f -c "$ARPING_COUNT" -w "$ARPING_WAIT" -I "$LAN_IFACE" "$TARGET_IP" >/dev/null 2>&1; then
            IS_ALIVE=1
        fi
    fi

    # 5. 状態に応じた遷移処理
    if [ "$CUR_STATUS" = "PENDING" ]; then
        if [ "$IS_ALIVE" -eq 1 ]; then
            NEW_COUNT=$((CUR_VAL + 1))
            if [ "$NEW_COUNT" -ge "$ENTER_THRESHOLD" ]; then
                echo "PRESENT:0" > "$STATE_FILE"
                SUBJ=$(echo "$SUBJECT_ENTER" | sed -e "s|{NAME}|$GUEST_NAME|g" -e "s|{TIME}|$NOW_STR|g")
                BODY=$(printf "%b" "$BODY_ENTER" | sed -e "s|{NAME}|$GUEST_NAME|g" -e "s|{TIME}|$NOW_STR|g")
                send_mail "$GUEST_EMAIL" "$SUBJ" "$BODY"
            else
                echo "PENDING:$NEW_COUNT" > "$STATE_FILE"
            fi
        else
            rm -f "$STATE_FILE"
        fi

    elif [ "$CUR_STATUS" = "PRESENT" ]; then
        if [ "$IS_ALIVE" -eq 1 ]; then
            [ "$CUR_VAL" -ne 0 ] && echo "PRESENT:0" > "$STATE_FILE"
        else
            NEW_NG=$((CUR_VAL + 1))
            if [ "$NEW_NG" -ge "$EXIT_THRESHOLD" ]; then
                echo "COOLDOWN:$NOW" > "$STATE_FILE"
                SUBJ=$(echo "$SUBJECT_EXIT" | sed -e "s|{NAME}|$GUEST_NAME|g" -e "s|{TIME}|$NOW_STR|g")
                BODY=$(printf "%b" "$BODY_EXIT" | sed -e "s|{NAME}|$GUEST_NAME|g" -e "s|{TIME}|$NOW_STR|g")
                send_mail "$GUEST_EMAIL" "$SUBJ" "$BODY"
            else
                echo "PRESENT:$NEW_NG" > "$STATE_FILE"
            fi
        fi
    fi
done

exit 0
