#!/bin/bash

# ─── Configuratie ────────────────────────────────────────────────────────────
SERVER_NAME="$(hostname -s)"
MONITOR_DIR="/var/www"
PWA_DIR="$MONITOR_DIR/_pwa"
BACKUP_DIR="/Backup"
LOCK_FILE="/tmp/backup_cleanup_last_run"
EXCLUDE_FILE="/var/www/backup_exclude.list"
LOG_BASE="/var/log/fp-monitor-www"
VERSION_DIR="/tmp"
COOLDOWN_SEC=30
LAST_BACKUP=0

DB_HOST="192.168.30.23"
DB_PORT="3306"
DB_NAME="finance"
DB_USER="dbuser"
DB_PASS="dbuser"

# ─── Logging & DB helper ─────────────────────────────────────────────────────
get_log() {
    echo "${LOG_BASE}-$(date +%Y-%m).log"
}

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [$SERVER_NAME] - $*" | tee -a "$(get_log)"
}

sql_exec() {
    local sql="$1"
    MYSQL_PWD="$DB_PASS" /usr/bin/mysql -h "$DB_HOST" -P "$DB_PORT" -u "$DB_USER" --default-character-set=utf8mb4 -N -B -e "$sql" "$DB_NAME"
}

sql_escape() {
    printf '%s' "$1" | sed "s/'/''/g"
}

log "fp-monitor gestart op $SERVER_NAME (monitort $MONITOR_DIR)"

# ─── PWA versie bijwerken ─────────────────────────────────────────────────────
update_version() {
    local APP_NAME=$1
    local LATEST_FILE
    LATEST_FILE=$(find "$PWA_DIR/$APP_NAME" -type f \
        ! -name '*_safe_save_*' \
        ! -name '*.tmp' \
        ! -name '.*' \
        -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -f2- -d" ")

    local VERSION=""
    local SOURCE_FILE="/tmp/bubbelbier_source"

    if [ -n "$LATEST_FILE" ] && [ -f "$LATEST_FILE" ]; then
        VERSION=$(date -r "$LATEST_FILE" +%Y%m%d%H%M%S)
    fi

    if [ -f "$SOURCE_FILE" ]; then
        local SOURCE_VERSION
        SOURCE_VERSION=$(cat "$SOURCE_FILE")
        if [[ "$SOURCE_VERSION" > "$VERSION" ]]; then
            VERSION="$SOURCE_VERSION"
            log "PWA update voor $APP_NAME: bubbelbier_source ($SOURCE_VERSION) is nieuwer dan bestand"
        fi
    fi

    if [ -n "$VERSION" ]; then
        echo "$VERSION" > "$VERSION_DIR/$APP_NAME"
        log "PWA update voor $APP_NAME: $VERSION"
    fi
}

