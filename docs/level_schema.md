# Схема уровня AppleRush

Уровень — JSON-файл в `res://levels/`. Это единственный источник параметров уровня: код игры не содержит своих значений для них и не ветвится по номеру уровня. Загрузка и проверка — `scripts/game/level_config.gd`; список уровней — `levels/catalog.json`.

## schema_version

| Версия | Где | Как читается |
|---|---|---|
| 2 | все файлы уровней с 0.3.1 | по этой схеме, строго |
| нет поля (1) | формат 0.1 и 0.2 | прежними правилами 0.2, без изменений, чтобы старые файлы и тестовые конфиги работали |

Новая несовместимая версия — следующее число. Тогда загрузчик получает свой `_read_vN`, а старые версии читаются как прежде.

## Пример

```json
{
  "schema_version": 2,
  "level_id": 1,
  "name": "Level 1",
  "mode": "prototype",
  "board": { "width": 8, "height": 6 },
  "colors": ["RED", "CYAN", "LIME", "GREEN", "BROWN", "BEIGE"],
  "target_score": 1000,
  "random": { "seed": 0 },
  "supers_enabled": ["LIME"],
  "debuffs": {
    "freeze": { "initial": 0, "spawn_rate": 0 },
    "stone":  { "initial": 0, "spawn_rate": 0 },
    "worm":   { "initial": 0, "spawn_rate": 0 }
  },
  "tutorial": { "enabled": false, "text": "", "introduces": [] }
}
```

## Поля

| Поле | Обяз. | Тип и диапазон | Смысл |
|---|---|---|---|
| `schema_version` | да | 2 | версия схемы |
| `level_id` | да | целое 1…2³⁰ | номер уровня |
| `name` | нет | непустой текст; по умолчанию «Level N» | название в HUD и DEV-панели |
| `mode` | да | `prototype`, `tutorial`, `standard`, `dev` | вид уровня; `dev` — только для debug-сборки |
| `board.width`, `board.height` | да | целое 3…12 | размер поля |
| `colors` | да | 3…9 разных цветов из RED, CYAN, LIME, GREEN, BROWN, BEIGE, BLUE, PURPLE, GOLD | цвета яблок |
| `target_score` | да | целое 1…10 000 000 | цель по очкам |
| `random.seed` | нет | целое 0…2³¹−1; по умолчанию 0 | 0 — каждая попытка получает новое стартовое поле (seed виден в DEV); иначе стартовое поле уровня всегда одно и то же. Продолжение (новые яблоки, выборы SUPER) всегда идёт из потока сессии (0.3.8) |
| `supers_enabled` | да | список разных цветов из `colors`, может быть пустым | цвета, группы 4+ которых создают SUPER |
| `debuffs.freeze.initial` | нет | целое 0…клетки/4 | сколько синих заморожено на старте |
| `debuffs.freeze.spawn_rate` | нет | 0…1 | шанс, что новое синее яблоко придёт замороженным |
| `debuffs.stone.initial` | нет | целое 0…клетки/4 | камней на старте |
| `debuffs.stone.spawn_rate` | нет | 0…1 | шанс, что новая фишка — камень |
| `debuffs.worm.initial` | нет | целое 0…клетки/8 | червяков на старте (в разных рядах и столбцах, не на синих) |
| `debuffs.worm.spawn_rate` | нет | только 0 | зарезервировано: появление червяков ещё не реализовано |
| `tutorial.enabled` | нет | true/false | данные для будущих экранов обучения |
| `tutorial.text` | нет | текст | подсказка уровня |
| `tutorial.introduces` | нет | список из `SUPER_<ЦВЕТ>`, `FREEZE`, `STONE`, `WORM` | что уровень вводит |
| `dev.endless` | нет | true/false | уровень не завершается по очкам |
| `dev.test_board` | нет | поле `BoardSerializer` размера `board` | готовое стартовое поле |

## Проверки

- Неизвестное поле на любом уровне вложенности — ошибка с именем поля, чтобы опечатка не терялась молча.
- Обязательное поле отсутствует → «"<поле>" is missing».
- Неверный тип или выход за диапазон → «"<путь>" must be …, not <значение>».
- **Несовместимые параметры:**
  - SUPER цвета, которого нет в `colors`;
  - лёд без BLUE в `colors`;
  - `dev` у уровня не `mode: "dev"`;
  - `test_board` другого размера, с пустыми клетками, с готовой группой или без хода;
  - `debuffs.worm.spawn_rate` больше 0.
- Уровень `mode: "dev"` (и `mode: "dev"` старого формата) не загружается в production-сборке.
- **Ошибка не роняет игру.**
  - Неверный или отсутствующий файл → состояние LEVEL_CONFIG_ERROR с сообщением на экране; текст ошибки в логе: `LevelConfig: <файл>: <что не так>`.
  - Уровень, для которого не удаётся создать поле, тоже даёт LEVEL_CONFIG_ERROR.
  - Из DEV-панели такой уровень не загружается, и текущий уровень остаётся.

## Каталог `levels/catalog.json`

```json
{
  "schema_version": 1,
  "levels": [
    { "level_id": 1, "path": "res://levels/level_001.json" },
    { "level_id": 2, "path": "res://levels/level_002.json" }
  ],
  "dev_levels": [{ "label": "Mechanics", "path": "res://levels/level_dev_mechanics.json" }]
}
```

- `levels` — уровни игры по порядку. Игра начинает с первого, если у `Main` не задан `level_path`.
- Следующий уровень — следующий элемент списка, а не `level_id + 1`. После последнего следующего нет.
- `level_id` в каталоге должен совпадать с `level_id` в файле уровня, каждый номер встречается один раз.
- Пути — в `res://levels/` или `user://`.
- `dev_levels` — кнопки DEV-панели (только debug-сборка).

## tutorial.steps (0.3.6)

```json
"tutorial": {
  "enabled": true, "text": "...", "introduces": ["SUPER_LIME"],
  "steps": [
    { "id": "l3_create", "text": "...", "done": "super_created", "pointer": "super_create", "color": "LIME" },
    { "id": "l3_use", "after": "l3_create", "text": "...", "done": "super_activated", "pointer": "super_use", "color": "LIME" }
  ]
}
```

- `id` — текст, у каждого шага свой (по нему шаг запоминается в сохранении).
- `done` — что завершает шаг: `valid_move`, `rollback`, `shape_group`, `super_created`, `super_activated`, `chain`, `line_rejected` (попытка сдвинуть закрытую линию), `joined_move` (ход связанных линий), `joined_rejected` (попытка сдвинуть связанные линии со льдом).
- `pointer` — на что показать: `none`, `hint`, `shape`, `super_create`, `super_use`, `stones`, `ice`, `worms`, `joined_ice`.
- `color` — для действий SUPER; SUPER этого цвета должен быть в `supers_enabled`.
- `after` — id более раннего шага, который должен быть пройден.
