# Тремор (рабочее название)

Пустынный экшен на багги **Чаборз М-3** про охоту на грабоидов: черви чуют вибрацию, не копают камень, выпрыгивают из песка. Механика **«Тремор»** — скорость машины равна громкости, бой на турели идёт в окно уязвимости (Клавиатура+Мышь и геймпад Logitech F710).

План: [docs/PLAN.md](docs/PLAN.md).

## Запуск

```bash
godot --path .               # запустить сцену
godot --editor --path .      # открыть в редакторе
```

Движок: **Godot 4.7.x** (проверено на 4.7.2), GDScript.

## Гейты

В проекте настроены **локальные Git-хуки** ([.pre-commit-config.yaml](.pre-commit-config.yaml)), а **CI намеренно отсутствует**:

- **`pre-commit`** (блокирующий, срабатывает при изменении `*.gd`, < 10 с):
  - `godot --headless --path . --check-only --script res://<file>` по изменённым `*.gd` (парсер, типизация Godot 4.7.2 и 32 правила `gdscript/warnings/*=2` из `project.godot`, с контролем `SCRIPT ERROR:` / `ERROR:` в `stderr`);
  - `godot --headless --path . --script res://scripts/rules/test_combat_rules.gd` (unit-тесты правил, также с проверкой `stderr`);
  - `gdlint` из `gdtoolkit 4.5.0` с конфигом [.gdlintrc](.gdlintrc) (нейминг, гигиена кода и пороги сложности без шума по длине строк).
- **`pre-push`** (блокирующий, все Godot-хуки проверяют `stderr` на `SCRIPT ERROR:` / `ERROR:`):
  - `godot --headless --path . --import` (импорт ассетов и реестра классов);
  - `godot --headless --path . --quit-after 120` (проверка запуска главной сцены);
  - `godot --headless --path . --script res://scripts/rules/test_combat_rules.gd` (при изменении `*.gd`).

Установка хуков на новом клоне:

```bash
uv tool install pre-commit
pre-commit install
pre-commit install --hook-type pre-push
godot --headless --path . --import   # первичный импорт ассетов в .godot/
```

Ручной прогон и осознанный обход:

```bash
pre-commit run --all-files                        # прогнать pre-commit гейты по всему репозиторию
pre-commit run --hook-stage pre-push --all-files  # прогнать pre-push гейты целиком
git commit --no-verify / git push --no-verify     # явный обход локальных хуков при необходимости
```

Отдельные команды без `pre-commit`:

```bash
godot --headless --path . --import                              # импорт ассетов и классов
godot --headless --path . --script res://scripts/rules/test_combat_rules.gd  # unit-тесты
godot --headless --path . --quit-after 120                      # сцена поднимается без ошибок
```

## Структура

- `.pre-commit-config.yaml` — локальные `pre-commit` и `pre-push` гейты (без CI)

- `project.godot` — конфиг проекта
- `scenes/main.tscn` — главная сцена
- `scripts/main.gd` — песочница вождения, камера и синхронизация рига
- `scripts/buggy_rig.gd` — рантайм-риг, склейка мешей (541 → 46) и запекание `CUSTOM0` для камуфляжа
- `scripts/camo_materials.gd` + `shaders/camo.gdshader` — 3D-камуфляж (`desert`/`forest`) и PBR-материалы
- `scripts/desert_track.gd` — процедурная песчаная трасса, дюны, пропы (`MultiMesh`), пыль и проверка LOS
- `scripts/input_controller.gd` — единый ввод Клавиатура+Мышь и Logitech F710 (XInput)
- `scripts/gpu_hud.gd` — GPU-метрики, телеметрия и подсказки
- `scripts/rules/` — чистые правила (`lock_rules.gd`, `test_combat_rules.gd`)
- `assets/models/chaborz.glb` — модель багги

## Важно

Имена мешей в glb (`tire_*`, `rim_*`, `hub_*`, `brake_*`, `turret_ring`, `turret_pintle_pin`, `mg_*`, `steering`) — контракт рига. Переименование в Blender ломает скрипт.