for DIR in "$PWA_DIR"/*/; do
    [ -d "$DIR" ] || continue
    update_version "$(basename "$DIR")"
done

# ─── Wijzigingen naar MySQL schrijven ─────────────────────────────────────────
record_backup_to_db() {
    local backup_version="$1"
    local started_at="$2"
    local finished_at="$3"
    local duration_ms="$4"
    local trigger_file="$5"
    local target="$6"
    local status="$7"

    local s_esc v_esc t_esc
    s_esc=$(sql_escape "$SERVER_NAME")
    v_esc=$(sql_escape "$backup_version")
    t_esc=$(sql_escape "$trigger_file")

    local changed_count=0
    local total_bytes=0
    local values_sql=""

    if [ "$status" = "ok" ] && [ -d "$target/__changes" ]; then
        while IFS= read -r -d '' file; do
            local rel_path="${file#$target/__changes/}"
            local dir_path
            dir_path=$(dirname "$rel_path")
            [ "$dir_path" = "." ] && dir_path=""
            local file_name
            file_name=$(basename "$rel_path")
            local ext=""
            if [[ "$file_name" == *.* && "$file_name" != .* ]]; then
                ext="${file_name##*.}"
                ext="${ext,,}"
            fi
            local fsize
            fsize=$(stat -c '%s' "$file" 2>/dev/null || echo 0)

            changed_count=$((changed_count + 1))
            total_bytes=$((total_bytes + fsize))

            local rp_esc dp_esc fn_esc ext_esc
            rp_esc=$(sql_escape "$rel_path")
            dp_esc=$(sql_escape "$dir_path")
            fn_esc=$(sql_escape "$file_name")
            ext_esc=$(sql_escape "$ext")

            local row="(@run_id, '$s_esc', '$v_esc', '$rp_esc', '$dp_esc', '$fn_esc', '$ext_esc', $fsize, '$finished_at')"
            if [ -z "$values_sql" ]; then
                values_sql="$row"
            else
                values_sql="$values_sql, $row"
            fi
        done < <(/usr/bin/find "$target/__changes" -type f -print0)
    fi

    local batch_sql="
INSERT INTO fp_mon_runs
  (server_name, backup_version, started_at, finished_at, duration_ms, trigger_file, changed_count, total_bytes, status)
VALUES
  ('$s_esc', '$v_esc', '$started_at', '$finished_at', $duration_ms, '$t_esc', $changed_count, $total_bytes, '$status')
ON DUPLICATE KEY UPDATE
  finished_at = VALUES(finished_at),
  duration_ms = VALUES(duration_ms),
  trigger_file = VALUES(trigger_file),
  changed_count = VALUES(changed_count),
  total_bytes = VALUES(total_bytes),
  status = VALUES(status);
SET @run_id = (SELECT id FROM fp_mon_runs WHERE server_name = '$s_esc' AND backup_version = '$v_esc' LIMIT 1);
DELETE FROM fp_mon_changes WHERE run_id = @run_id;
"
    if [ -n "$values_sql" ]; then
        batch_sql="$batch_sql
INSERT INTO fp_mon_changes
  (run_id, server_name, backup_version, rel_path, dir_path, file_name, extension, file_size, changed_at)
VALUES
  $values_sql;
"
    fi

    if ! sql_exec "$batch_sql" >/dev/null; then
        log "WAARSCHUWING: MySQL logging mislukt voor $backup_version"
    else
        log "MySQL gelogd: $backup_version ($changed_count gewijzigde bestanden)"
    fi
}

delete_backup_from_db() {
	local ver="${1%/}"
    local s_esc v_esc now_sql
    s_esc=$(sql_escape "$SERVER_NAME")
    v_esc=$(sql_escape "$ver")
    now_sql=$(date '+%Y-%m-%d %H:%M:%S')
    sql_exec "UPDATE fp_mon_runs SET purged_at = '$now_sql' WHERE server_name = '$s_esc' AND backup_version = '$v_esc';" >/dev/null 2>&1 || true
}

# ─── Backup uitvoeren ─────────────────────────────────────────────────────────
execute_backup() {
    local trigger_file="${1:-}"
    local start_ns end_ns duration_ms started_at finished_at
    start_ns=$(date +%s%3N)
    started_at=$(date '+%Y-%m-%d %H:%M:%S')

    local backup_version
    backup_version=$(/bin/date +%Y%m%d%H%M%S)
    local target="$BACKUP_DIR/$backup_version"
    local latest
    latest=$(/bin/ls -1d "$BACKUP_DIR"/*/ 2>/dev/null | /usr/bin/sort -r | /usr/bin/head -n 1)

    /bin/mkdir -p "$target"
    # Geen --size-only: ook edits met gelijke byte-lengte in scripts/config worden gedetecteerd
    local OPTS="-a --delete --prune-empty-dirs --exclude-from=$EXCLUDE_FILE"
    [ -n "$latest" ] && OPTS="$OPTS --link-dest=$latest"

    log "Start backup: $backup_version"
    local tmp_rsync_log rsync_exit
    tmp_rsync_log=$(mktemp /tmp/rsync_out.XXXXXX)
    /usr/bin/rsync $OPTS "$MONITOR_DIR/" "$target/" > "$tmp_rsync_log" 2>&1
    rsync_exit=$?
    cat "$tmp_rsync_log" >> "$(get_log)"
    cat "$tmp_rsync_log"
    rm -f "$tmp_rsync_log"
    log "Rsync exit code: $rsync_exit"

    end_ns=$(date +%s%3N)
    finished_at=$(date '+%Y-%m-%d %H:%M:%S')
    duration_ms=$((end_ns - start_ns))
    [ "$duration_ms" -lt 0 ] && duration_ms=0

    if [ "$rsync_exit" -eq 0 ]; then
        /usr/bin/find "$target" -type d -empty -delete
        mkdir -p "$target/__changes"
        /usr/bin/find "$target" -path "$target/__changes" -prune -o -type f -links 1 -print0 | while IFS= read -r -d '' file; do
            local rel_path="${file#$target/}"
            mkdir -p "$(dirname "$target/__changes/$rel_path")"
            ln "$file" "$target/__changes/$rel_path"
        done
        log "Backup succesvol: $target"
        record_backup_to_db "$backup_version" "$started_at" "$finished_at" "$duration_ms" "$trigger_file" "$target" "ok"
    else
        log "ERROR: Rsync gefaald voor backup $backup_version! Target map verwijderd."
        /bin/rm -rf "$target"
        record_backup_to_db "$backup_version" "$started_at" "$finished_at" "$duration_ms" "$trigger_file" "$target" "error"
    fi
}

