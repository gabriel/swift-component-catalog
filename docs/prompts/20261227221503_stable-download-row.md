# Keep the expanded model row steady during downloads

## User request

> The row resizes a lot on download as lines are added and removed making the height change.. don't have the height change so much (maybe only once when progress + labels are shown

The screenshot shows a model downloading in Hancho’s expanded Local Models row.

## Delegated PR monitoring

> Monitor the gabriel/swift-component-catalog PR on stabilize-download-row in /Users/local/projects/hancho-download-components through all automatic checks. Diagnose and fix any change-related failures, coordinating with me before edits, then commit, push and recheck any updated head. Do not merge, launch apps or run GUI tests locally. Report the final SHA, check results and run link. This prompt is logged.

## User follow-up

> hide and show on > icon doesn't give a correct row height? something is wrong... is this an AppKit bug?

The screenshot shows a reopened detail row clipped to one line under the installed model.

## Delegated PR monitoring

> Recheck gabriel/swift-component-catalog PR #9 on the new disclosure fix. Monitor all automatic checks, coordinate before edits, fix any change-related failures, push and monitor again. Do not merge, launch apps or run GUI tests locally. Report the SHA and results. This prompt is logged.

## User follow-up

> For "Families" view, show a tree... it should go...
>
> Family -> Version -> List
>
> So Qwen -> 4.x -> all qwen4 models
>
> Change the UI to be more like a tree view it it isn't already.

## Delegated PR monitoring

> Monitor the new Families tree revision of gabriel/swift-component-catalog PR #9 through all automatic checks. Diagnose and fix any change-related failures, coordinating with me before edits, then commit, push and recheck any updated head. Do not merge, launch apps or run tests locally. Report the SHA, run link and results. This prompt is logged.

## User follow-up

> Normalize all the names and use that name as the primary display name... this is us "correcting" misnamed or names without enough info to disambiguate...
>
> Family Name Version Size (Active-Quant-Variant)
> (Name and Version are optional, Version can be semver)
>
> Qwen 4 35B (3B-IQ3-XXS)
> Muse Glimmer 30B (30B-Q4_K-M)
> Muse Glimmer 1.5 30B (30B-Q4_K-M)
>
> Does this make sense. Fix this in model catalog repo

## User follow-up

> Also remove the approx symbol on score

## Delegated PR monitoring

> Monitor the model names and numeric scores revision of gabriel/swift-component-catalog PR #9 through all automatic checks. Diagnose and fix any change-related failures, coordinating with me before edits, then commit, push and recheck any updated head. Do not merge, launch apps or run tests locally. Report the SHA, run link and results. This prompt is logged.

## Delegated checks for the imported model label fix

> Monitor the imported model label fix on gabriel/swift-component-catalog PR #9 again through all checks, including all Mac tests. Coordinate before edits, fix any change-related failures, commit and push and recheck any new head. Do not merge or launch apps or tests locally. Report the final SHA, run link and results. This prompt is logged.

## Delegated checks for restoring family disclosure

> Monitor the family disclosure restoration fix on gabriel/swift-component-catalog PR #9 again through all checks, including all Mac tests. Coordinate before edits, fix any change-related failures, commit and push and recheck any new head. Do not merge or launch apps or tests locally. Report the final SHA, run link and results. This prompt is logged.


## User follow-up

> Merge all four PRs in dependency order and make sure the pins are updated.

## Delegated PR monitoring

> Monitor the updated merged dependency pins on gabriel/swift-component-catalog PR #9 through all PR checks. Report success promptly so I can merge. If checks fail, coordinate fixes with me before editing, commit and push any needed fixes and recheck. Do not merge, run local app tests or launch apps. This prompt is logged.

## User follow-up

> Muse Glimmer has 12.5G est mem usage, but says "Low Memory".. I think Low Memory should be reserved for much titghter memory situatiojns

## Delegated PR monitoring

> Monitor the new memory warning on gabriel/swift-component-catalog PR #9 through all PR checks. Report success promptly so I can merge. If checks fail, coordinate fixes with me before editing, commit and push any needed fixes and recheck. Do not merge, run local app tests or launch apps. This prompt is logged.
