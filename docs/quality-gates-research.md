# Исследование quality-гейтов для `chaborz-convoy` (Godot 4.7.2)

Дата проверки: 2026-12-02.  
Среда: Linux, `Godot Engine v4.7.2.stable.arch_linux.ed1daf0bf`, `gdtoolkit 4.5.0`, `pre-commit 4.7.0`.  
Кодовая база на момент замеров: 9 файлов `scripts/**/*.gd`, 2133 строки (по `lizard`: 1766 NLOC, 90 функций).

> **Примечание о честности замеров:** все эксперименты с установкой/правками выполнялись только в копиях под `/tmp` и потом удалены; исходники и конфиги репозитория не менялись. Пункты, которые не запускались на Godot 4.7.2, явно помечены как **НЕ ПРОВЕРЕНО**.

---

## Базовый замер текущих гейтов (и найденные скрытые баги)

- `godot --headless --path . --check-only --script "res://<file>"` (по всем 9 файлам циклом): **`4.568 s`** (`0.508 s/файл`), один файл `scripts/main.gd`: **`0.587 s`**, `rc=0`.
- `godot --headless --path . --script res://scripts/rules/test_combat_rules.gd`: **`0.492 s`**, `rc=0`.
- **Три критические дыры в текущих хуках (воспроизведены на `/tmp`-копии):**
  1. `godot --headless --path . --import` и `godot --headless --path . --quit-after 10` вернули **`rc=0`**, даже когда в `scripts/main.gd` была намеренно внесена грубая синтаксическая ошибка (`Expected parameter name`), а также при `Parse Error` от `Warning=2`. В `pre-push` оба хука сейчас ловят только ошибки в `stderr` глазами, но **не блокируют push**.
  2. `godot --headless --path . --check-only --script res://scripts/main.gd` возвращает **`rc=0`**, если падает не сам `main.gd`, а его зависимость (`SCRIPT ERROR: Compile Error: Failed to compile depended scripts` в `desert_track.gd` / `camo_materials.gd`).
  3. `test_combat_rules.gd` при ошибке компиляции `lock_rules.gd` печатает `Invalid call. Nonexistent function 'can_acquire'` в `stderr`, оставляет `_failures == 0`, выводит `ALL COMBAT RULE TESTS PASSED` и завершается с **`rc=0`**.

---

## 1. Инвентаризация `gdtoolkit 4.5.0`

Установлены команды: `gdlint`, `gdformat`, `gdradon`, `gdparse`, `gd2py` (MIT, PyPI-релиз от 2025-10-09, коммиты в GitHub продолжаются в 2026).

### `gdlint`: полный список проверок из конфига по умолчанию (`gdlint -d`)

Из 29 ключей `DEFAULT_CONFIG` (`gdtoolkit/linter/__init__.py`) 2 служебных (`disable: []`, `excluded_directories: {.git}`) и 27 правил/порогов:
- **Имена (14):** `class-name`, `sub-class-name`, `function-name`, `signal-name`, `class-variable-name`, `class-load-variable-name`, `function-variable-name`, `function-preload-variable-name`, `function-argument-name`, `loop-variable-name`, `enum-name`, `enum-element-name`, `constant-name`, `load-constant-name`.
- **Базовые (5):** `duplicated-load`, `expression-not-assigned`, `unnecessary-pass`, `unused-argument`, `comparison-with-itself`.
- **Класс (1):** `class-definitions-order` (14 секций: `tools` → `classnames` → `extends` → `docstrings` → `signals` → `enums` → `consts` → `staticvars` → `exports` → `pubvars` → `prvvars` → `onreadypubvars` → `onreadyprvvars` → `others`; на неизвестном типе узла падает с `NotImplementedError`).
- **Дизайн (3):** `max-public-methods: 20`, `max-returns: 6`, `function-arguments-number: 10`.
- **Формат (4 + `tab-characters: 1`):** `max-file-lines: 1000`, `max-line-length: 100`, `trailing-whitespace`, `mixed-tabs-and-spaces`.
- **Поток управления (2):** `no-elif-return`, `no-else-return`.
- **Закомментированы в коде (НЕ реализованы в 4.5.0):** `unused-variable`, `redefined-argument-from-local`, `unreachable`, `duplicate-key`, `never-returning-function`, `max-locals`, `max-branches`, `max-statements`, `max-attributes`, `max-nested-blocks`, `inconsistent-return-statements`, `pointless-statement` и др.

