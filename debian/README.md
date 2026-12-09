# Debian: автоматическое обслуживание сервера

Практическая инструкция для Debian 12 Bookworm, amd64, systemd. Команды ниже выполняются от root в Bash (если интерактивная оболочка fish, сначала выполнить bash). Для других релизов и архитектур нужно адаптировать кодовые имена, компоненты и скрипт выбора зеркал; не заменять bookworm на stable без планирования обновления ОС.

## 1. Политика обслуживания

| Механизм | Настройка |
|---|---|
| Основной архив | bookworm + bookworm-updates, main non-free-firmware |
| Security | bookworm-security, отдельный рейтинг официальных источников |
| Выбор зеркал | GPG, актуальность относительно официальных метаданных, SHA-256, скорость, HTTPS в приоритете |
| Резервирование | APT mirror+file с приоритетами |
| Тест Main | Воскресенье 01:00, случайная задержка до 15 минут |
| Тест Security | Ежедневно 02:00, случайная задержка до 15 минут |
| Обновление индексов и установка | Ежедневно, штатные таймеры APT |
| Обновления | Обычные, Security, опционально доверенные сторонние репозитории |
| Очистка устаревшего кеша | Каждые 7 дней |
| Автоперезагрузка / автоудаление | Отключены |
| Время | Chrony, пять фиксированных источников, автоматический выбор |
| Ядро | Новое ядро и проверенное резервное; перезагрузка вручную |
| Журналы | systemd journal и штатные логи APT |

Время таймеров соответствует локальному часовому поясу машины. Фиксированный релиз защищает от случайного перехода на следующую версию Debian.

## 2. Подготовка

Проверить текущие источники (в том числе файлы .sources и .list), версию ОС, время и состояние APT. Не запускать одновременно несколько операций с пакетами.

~~~bash
cat /etc/os-release
dpkg --print-architecture
timedatectl
grep -RnE '^(deb|Types:|URIs:|Suites:|Components:|Signed-By:)' /etc/apt/sources.list /etc/apt/sources.list.d/
apt-cache policy
dpkg --audit
systemctl --failed
apt-get update -o APT::Update::Error-Mode=any
apt-get install -y python3 curl gpgv debian-archive-keyring ca-certificates unattended-upgrades apt-listchanges debian-security-support
~~~

Если текущий репозиторий не работает, восстановить доступ к официальным источникам Debian до установки зависимостей. Не отключать проверку сертификатов или подписей. Сохранить резервную копию /etc/apt перед изменениями. Сторонние источники и их ключи не заменять.

## 3. Синхронизация времени: Chrony

Пример набора публичных NTP-серверов для подключений из России:

- ntp.msk-ix.ru
- ntp4.vniiftri.ru
- ntp1.vniiftri.ru
- mskm9-ntp02c.ntppool.yandex.net
- mskmar-ntp01c.ntppool.yandex.net

Это пять фиксированных имён, включая два узла Яндекса из NTP Pool; динамические директивы pool в этом варианте не используются. Chrony выбирает и комбинирует источники сам. Не задавать жёсткий prefer и не запускать принудительную синхронизацию по cron.

~~~bash
systemctl is-active chrony systemd-timesyncd ntpsec ntp
apt-get -s install chrony
~~~

Проверить план APT. Удаление systemd-timesyncd при установке Chrony нормально для обычного NTP-клиента; на сервере с существующей специализированной конфигурацией NTP её нужно отдельно проверить.

~~~bash
apt-get install -y chrony
cp -a /etc/chrony/chrony.conf "/etc/chrony/chrony.conf.bak.$(date +%Y%m%d-%H%M%S)"
sed -i -E '/^[[:space:]]*(pool|server|peer|sourcedir)[[:space:]]/s/^/# /' /etc/chrony/chrony.conf
cat >> /etc/chrony/chrony.conf <<'EOF'

# NTP sources
server ntp.msk-ix.ru iburst
server ntp4.vniiftri.ru iburst
server ntp1.vniiftri.ru iburst
server mskm9-ntp02c.ntppool.yandex.net iburst
server mskmar-ntp01c.ntppool.yandex.net iburst
EOF
chronyd -p && systemctl enable chrony && systemctl restart chrony
chronyc waitsync 30
chronyc -N sources -v
chronyc sourcestats -v
chronyc tracking
timedatectl
~~~

Сохраняются штатные настройки driftfile, rtcsync, makestep, leap seconds и прочие параметры Chrony. Проверить вывод chronyd -p на наличие посторонних источников, в том числе из confdir/include. Если нужно, настроить часовой пояс отдельно с помощью timedatectl set-timezone, выбрав значение из timedatectl list-timezones. RTC оставить в UTC.

