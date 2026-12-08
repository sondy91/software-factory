# Factory directories and settings

The prototype exposes four pages under the existing Factory navigation.

| Route | What to try |
| --- | --- |
| `/factory/runs?selected=1869` | Select a run, sort by start time or duration, change the scope to Live, and open the session observation view. |
| `/factory/tasks?view=board` | Use the same task collection and filters in Board and List. Select a card or row to inspect the task and follow its run link. |
| `/factory/agents?selected=worker-1` | Filter by role and status, inspect the latest assignment, and open its run or session. |
| `/factory/settings` | Edit local settings, validate and save or discard changes, view example integration statuses, and change the accent. |

Directory selection, filters, sort, and view mode live in the URL. Changing filters clears selection. A record outside the filtered results has no detail pane. Board and List preserve an eligible selected task. Below 700px, selecting a record with a back path displays its details at full width, with a link that restores the results and their filters.

The four demo runs reference existing session IDs. Their detail views show recent events from the same fixtures as the session observation screen. Live filters to fixture runs that are running or waiting for input. Real run updates, provider management, and durable settings require integration with the consuming application. Settings save and discard are scoped to the current LiveView. Theme preferences use the existing browser storage.

The component gallery and Storybook include record browsing, detail, worker identity, recent activity, view switch, task table, board, settings section, setting row, and integration status. Component callers supply content, routes, and state. Task cards display reported statuses and use selection links. Session execution and provider credentials are outside the responsibilities of these components.

The offline preview includes snapshots for the new routes, selections, scope, sort, and board/list. Parameter entry and settings saves require the Phoenix application. Server tests exercise route rendering, selection and filter behavior, session links, and local validation. Responsive styles are present in the build, with browser interaction and layout verification pending.

Validation for 0.17: 206 ExUnit tests, 17 HTTP checks, and 357 rendered offline snapshots. Independent source review checked route correlations, URL state, event handling, and responsive CSS. Its integration status color finding was resolved with a semantic positive token in both themes.
