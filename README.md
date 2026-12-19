# ChaosChess

Игра-шахматы с супер-изменёнными правилами.

## Идеи для режимов
- [ ] Классические шахматы + модификаторы
- [ ] Новые фигуры / способности
- [ ] Изменённая доска (размеры, форма)
- [ ] Хаос-режимы: случайные события, телепорты, двойные ходы

## Структура
- `game/` — проект Godot 4.8 (`project.godot`, `scenes/main.tscn`)
- `models/white/`, `models/black/` — фигуры: `.glb`, `.png` (превью), `.blend`
- `models/board/` — доска: `board.glb`, `.blend`, превью `board.png` / `board_top.png`
- `models/src/` — исходники Sculta-Pipe (`.sculta`)

## Модели
Клетка доски 40×40 мм (основание фигур 28 мм), доска 364×364×14.4 мм.
Высота всех фигур — 50 мм (было 42–61.5, выровнено масштабом по Z).
Белые — ivory, чёрные — ebony.
Исходники всех фигур — `models/src/{pawn,rook,bishop,knight,queen,king}.sculta`
(белый вариант; для чёрного заменить `mat("ivory", ...)` на `mat("ebony", color=(0.11,0.10,0.09), roughness=0.3)`).
Пересборка: `sculta eval --strict --out out.glb --render out.png --size 512 --view iso models/src/<имя>.sculta`.

## Запуск
Открыть проект в Godot 4.8: `godot --path game -e` (файл `game/project.godot`).
Запустить игру: `godot --path game`.
Рендерер — `gl_compatibility` (так же, как в 5D Chess).