Ограничения `gdlint`:
- Не резолвит типы/API Godot и соседние скрипты.
- `unused-argument` считает любые токены `NAME` внутри всего поддерева функции (если имя аргумента совпало с ключом/полем `obj.arg` или лямбдой — ложный пропуск).

### Прогоны на `scripts/`

- `gdlint scripts/` (дефолт): **`1.166 s`**, **`rc=1`**, **19 ошибок** — все 19 это `max-line-length (100)` в 8 из 9 файлов (чист только `camo_materials.gd`).
- `gdlint` с `disable: [max-line-length]` (в `/tmp`): **`rc=0`**, `Success: no problems found`.
- `gdformat --check scripts/`: **`1.113 s`**, **`rc=1`**, `9 files would be reformatted, 0 files would be left unchanged`.
- `gdformat -l 140 --check scripts/`: **`rc=1`**, `7 files would be reformatted` (не тронуты только `main.gd` и `test_combat_rules.gd`). Причина отказа: `gdformat` ломает `class _ReticleOverlay extends Control:` на 2 строки, раздувает компактные словари в `camo_materials.gd` по одному ключу на строку и уродует `valid.append({...})` в `lock_rules.gd` до `(\n\tvalid\n\t. append(...))`.
- `gdradon cc scripts/`: **`1.035 s`**, **`rc=0`**. Покрыл все 9 файлов; максимум — `C (14)` у `_merge_direct_meshes` (`buggy_rig.gd`), `C (12)` у `_build_material` (`camo_materials.gd`) и `handle_event` (`input_controller.gd`), `C (11)` у `_discover_sensors` (`gpu_hud.gd`), `B (10)` у `update_reticle` (`gpu_hud.gd`).
- `gdparse scripts/*.gd scripts/rules/*.gd`: **`0.803 s`**, **`rc=0`**. Проверено в `/tmp`: `gdparse` переварил `Dictionary[String, int]` (Godot 4.4), `@abstract` и `...args` (Godot 4.5) с `rc=0`. Синтаксис 4.6/4.7 целиком **НЕ ПРОВЕРЕН**.
- `gd2py`: преобразовал проверенные скрипты (`buggy_rig.gd`, `desert_track.gd`, `gpu_hud.gd`, `lock_rules.gd`) с `rc=0`.

### Детерминизм и коды возврата `gdtoolkit`

- **`gdlint`**: детерминирован (не зависит от `.godot/`), возвращает `0` при успехе и `1` при ошибке парсинга или нарушении правила.
- **`gdformat --check`**: детерминирован, возвращает `0` если изменений нет и `1` если нужен реформат или не прошла проверка безопасности/парсинга.
- **`gdradon cc`**: детерминирован по выводу, но **всегда возвращает `rc=0`** — проверено на синтетической функции ранга `F (46)` и на файле с синтаксической ошибкой (`Cannot process file ...`, `rc=0`). Пороговых флагов (`--min`/`--fail-on`) в CLI нет; без внешней обёртки как гейт непригоден.

---

## 2. Оценка Godot Qube (`graydwarf/godot-gdscript-linter`, MIT)

Проверен клон из GitHub (`addons/gdscript-linter/plugin.cfg` v3.3.0, README 3.2.1, коммит `e45b640` от 2026-07-27) на копии `/tmp/chaborz-copy` под Godot 4.7.2.

