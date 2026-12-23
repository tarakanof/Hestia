# Chores for a child: owner guide

A child's person page (big & simple layout) turns their to-do list into
chores: each tick fills a progress bar, and ticking the last open chore shows
a short celebration (a still card when Reduce Motion is on). The panel shows
only each chore's **name**; the schedule line below is never shown on it.

Chores live on the member's own **Local To-do** list (for Даша, `todo.dasha`)
and only repeating chores go there. One-off items go on Семья (`todo.semia`).
Hestia resets nothing: a Home Assistant automation reopens done chores.

## Add a chore

1. Open the Home Assistant app and go to **To-do lists**.
2. Open Даша's list.
3. Tap **+** (add item) and type the chore's name, e.g. `Покормить кота`.
4. Tap the new item to open it.
5. In **Description**, type its schedule line (see below). Leave it empty for
   every day.
6. Tap **Save**. The chore shows on the panel at once.

## The four kinds of schedule

| Kind | Description line | Examples |
|---|---|---|
| Every day | empty, `каждый день` or `ежедневно` | `каждый день` |
| Some weekdays | `пн вт ср чт пт сб вс`, any mix | `сб`, `пн ср пт` |
| Once a week | `раз в неделю`: reopens on Monday, stays until done | `раз в неделю` |
| Day of the month | `N числа` | `1 числа` |

"Every N days" is not supported.

## What reopens the chores

Every day at 04:00 the automation **«Даша: chores come back (Hestia)»**
reopens the done chores due that day. Find it in Home Assistant under
**Settings › Automations & scenes › «Даша: chores come back (Hestia)»**
(`automation.dasha_chores_come_back_hestia`). It never closes, hides or
deletes anything, so a chore nobody ticked stays on the page until someone
does.

## The progress bar

The bar shows done ÷ all items on the list, so a chore done earlier in its
week counts as done until HA reopens it. On Frame's Home the card is **Дела на
неделю** and says the same as a count, «1/3», in place of the bar. It always
holds the list as it is now: looking at another week says «Текущая неделя».

## Stars toward a goal

Each chore ticked earns one star, and stars add up over days toward one
reward a parent sets, such as «Кино» for 20 stars (#65). Her chores card shows
the stars in gold: the count over the goal, the reward, a bar, and how many
she earned today. Once she reaches the goal, a card in her colour says «Цель
достигнута: Кино!»; ticking the chore that gets her there also plays the
celebration. Stars keep counting past the goal until a parent gives the reward.

Home Assistant keeps the stars in four helpers, named after her list
(`todo.dasha`):

| Helper | Entity | What it holds |
|---|---|---|
| «Даша: звёзды» | `counter.dasha_stars` | the stars banked so far |
| «Даша: цель (звёзд)» | `input_number.dasha_star_goal` | how many stars the reward needs |
| «Даша: награда» | `input_text.dasha_star_reward` | the reward's name (may be empty) |
| «Даша: награда выдана» | `input_button.dasha_reward_given` | pressed when the reward is given |

Without the counter and the goal, the panel shows no stars. Another child
gets stars by adding the same four helpers with their list's name, e.g.
`counter.misha_stars` for `todo.misha`, and copies of both automations for
their list.

### How stars are counted

- A chore ticked today shows as a star on the panel at once, wherever it was
  ticked (panel or phone). Unticking it today takes the star back.
- Every day at 04:00, before reopening chores, the automation «Даша: chores
  come back (Hestia)» adds the chores completed since 04:00 the day before to
  «Даша: звёзды». A chore ticked on an earlier day keeps its star even if it
  is unticked later.
- Pressing «Даша: награда выдана» starts the count again: today's stars from
  before the press were part of the reward, so they don't show again and are
  not banked at 04:00.
- If Home Assistant is down at 04:00, that day's stars are not banked.

### Set the goal and the reward

1. Open the Home Assistant app and go to **Settings › Devices & services ›
   Helpers**.
2. Tap «Даша: цель (звёзд)», type the number of stars, e.g. `20`, and press
   Return.
3. Tap «Даша: награда», type the reward, e.g. `Кино`, and press Return.
   The panel shows both at once.

### After the reward is given

1. In **Settings › Devices & services › Helpers**, tap «Даша: награда выдана».
2. Tap **Press**. The automation «Даша: награда выдана (Hestia)» sets
   «Даша: звёзды» to 0, and the panel shows `0 / 20` at once.
3. Change the goal and the reward then if the next reward is different.

Use the button rather than resetting «Даша: звёзды» by hand: a hand reset
leaves today's stars on the panel, and 04:00 banks them again.
