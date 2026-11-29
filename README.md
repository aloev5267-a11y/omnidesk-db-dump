# Omnidesk — полный дамп базы данных

Резервная копия PostgreSQL-базы `omnidesk` (приложение **Omnidesk**, панель
`charter-panel.com`) — схема, все данные, метаданные и процедура проверки.

Репозиторий **приватный**: в дампе есть персональные данные и действующие
секреты (см. раздел «Безопасность»).

| Параметр | Значение |
| --- | --- |
| Источник | `150.241.81.161` (Ubuntu 24.04, PostgreSQL 16.15) |
| База | `omnidesk` (80 МБ на диске) |
| Снято | 2026-11-29, 12:10 UTC (15:10 MSK) |
| Объектов в архиве | 676 (все 101 таблица с данными) |
| Строк | 133 782 |
| Способ | `pg_dump -Fc --no-owner --no-privileges` (схема + данные) |

---

## 1. Состав репозитория

```
data/
  omnidesk-2026-11-29.dump   10.0 МБ  custom-формат pg_dump — основной архив
  omnidesk-2026-11-29.sql    31.7 МБ  тот же дамп в виде обычного SQL
  schema.sql                 161 КБ   только схема (DDL)
  globals.sql                1.6 КБ   роли кластера, без хеша пароля (см. ниже)
  row-counts.tsv             2.0 КБ   точное число строк в каждой таблице
  columns.tsv                31 КБ    все колонки: таблица, колонка, тип
  text-columns.tsv           8.4 КБ   текстовые колонки (где может лежать PII)
  SHA256SUMS                        контрольные суммы файлов
tools/
  restore.sh                        восстановление базы из дампа
  verify-restore.sh                 проверка: восстановить в scratch-БД и
                                    сравнить счётчики строк и схему
```

## 2. Проверка дампа

Дамп проверен восстановлением, а не только «файлом получился»:

1. Архив развёрнут в отдельную базу `omnidesk_restore_check` на том же сервере.
2. Сравнены построчные счётчики всех 101 таблицы с живой базой — **совпадают
   точно**, кроме `cron_runs`: в живой базе на 3 строки больше, потому что
   cron-процесс продолжает писать в неё уже после снятия дампа.
3. Сравнены схемы (`pg_dump --schema-only`) — **идентичны**, различаются только
   служебные nonce-токены `\restrict` / `\unrestrict`, которые `pg_dump` генерирует
   случайно для каждого запуска.
4. Контрольные суммы файлов сверены после копирования на рабочую машину —
   совпадают с серверными (`SHA256SUMS`).

Точные счётчики в `data/row-counts.tsv` получены подсчётом строк **в
восстановленной копии**, а не из оценок `pg_stat_user_tables`.

### Крупнейшие таблицы

| Таблица | Строк |
| --- | --- |
| `cron_runs` | 62 213 |
| `messages` | 53 874 |
| `media_blobs` | 3 645 |
| `conversations` | 3 169 |
| `telegram_peers` | 2 577 |
| `telegram_backfill_watermarks` | 2 524 |
| `cities` | 1 177 |
| `contact_avatars` | 869 |
| `message_edits` | 564 |
| `ai_generation_metrics` | 501 |
| `audit_log` | 468 |
| `ai_assist_lessons` | 358 |
| `ai_logs` | 271 |
| `lead_status_history` | 217 |
| `conversation_transfers` | 191 |
| `admin_audit_log` | 179 |
| `schema_migrations` | 172 |
| `lead_card_comments` | 156 |

Полный список — в `data/row-counts.tsv`.

## 3. Как восстановить

```bash
# в каталоге репозитория
./tools/restore.sh                      # -> база "omnidesk" на локальном PG
TARGET_DB=omnidesk_test ./tools/restore.sh
```

Скрипт создаёт целевую базу (если её нет) и разворачивает архив. Для
plain-SQL варианта:

```bash
DUMP=data/omnidesk-2026-11-29.sql ./tools/restore.sh
```

Проверка целостности архива:

```bash
sha256sum -c data/SHA256SUMS
pg_restore --list data/omnidesk-2026-11-29.dump | head
```

## 4. Безопасность

**Дамп содержит чувствительные данные.** Это не тестовый набор:

- `managers` — учётные записи менеджеров: email, хеш пароля, `temp_password_enc`,
  `twofa_totp_secret_enc`, `twofa_backup_codes`, `twofa_telegram_token_enc`.
- `channel_secrets` — 46 строк с Telegram-сессиями и токенами
  (`tg_session_enc`, `tg_api_id_enc`, `tg_api_hash_enc`, `token_enc`).
- `proxies` — учётные данные прокси (`username_enc`, `password_enc`, `secret_enc`).
- `telegram_peers` — `access_hash` пиров, `messages` / `conversations` — переписка
  с клиентами, `contact_avatars`, `lead_cards`, `login_devices` (IP и user-agent).
- `console_session_archive` — архив сессий админ-консоли.

Секреты лежат в БД в зашифрованном виде (`*_enc`), но ключ шифрования живёт в
`/opt/omnidesk/.env` на сервере — вместе с дампом он даёт доступ к расшифровке.

**Хеш пароля роли `omnidesk` из `globals.sql` удалён намеренно.** SCRAM-верификатор
не нужен для восстановления базы и поддаётся офлайн-подбору. Оригинал остался на
сервере: `/root/omnidesk-db-dump-2026-11-29/globals.sql` (mode 600, root).

Репозиторий приватный. Не переводить в public, не клонировать в публичные
CI-артефакты, не загружать в сторонние сервисы.

## 5. Контрольные суммы

```
b5820f2e41cee344777906833b3951300152f9a3e2b08a3d56a9058d0dd06a0b  omnidesk-2026-11-29.dump
534ef4f05773a2c54b14e3c0e03f63c95d9526e2e72430b49789c844585fd3e9  omnidesk-2026-11-29.sql
d41d3d854e76393832066c877f7985a63b2acbcc26b1b3e8f795c7eb6fefe073  schema.sql
504108b11b5746c75c6949e322fd1a9ca8f47fb5c8021c7ad0eb914ee96057b2  globals.sql
27290ba7e4dc179ae171a14a83589f0cf6f87a68a413fb75042bad4984bd81af  row-counts.tsv
43340fcadc7eb2d9c080b37cdc40ca523bd30c3575ba51ba5119a117aae224f3  columns.tsv
a29a2a016bb26be7d8775bb86a31dc515b32f5e6ec1c5686116f99f1dcf1417f  text-columns.tsv
```

## 6. Происхождение

Дамп снят с продакшен-хоста `150.241.81.161` после аудита безопасности
(29.11.2026) — как страховка перед санитарной очисткой сервера от исходников.
Приложение продолжает работать: база на сервере не изменялась, дамп сделан
read-only (`pg_dump` без блокировок на запись).