- **Установка и запуск:** без `--import` после копирования аддона `analyze-cli.gd` падает с `Could not find type "GDLintIgnoreHandler"` в `code-analyzer.gd` и при этом возвращает **`rc=0`**. После `godot --headless --path /tmp/chaborz-copy --import` (`4.486 s`, `rc=0`) CLI запускается штатно.
- **Тайминги и коды возврата:**
  - `godot --headless --path /tmp/chaborz-copy --script res://addons/gdscript-linter/analyzer/analyze-cli.gd`: **`1.426 s`** (анализ `837 ms`), **`rc=2`**.
  - `--clickable`: **`1.423 s`**, `rc=2`; `--json`: **`1.435 s`**, `rc=2`; `--severity critical --clickable`: **`1.426 s`**, `rc=2`; внешний запуск из репо Qube по пути `-- --json .../scripts`: **`1.429 s`**, `rc=2`.
  - Ловушка CLI: с Godot-флагом `--quiet` вывод `print()` исчезает полностью (`stdout=''`), а без `--quiet` в первой строке `--json` идёт баннер `Godot Engine v4.7.2...` (парсер JSON падает без стрипа первой строки).
  - Коды возврата при корректной компиляции аддона: `0` (нет проблем после фильтра `--severity`), `1` (только warning/info), `2` (есть critical).
- **Находки на `chaborz-convoy` (365 проблем: 9 critical, 35 warning, 321 info, Debt Score 560):**
  - Реальный сигнал по размеру/сложности (9 critical): `desert_track.gd` (621 строка), `gpu_hud.gd` (370 строк), `_build_terrain_mesh` (106 строк), `_build_ui` (96 строк), `update_reticle` (61 строка), `_merge_direct_meshes` (CC=18), `handle_event` (CC=17), `poll` (CC=22), `_update_driving` (CC=19); warnings по делу: `_discover_sensors` (nesting 5), `set_combat_status` (10 параметров).
- **Ложные срабатывания и дыры (проверены в коде Qube и на синтетике):**
  - **Не AST, а построчные регулярки/подстроки:** `missing-return-type` ложно сработал на `desert_track.gd:110` (`has_line_of_sight`) и `gpu_hud.gd:189` (`set_combat_status`) — у обеих функций есть `-> bool` и `-> void`, но на последней строке многострочной сигнатуры (`function-checker.gd:49` проверяет `"->" in line` только на строке `func `).
  - **Полный пропуск `static func`:** `function-checker.gd:26` и `unused-checker.gd:41` ищут только `trimmed.begins_with("func ")`. Все 5 `static func` в `lock_rules.gd` и тестовая `static func` с неиспользуемым параметром в `/tmp` были полностью проигнорированы.
  - **Сломанный scope `unused-variable` (ложноотрицательный):** `unused-checker.gd:222` ищет `\bname\b` по всему файлу, а не в теле функции. Неиспользуемая `var shadow_unused := 123` в `foo()` не поймалась, потому что в `bar()` было обращение `obj.shadow_unused`.
  - **Раздутая цикломатическая сложность:** `poll()` (`input_controller.gd`) получила **22** вместо реальных **7** (`gdradon` и `lizard`), потому что подсчёт идёт строковым поиском `if ` / ` and ` / ` or `.
  - **Шум:** 315 из 365 проблем (86%) — `magic-number` (координаты в тестах `-35.0`, размеры колеса `0.425`), 5 warning `print-statement` в `test_combat_rules.gd` и `diag.gd`.
- **Совместимость с Godot 4.7:** сам аддон после `--import` на 4.7.2 работает, но семантически на 4.7 не опирается (пропускает `static func`, ломается на многострочных сигнатурах, не проверяет типы/4.7 API). **Как блокирующий гейт ненадёжен.**

---

## 3. Встроенные предупреждения Godot 4.7.2 (`debug/gdscript/warnings/*`)

Через `ProjectSettings.get_property_list()` в Godot 4.7.2 найдено **47** предупреждений (`0=Ignore`, `1=Warn`, `2=Error`; 4 уже имеют `2` по умолчанию: `inference_on_variant`, `native_method_override`, `get_node_default_without_onready`, `onready_with_export`).

### Что проверено на копии `/tmp/chaborz-warn-test`

