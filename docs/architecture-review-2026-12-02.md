# Architecture review, 2026-12-02 (end of M1)

The code is small and clear: 2,855 lines, no file over 230 lines, no drifted copies, and the logic that tests need already lives in `GrabKit`. Nothing needs a refactor on its own. One thing is worth shaping before M2 adds bulk downloads.

## A queue that decides what starts next  [Strong]

Files: Sources/Grab/Engine.swift, Sources/Grab/Models.swift (`startDownloadFromComposer`, `retry`)
Signal: before a big feature. M2 needs "never more than N at once", pause, and "retry failed".
Problem: `DownloadEngine.start` runs a download at once. Two callers (`startDownloadFromComposer`, `retry`) each decide to start it. With limits, each would have to count running downloads, so the rule would live in several places.
Proposal: a pure type in GrabKit that holds the rule, and the engine asks it what to start.

```swift
public struct QueuePlanner {
    public init(limit: Int)
    /// The ids to start now, in order, given each download's state and whether the queue is paused.
    public func next(states: [(id: UUID, state: DownloadState)], paused: Bool) -> [UUID]
}
```

Callers only mark a download `queued`. The engine runs `planner.next` after every change (a download ends, the limit changes, Resume).
Benefits: the limit, order, and pause rules sit in one place and have unit tests without a process or a window. Callers shrink to "mark queued".
Proof of same behavior: the 25 self-test checks from M1 still pass (one download at a time behaves as before with a limit of 1 to 4), plus new planner tests.
Plan: done inside S-012 (run a few at once): add `QueuePlanner` and its tests first, then move `start` calls behind it.

## Top recommendation

Do the queue planner as part of S-012. It is the only change that M2 needs from the structure.

## Considered, not recommended

- Splitting `AppModel` (180 lines): small, no god model yet.
- A protocol for `DownloadEngine` so tests can swap it: the fake tools already act as the test adapter at the process boundary, which is the right seam.
- A separate package for `ToolsManager`: one caller, no reason.
