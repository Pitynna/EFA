# Комплект автора контента EFA

Краткая шпаргалка, какие объекты и поля менять автору при создании своих карт, предметов, заданий, модулей и рецептов, и как быстро всё проверить.

## 1. Маркеры на карте рейда (`.dmm`)

Рабочие примеры: `maps/efa/test_raid.dmm` и `maps/efa/combat_probe.dmm`.

| Объект | Назначение |
|---|---|
| `/obj/effect/efa_raid_spawn` | Точка появления отряда при входе в рейд. |
| `/obj/effect/efa_extract_zone` + `/area/efa_raid_extract` | Гарантированный выход (5 сек отсчёта). |
| `/obj/structure/efa_conditional_exit_switch` | Рубильник, открывающий условный выход в текущей копии рейда. |
| `/obj/effect/efa_conditional_extract_zone` | Зона условного выхода (красная пока закрыта, зелёная после включения рубильника). |
| `/obj/effect/efa_loot_marker` | Точка видимой добычи в мире. |
| `/obj/structure/efa_loot_container` | Шкаф с постепенным индивидуальным обыском. |
| `/obj/effect/efa_quest_marker` | Точка персональной квестовой находки (журнал). |
| `/obj/effect/efa_scav_spawn_calm` / `_aggressive` | Точки появления спокойного и агрессивного дикого. |
| `/obj/effect/efa_boss_poi_spawn` | Точка возможного появления босса («Комендант полигона») и двух охранников свиты со снимаемым снаряжением. |
| `/obj/structure/efa_low_cover` | Низкое укрытие (стоя видно поверх, лёжа обзор закрыт). |
| `/obj/structure/efa_weather_switch` | Тестовый пульт погоды (`Ясно / Дождь / Туман / Ночь`). |

Проверка любой новой карты перед запуском:
```powershell
python -m tools.maplint.source maps/efa/<имя_карты>.dmm
```

## 2. Предметы (`modular_efa/code/item_catalog.dm`)

Создайте подтип `/datum/efa_item_def/<id>`:
- `type_id` — стабильный внутренний ключ (не менять после появления в БД!).
- `display_name` — русское название (можно менять свободно, сохранённые вещи не сломаются).
- `grid_w`, `grid_h` — внешние размеры в клетках.
- `inner_w`, `inner_h` — внутренняя сетка (если это контейнер).
- `allow_nested_filled` — `TRUE` для разгрузок, `FALSE` для рюкзаков.

## 3. Торговец Завхоз и задания (`modular_efa/code/progression.dm`)

- Задания задаются в `GLOB.efa_quest_defs`: редактируйте `title`, `full_dialogue` (полный рассказ при выдаче), `brief` (краткая запись в журнале), `required_quest_item`, `reward_rubles`, `reward_item_type`, `unlock_offer`.
- Товары магазина задаются в `GLOB.efa_trader_offers`: редактируйте `name`, `price`, `qty`, `requires_unlock`.

## 4. Оружейные модули и конфликты (`modular_efa/code/progression.dm`)

- Модули задаются в `GLOB.efa_weapon_mod_defs`: `name`, `slot`, `conflicts_with`, `conflict_reason`, `ergo_delta`, `recoil_delta`, `accuracy_delta`.

## 5. Проверка после правок

```powershell
$env:DM_EXE = 'E:\BYOND\bin\dm.exe'
.\bin\build.cmd
```
Ожидаемый результат: `0 errors, 0 warnings` и успешная сборка `webpack`.
