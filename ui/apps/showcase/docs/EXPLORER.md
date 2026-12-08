# Session explorer and structured output — version 0.4

Open `/sessions` to inspect four deterministic sample sessions: running, awaiting approval, failed, and complete. `/sessions/:id` has a reusable session list, identity header, execution timeline, event inspector, and structured output panel. These are fixtures; there is no harness transport or real process execution.

The list filters by text and execution status. Search covers issue, title, branch and worker. Each session has a direct URL. Selecting a timeline event updates the inspector and narrows output by correlation ID. Output text search and stdout/stderr filters intersect with that correlation; clearing the event restores all events without losing those filters. A no-results state is explicit. Scrolling away stops auto-follow; this is a display preference, not an execution pause. Input and output are escaped, with no ANSI/HTML execution and no stdin channel.

`/sessions/:id/output` downloads the matching fixture rows as NDJSON, preserving IDs, timestamp, channel, text and event correlation. The download uses the same filter function as the view. Unknown sessions return 404. NDJSON is a convenient export contract, not a claim that a real agent emits this exact format.

New functions in `LiveforgeWeb.ExplorerComponents`:

```heex
<.session_list id="sessions" sessions={@sessions} selected_id={@session.id}/>
<.output_controls id="output" lines={@output_lines}
  query={@output_query} channel={@channel}
  event_id={@correlated_event} on_filter="filter_output"/>
```

The owning LiveView controls filtering, correlation, and data retention. The component does not subscribe to a harness or allocate a process per row. Fixture output is bounded and small; batching, backpressure, stream retention, pagination and recovery cursors are still required for real high-volume agent output. Session statuses/outcomes are represented consistently in their fixture events and output. No production auth or persistent event store is included.

Both new components have PhoenixStorybook stories and catalog variations, including empty states. The inventory contains 12 component prototypes, two composed prototypes, nine planned entries, and zero production-ready claims. Native Storybook has 14 entries. The session explorer is a separate composed route and is reachable from the session-list specimen; the Storybook session example remains a focused header/timeline/inspector demonstration.

Validation: 20 tests pass. They cover query intersections, identity-specific routes, event correlation, filtering without losing state, unknown records, exact NDJSON row selection/content type/filename, coherent completed-session output, all catalog variations and all Storybook entries. Actual HTTP requests to the explorer, export endpoint, Storybook and scoped CSS passed. Browser tests are supplied but remain unexecuted successfully; no screenshot, responsive-layout, focus or visual-regression claims are made.

Next priorities: real harness adapter and durable event history, file/diff/artifact review, then supported intervention controls. Preserve the separation between operator messages, approval answers, process stdin and raw output.
