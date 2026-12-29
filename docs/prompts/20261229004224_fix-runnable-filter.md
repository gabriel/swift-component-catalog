# User request

Runnable filter is not correct

## Clarification

It hides models that can run with a shorter context or 8-bit cache

## Delegated PR monitoring

> Monitor the ready PR on gabriel/swift-component-catalog branch codex/fix-runnable-filter from /Users/local/projects/components-runnable through all automatic checks. Diagnose failures, coordinate with me before editing so I can repin downstream, fix change-related failures, commit, push and recheck any new head. No merges, app launches or local GUI tests. Report the tested SHA, results, run links and blockers. This prompt is logged.

## CI fixture correction

> Component run 52484146458 failed only in testRunnableRequiresRoomForWeightsAndTheSmallestChatCache. The synthetic Decision row is CPU-only so its budget on the Metal-limited fixture is 24 GiB, exceeding the 19 GiB requirement. I propose increasing only the Decision fixture cache to 8 GiB so the 25 GiB reference exceeds both budgets and the test detects any improper chat scaling. Please confirm before I edit and push.

> Please make that Decision fixture correction, append your proposed change and this response to the shared component prompt log, push and monitor again. Send the new SHA when pushed.

## Merge request

> Merge all three PRs

## Pre-merge checks

> Recheck gabriel/swift-component-catalog #19 after the merge request log update in /Users/local/projects/components-runnable. Monitor all automatic checks on the new head through completion and report the SHA and results. Coordinate with me before any edits, fix change-related failures, commit, push and recheck. No merges, app launches or local tests. This prompt is logged.

## Checks after integrating model grouping

> Recheck gabriel/swift-component-catalog #19 after integrating the model grouping changes in /Users/local/projects/components-runnable. Monitor the new head through all automatic checks. Coordinate before editing, fix change-related failures, commit, push and recheck. No merges, local launches or local tests. Report the SHA, results and blockers. This prompt is logged.
