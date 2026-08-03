# switchyard.nvim — дизайн

**Дата:** 2026-08-03
**Статус:** затверджено, готово до планування реалізації
**Репозиторій:** `~/projects/switchyard.nvim` (окремий проєкт, публікується на GitHub)

## Проблема

Зараз сесії AI-агентів і git worktree живуть окремо. `claudecode.nvim` (`<leader>a*`)
відкриває термінал у поточному каталозі; `worktrees.nvim` (`<leader>gw*`) перемикає
worktree через Snacks picker. Між ними немає зв'язку, хоча фізично він є: worktree лежать
у `<repo>/.claude/worktrees/<branch>`, і кожен отримує власну папку сесій
`~/.claude/projects/<slug>/`, де slug — це шлях worktree із заміною `/` на `-`.

Наслідок: щоб повернутись до роботи, треба вручну згадати який worktree, перейти в нього,
відкрити термінал, знайти потрібну сесію у безконтекстному списку `--resume`. Після
переходу залежні плагіни (neo-tree, LSP, lazygit) лишаються з попереднім коренем.

## Що робить switchyard

Один picker, який показує worktree репозиторію разом із AI-сесіями в них, дає перейти в
будь-який з повною заміною робочої області і безпечно видалити worktree.

**Поза scope v1:** запуск і оркестрація агентів, моніторинг «хто зараз працює»,
merge/PR-флоу, LLM-генеровані перекази сесій.

## Модель даних

Рядок у picker'і — **worktree**; сесії — його атрибут. Головний репозиторій теж рядок.
Другий рівень (`<C-s>`) розгортає список сесій конкретного worktree.

Причина: worktree — це те, між чим користувач фізично перемикається, і його стан
(гілка, брудність, розбіжність із базою) визначає що робити далі. Сесія без worktree
не має сенсу — resume завжди відбувається всередині якогось каталогу.

## Модулі

```
lua/switchyard/
  init.lua        setup(), config, :Switchyard, keymaps
  git.lua         виявлення worktree + git-статус
  providers/
    init.lua      реєстр, інтерфейс провайдера
    claude.lua    ~/.claude/projects: пошук, парсинг, resume
  recap.lua       евристичний recap із даних провайдера
  switch.lua      заміна робочої області
  actions.lua     create / delete зі звітом-підтвердженням
  picker.lua      snacks.picker: рівень worktree + рівень сесій
```

Межі відповідальності:

- `git.lua` і `providers/claude.lua` — чисті функції над процесами й файлами, нічого не
  знають про UI. Тестуються фікстурами.
- `picker.lua` нічого не знає про формат jsonl — споживає `SwitchyardSession`.
- `switch.lua` не знає про AI взагалі — приймає шлях і замінює робочу область.
- `recap.lua` перетворює `SwitchyardSession` на масив рядків для preview.

## Інтерфейс провайдера

v1 має одну реалізацію (`claude`), але за інтерфейсом — щоб додати `opencode`/`codex`
означало додати один файл.

```lua
---@class SwitchyardProvider
---@field name string
---@field sessions_for fun(cwd: string, cb: fun(sessions: SwitchyardSession[]))  -- асинхронно
---@field resume_cmd fun(session: SwitchyardSession): string[]

---@class SwitchyardSession
---@field id string           -- 16761fd2-b62e-4b0e-ac98-b8e52a67e1a6
---@field provider string     -- "claude"
---@field path string         -- шлях до jsonl
---@field mtime integer
---@field title string?       -- aiTitle: LLM-заголовок від самого агента
---@field first_prompt string?
---@field last_prompt string?
---@field message_count integer
---@field duration_sec integer?
---@field files string[]      -- файли, торкнуті через tool_use Edit/Write
---@field version string?     -- версія агента з system-рядка
```

### Реалізація claude-провайдера

Мапінг `cwd` → папка сесій: узяти абсолютний шлях і замінити кожен `/` **та кожну `.`**
на `-`. Приклад:

```
/home/werdin/projects/api/.claude/worktrees/feat-289
→ -home-werdin-projects-api--claude-worktrees-feat-289
```

Подвійний дефіс перед `claude` виникає саме через `.` — правило «тільки `/`» дає хибний
шлях. Перевірено емпірично на 14 папках.

**Не покладатись на `cwd` всередині jsonl.** Сесія може початись у головному репо, потім
перейти у щойно створений worktree — файл лежатиме в папці *останнього* cwd, а перші
`system`-записи нестимуть старий шлях. Заміряно: сесія `feat-295` має 4 записи з
`/…/api` і 30 із `/…/worktrees/feat-295`. Тому джерело істини — **ім'я папки**, яке
ми обчислюємо зі шляху worktree; `cwd` усередині файлу ігноруємо.

Формат jsonl (перевірено на Claude Code 2.1.214):

- `type:"ai-title"` — поле `aiTitle`, LLM-згенерований заголовок сесії, який Claude Code
  пише сам. Переписується по ходу розмови, тож брати **останній** запис. Це головний
  рядок recap і він дістається безкоштовно.
- `type:"system"` — містить `cwd`, `gitBranch`, `timestamp`, `version`
- `type:"user"` — перший непорожній непсевдо-промпт дає `first_prompt`
- `type:"last-prompt"` — поле `lastPrompt`, останній запис дає `last_prompt`
- `type:"assistant"` — рахуємо для `message_count`, всередині шукаємо `tool_use` з
  `Edit`/`Write` для `files`
- `type:"summary"` **більше не пишеться** у 2.1.x