Нормальное состояние: ^* — выбранный источник, ^+ — комбинируемый, ^- — доступный, но не используемый в расчёте; Reach 377 после накопления статистики, Leap status Normal, System clock synchronized: yes. KoD RATE означает просьбу сервера снизить частоту опросов. Не уменьшать minpoll без необходимости. System time — остаточная поправка, не абсолютная погрешность UTC. Эти источники используют обычный NTP, не NTS; для криптографически аутентифицированного времени нужна отдельная политика.

## 4. Безопасность APT

~~~bash
cat > /etc/apt/apt.conf.d/90repository-security <<'EOF'
Acquire::Check-Date "true";
Acquire::Check-Valid-Until "true";
Acquire::AllowInsecureRepositories "false";
Acquire::AllowDowngradeToInsecureRepositories "false";
Acquire::https::Verify-Peer "true";
Acquire::https::Verify-Host "true";
APT::Get::AllowUnauthenticated "false";
Acquire::Retries "2";
EOF
~~~

Для Debian использовать подписанные метаданные с отдельным Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg. Для сторонних репозиториев — собственные проверенные keyring и Signed-By. Не использовать trusted=yes или отключение проверки времени. Check-Valid-Until проверяет срок при наличии поля; bookworm и bookworm-updates могут не содержать Valid-Until.

HTTP допустим как запасной транспорт для подписанного архива Debian, но не обеспечивает конфиденциальность и транспортную аутентификацию. GPG и контрольные суммы остаются обязательными. Для Security предпочтителен HTTPS; скрипт допускает HTTP в качестве резервного транспорта, если соответствующий хост не прошёл проверку по HTTPS.

## 5. Автоматический выбор зеркал

Используется [debian-mirror-rank.py](debian-mirror-rank.py), для Debian 12 amd64.

### Кандидаты

Основной архив (/debian), HTTP и HTTPS:

| Хост |
|---|
| deb.debian.org |
| cdn-fastly.deb.debian.org |
| ftp.ru.debian.org |
| mirror.mephi.ru |
| mirror.yandex.ru |
| mirror.truenetwork.ru |
| mirrors.powernet.com.ru |
| mirror.docker.ru |
| mirror.kpfu.ru |
| mirror.neftm.ru |
| ftp.psn.ru |
| repository.su |
| mirror.sprinthost.ru |

Security (/debian-security), HTTP и HTTPS: security.debian.org, deb.debian.org, cdn-fastly.deb.debian.org. Только официальная инфраструктура Debian.

Это фиксированный набор из 13 основных и 3 security-хостов, ориентированный на РФ, а не все зеркала мира. Периодически сверять с официальным списком и мониторингом Debian. ftp.ru.debian.org и mirror.mephi.ru могут вести к одному оператору; разные имена CDN также не гарантируют независимости инфраструктуры.

### Алгоритм

1. Получить подписанные InRelease из официальных HTTPS-источников, выбрать самый свежий доступный эталон отдельно для каждого suite.
2. Проверить GPG, Origin, Codename, Label, Date, Valid-Until (обязательно для security), архитектуру amd64, компоненты main/non-free-firmware. Для Security учитывать исторический префикс updates/ в Components.
3. Сопоставить даты, сроки и SHA256-таблицы зеркала с эталоном. Отличающиеся метаданные исключить до следующего теста.
4. Загрузить индекс Packages, проверить размер и SHA-256; основной индекс тестировать дважды по умолчанию, остальные проверять дополнительно.
5. Сортировать сначала HTTPS, затем медианную скорость загрузки, затем TTFB. Оставить один адрес на имя хоста.
6. Атомарно обновить список каждой группы при наличии минимум двух успешно проверенных хостов. Если эталон недоступен или кандидатов недостаточно, оставить прежний список и вернуть ненулевой код.
7. APT использует ранжированные списки и пробует резервные адреса при ошибках скачивания.

Скрипт не устанавливает пакеты и не меняет sources.list. Проверка актуальности — относительно доступных эталонов в момент теста, не гарантия глобально последней версии. Подписанные метаданные могут обновиться во время теста: временное исключение зеркала нормально.

### Установка

Из локального клона репозитория (сначала просмотреть код):

~~~bash
install -o root -g root -m 0755 debian/debian-mirror-rank.py /usr/local/sbin/debian-mirror-rank
sha256sum /usr/local/sbin/debian-mirror-rank
debian-mirror-rank all --apply
cat /etc/apt/mirrors/debian-main.list
cat /etc/apt/mirrors/debian-security.list
~~~

Другие команды:

~~~bash
debian-mirror-rank all                  # только тест
debian-mirror-rank main --apply
debian-mirror-rank security --apply
debian-mirror-rank all --repeats 3 --apply
~~~