- **Режим `Warn=1` в headless НЕ работает как диагностика:** на файле-пробе с `unused_local` и `5 / 2` команды `--check-only`, `--check-only --verbose`, `--import`, `--quit-after 5`, `--editor --headless --quit` и `--editor --headless --check-only` не вывели ни одного предупреждения (`rc=0`). Флаг `--headless --debug --check-only` уронил Godot 4.7.2 с `signal 11` (SIGSEGV).
- **Режим `Error=2` + `--check-only` реально ловит ошибки компилятором Godot 4.7.2:** на синтетическом `warn_probe.gd` с `rc=1` пойманы `unused_variable`, `unused_parameter`, `unused_local_constant`, `unused_private_class_variable`, `unused_signal`, `shadowed_variable`, `shadowed_global_identifier`, `integer_division`, `narrowing_conversion`, `unreachable_code`, `unsafe_cast`, `unsafe_method_access`, `return_value_discarded` (а на `diag.gd:15` также `unsafe_property_access`).
- **Проверка профилей `=2` на текущих 9 скриптах проекта:**
  - **32 «безопасных» правила из default-Warn → `Error=2`** (`unused_*`, `unassigned_*`, `shadowed_variable`, `shadowed_global_identifier`, `integer_division`, `narrowing_conversion`, `unreachable_*`, `standalone_*`, `incompatible_ternary`, `unsafe_void_return`, `static_called_on_instance`, `redundant_await`, `assert_always_*`, `int_as_enum_*`, `enum_variable_without_default`, `confusable_*`, `*_used_as_*`): **все 9 файлов прошли с `rc=0` и пустым `stderr`**.
  - **`shadowed_variable_base_class=2`**: поймал **4 реальных** затенения `Node3D.basis` (`var basis := ...` в `desert_track.gd:106,499,560` и `main.gd:225`).
  - **`unsafe_*=2`** (`unsafe_property_access`, `unsafe_method_access`, `unsafe_cast`, `unsafe_call_argument`): завалил 8 из 9 файлов (из-за работы со словарями/вариантами без явных промежуточных типов).
  - **`return_value_discarded=2`**: завалил `desert_track.gd` и `camo_materials.gd` (Godot считает возврат ошибки от `Packed*Array.resize()`, `Array.append()`, `Image.generate_mipmaps()`, `Image.create()`).
  - **`inferred_declaration=2`**: завалил каждое объявление через `:=`.
- **Поведение `--import` и `--quit-after` при `Error=2`:** обе команды **всё равно вернули `rc=0`** даже при `Parse Error` в `main.gd`, а также пропустили скрипты, не подключённые к главной сцене (`diag.gd`, `test_combat_rules.gd`).
- **Детерминизм без Editor UI:** настройки `[debug] gdscript/warnings/*=2` в `project.godot` читаются `--check-only` детерминированно без запуска UI редактора. Но `--check-only` требует актуальный `.godot/global_script_class_cache.cfg` (от `--import`): при удалённом `.godot/` проверка `test_combat_rules.gd` и `main.gd` падает с `Could not find type "DesertTrack"` / `Identifier "LockRules" not declared`.

---

## 4. Поддерживаемые альтернативы для GDScript

Собрано и проверено на реальной базе (без CI/SaaS):

- **`atelico/gdstyle` v0.8.0** (Rust, MIT, релиз `2026-11-19`) — собран из исходников в `/tmp`:
  - 58 правил (`syntax/*`, `naming/*`, `format/*`, `order/*`, `quality/*`), единый бинарь, настраивается через `gdstyle.toml` (`off`/`warn`/`error`).
  - Замеры на `scripts/`: `gdstyle check` — **`8.29 ms`**, `rc=0` (102 warning: 35 `max-line-length`, 24 `brace-spacing`, 13 `class-member-order`, 10 `max-local-variables`, 7 `max-function-length`, 4 `allocation-in-loop` на `.new()` при инициализации, 3 `max-parameters`, 2 `max-branches`, 2 `max-class-variables`, 1 `trailing-comma`, 1 `max-nesting-depth`); `gdstyle check --max-warnings 0` — **`7.29 ms`**, `rc=1`; `gdstyle fmt --check` — **`16.05 ms`**, `rc=1` (9/9 файлов).
  - С селективным `gdstyle.toml` (ошибки только на баг-правила `duplicate-dict-key`, `self-comparison`, `no-self-assign`, `duplicated-load`, `process-get-node`, `await-in-loop`, `unreachable-code`): на репо `rc=0` за **`8.16 ms`**, на дефектном тесте `rc=1`. Распарсил `@abstract`, `Dictionary[String, int]`, `...rest` с `rc=0`.
  - Минус: не проверяет `unused-variable`, `unused-parameter`, `shadowed-*`, `integer_division` и типы; дефолтный `fmt` переставляет члены класса и требует пробелы в `{ "a": 1 }`. Плагин Editor/GDExtension в Godot 4.7 GUI **НЕ ПРОВЕРЕН**.
