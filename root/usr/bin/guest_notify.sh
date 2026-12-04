#!/bin/sh
# /usr/bin/guest_notify.sh
# DHCP Hotplug から呼び出される接続検知スクリプト（UCI対応版）

export PATH="/usr/sbin:/usr/bin:/sbin:/bin"

. /lib/functions.sh

STATE_DIR="/tmp/guest_state"
LOCK_DIR="/tmp/guest_notify.lock"

ACTION="$1"
MAC=$(echo "$2" | tr 'A-F' 'a-f')
IP="$3"
HOST="${4:-不明}"

case "$ACTION" in
    add|old) ;;
    *) exit 0 ;;
esac

[ -z "$MAC" ] || [ -z "$IP" ] && exit 0

# システム言語の検知
SYS_LANG=$(uci get system.@system[0].language 2>/dev/null || echo "")
case "$SYS_LANG" in
    ja)
        SUBJECT_UNKNOWN_JA="【Wi-Fi検知】未登録の端末が接続しました"
        BODY_UNKNOWN_JA="リスト未登録の端末が自宅Wi-Fiに接続しました。\nIPアドレス: {IP}\nMACアドレス: {MAC}\nホスト名: {HOST}\n時刻: {TIME}"
        ;;
    *)
        SUBJECT_UNKNOWN_JA=""
        BODY_UNKNOWN_JA=""
        ;;
esac

# UCI設定の読み込み
config_load guest_watch

config_get ENABLED global enabled "1"
[ "$ENABLED" != "1" ] && exit 0

config_get ADMIN_EMAIL global admin_email ""
config_get UNKNOWN_NOTIFY global unknown_notify "1"
config_get COOLDOWN_SEC global cooldown_sec "900"
config_get UNKNOWN_COOLDOWN_SEC global unknown_cooldown_sec "3600"
config_get SUBJECT_UNKNOWN global subject_unknown ""
[ -z "$SUBJECT_UNKNOWN" ] && SUBJECT_UNKNOWN="$SUBJECT_UNKNOWN_JA"
config_get BODY_UNKNOWN global body_unknown ""
[ -z "$BODY_UNKNOWN" ] && BODY_UNKNOWN="$BODY_UNKNOWN_JA"

# 登録済みゲストの検索コールバック
FOUND_GUEST=0
check_guest_cb() {
    local cfg="$1"
    local g_enabled g_mac

    config_get g_enabled "$cfg" enabled "1"
    [ "$g_enabled" != "1" ] && return

    config_get g_mac "$cfg" mac ""
    g_mac=$(echo "$g_mac" | tr 'A-F' 'a-f')

    if [ "$g_mac" = "$MAC" ]; then
        FOUND_GUEST=1
    fi
}
config_foreach check_guest_cb guest

mkdir -p "$STATE_DIR"
chmod 777 "$STATE_DIR" 2>/dev/null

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
SAFE_MAC=$(echo "$MAC" | tr ':' '-')
STATE_FILE="$STATE_DIR/$SAFE_MAC"

# ---------------------------------------------------------
# ケースA：登録済み端末の場合 -> 入室判定待ち(PENDING)へ遷移
# ---------------------------------------------------------
if [ "$FOUND_GUEST" -eq 1 ]; then
    if [ -f "$STATE_FILE" ]; then
        CUR_STATUS=$(awk -F':' '{print $1}' "$STATE_FILE")
        CUR_VAL=$(awk -F':' '{print $2}' "$STATE_FILE")

        if [ "$CUR_STATUS" = "COOLDOWN" ]; then
            DIFF=$((NOW - CUR_VAL))
            if [ "$DIFF" -ge "$COOLDOWN_SEC" ]; then
                echo "PENDING:1" > "$STATE_FILE"
            fi
        fi
    else
        echo "PENDING:1" > "$STATE_FILE"
    fi
    exit 0
fi

# ---------------------------------------------------------
# ケースB：未登録端末の場合 -> .100〜.199 かつ通知有効なら管理者へ通知
# ---------------------------------------------------------
if [ "$UNKNOWN_NOTIFY" = "1" ] && [ -n "$ADMIN_EMAIL" ]; then
    case "$IP" in
        192.168.1.1[0-9][0-9])
            UNKNOWN_FILE="$STATE_DIR/unknown_$SAFE_MAC"
            SHOULD_NOTIFY=0

            if [ -f "$UNKNOWN_FILE" ]; then
                LAST_NOTIFY=$(cat "$UNKNOWN_FILE")
                DIFF=$((NOW - LAST_NOTIFY))
                [ "$DIFF" -ge "$UNKNOWN_COOLDOWN_SEC" ] && SHOULD_NOTIFY=1
            else
                SHOULD_NOTIFY=1
            fi

            if [ "$SHOULD_NOTIFY" -eq 1 ]; then
                echo "$NOW" > "$UNKNOWN_FILE"

                SUBJ=$(echo "$SUBJECT_UNKNOWN" | sed -e "s|{IP}|$IP|g" -e "s|{MAC}|$MAC|g" -e "s|{HOST}|$HOST|g" -e "s|{TIME}|$NOW_STR|g")
                BODY=$(printf "%b" "$BODY_UNKNOWN" | sed -e "s|{IP}|$IP|g" -e "s|{MAC}|$MAC|g" -e "s|{HOST}|$HOST|g" -e "s|{TIME}|$NOW_STR|g")

                {
                    echo "To: $ADMIN_EMAIL"
                    echo "Subject: $SUBJ"
                    echo "Content-Type: text/plain; charset=UTF-8"
                    echo ""
                    echo "$BODY"
                } | msmtp -t
            fi
            ;;
    esac
fi

exit 0