При первом запуске должны быть успешно созданы оба непустых списка. Если тест не прошёл, не переключать APT на отсутствующие списки. При проблемах DNS проверить resolv.conf, разрешение имён и доступность HTTPS. Тест Main может скачать несколько сотен МБ; замеры выполняются последовательно.

## 6. Подключение списков к APT

Проверить, что системные репозитории не дублируются в /etc/apt/sources.list.d/*.sources или *.list. Ниже заменяется только /etc/apt/sources.list для конфигурации с main и non-free-firmware; если уже используются contrib, non-free, deb-src или другие источники, сохранить нужные записи и адаптировать скрипт для проверки дополнительных компонентов. Сторонние файлы оставить без изменений.

~~~bash
(
set -e
test -s /etc/apt/mirrors/debian-main.list
test -s /etc/apt/mirrors/debian-security.list
cp -an /etc/apt/sources.list /etc/apt/sources.list.before-mirror-ranking
cat > /etc/apt/sources.list <<'EOF'
deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] mirror+file:/etc/apt/mirrors/debian-main.list bookworm main non-free-firmware
deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] mirror+file:/etc/apt/mirrors/debian-main.list bookworm-updates main non-free-firmware
deb [signed-by=/usr/share/keyrings/debian-archive-keyring.gpg] mirror+file:/etc/apt/mirrors/debian-security.list bookworm-security main non-free-firmware
EOF
if apt-get update -o APT::Update::Error-Mode=any; then
    echo "Mirror configuration OK"
else
    cp -a /etc/apt/sources.list.before-mirror-ranking /etc/apt/sources.list
    apt-get update -o APT::Update::Error-Mode=any
    exit 1
fi
)
~~~

Предполагается, что исходный sources.list существует и содержит рабочую конфигурацию. При первом переходе резервная копия должна быть сделана до замены. На повторных запусках она не перезаписывается. Если проверка списков или резервное копирование не проходят, блок завершится до замены конфигурации.

APT читает локальные списки с записями вида URL, табуляция, priority:1. Меньшее число означает более высокий приоритет. Пересчёт списка больше не требует менять sources.list.

## 7. Периодический рейтинг через systemd

~~~bash
cat > /etc/systemd/system/debian-mirror-rank@.service <<'EOF'
[Unit]
Description=Rank Debian %i mirrors
Wants=network-online.target
After=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/debian-mirror-rank %i --apply
Nice=10
TimeoutStartSec=45min
EOF

cat > /etc/systemd/system/debian-mirror-rank@main.timer <<'EOF'
[Unit]
Description=Weekly Debian main mirror benchmark

[Timer]
OnCalendar=Sun *-*-* 01:00:00
RandomizedDelaySec=15min
Persistent=true

[Install]
WantedBy=timers.target
EOF

cat > /etc/systemd/system/debian-mirror-rank@security.timer <<'EOF'
[Unit]
Description=Daily Debian security mirror benchmark

[Timer]
OnCalendar=*-*-* 02:00:00
RandomizedDelaySec=15min
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now debian-mirror-rank@main.timer debian-mirror-rank@security.timer
systemctl list-timers --all 'apt-*' 'debian-mirror-*'
~~~

Таймеры с Persistent=true наверстывают пропущенные запуски после простоя. Раздельные задания не гарантируют, что рейтинг обязательно завершится до начала штатного APT; атомарная замена списка позволяет не читать частично записанный файл.

## 8. Автообновления

~~~bash
cat > /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Enable "1";
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Download-Upgradeable-Packages "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

cat > /etc/apt/apt.conf.d/52unattended-upgrades-local <<'EOF'
#clear Unattended-Upgrade::Origins-Pattern;
Unattended-Upgrade::Origins-Pattern {
    "origin=Debian,codename=bookworm,label=Debian";
    "origin=Debian,codename=bookworm-updates,label=Debian";
    "origin=Debian,codename=bookworm-security,label=Debian-Security";
};
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Kernel-Packages "false";
Unattended-Upgrade::Remove-New-Unused-Dependencies "false";
Unattended-Upgrade::Remove-Unused-Dependencies "false";
Unattended-Upgrade::SyslogEnable "true";
EOF

systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
~~~

Штатные таймеры APT имеют собственное расписание и случайную задержку; дневные интервалы APT не означают жёсткое время установки. Обычно apt-daily-upgrade запускается утром. Не добавлять конкурирующий cron с apt upgrade. Не разрешать все сторонние источники шаблоном '*'.

### Опционально: сторонние репозитории

Если необходимо автоматически обновлять стороннее ПО, сначала проверить происхождение ключа поставщика, отдельный Signed-By и метаданные репозитория через apt-cache policy. Затем добавить узкий шаблон Origins-Pattern, например:

~~~text
    "site=packages.example.org,codename=bookworm";
~~~

Заменить домен и кодовое имя на реальные значения из метаданных выбранного репозитория. Это пример, а не адрес действующего репозитория. Не разрешать обновления из непроверенных источников. При необходимости настроить отдельный прокси APT для конкретного хоста. Скрипт рейтинга Debian не управляет сторонними источниками.

### Проверка

~~~bash
apt-config dump | grep -E 'APT::Periodic|Unattended-Upgrade'
apt-get update -o APT::Update::Error-Mode=any
apt-cache policy
unattended-upgrade --dry-run --verbose
~~~

Для реальной установки в согласованное окно обслуживания:

~~~bash
unattended-upgrade --verbose
apt list --upgradable
dpkg --audit
~~~

Dry-run не устанавливает пакеты, но может скачивать их в кеш. Автообновления могут перезапускать отдельные службы даже при отключённой автоматической перезагрузке. Пакеты с конфликтами, удержаниями или требующие вмешательства могут остаться необновлёнными.

## 9. Ядро и обслуживание

~~~bash
uname -r
apt-cache policy linux-image-amd64
dpkg -l 'linux-image*'
ls -lh /boot/vmlinuz-* /boot/initrd.img-*
apt-mark showhold
apt-get -s autoremove
check-support-status
df -h
free -h
~~~

Сохранять метапакет linux-image-amd64. После установки нового ядра проверить наличие initramfs и загрузочной записи. Перезагрузить вручную в окно обслуживания, убедиться в работе служб, оставить предыдущее проверенное ядро и удалить только действительно ненужные старые версии. При необходимости отметить резервное ядро apt-mark manual (позже обновить выбор резервного ядра). Не запускать autoremove без просмотра списка: там могут оказаться инструменты, используемые сторонними скриптами.

Проверить работоспособность установленных серверных служб через systemctl. Предупреждения check-support-status требуют отдельной оценки: доступность исправлений зависит от релиза, архитектуры и пакета.

## 10. Диагностика, откат

~~~bash
chronyc -N sources -v
chronyc tracking
timedatectl
cat /etc/apt/sources.list
cat /etc/apt/mirrors/debian-main.list
cat /etc/apt/mirrors/debian-security.list
systemctl list-timers --all 'apt-*' 'debian-mirror-*'
systemctl --failed
apt-cache policy
apt list --upgradable
journalctl -u debian-mirror-rank@main.service -n 100 --no-pager
journalctl -u debian-mirror-rank@security.service -n 100 --no-pager
journalctl -u apt-daily-upgrade.service -n 100 --no-pager
~~~

При необходимости отключить только рейтинг зеркал и восстановить прежние рабочие источники (убедиться, что тесты не выполняются):

~~~bash
systemctl disable --now debian-mirror-rank@main.timer debian-mirror-rank@security.timer
systemctl stop debian-mirror-rank@main.service debian-mirror-rank@security.service
cp -a /etc/apt/sources.list.before-mirror-ranking /etc/apt/sources.list
apt-get update -o APT::Update::Error-Mode=any
~~~

Автообновления, Chrony и проверки безопасности при этом остаются включёнными.

## 11. Ограничения

Резервирование не гарантирует обнаружение устаревшего, но ещё доступного зеркала между тестами. Скрипт использует статический набор хостов, точное сравнение с эталонными метаданными, ограничение размеров индексов и не учитывает специфические настройки прокси APT при curl-тестах. Не считать его универсальным оптимизатором для всех архитектур, версий и репозиториев. После настройки проверить ручной запуск каждой службы рейтинга, следующее срабатывание таймеров, доступность резервных зеркал и журнал автоматических обновлений. Перед принудительным тестом отказа источника сохранить рабочую конфигурацию.

## Справка

- [Список зеркал Debian](https://www.debian.org/mirror/list-full)
- [Мониторинг зеркал](https://mirror-master.debian.org/status/mirror-status.html)
- [APT mirror transport (Bookworm)](https://manpages.debian.org/bookworm/apt/apt-transport-mirror.1.en.html)
- [APT secure](https://manpages.debian.org/bookworm/apt/apt-secure.8.en.html)
- [APT configuration](https://manpages.debian.org/bookworm/apt/apt.conf.5.en.html)
- [Unattended Upgrades](https://wiki.debian.org/UnattendedUpgrades)
- [Debian LTS](https://wiki.debian.org/LTS)
- [Chrony 4.3 documentation](https://chrony-project.org/doc/4.3/chrony.conf.html)
- [NTP Pool Russia](https://www.pool.ntp.org/zone/ru)