- **`GDQuest/GDScript-formatter` v0.28.0** (Rust + `tree-sitter-gdscript`, MIT, коммит `2026-11-27`) — собран в `/tmp`:
  - `lint`: **`29.71 ms`**, `rc=1` (только `max-line-length=100`); с `--max-line-length 140` или `--disable max-line-length`: **`28.85–29.01 ms`**, **`rc=0`** по всем 9 файлам.
  - `--check`: **`16.30 ms`**, `rc=1` (9/9 файлов; при `-l 140` — 8/9 файлов, переформатирует `{ "a": 1 }` и сворачивает многострочные сигнатуры).
  - Плюсы/минусы: `tree-sitter` парсит `@abstract`, `Dictionary[K, V]`, `...rest` и поймал `unused-argument` в `static func`, но в `lint` всего 17 правил (нет `unused-variable`, сложности, `duplicate-dict-key`, `process-get-node`). Аддон редактора **НЕ ПРОВЕРЕН**.
- **`terryyin/lizard` v1.26.1** (Python, MIT, поддерживается):
  - Важный нюанс CLI: язык пишется в точном регистре `-l GDScript` (при `-l gdscript` молча анализирует `0` файлов и возвращает `rc=0`).
  - Замер через `uvx lizard -l GDScript scripts/`: **`0.193 s`**, `rc=0`. С порогом `-C 10 -w` возвращает **`rc=1`** (5 функций: `_merge_direct_meshes` CCN=15, `update_reticle` 12, `handle_event` 12, `_update_driving` 12, `_discover_sensors` 11); с `-C 15 -w` возвращает **`rc=0`**. Только метрики (NLOC/CCN/params), без типов и dead code.
- **`kucherenko/jscpd` v5.4.3** (Node/Rust, MIT, поддерживается):
  - Замер `npx jscpd --min-lines 5 --min-tokens 50 scripts/`: **`2.412 s`** (`11.29 ms` сам скан). Нашёл 2 реальных клона (13 строк, 0.61%: `camo_materials.gd` 90–95 vs 184–189, `desert_track.gd` 50–56 vs 345–350). При `--threshold 0` вернул `rc=1`. Для pre-commit шумен (требует Node и на малой базе % плавает); полезен для редкого ручного аудита.
- **Отклонены без внедрения:**
  - `ai-slopcheck` / `mat-1/slopcheck`: GDScript не поддерживается (только Python, JS/TS, Go, C/C++, SQL, Markdown) — **НЕ ПРОВЕРЕНО** запуском.
  - `godot --headless --editor --lsp-port`: поднимает весь headless-редактор и требует отдельного LSP-клиента; избыточно по сравнению с `--check-only` (**НЕ ПРОВЕРЕНО** с живым клиентом).
  - SonarQube GDScript / CodeClimate / SaaS: отброшены (требуют CI/сервер).
  - `GodotResourceCleaner`: ищет только неиспользуемые ассеты, не качество кода (**НЕ ПРОВЕРЕНО**).

---

## 5. Вердикты по инструментам (списки)

