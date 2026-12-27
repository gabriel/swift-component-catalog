# Local model families and capability ranking

## User request

> Allow model families to be collapsed (e.g. hide all Qwen).
> Also allow us to go into a model family and view only that model.
> Also can we break out size and version and make that sortable.
>
> E.g.
>
> Qwen4 35B-A3B .. would be Family "Qwen", Version "4", Size "35B", Active "3B"  and whatever IQ_1 vs IQ_3 and XXS vs M.
>
> Also lets score EVERY model with how capable it is. Use semi-analysis metrics if possible.
> Add a score column and make it sortable, it should be default so we show best models first.

## Delegated prompt for GPT-6 Luna

> Monitor the ready PR for gabriel/swift-component-catalog branch codex/model-family-capability-ranking. Work only in /Users/gabe/.codex/worktrees/0185/swift-component-catalog. Verify every automatic job on the latest head through completion. Diagnose failures and coordinate with me before editing. Fix failures caused by this change, commit and push any necessary corrections and recheck each updated head until green. No merges, deploys, model downloads, app launches or local GUI tests. Report the PR, SHA, results, run links and blockers. This prompt is logged in docs/prompts/20261227102921_model-family-capability-ranking.md.

## User follow-up

> are there any good benchmarska and scoring for local models on consumer hardware (like Qwen 4?) find the best one and use that.. maybe check&#x20;
>
> - **llm-bench.io**

## Delegated benchmark follow-up for GPT-6 Luna

> Recheck all automatic jobs after the consumer benchmark update on the latest head of gabriel/swift-component-catalog#6 as GPT-6 Luna, working only in /Users/gabe/.codex/worktrees/0185/swift-component-catalog. Keep watching through completion, including if runner-ci is offline. Use longer intervals while blocked and report only meaningful status changes. Diagnose failures, coordinate before editing, fix regressions from this change, commit and push corrections, then recheck any updated head. No local tests, launches, downloads of models, runner changes, merges or deployment. Report the SHA and run links. This follow-up is logged in docs/prompts/20261227102921_model-family-capability-ranking.md.
