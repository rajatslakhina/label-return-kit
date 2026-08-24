# LabelReturnKit

**A risk figure computed from the labels that have come back is not a property of your system. It is a property of how long you waited.**

`LabelReturnKit` audits the gap between a decision and its verified outcome. It takes a log of
requests that were answered — some by policy, some admitted deliberately by an exploration channel
at a known probability — together with the verified outcomes that arrive later, out of order, and
incompletely, and it returns an interval rather than a number.

The interval's floor is the finding. It is not a conservative construction bolted on for safety: it
is exactly the figure a system produces by counting the labels it has and closing the books. Nobody
decides to treat an unreturned label as a clean one; it is what happens when the outstanding column
is left out of the arithmetic. Naming that figure as the *most optimistic value the evidence allows*
is the whole argument of this package.

Built to sit downstream of
[`ExplorationChannelKit`](https://github.com/rajatslakhina/exploration-channel-kit), which buys
labels a refusing gate can never produce on its own, and
[`CensoredFeedbackKit`](https://github.com/rajatslakhina/censored-feedback-kit), which prices what
those labels are worth. Those two admit traffic and record that it had a chance. This one asks what
came back.

## Why this is not just "wait longer"

The labels that arrive first are systematically the flattering ones. A clean outcome is confirmed
quickly — nobody escalates an answer that worked. A bad one surfaces through a complaint, a
retraction, or a downstream failure, and that takes far longer. So an early read is not a noisy
sample of the population; it is a clean sample of its best half.

That is the [delayed-feedback](https://arxiv.org/abs/2202.06472) problem as it appears in
conversion modelling, where an unconverted impression and a not-yet-converted impression are
indistinguishable in the log, and the
[selective-labels](https://cs.stanford.edu/~jure/pubs/contraction-kdd17.pdf) problem as it appears
in decision systems. Both come down to the same thing: the missing labels are missing for a reason
related to what they would have said.

## Architecture

![Architecture](Screenshots/architecture.svg)

| Type | Responsibility |
|---|---|
| `PendingAdmission` | A request answered but not yet verified. Carries the admission probability, the region, and the gate fingerprint — all fixed at admission, none reconstructable later. |
| `ReturnedLabel` | A verified outcome arriving for an earlier admission. Two-valued on purpose. |
| `ReturnLedger` | An `actor`. Matches returning labels to admissions and refuses four kinds it cannot place. |
| `LedgerSnapshot` | The ledger as of one tick, with nothing in it that had not happened yet. |
| `ReturnDiagnosis` | Whether the return process itself is fit to reweight: `noAdmissions`, `complete`, `selectiveByRegion`, `incomplete`. |
| `CorrectedRisk` | The bracket, the withheld-or-offered point estimate, and the Kish effective sample size. |
| `ReauditVerdict` | `holds` / `withdrawn` / `undetermined` — three arms, and the third is the one that earns the type. |
| `WaitCurve` | The same ledger read at a series of cutoffs, which is the only cheap way to see a figure move with the clock rather than the system. |
| `ExplorationReturnAudit` | Bridge target. Supplies a channel ledger the tick, the fingerprint and the depth band it does not record. |

### Four labels the ledger will not take

Every one of these would be silently accepted by a ledger matching on id alone, and each says
something different about the system upstream — a retry, a bookkeeping fault, a verifier running
behind a deploy, a clock that ran backwards. A boolean here would leave the operator with a count
and no cause.

- `unmatched` — a label for a request this ledger never admitted.
- `duplicate` — the first label stands; a verifier changing its mind must say so where the audit can see it.
- `staleGate` — the label names a threshold that has since moved. It labels a rule that no longer exists.
- `notAfterAdmission` — the label is dated at or before its own admission.

## Install

```swift
.package(url: "https://github.com/rajatslakhina/label-return-kit.git", from: "1.0.0")
```

```swift
.product(name: "LabelReturnKit", package: "label-return-kit")
.product(name: "LabelReturnExploration", package: "label-return-kit")  // exploration-channel-kit bridge
```

## Usage

```swift
let gate = GateFingerprint(identifier: "risk-gate", threshold: 0.30)

let ledger = try ReturnLedger(admissions: [
    PendingAdmission(id: "p0", region: "policy",   admissionProbability: 1.00,
                     admittedAt: LogicalTime(0), gate: gate),
    PendingAdmission(id: "e0", region: "explored", admissionProbability: 0.25,
                     admittedAt: LogicalTime(0), gate: gate)
])

await ledger.record(ReturnedLabel(id: "p0", outcome: .noLoss,
                                  returnedAt: LogicalTime(3), gate: gate))

let snapshot = await ledger.snapshot(asOf: LogicalTime(3))
guard let risk = CorrectedRisk.estimate(from: snapshot, selectivityTolerance: 0.15) else {
    return  // nothing admitted — reported rather than answered
}

risk.lower           // what closing the books right now would report
risk.upper           // what it would report if every outstanding label came back bad
risk.pointEstimate   // nil when the return process is itself selective

ReauditVerdict.reaudit(risk, alpha: 0.15)
```

## What the demo actually prints

![Demo output](Screenshots/demo-output.svg)

`swift run LabelReturnDemo`. Every figure below is real output, and every one is asserted by the
`READMEFigures` suite rather than pasted.

**B — one population, eight cutoffs.** Twenty-four turns the gate answered on its own plus eight
refusals an exploration channel admitted at one in four. Losses take nine ticks or more to verify;
clean answers take two to four.

```
  cutoff  back  out   floor   ceiling   width    point     diagnosis    verdict
  t1     0     32    0.0000  1.0000    1.0000   withheld  incomplete   undetermined
  t2     10    22    0.0000  0.6607    0.6607   0.0000    incomplete   undetermined
  t3     17    15    0.0000  0.5357    0.5357   withheld  selective    undetermined
  t4     26    6     0.0000  0.2679    0.2679   withheld  selective    undetermined
  t6     26    6     0.0000  0.2679    0.2679   withheld  selective    undetermined
  t9     27    5     0.0714  0.2679    0.1964   0.0889    incomplete   undetermined
  t10    28    4     0.1429  0.2679    0.1250   0.1633    incomplete   undetermined
  t12    32    0     0.2679  0.2679    0.0000   0.2679    complete     withdrawn
```

The floor moves from `0.0000` to `0.2679` and nothing about the system changed in between. At **t6,
with 26 of 32 labels in, it still reads `0.0000`** — a team quoting it there is 0.27 away from the
truth with 81% of its labels back.

**The point estimate is not the safer number.** At t2 it reads `0.0000` on ten returned labels, and
it is *offered* rather than withheld, because both regions are equally behind. The selectivity here
is by outcome, and outcome is the one thing you cannot stratify on — you would need the labels you
are missing in order to notice they are missing.

**The diagnosis column flickers**, and that is a limit rather than an artefact. The explored region
holds eight admissions, so its return rate moves in steps of 12.5% and crosses the 15% tolerance
repeatedly. Whether a point estimate is available is itself a function of when you looked. On
regions this small the check is a smoke alarm, not a measurement.

**C — the same audit while the channel is still admitting.** The ceiling goes `1.0000`, `0.3750`,
`0.5000`, `0.5714`, `0.6500` before it starts down: each new admission adds unlabelled weight faster
than returning labels remove it. The floor is still `0.0000` at t12, four ticks after B had settled.
At t30, with one admission outstanding, the bracket is still `0.0714` wide, and
`narrowsMonotonically` is `false` against B's `true`.

> **A channel that never stops exploring never converges.** Deciding to stop is a scheduling
> decision, not a statistical one, and this is where it shows up as a number.

**D — a real channel's spend, audited by depth.** An `ExplorationChannel` over 40 refusals admits 17
for `$0.0443` of a `$0.3000` budget. Verification has reached the shallow end and not the deep one.

```
  pooled return rate: 64.71%
    depth0(0.0000, 0.0800] -> 100.00%
    depth1(0.0800, 0.1600] -> 100.00%
    depth2(0.1600, ∞) -> 0.00%
  diagnosis: selective — depth2(0.1600, ∞) returns 0.00% against 64.71% pooled
  reading:   [0.2941, 0.6471] width 0.3529, point withheld, ESS 11.00
```

The channel's own ledger reports a labelled count and a spend and is content. Split by depth, the
same spend says what it could not: the deep band — the expensive labels, the only reason the region
was widened past the shallow end — has returned nothing. The point estimate is withheld rather than
computed, because reweighting what came back would be reweighting the cheap end of a band and
calling it the band.

## Design decisions worth arguing with

**Logical ticks, not wall clocks.** A wall clock makes every figure a function of the machine that
produced it. The package only ever compares two ticks, so it never needs to know whether one is an
hour or a deploy.

**The gate fingerprint rounds its threshold.** A rule is not a different rule for being one
floating-point ulp away from itself.

**`worstOffender` returns `nil` for "nobody is out of line", never for "there were no regions".**
The second case is unreachable by the time it is called, and an optional whose empty arm is
unreachable is one a coverage report will happily call exercised.

**The bridge collapses continuous loss to two values at the boundary, not inside a type.** A
partial-credit scale would carry the caller's uncertainty *about an outcome* in the same field the
package uses for uncertainty about *whether there is one*, and keeping those apart is the entire
job.

**An empty ledger returns `nil`, not an interval of zero width.** `[0, 0]` satisfies every budget
anybody could put to it, which is the exact shape of failure this package exists to catch.

## What this does not do

It cannot tell you *why* a label has not come back. The selectivity check reads regions, and regions
are observable; the censoring that matters most in the demo is by outcome, which is not. The package
is explicit that the bracket is always valid and the point estimate never is without an assumption
the package cannot check.

## Status

![Gates](Screenshots/gates.svg)

| Gate | Result |
|---|---|
| `swift build` | 0 warnings, 0 errors |
| `swift test` | **59 tests in 18 suites, 0 failures** |
| `llvm-cov report` | **100.00% regions, functions and lines** across all 16 library files (193 regions, 480 lines, 89 functions) |
| `swiftlint --strict` | **0 violations in 19 files** (SwiftLint 0.63.2, real binary) |
| Swift | 6.2.4, `StrictConcurrency` enabled on every target |

## License

MIT.