- **Godot `--check-only` + `[debug] gdscript/warnings/*=2` в `project.godot` (с проверкой `stderr`)**
  - **Вердикт:** **БРАТЬ (ядро pre-commit)**.
  - **Время / exit code:** `0.59 s` на 1 файл, `4.57 s` на 9 файлов; без обёртки `rc=0` на ошибках зависимостей, со `stderr`-фильтром — строго `rc=1`.
  - **Плюсы:** единственный инструмент с реальным парсером, типами и API Godot 4.7.2; с `=2` на 32 безопасных предупреждения ловит unused vars/args/signals/consts, shadowing, `integer_division`, `narrowing_conversion`, `unreachable_code` при 0 ложных срабатываний на текущем коде.
  - **Минусы / не проверено:** требует `.godot/` после `--import`; 4 реальных затенения `var basis` в `desert_track.gd`/`main.gd` нужно починить перед включением `shadowed_variable_base_class=2`.

- **Headless unit-тесты (`test_combat_rules.gd`, с проверкой `stderr`)**
  - **Вердикт:** **БРАТЬ (ядро pre-commit)**.
  - **Время / exit code:** `0.49 s`; без проверки `stderr` может вернуть `rc=0` при сбое компиляции `LockRules`.
  - **Плюсы:** единственная проверка поведенческих инвариантов.

- **`gdlint` из `gdtoolkit 4.5.0` с `.gdlintrc` (`disable: [max-line-length]`)**
  - **Вердикт:** **БРАТЬ как минимальный 3-й шаг без новых зависимостей** (уже установлен через `uv`).
  - **Время / exit code:** `1.17 s` на весь `scripts/`; детерминированный `rc=0/1`.
  - **Плюсы:** ловит `duplicated-load`, `expression-not-assigned`, `unnecessary-pass`, `comparison-with-itself`, `mixed-tabs-and-spaces`, `trailing-whitespace`, `no-elif-return`/`no-else-return` и нейминг.
  - **Минусы / не проверено:** `unused-argument` слабый; на будущем новом синтаксисе Godot 4.7+ может отстать (проверено до конструкций 4.5).

- **`atelico/gdstyle` v0.8.0**
  - **Вердикт:** **Опциональная замена `gdlint` (если готов поставить 1 внешний бинарь)**.
  - **Время / exit code:** `8 ms`; детерминированный `rc=0` на warning, `rc=1` на `error`.
  - **Плюсы:** на 2 порядка быстрее `gdlint`, ловит `duplicate-dict-key`, `no-self-assign`, `process-get-node`, `await-in-loop`, разделяет `error` и `warn`.
  - **Минусы / не проверено:** внешний Rust-бинарь (или сборка через `cargo` в pre-commit), не заменяет Godot по unused/shadow/types; GUI-плагин для 4.7 **НЕ ПРОВЕРЕН**.

- **`GDQuest/GDScript-formatter` v0.28.0**
  - **Вердикт:** **Отклонить для этого репо** (`gdstyle` покрывает больше проверок в `lint`, а `--check` конфликтует со стилем словарей и сигнатур).
  - **Время / exit code:** `29 ms` (`lint`), `16 ms` (`--check`); `rc=0/1/2`.

- **Godot Qube (`godot-gdscript-linter` 3.3.0)**
  - **Вердикт:** **ОТКЛОНИТЬ (сильнейший отброшенный встроенный аддон)**.
  - **Время / exit code:** `1.43 s` (после `--import` за `4.49 s`); `0/1/2`, но `rc=0` при ошибке компиляции аддона.
  - **Почему нет:** строковый псевдопарсер даёт ложный `missing-return-type` на многострочных сигнатурах, полностью слеп к `static func` (`lock_rules.gd`), пропускает `unused-variable` при совпадении имени в другом методе, завышает сложность (`poll`: 22 вместо 7) и заливает вывод 315 `magic-number`.

- **`gdformat --check` (`gdtoolkit 4.5.0`)**
  - **Вердикт:** **ОТКЛОНИТЬ**.
  - **Время / exit code:** `1.11 s`; `rc=1` даже при `-l 140` на 7/9 файлов.
  - **Почему нет:** ломает компактные таблицы в `camo_materials.gd`, разрывает `class ... extends ...` и уродует `valid.append({...})` в `lock_rules.gd`.

