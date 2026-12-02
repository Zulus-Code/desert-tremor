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

```bash
godot --headless --path . --import                              # импорт ассетов и классов
godot --headless --path . --script res://scripts/rules/test_combat_rules.gd  # unit-тесты
godot --headless --path . --quit-after 120                      # сцена поднимается без ошибок
```

## Структура

- `project.godot` — конфиг проекта
- `scenes/main.tscn` — главная сцена
- `scripts/main.gd` — цикл рейда, вождение, камера и столкновения
- `scripts/buggy_rig.gd` — рантайм-риг, склейка мешей (541 → 46) и запекание `CUSTOM0` для камуфляжа
- `scripts/camo_materials.gd` + `shaders/camo.gdshader` — 3D-камуфляж (`desert`/`forest`) и PBR-материалы
- `scripts/desert_track.gd` — процедурная песчаная трасса, дюны, пропы (`MultiMesh`), пыль и проверка LOS
- `scripts/land_train.gd` — **мёртвый код** от снесённого плана про поезд, под удаление
- `scripts/turret_weapons.gd` — Lock-On автосопровождение турели и стрельба трассерами
- `scripts/input_controller.gd` — единый ввод Клавиатура+Мышь и Logitech F710 (XInput)
- `scripts/gpu_hud.gd` — GPU-метрики, прицел захвата цели, телеметрия и подсказки
- `scripts/rules/` — чистые правила (`lock_rules.gd`, `train_rules.gd`, `test_combat_rules.gd`)
- `assets/models/chaborz.glb` — модель багги
- `legacy/threejs/` — предыдущее веб-демо (справка)

## Важно

Имена мешей в glb (`tire_*`, `rim_*`, `hub_*`, `brake_*`, `turret_ring`, `turret_pintle_pin`, `mg_*`, `steering`) — контракт рига. Переименование в Blender ломает скрипт.
