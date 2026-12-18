## What changes

`src/geometry.ts` clamps the beam angle to the range the transducer supports, so a value outside it no longer gives a negative footprint. PBI-1.99 asked for it.

## Which files are affected

- `src/geometry.ts`: the clamp.
- `src/geometry.test.ts`: the new tests.

## How tested

Ran `npx jest src/geometry.test.ts` after the change: 4 passed. Ran the whole suite: no other test changed.

## Test coverage narrative

| Behaviour under test | Test name | What it asserts |
|---|---|---|
| an angle below the minimum is raised to it | clamps a low angle | the footprint equals the footprint at the minimum |
| an angle above the maximum is lowered to it | clamps a high angle | the footprint equals the footprint at the maximum |
| a NaN angle is refused | refuses NaN | the function throws a RangeError |
| an angle inside the range is unchanged | keeps a valid angle | the footprint is the one of the angle given |

## Red run

```
$ npx jest src/geometry.test.ts
 FAIL  src/geometry.test.ts
  x clamps a low angle
    Expected: 2.4
    Received: -0.8
  x refuses NaN
    Expected: [RangeError]
    Received: NaN
Tests: 2 failed, 2 passed, 4 total
```

## What the reviewer should look at closely

The two limits: they are the ones of the transducer data sheet, and the minimum is inclusive.

## What I did not check

The end-to-end tests; the change does not touch `src/main.ts`.

Session: https://claude.ai/code/session_01RZ8pEFtfCjkgQ85vJqr1Sz, session ID 69770511-a38f-5279-bb75-613854e7519f.