- **`gdradon cc` (`gdtoolkit 4.5.0`)**
  - **Вердикт:** **ОТКЛОНИТЬ как гейт** (`1.04 s`, всегда `rc=0`, нет порогов). Для ручной оценки сложности лучше `lizard -l GDScript` (`0.19 s`, умеет `rc=1` с `-w`).

- **`lizard` / `jscpd`**
  - **Вердикт:** **Оставить вне pre-commit (только ручной аудит или редкие warnings)**. Быстрые (`0.19 s` / `2.41 s`), но на порогах для 2k LOC дают слишком много вкусовщины.

---

## 6. Рекомендуемый минимальный набор (≤ 3 инструмента, < 10 с)

Оптимально для solo + ИИ-агентов без добавления новых инструментов:
1. **`gdscript-check`** (Godot `--check-only` + `[debug] gdscript/warnings/*=2` в `project.godot` + проверка `stderr` на `SCRIPT ERROR:` / `ERROR:`) — ~`0.6–4.6 s`.
2. **`combat-rule-tests`** (`test_combat_rules.gd` + проверка `stderr`) — ~`0.5 s`.
3. **`gdlint`** (уже установлен в `uv`, конфиг `.gdlintrc` без `max-line-length`) — ~`0.3–1.2 s`.  
*(Плюс в `pre-push` добавить проверку `stderr` у `--import` и `--quit-after 120`, иначе они не ловят ошибки скриптов.)*

### Точные сниппеты конфигов (для справки, в репо НЕ применены)

**1) Секция `[debug]` в `project.godot` (только реальные дефекты = `2`, 0 ложных срабатываний на текущем коде):**
```ini
[debug]

gdscript/warnings/enable=true
gdscript/warnings/unassigned_variable=2
gdscript/warnings/unassigned_variable_op_assign=2
gdscript/warnings/unused_variable=2
gdscript/warnings/unused_local_constant=2
gdscript/warnings/unused_private_class_variable=2
gdscript/warnings/unused_parameter=2
gdscript/warnings/unused_signal=2
gdscript/warnings/shadowed_variable=2
gdscript/warnings/shadowed_global_identifier=2
gdscript/warnings/unreachable_code=2
gdscript/warnings/unreachable_pattern=2
gdscript/warnings/standalone_expression=2
gdscript/warnings/standalone_ternary=2
gdscript/warnings/incompatible_ternary=2
gdscript/warnings/unsafe_void_return=2
gdscript/warnings/static_called_on_instance=2
gdscript/warnings/redundant_await=2
gdscript/warnings/assert_always_true=2
gdscript/warnings/assert_always_false=2
gdscript/warnings/integer_division=2
gdscript/warnings/narrowing_conversion=2
gdscript/warnings/int_as_enum_without_cast=2
gdscript/warnings/int_as_enum_without_match=2
gdscript/warnings/enum_variable_without_default=2
gdscript/warnings/confusable_identifier=2
gdscript/warnings/confusable_local_declaration=2
gdscript/warnings/confusable_local_usage=2
gdscript/warnings/confusable_capture_reassignment=2
gdscript/warnings/confusable_temporary_modification=2
gdscript/warnings/property_used_as_function=2
gdscript/warnings/constant_used_as_function=2
gdscript/warnings/function_used_as_property=2
; После переименования 4 локальных `var basis` в desert_track.gd/main.gd включить:
; gdscript/warnings/shadowed_variable_base_class=2
```

**2) Минимальный `.gdlintrc` в корне (только реальная гигиена, без ложных срабатываний по длине строки):**
```yaml
disable:
  - max-line-length
  - max-file-lines
  - class-definitions-order
max-public-methods: 25
max-returns: 8
function-arguments-number: 10
```

