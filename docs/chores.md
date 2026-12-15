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
week counts as done until HA reopens it.
