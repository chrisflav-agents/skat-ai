# The card play's stop: how long a world being solved runs on after it

`skat-league run --path DIR --leagues full --deals N --seed S`, one core (`taskset`), the weights of
`weights-v1`, skat-ai with `--verbose` and a low budget and stop so that the stop is reached often
(with the defaults, 4 s and 6.5 s, it is rare: none in 6 deals). "Before": the solver of
`main` (a world started before the stop is solved to its end); "after": the candidate cards of a world
are solved one at a time and the worker gives the world up at the stop. The "late" time is from the
stop to the end of the last solve still running (it competes with the next decision for the CPU).

| setting | version | card decisions with worlds | mean worlds | decisions stopped | late solves | mean late | max late |
|---|---|---|---|---|---|---|---|
| `--budget 1500 --stop 2000`, 8 deals, seed 7 | before | 364 | 29.66 | 42 | 2 | 616 ms | 752 ms |
| | after | 363 | 29.68 | 42 | 2 | 315 ms | 370 ms |
| `--budget 200 --stop 300`, 6 deals, seed 5 | before | 165 | 27.87 | 30 | 9 | 25 ms | 126 ms |
| | after | 164 | 28.49 | 24 | 16 | 13 ms | 28 ms |

(Both runs stopped by `timeout` before the end of the last deal; the same decisions were reached.)
With `--budget 200` many decisions have no solved world (the 200 ms pass while the worlds are
drawn): 64 of 228 in "after", now reported on stderr.