**3) Хуки в `.pre-commit-config.yaml` (закрывают баг `rc=0` при сбое зависимостей и сбое `--import`/`--quit-after`):**
```yaml
repos:
  - repo: local
    hooks:
      - id: gdscript-check
        name: GDScript compile & strict warnings (Godot)
        language: system
        stages: [pre-commit]
        files: \.gd$
        require_serial: true
        entry: >-
          bash -c 'rc=0; for f in "$@"; do
          err=$(godot --headless --path . --check-only --script "res://$f" 2>&1 >/dev/null);
          status=$?;
          if [ $status -ne 0 ] || echo "$err" | grep -qE "SCRIPT ERROR:|ERROR:"; then
            echo "$err" >&2; rc=1;
          fi; done; exit "$rc"' --

      - id: combat-rule-tests
        name: Headless combat rule tests
        language: system
        stages: [pre-commit]
        files: \.gd$
        pass_filenames: false
        entry: >-
          bash -c 'out=$(godot --headless --path . --script res://scripts/rules/test_combat_rules.gd 2>&1);
          status=$?; echo "$out";
          if [ $status -ne 0 ] || echo "$out" | grep -qE "SCRIPT ERROR:|ERROR:"; then exit 1; fi'

      - id: gdlint
        name: GDScript lint (gdtoolkit)
        language: system
        stages: [pre-commit]
        files: \.gd$
        require_serial: true
        entry: gdlint

      - id: godot-import
        name: Godot headless import
        language: system
        stages: [pre-push]
        pass_filenames: false
        entry: >-
          bash -c 'out=$(godot --headless --path . --import 2>&1); status=$?;
          echo "$out"; if [ $status -ne 0 ] || echo "$out" | grep -qE "SCRIPT ERROR:|ERROR:"; then exit 1; fi'

      - id: godot-scene-smoke
        name: Godot headless scene smoke test
        language: system
        stages: [pre-push]
        pass_filenames: false
        entry: >-
          bash -c 'out=$(godot --headless --path . --quit-after 120 2>&1); status=$?;
          echo "$out"; if [ $status -ne 0 ] || echo "$out" | grep -qE "SCRIPT ERROR:|ERROR:"; then exit 1; fi'
```

*(Опциональная замена `gdlint` → `gdstyle check` с бинарём в `PATH` даёт `8 ms` и добавляет `duplicate-dict-key`/`process-get-node` в `"error"`, оставляя метрики в `"warn"` — но требует установки бинаря `gdstyle`.)*

### Что оставлять предупреждением (не блокировать коммит)
- Длина строки (`> 100/140`), длина файла (`> 300`), длина функции (`> 50` строк), число локальных переменных (`> 10`), число параметров (`> 5`), вложенность (`> 4`), цикломатическая сложность (ручной порог `lizard -l GDScript -C 15 -w`).
- Порядок членов класса (`class-definitions-order`) и форматирование пробелов/переносов (`gdformat` / `brace-spacing`).
- `unsafe_*`, `return_value_discarded`, `untyped_declaration`, `inferred_declaration` в Godot (слишком шумят по существующему коду со словарями, `:=` и `resize()`).
- `allocation-in-loop` (`.new()` нормален в init/setup-методах вроде `_merge_direct_meshes`), `magic-number`, `print-statement` (используются в CLI-тестах и `diag.gd`).
- Текстовое дублирование в `jscpd` (`--min-lines 5 --min-tokens 50` — годится как периодическая подсказка).

### Что вообще нельзя надёжно автоматизировать
- **Семантическое дублирование:** две функции с разными именами, порядком вычислений или параметрами (как формула высоты в `sample_height` и встроенный цикл в `_build_terrain_mesh`, если менять имена/выражения).
- **Архитектура и границы модулей:** соблюдение контракта «чистая логика в `scripts/rules/` без узлов сцены», верная декомпозиция геймплейных систем под `docs/PLAN.md`, связность сцен и контракты имён GLB-мешей (`buggy_rig.gd`).
- **«AI slop»:** переусложнённые обёртки «на вырост», бессмысленные fallback-ветки, переписывание тестов под сломанную логику, лишние комментарии-пересказы кода и дрейф от игрового плана. Это решается только ревью диффа человеком и жёсткими юнит-тестами правил.