# ─── Opruimen oude backups ────────────────────────────────────────────────────
cleanup() {
    if [[ -f "$LOCK_FILE" && "$(/bin/cat "$LOCK_FILE")" == "$(/bin/date +%Y%m%d%H)" ]]; then return; fi
    cd "$BACKUP_DIR" || return

    local now
    now=$(/bin/date +%s)
    local dirs
    mapfile -t dirs < <(/bin/ls -1d */ 2>/dev/null | /usr/bin/sort -r)
    local count=${#dirs[@]}

    if [ "$count" -gt 5 ]; then
        local prev=""
        if [ "$count" -gt 20 ]; then
            prev="${dirs[19]}"
        elif [ "$count" -gt 0 ]; then
            prev="${dirs[$((count - 1))]}"
        fi

        for (( i=5; i<count; i++ )); do
            local d="${dirs[$i]}"
            local ts
            ts=$(/bin/date -d "${d:0:4}-${d:4:2}-${d:6:2} ${d:8:2}:${d:10:2}:${d:12:2}" +%s 2>/dev/null)
            [ $? -ne 0 ] && continue

            local age=$(( (now - ts) ))
            local keep=0

            if [ "$age" -gt 31536000 ]; then
                log "Verwijderen (>1 jaar): $d"
                /bin/rm -rf "$d"
                delete_backup_from_db "$d"
                continue
            elif [ "$age" -ge 7776000 ]; then
                [[ "${d:0:6}" != "${prev:0:6}" ]] && keep=1
            elif [ "$age" -ge 5184000 ]; then
                [[ "${d:0:7}" != "${prev:0:7}" ]] && keep=1
            elif [ "$age" -ge 2592000 ]; then
                [[ "${d:0:8}" != "${prev:0:8}" ]] && keep=1
            elif [ "$age" -ge 1209600 ]; then
                [[ "${d:0:9}" != "${prev:0:9}" ]] && keep=1
            elif [ "$age" -ge 604800 ]; then
                [[ "${d:0:10}" != "${prev:0:10}" ]] && keep=1
            elif [ "$age" -ge 259200 ]; then
                [[ "${d:0:11}" != "${prev:0:11}" ]] && keep=1
            elif [ "$age" -ge 129600 ]; then
                [[ "${d:0:12}" != "${prev:0:12}" ]] && keep=1
            else
                [[ "${d:0:13}" != "${prev:0:13}" ]] && keep=1
            fi

            if [[ $keep -eq 1 ]]; then
                prev="$d"
            else
                log "Verwijderen: $d"
                /bin/rm -rf "$d"
                delete_backup_from_db "$d"
            fi
        done
    fi

    /bin/date +%Y%m%d%H > "$LOCK_FILE"
}
# ─── Hoofdlus: events verwerken (geen subshell voor LAST_BACKUP) ──────────────
while IFS= read -r LINE; do
    if [[ "$LINE" =~ ^(Setting\ up|Watches\ |Couldn\'t\ watch) ]]; then
        [[ "$LINE" =~ ^Couldn\'t\ watch ]] && log "WAARSCHUWING (inotifywait): $LINE"
        continue
    fi

    FILE="$LINE"

    if [[ "$FILE" == "/var/www/fp-monitor.sh" ]]; then
        log "Monitor script gewijzigd, service herstarten..."
        /usr/bin/systemctl restart fp-monitor.service
        exit 0
    fi

    if [[ "$FILE" == "$PWA_DIR/"* ]]; then
        APP_NAME=$(echo "$FILE" | sed "s|$PWA_DIR/||" | cut -d'/' -f1)
        update_version "$APP_NAME"
    fi

    case "$(basename "$FILE")" in
        *.sh|*.py|*.gz|*.php)
            NOW=$(date +%s)
            if (( NOW - LAST_BACKUP < COOLDOWN_SEC )); then continue; fi
            sleep 2
            log "Event voor kritiek bestand: $FILE (start backup)"
            LAST_BACKUP=$(date +%s)
            execute_backup "$FILE"
            cleanup
            ;;
    esac
done < <(/usr/bin/inotifywait -m -r \
    -e close_write -e moved_to \
    --format '%w%f' \
    --exclude '/(cache|tmp|wp-super-cache|\.git|Fotos-Beitem|_pwa/fotos/[tp])/' \
    "$MONITOR_DIR" 2>&1)