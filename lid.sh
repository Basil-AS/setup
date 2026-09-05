#!/usr/bin/env bash

set -Eeuo pipefail

readonly DROPIN_DIR="/etc/systemd/logind.conf.d"
readonly DROPIN_FILE="${DROPIN_DIR}/99-ignore-lid.conf"

info() {
    printf '[INFO] %s\n' "$*"
}

ok() {
    printf '[ OK ] %s\n' "$*"
}

die() {
    printf '[ERROR] %s\n' "$*" >&2
    exit 1
}

# Скрипт должен выполняться от root, так как изменяет конфигурацию systemd.
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
    die "Запустите скрипт от root: sudo $0"
fi

# Проверяем наличие необходимых утилит до внесения каких-либо изменений.
for cmd in systemctl systemd-analyze install mktemp awk grep cmp cp date; do
    command -v "$cmd" >/dev/null 2>&1 || die "Не найдена необходимая команда: $cmd"
done

# Убеждаемся, что systemd-logind существует в этой системе.
if [[ "$(systemctl show systemd-logind.service -p LoadState --value 2>/dev/null || true)" != "loaded" ]]; then
    die "systemd-logind.service не найден или недоступен."
fi

info "Создаю локальную конфигурацию systemd-logind..."
install -d -m 0755 "$DROPIN_DIR"

tmp_file="$(mktemp "${DROPIN_DIR}/.99-ignore-lid.conf.tmp.XXXXXX")"
trap 'rm -f "$tmp_file"' EXIT

cat > "$tmp_file" <<'EOF'
[Login]
HandleLidSwitch=ignore
HandleLidSwitchExternalPower=ignore
HandleLidSwitchDocked=ignore
EOF

changed=0

if [[ -f "$DROPIN_FILE" ]] && cmp -s "$tmp_file" "$DROPIN_FILE"; then
    ok "Drop-in уже содержит нужные настройки: $DROPIN_FILE"
else
    if [[ -e "$DROPIN_FILE" ]]; then
        backup_file="${DROPIN_FILE}.bak.$(date +%Y%m%d-%H%M%S).$$"
        cp -a "$DROPIN_FILE" "$backup_file"
        ok "Создана резервная копия: $backup_file"
    fi

    # install сначала создаёт/заменяет файл, а затем задаёт корректные права.
    install -o root -g root -m 0644 "$tmp_file" "$DROPIN_FILE"
    changed=1
    ok "Записан drop-in: $DROPIN_FILE"
fi

# Проверяем не только содержимое нашего файла, но и итоговую конфигурацию.
# Это позволяет обнаружить другой drop-in, который загружается позже и
# переопределяет HandleLidSwitch обратно на suspend/poweroff и т. п.
merged_config="$(systemd-analyze cat-config systemd/logind.conf 2>/dev/null)" \
    || die "Не удалось получить объединённую конфигурацию systemd-logind."

if ! grep -Fq "# $DROPIN_FILE" <<< "$merged_config"; then
    die "systemd не видит созданный drop-in: $DROPIN_FILE"
fi

effective_value() {
    local wanted_key="$1"

    awk -v wanted_key="$wanted_key" '
        function trim(s) {
            sub(/^[[:space:]]+/, "", s)
            sub(/[[:space:]]+$/, "", s)
            return s
        }

        {
            line = trim($0)

            if (line ~ /^\[/) {
                section = line
                next
            }

            if (section != "[Login]" || line == "" || line ~ /^[#;]/)
                next

            pos = index(line, "=")
            if (pos == 0)
                next

            key = trim(substr(line, 1, pos - 1))
            value = trim(substr(line, pos + 1))

            if (key == wanted_key)
                result = value
        }

        END {
            print result
        }
    ' <<< "$merged_config"
}

for key in HandleLidSwitch HandleLidSwitchExternalPower HandleLidSwitchDocked; do
    value="$(effective_value "$key")"

    if [[ "$value" != "ignore" ]]; then
        printf '[ERROR] Итоговое значение %s=%s, ожидалось ignore.\n' "$key" "${value:-<не задано>}" >&2
        printf '[ERROR] Проверьте другие файлы в %s и вывод:\n' "$DROPIN_DIR" >&2
        printf '        systemd-analyze cat-config systemd/logind.conf\n' >&2
        exit 1
    fi

done

ok "Итоговая конфигурация проверена: закрытие крышки игнорируется во всех режимах."

info "Перезапускаю systemd-logind..."
if ! systemctl restart systemd-logind.service; then
    die "Не удалось перезапустить systemd-logind.service."
fi

if ! systemctl is-active --quiet systemd-logind.service; then
    systemctl --no-pager --full status systemd-logind.service >&2 || true
    die "systemd-logind.service не активен после перезапуска."
fi

ok "systemd-logind.service активен."

if [[ $changed -eq 0 ]]; then
    info "Конфигурация уже была правильной; сервис перезапущен для гарантированного применения."
fi

printf '\nГотово. Закрытие крышки ноутбука не должно переводить систему в сон.\n'
printf 'Для проверки событий выполните:\n'
printf '  journalctl -u systemd-logind -f\n'
printf 'При закрытии крышки должна появиться строка "Lid closed.", но не "Suspending...".\n'