Рядок `※ recap:`, який Claude Code показує в UI, у jsonl **не зберігається** — це рендер
кінцевого підсумку ходу, не персистентний запис. Розраховувати на нього не можна.

`aiTitle` покриває приблизно 78% сесій (заміряно на 40 останніх): короткі сесії його не
встигають отримати. Для решти заголовком стає обрізаний `first_prompt`.

Парсинг лінивий: файли бувають по 1 МБ. Рядки пре-фільтруються `string.find` за
типом перед `vim.json.decode`; парситься тільки сесія, яка зараз у preview; результат
кешується за парою `mtime + size`. Читання і парсинг — асинхронні, preview дорисовується
коли дані готові.

## Заміна робочої області

Перехід у worktree — це повна заміна робочої області, а не просто `:cd`. Причина: шляхи
worktree відрізняються від головного репо одним сегментом, тож змішаний буферлист веде
до редагування не того файлу.

```
1. User SwitchyardLeavePre         -- хук для чужих плагінів
2. require("persistence").save()
3. закрити всі буфери та термінали
4. vim.cmd.cd(target)
5. require("persistence").load()
6. LSP: зупинити клієнтів (піднімуться з новим root_dir на BufReadPost)
7. neo-tree: set_root / refresh
8. User SwitchyardEnter            -- lualine, tabby, lazygit підхоплюють
```

`persistence.current()` виводить ім'я файлу сесії з `vim.fn.getcwd()` при кожному
виклику. Тому save до `cd` і load після `cd` самі собою дають окрему сесію на кожен
worktree — патчити persistence не потрібно.

Крок 3 блокуючий: незбережені буфери — єдиний спосіб втратити роботу при переході.
Показуємо діалог; скасування перериває перехід і лишає робочу область недоторканою.

Очікувана затримка переходу — 300–500 мс, майже вся на відновленні сесії.

## Дані для рядка та preview

`git.lua` збирає стан асинхронно через `vim.system`:

- `git worktree list --porcelain` — список worktree, гілки, detached-стан
- `git status --porcelain=v2 --branch` на кожен — брудність і ahead/behind одним викликом
- `git diff --shortstat` проти бази — статистика змін

Git-стан збирається наново на кожне відкриття picker'а — кешу тут немає навмисно.
Worktree небагато (одиниці), виклики паралельні й асинхронні, а кеш із TTL показував би
застарілу брудність одразу після коміту. Кешуються лише розпарсені сесії (за `mtime` і
розміром файлу), бо там мегабайтні jsonl.

Рядок списку: `● feat/289-widget-refund  2 сесії · △2 ▼1`

Preview: назва worktree, гілка й розбіжність із базою, статистика змін, далі список сесій
із recap на кожну.

Recap однієї сесії:

```
▸ Плагін nvim для управління сесіями AI          ← aiTitle (фолбек: first_prompt)
  claude 2.1.214 · 32 повідомлення · 1г 20хв · 2 год тому
  зупинились на: «перевір тести ще раз»          ← last_prompt
  файли: Order.php RefundTest.php WidgetController.php +1
```

Заголовок несе зміст, `last_prompt` відповідає на «де я зупинився», список файлів дає
прив'язку до коду. Усе це вже лежить у jsonl — жодних викликів LLM.

## Дії picker'а

| Клавіша | Дія |
|---|---|
| `<CR>` | перейти в worktree (заміна робочої області) |
| `<C-s>` | розгорнути список сесій цього worktree |
| `<C-n>` | створити worktree з гілки (prompt на назву) |
| `<C-d>` | видалити worktree — звіт про втрати + підтвердження |
| `<C-y>` | скопіювати шлях |

У списку сесій `<CR>` переходить у worktree **і** відкриває термінал з
`claude --resume <id>`.

### Видалення

Одна дія на рівні worktree. Перед виконанням показує звіт: незакомічені зміни,
незмерджені комітти, чи злито в базу, скільки сесій знайдено. Сесії в
`~/.claude/projects` **не видаляються** — історія розмов лишається.

Виклик `git worktree remove` без `--force`, тож git сам заблокує брудний worktree;
звіт лише робить наслідки видимими наперед. Видалення гілки — окреме підтвердження
в тому ж діалозі.

## UI

Жорстка залежність від `snacks.nvim` — це вже основний picker у конфізі, він дає
найкращий preview API і найменше коду. Абстракція над telescope/fzf-lua не робиться.

## Інтеграція з nixos-config

Замінює `home/werdin/programs/nvim/lua/plugins/git-worktree.lua`: `worktrees.nvim`
прибирається, `<leader>gw` стає точкою входу в switchyard. Шлях worktree лишається
`.claude/worktrees` — існуючі worktree й папки сесій продовжують працювати.

Розробка через `dev = true` на `~/projects/switchyard.nvim`; після публікації —
звичайний lazy-spec на GitHub-репозиторій.

`claudecode.nvim` і група `<leader>a*` лишаються без змін — switchyard їх не заміняє.

## Тести

`plenary.nvim` у busted-стилі, на чистих модулях із фікстурами:

- парсинг виводу `git worktree list --porcelain`
- парсинг `git status --porcelain=v2 --branch` (брудність, ahead/behind)
- слаг `cwd` → папка проєкту, включно з worktree-шляхами
- парсинг jsonl на зрізаних фікстурах (порожня сесія, сесія без `ai-title`, сесія без
  `last-prompt`, сесія з мультимодальним контентом, кілька `ai-title` поспіль)
- формування recap із `SwitchyardSession`

`switch.lua` і `picker.lua` перевіряються вручну — вони є інтеграцією з Neovim і
чужими плагінами, юніт-тести дали б хибну впевненість.
