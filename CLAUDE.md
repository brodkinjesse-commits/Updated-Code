# CLAUDE.md — Bond Ladder Decumulation Thesis (Hutchison & Brodkin)

Project context for future sessions. Read this before continuing work.

## Project overview

Master's/Honours thesis project (UCT, BUS4129H) for supervisor Emlyn Flint's topic **EF3**:
> "Dynamic Retirement Strategies for South Africa: Testing the Inflation-Linked Bond Ladder as a Decumulation Solution"

Authors: Greig Hutchison & Jesse Brodkin.

An R Monte Carlo model that tests a **dynamic ILB-ladder + ARVA decumulation strategy** for
South African retirees: buy a cash-flow-matched inflation-linked bond ladder to secure
near-term real income, hold equity for growth, review annually via a funded-ratio decision
matrix (extend / hold / repair / defend), and switch to ARVA drawdown once the ladder runs
out.

---

## Current state: the invariant rewrite is done

`Thesis.R` runs end-to-end, headless, under `Rscript`, and every accounting identity in the
model is now checked on every path in every month.

The previous version of this document opened by describing a working ILB migration. The
migration *was* working in the sense that it ran; it was not producing correct numbers. Five
separate defects were all the same mistake — **a REAL rand amount used where a NOMINAL one
belonged** — and every one of them was silent. Nothing crashed, no number looked absurd, and
the model produced a clean-looking distribution that was wrong by up to 1.8×.

All five are fixed, and `Functions/Invariants.R` now exists specifically so that class of
failure cannot recur silently. **Each of the five was re-introduced deliberately and confirmed
to be caught** — see "Proving the layer works" below.

### The five defects

| # | Where | What was wrong |
|---|---|---|
| 1 | `ILB_Indexation.R`, `ILB_Repricing.R` | The **index-ratio double count** — the root cause. Every deposit and every ladder mark was over-stated by the bond's own t0 index ratio (1.138 – 3.188 on this universe). Measured: the base-case ladder marked at **R6,127,443 against a purchase cost of R3,404,649 — 1.80×, at t0 itself**, before a single month of inflation. |
| 2 | `Dynamic_Ladder.R` | `extend_ilb_ladder()`'s `bond_cost` / `cash_top_up` came back in **t0-real** rands and were charged straight to nominal `EPort` and nominal cash. Every extension was cheaper than it really was, by a factor that grew with cumulative inflation (~1.4× by year 10 at 5%). |
| 3 | `Dynamic_Ladder.R` | `compute_funded_ratio()` was handed a **real** income as though it were the current nominal spend, understating the liability and biasing every review toward Extend & Harvest. |
| 4 | `Dynamic_Ladder.R`, `Decision_Matrix.R` | `current_income` **changed denomination mid-run** — see the next section, it is subtler than it looks. |
| 5 | `Thesis.R` | The bequeathment target was **nominal**. R1m at month 360 is R231,377 of today's money at 5% — the metric scored a 77% erosion of the retiree's stated goal as a success. |

Plus two smaller ones surfaced by building the checks: the cash account credited interest
**after** the month's flows while the selector credits it on the opening balance (an extra
month of interest on every flow), and the ARVA branch clamped `EPort` to zero rather than the
withdrawal, silently writing off a negative equity balance.

### Two more, found once the arithmetic was trustworthy

Fixing the units made two **policy** defects visible that the audit could never have caught —
the books balanced perfectly throughout. That division is the point: the invariant layer proves
the arithmetic, not that the strategy is sensible.

| # | Where | What |
|---|---|---|
| 6 | `Thesis.R` | **`inflation_rate` was 5% against a CPI series averaging 5.82%.** The model assumed one number and fed itself another, on the one parameter that sets the Fisher real rate on ladder cash *and* escalates the funded ratio's forward liability. The realised real cash rate was −0.74% against an assumed 0.00%, on 86.5% of paths. Since the cash solve is exactly binding (`min_balance = 0`), that drift alone put **308/1000 paths into overdraft**. Now 5.8%, with `check_inflation_assumption()` re-deriving the realised figure every run. |
| 7 | `ILB_Repricing.R`, `Dynamic_Ladder.R` | **`cash_top_up` was a requirement, not an increment.** `extend_ilb_ladder()` returned `fresh$cash_at_start` — the *full* opening balance its sub-ladder needs on its own start date — and the engine charged it to equity every year. Because the anchor often sits still for several consecutive extensions, the same bridge was funded three or four times. Sim 1 paid R155k, R165k, R179k and R186k of **real** rands across months 12/24/36/48, all solving from the same anchor (R202, month 88); across 25 paths the double-charge totalled R31.8m nominal. Equity was converted into idle cash earning −0.8% real. |

### Defect 4 in full — the one that is not what it looks like

An earlier version of this document recorded, as limitation 1, that "the real income gets a 5%
REAL raise every Extend year, compounding". **That was wrong** and has been removed. Tracing
the mechanic numerically:

`decision_matrix()`'s `current_income × (1 + inflation_rate)` on an Extend cancelled against
`income_reset_month`, which re-based the CPI indexation to 1 on every reset. The bump
*replaced* the year's indexation rather than stacking on it. With an Extend every year and
realized inflation of exactly 5%, the income actually **paid** stayed flat at R600,000 real
even while the logged `current_income` climbed to R804,057 — reading the logged variable
instead of the payment is what produced the false alarm.

The mechanic was only correct by coincidence, and failed in two ways that mattered:

- **Realized ≠ assumed inflation.** The reset substitutes the flat 5% assumption for whatever
  inflation actually happened. At 10% realized inflation the real income eroded from
  R600,000 to **R453,869** over seven years, with no Defend ever taken.
- **A gap between resets.** The reset discards all CPI accrued since the previous one. Hold
  for three years, then a single Extend: real income drops R600,000 → **R518,303**, a 14%
  real cut delivered by the decision labelled *"raise income"*.

The root was that `current_income` was **t0-real before the first decision fired and
reset-date-nominal after it**, while being consumed by two call sites wanting different things
(`extend_ilb_ladder()` wants t0-real; `compute_funded_ratio()` wants current-nominal).

**Both halves were removed together**, since neither makes sense without the other. See "The
income mechanic" below.

---

## The real-vs-nominal boundary — read this first

This is the concept the whole codebase is organised around, and the thing that went wrong five
times.

**The bond ladder is the only thing in real terms. Everything else is nominal.**

- `Functions/Bond Selection ILB.R` works *entirely* in real rands as at `start_date`. Its
  liability is a **level real income**, its prices are `market_price / index_ratio`, its
  cash-flow schedule is real, and its cash account earns a **Fisher-derived real rate**.
- `EPort`, the cash account, ARVA, the funded ratio, and every rand actually paid to the
  retiree are **nominal** throughout.
- The bridge: **a real rand at t0 IS a nominal rand at t0**, so `total_cost`, `cash_at_start`
  and `total_outlay` are used against `pot` with no conversion. Values at *future* dates must
  be translated.

### The conversion factor, and why the obvious one is wrong

`Bond Selection ILB.R` measures money in **ONE UNIT = R100 of START-DATE-INDEXED par**. Under
that convention a bond's quoted real flows (R*c*/2, R100) are **already denominated in t0
rands**, because the par they are struck off has already been grossed up by the t0 index ratio:

```
base par          = units * 100 / index_ratio(t0)
nominal flow at t = base par / 100 * quoted_flow * index_ratio(t)
                  = units * quoted_flow * index_ratio(t) / index_ratio(t0)
                  = units * quoted_flow * CPI(t) / CPI(t0)
```

So the conversion factor for the selector's own money is **`CPI(t)/CPI(t0)` — bond-independent
— and NOT the bond's index ratio `CPI(t)/base_cpi`.** Using the index ratio over-states every
converted amount by that bond's t0 ratio. That is exactly what three separate call sites did.

The index ratio is still the right number for **prices quoted per R100 of BASE par**
(`reprice_universe()`'s `market_price`) and, via the frozen `index_ratio_t0`, for converting
units to original par. **It is never the right number for converting the selector's rand
amounts.** Keep the two jobs apart.

There is now exactly **one** sanctioned crossing: **`real_to_nominal_factor()`** /
**`nominal_factor_matrix()`** in `Functions/ILB_Indexation.R`. Anything that crosses the
boundary any other way is a bug.

### The month convention, stated once

Two indexings coexist, and the relationship is fixed:

| | | |
|---|---|---|
| **elapsed month `k`** | 0-based | the **instant** `t0 %m+% months(k)`. `k = 0` IS t0. This is `ILB_Repricing.R`'s `month`. |
| **simulation month `m`** | 1-based | the **span** `[t0 + (m-1)mo, t0 + m mo)`. This is `Dynamic_Ladder.R`'s loop counter and the selector's `schedule$month`. |

**`k = m - 1`.** A month's valuation instant is its **start**, so everything happening "in
month m" — the annuity-due withdrawal, the annual review, an extension purchase, a coupon
credited — converts at the factor for elapsed month `m-1`. This is why the engine calls
`reprice_ladder(month = k)` and not `month = m`; the old code passed `m`, pricing a month late.

Cash flows are therefore indexed at the *start* of the month they land in, up to a month early.
That is deliberate, and if anything closer to the market than the alternative: SA ILBs index
off a **4-month-lagged** CPI, so the true reference level is earlier still. One convention
applied everywhere beats sub-monthly precision the model does not otherwise have.

One naming trap survives: `real_curve_yield()` (in `ILB_Repricing.R`) is a **generic** clamped
linear interpolator. `ARVA.R` and `compute_funded_ratio()` both call it with *nominal* curves.
The name is a historical accident; the behaviour is correct.

---

## The invariant layer (`Functions/Invariants.R`)

Three layers, cheapest and loudest first.

### 1. Boundary checks — before the run, `stop()` on failure

Called from `Thesis.R` as `run_boundary_checks()`, immediately after the initial
`optimize_ilb_ladder()`. A corrupted run never starts.

- **`assert_cpi_anchor()`** — the bootstrapped CPI path is anchored to the last actual CPI
  print (`cpi_values[length(cpi_values)]`, Jun 2026 = **107.5**); the workbook's index ratios
  are struck off `ILB_REFERENCE_CPI` (**107.5**). `real_to_nominal_factor()` divides one by the
  other, so if a data refresh moves one without the other, *every* conversion is silently
  mis-scaled. Stops rather than warns.
- **`boundary_check_reprice_t0()`** — `reprice_ladder(month = 0)` must equal the selector's
  `total_cost`. Marking the ladder on the day it was bought must return what was paid for it.
  This one line catches any per-unit vs per-base-par slip.
- **`boundary_check_deposits_vs_schedule()`** — with inflation switched off, nominal *is* real,
  so `nominal_deposits_for_holdings()` must reproduce the selector's own `schedule$bond_inflow`
  exactly. The two are built by completely independent code paths from the same contractual
  cash flows.

### 2. The golden path — end to end, `stop()` on failure

**`boundary_check_golden_path()`** runs the *whole engine* on one deterministic path:
realized inflation exactly `inflation_rate`, decisions disabled, flat equity. It then deflates
the engine's nominal cash ledger back to t0 rands and requires it to reproduce the selector's
own real schedule **month for month for the full initial ladder**.

Every conversion, the withdrawal indexation, the deposit schedule and the cash mechanics all
have to be simultaneously right for this to pass. Currently it matches to **R0.000000** across
all 96 months. It is the single check that would have caught all five defects on its own.

It is also what found the interest-ordering mismatch and a one-month deflation offset (0.407%
at 5% — small enough to look like rounding, large enough to be a real error).

### 3. The per-(path, month) audit — collected, reported at the end

`audit_new()` → passed into `run_dynamic_ladder_simulation(audit = ...)` → `audit_report()`.
Nothing stops mid-run: a stray path aborting a 1,000-path job costs more than it saves, and a
breach on one path is usually a breach on all of them. Each check records its count, worst
absolute and relative breach, and the exact `(sim, month)`, so a failure is reproducible on a
single path.

| Check | Identity |
|---|---|
| `cash identity` | `opening × (1+i) + deposits − withdrawals == closing` |
| `deposit conversion` | nominal deposit `==` contractual real flow `× CPI(t)/CPI(t0)`, over the whole grid |
| `extension conserves wealth` | total assets immediately before an extension `==` immediately after |
| `funded ratio matches income paid` | the liability the ratio prices `==` 12 × the payment actually made that month |
| `real income never rises` | the real level can only be cut, by Defend |
| `terminal reconciliation` | `EPort + cash` at the end `==` pot − bond cost + returns + coupons − spending, per path, over all 360 months |
| `cash/equity balance is finite` | no `NaN`/`Inf` leaks |

Tolerance: `1e-6` absolute + `1e-8` relative (10 cents on a R10m portfolio).

`audit_new(enabled = FALSE)` turns every call into an immediate return. The
`extension conserves wealth` check costs a second repricing, so it only runs when the audit is
on.

### Two things the audit deliberately does NOT call failures

Reported as counters in `Thesis.R` instead, because they are accepted model behaviours rather
than broken arithmetic:

- **The cash account may go negative.** Nothing tops it up from equity mid-ladder, and the
  ladder is solved to be exactly solvent under the *assumed* inflation rate.
- **Unaffordable extensions are skipped.** An Extend & Harvest whose purchase exceeds available
  equity is now logged and skipped rather than driving `EPort` negative. Nothing enforced this
  before.

### Proving the layer works

`scratchpad/regression_proof.R` (not in the repo — rebuild if needed) monkey-patches each
original defect back in and confirms the corresponding check fires:

```
[1] deposits converted with index ratio          CAUGHT  ratio 2.72
[2] ladder marked at real_price x index_ratio    CAUGHT  ratio 1.80
[3] extension cost spent as nominal              CAUGHT  'extension conserves wealth' 21/21, worst R498,988 (2.8%)
[4] real income escalated instead of held flat   CAUGHT  'real income never rises' 276/1080
[5] funded ratio priced off the t0-real income   CAUGHT  breach R360,000 (37.5% of the liability)
```

**If you change anything in the real/nominal plumbing, re-run this.**

---

## Repository layout

```
Thesis.R                          # MAIN entry point. Runs headless under Rscript.
Run_And_Save.R                    # WRAPPER entry point - sources Thesis.R, saves the bundle
Functions/
  moving_block_bootstrap.R        # sourced 1st - equity/bond/CPI bootstrap
  Bond Selection ILB.R            # sourced 2nd - THE ILB selector (~1130 lines)
  ARVA.R                          # sourced 3rd - mortality + nominal annuity factor
  Decision_Matrix.R               # sourced 4th - annual extend/hold/repair/defend rule
  Dynamic_Ladder.R                # sourced 5th - THE main simulation engine
  yield_curve_simulation.R        # sourced 6th - PCA/AR(1) nominal curve
  Real_Yield_Curve.R              # sourced 7th - nominal curve - stochastic breakeven
  ILB_Indexation.R                # sourced 8th - Reference CPI + THE real->nominal bridge
  ILB_Repricing.R                 # sourced 9th - reprice/extend the ladder at future dates
  Invariants.R                    # sourced 10th - identities, boundary checks, audit
  Summarise_Run.R                 # NOT sourced by Thesis.R - reporting layer for saved runs
  Sensitivity_Analysis.R          # SECOND entry point - migrated onto the real engine, see below
  bootstrap_returns.R             # LEGACY, unused
Data/                             # gitignored - present locally only
Runs/                             # gitignored - .rds run bundles, tens of MB each; also
                                   #   Runs/sensitivity_cache/ - small per-config .rds
                                   #   checkpoints from Sensitivity_Analysis.R (see below)
sensitivity_plots/                # 24 PNGs + one CSV from Sensitivity_Analysis.R (see below)
Rplots.pdf                        # tracked build artifact; probably should be gitignored
```

Source order matters. `Bond Selection ILB.R` and `ARVA.R` run code at source time and create
globals the rest depends on: **`ilb_fixed`**, **`ILB_MODEL_START_DATE`**,
**`ILB_REFERENCE_CPI`**, and **`data`** (the mortality table).

Directory casing is now consistent — `Functions/` and `Data/`, cased exactly, in both `source()`
and `here()`, and `ILB_FILE` matches the on-disk `Data/ILB Bond data.xlsx`. The project will run
on a case-sensitive filesystem.

### Data files (`Data/`, gitignored)

| File | Used? | Purpose |
|---|---|---|
| `ILB Bond data.xlsx`, sheet `Bond Data` | **yes** — the ILB universe | 10 IGOV bonds: code, real coupon, redemption date, nominal all-in price, base CPI, index ratio |
| `Bond & Equity Data.xlsx`, sheet `LT_DATA` | **yes** | SA equity & bond total-return index levels → monthly returns for the bootstrap |
| `CPI_Index_Long_Format.xlsx` | **yes** | Rows 168:558 (Dec 1993 →) → monthly CPI growth ratios, and the 107.5 anchor for Reference CPI |
| `SA Nominal Yield Curves - 1989-2026.xlsx` | **yes** | Historical nominal curves → PCA/AR(1) simulation |
| `SAIML98_SAIFL98_Mortality_Table.xlsx` | **yes** | SA insured lives mortality. Only the **male** `qx` column is read |
| `Bond Data.xls` | **no longer** | Was the nominal MTM universe. Read by nothing |
| `SA_ILB_Ladder_Candidates.xlsx` | no | Superseded by `ILB Bond data.xlsx` |

---

## The ILB universe (10 bonds, priced 1 Aug 2026)

| Code | Real coupon | Redeems | Index ratio | Real price |
|---|---|---|---|---|
| R210 | 2.600% | 2028-03-31 | 2.743 | 98.41 |
| I2029 | 1.875% | 2029-03-31 | 1.597 | 95.27 |
| I2031 | 4.250% | 2031-01-31 | 1.165 | 100.59 |
| I2033 | 1.875% | 2033-02-28 | 1.702 | 86.60 |
| R202 | 3.450% | 2033-12-07 | 3.188 | 94.60 |
| I2038 | 2.250% | 2038-01-31 | 1.997 | 80.76 |
| I2043 | 5.125% | 2043-01-31 | 1.138 | 108.99 |
| I2046 | 2.500% | 2046-03-31 | 1.882 | 76.35 |
| I2050 | 2.500% | 2050-12-31 | 1.995 | 72.49 |
| I2058 | 5.125% | 2058-01-31 | 1.138 | 116.70 |

**The shape of this grid drives most of the model's behaviour:**

- **Nothing redeems before Mar 2028** → months 1–19 of any ladder can only be funded from
  opening cash. Structural, not a solver failure (see `feasible` below).
- **Nothing between Dec 2033 and Jan 2038** — a 4-year hole, funded by buying more of the bond
  before it.
- **Nothing between Jan 2038 and Jan 2043** — a 5-year hole, which is what makes
  `ladder_locked` fire at the 15-year cap.

Index ratios run 1.14 – 3.19. Dividing them out of `market_price` moves the file into real
space; the *same* spread of ratios is what made defect 1 so large.

---

## Analysis workflow (`Thesis.R`, top to bottom)

1. **Source ten function files** (order matters).
2. **Load** the equity/bond, CPI and yield-curve workbooks.
3. **Clean & build `returns_matrix`** — drop the first 407 rows (hardcoded), form **gross**
   monthly return relatives, merge CPI growth ratios on `YearMon`.
4. **Bootstrap.** `set.seed(392)`; `moving_block_bootstrap()` → `[360 × 3 × 1000]`. Equity and
   CPI are used; the bond column is still computed and never used.
5. **Parameters.** `pot = R10m`, `wd = 6%`, `ladder_length = 8`, `max_ladder_years = 15`,
   `extend_by = 1`, `defend_cut = 5%`, **`inflation_rate = 5.8%`** (expectations only - set to
   the bootstrap's own mean, see defect 6), **`cash_buffer_months = 2`**,
   `bequeathment_pct = 10%` **real**, **`cash_annual_rate = 7%`** (raised from 5%; tracks the
   SARB repo rate context as of Aug 2026, ~7.00–7.2% — a live policy rate, see `Thesis.R`'s own
   comment for the full rationale and the note that it should be revisited if written up later),
   `horizon = 360`, ages 60 → 90.
6. **Simulate the nominal yield curve** — same horizon/n_sims as the bootstrap, so indices line
   up.
7. **Build the real curve and Reference CPI**, then **`assert_cpi_anchor()`** and
   **`nfac_all <- nominal_factor_matrix(...)`** — the shared real→nominal bridge used by the
   reporting layer.
8. **Build the initial ILB ladder**, `stop()` if `total_outlay > pot`, print the report.
9. **`run_boundary_checks()`** and **`boundary_check_golden_path()`** — both `stop()` on
   failure, both before any simulation runs.
10. **`audit <- audit_new()`**, then **run the simulation** — 1,000 paths × 360 months.
11. **`audit_report()` FIRST**, before any result is read. Then the negative-cash and
    unaffordable-extension counters, and the realized real-income summary.
12. **Report INCOME FIRST**, then wealth. A decumulation strategy is judged first on the income
    it pays and how reliably, not on what is left over.

    This used to be forced on us by a contradiction, which has since been fixed at source. ARVA
    was a pure **spend-down rule** — it amortised the portfolio to nothing by `max_age` — so any
    change that made the strategy more efficient showed up as a *larger income and a smaller
    bequest*, and a genuine improvement scored as a deterioration against the bequeathment
    target. ARVA now amortises down to the bequest instead of to zero, so the two objectives
    point the same way and the ruin figure is no longer fighting the withdrawal rule. Income
    still leads, because it is still the thing the retiree actually lives on.

    The income block reports total real income over the horizon, annual real income pooled over
    every path-year, the **income floor** (each path's single worst year), the share of path-years
    paid below target, the ladder/ARVA split, how much ARVA income came from cash already held
    rather than equity sales, and how often the ARVA income floor bound — i.e. how many years the
    bequest was deliberately sacrificed to keep the retiree eating.
13. **Then report wealth & plot** — terminal-value summary in **both nominal and today's rands**, ruin
    against the **per-path real** bequeathment target, nominal and real fan charts, a realized
    real-income chart, single-path diagnostics for `sim_index <- 1` (`View()` is now guarded by
    `interactive()`), and three yield-curve diagnostic plots.

### Base-case numbers (8y ladder, R10m pot, 6% wd, 1 Aug 2026)

**Refreshed 2026-08-24** — a fresh `Thesis.R` run at 1,000 paths, `cash_annual_rate = 7%`,
unmodified logic (`set.seed(392)`, so the equity/CPI paths are numerically identical to every
prior run below this point; only the parameter changed). Every audit passed (`RESULT: all
identities held on every path, every month` — cash identity, extension conserves wealth, funded
ratio matches income paid, deposit conversion, terminal reconciliation, all at 100%), so nothing
below is an arithmetic or plumbing defect. **The numbers below were initially flagged as an
unexplained anomaly and have since been investigated and resolved** — see "Investigated and
resolved" right after this block. Short version: the swing versus the *previously documented* 5%
figures was real, but it was not caused by `cash_annual_rate` — a controlled same-seed
comparison traced it to the old figures themselves being stale from an earlier, unrelated engine
change. The ruin figure and residual-cash figure below can be quoted directly; the *old* 5%
figures elsewhere in this document are the ones that can no longer be trusted without the same
kind of refresh.

The **bond** purchase is unchanged, exactly as documented — the selector was never the thing that
was wrong, and this run reconfirms it: **R3,404,648.81, to the cent**, identical to the pre-7%
run. Only the cash leg moved, and for the reason the Analysis workflow section states: at 7%
nominal against 5.8% inflation the Fisher real rate on ladder cash is now **+1.134% real**
(`= (1.07)/(1.058) - 1`), up from ≈0% at the old 5% rate — so less cash is needed upfront to
clear the same solve, and slightly more of the pot goes to equity instead.

```
ILB PURCHASE COST : R 3,404,648.81   (unchanged - the bond leg is untouched)
+ opening cash    : R   882,567.41   (17.7 months of income; cash is 20.6% of outlay)
    of which solved : R 782,567.41   (the binding minimum C*)
    of which buffer : R 100,000.00   (2 months, stated margin over C*)
= TOTAL t0 OUTLAY : R 4,287,216.22
Equity            : R 5,712,784      (57.13% of pot)
Bonds used        : R210, I2029, I2031, I2033, R202  (5 blocks, same bonds as before)
Cash-only months  : 1-19
```

What that bought, measured over 1,000 paths:

```
paths whose cash account ever went negative :    0 / 1000   (was 12 / 1000 at 5%; 308 / 1000 pre-defect-6-fix)
extend decisions skipped as unaffordable    :    0 / 1000

extensions executed                         : 3,874 across 1,000 paths (median 3, was median 6 at 5%)
harvested for bonds, median per path        : R2,232,858   (was R3,804,898 at 5%)
harvested for the cash bridge, median       : R0  -  1,000 of 1,000 paths needed NONE
```

### Headline results (1,000 paths, all identities passing)

> **STALE — every ARVA figure below predates 2026-08-25.** Two engine changes since:
> (1) ARVA's income floor no longer tracks Defend cuts (it is now the original `wd * pot`, not
> `real_income`), which **raises** measured ruin by removing the relief defended paths carried
> into ARVA; and (2) the `static_drawdown` comparator was rewritten from a percentage-of-equity
> rule into a fixed real amount `Z`. The arithmetic is unaffected — the invariant layer covers
> identities, not headline numbers — but the figures in this block, the ruin percentages, the
> income distribution and `real_income_final` are all from the previous behaviour. Re-run before
> quoting. This is the same failure mode documented under "Investigated and resolved": numbers
> embedded in prose go stale silently.


```
Terminal wealth, NOMINAL      median R 4,989,109   mean R 5,920,965   sd R 6,746,454
Terminal wealth, TODAY'S RANDS
     5%       25%       50%       75%       95%
       0         3   924,119 1,885,517 3,494,319      mean R 1,163,251

Terminal split (nominal medians)   equity R 4,889,725 | residual cash R 92,308
Paths ending with cash < 0                             0 / 1000

Bequeathment target                R 1,000,000 in today's rands
  per-path nominal target          median R 5,314,993  (R 3.75m - R 7.40m)

PROBABILITY OF RUIN                50.70%      [old equity-only measure: 50.80%]
Probability of complete depletion   0.00%

Real income   start R600,000 | final median R570,000, 5th pct R514,425, 95th pct R600,000
              339 / 1000 paths never had to cut income at all
Ladder        672 / 1000 locked; 393 finish at the 15-year cap
```

Total script runtime: 9.25 minutes (sim itself: 9.12 minutes) — see the load-sensitivity note
below; this is well under the 12.7–28.0 minute range the pre-7% runs took, on the same hardware
class, purely from shared system load.

#### Investigated and resolved: the anomaly was NOT `cash_annual_rate` — the old baseline was stale

An earlier version of this section flagged three figures (extensions/path, terminal residual
cash, the equity-only-vs-total ruin gap) as having moved by more than a 5%→7% rate change should
plausibly explain, with a "path-dependent decision cascade" hypothesis offered as unconfirmed
speculation. **That hypothesis was wrong, and has been replaced below with a confirmed
explanation** — traced 2026-08-24 by running three controlled comparisons: (1) a 100-path
same-seed A/B at 5% vs 7% on the *current* engine, (2) a full 1,000-path, `set.seed(392)` run of
`Thesis.R` completely unmodified except `cash_annual_rate` reverted to 5% (i.e. the exact
production setup, at the old rate, on the *current* code), compared directly against (3) the
already-refreshed 7% run above.

**(1) At matched seed/bootstrap on the current engine, `cash_annual_rate` 5%→7% changes almost
nothing per-path.** 98 of 100 paths had *identical* extension counts and *identical*
`ladder_end_month`; `ladder_locked` status matched on all 100. Terminal wealth improved on 99/100
paths (median +R241,392) — the *expected* direction from a higher cash rate — and terminal
residual cash went *up* slightly (median R62,585 → R90,759), not down. None of this resembles the
originally-flagged swing.

**(2) The full-scale confirmation makes the point conclusively.** Same seed, same bootstrap, same
unmodified `Thesis.R`, only the rate reverted:

| | Old CLAUDE.md figure ("at 5%") | **Confirmed 5%** (current code, N=1,000) | **Confirmed 7%** (this refresh) |
|---|---|---|---|
| Cash went negative | 12 / 1000 | **12 / 1000** (exact match) | 0 / 1000 |
| Extensions executed (median/path) | 6 | **3** | 3 |
| Harvested for bonds (median) | R3,804,898 | **R2,196,355** | R2,232,858 |
| Terminal residual cash (median) | R3,615,996 | **R63,117** | R92,308 |
| Ruin (equity + cash) | 45.30% | **52.80%** | 50.70% |
| Ruin (equity-only) | 80.60% | **53.00%** | 50.80% |
| Equity-only vs. total gap | 35 points | **0.2 points** | 0.1 points |

**Read the middle column against the outer two, not the outer two against each other.** The
*confirmed* 5% and 7% columns are close on every metric — modest, sensible differences in the
expected direction (median extensions unchanged at 3; residual cash slightly *higher*, not lower,
at 7%; ruin ~2 points *lower* at 7%). It is the **old CLAUDE.md column** that is the outlier on
both sides. The exact 12/1000 negative-cash match between the old figure and the confirmed-5%
column is the tell: it confirms the old run used this same seed and bootstrap, which means the
**engine code itself** — not `cash_annual_rate` — changed at some point between when those old
headline numbers were written and this refresh, most likely one of the many decision-matrix,
extension-sizing, or ARVA changes made earlier in this project's history, whose effect on the
headline numbers was simply never re-measured until now. The old numbers had gone stale over that
whole stretch, not just over the single rate change this refresh set out to update.

**What remains unresolved, and is a smaller, separate question than originally framed:** *which*
specific earlier change moved the median extension count from 6 to 3 and shrank the ladder-phase
residual by roughly 50×. That would need a `git bisect`-style walk through this project's history
re-running the base case at each step — not attempted here, since it is no longer blocking:
`cash_annual_rate` is exonerated, both the 5% and 7% figures above are now a clean same-codebase
pair, and the current headline numbers (this run, at 7%) can be quoted **without the
"provisional" caveat** the previous version of this section carried. If it matters for the
write-up, the interesting comparison to make would be "current engine vs. the engine as it stood
when the old figures were captured" — a code-archaeology question, not a `cash_annual_rate`
question.

What *did* change since the original invariant rewrite is everything downstream of it, for the
reasons already well-documented: **results from before that rewrite are still not comparable** —
the ladder was marked at 1.80× cost, deposits ran ~1.8× hot, extensions were under-charged, and
ruin was scored against a target worth 23% of its stated value. This investigation adds one more
data point to that same lesson: numbers embedded in prose go stale silently, and the invariant
layer catches arithmetic errors, not stale headline figures — only re-running catches those.

### Where the ladder-phase cash residual comes from

**This section's own A/B/C/D table below is still stale** — unlike "Base-case numbers" and
"Headline results" above, it was not refreshed by the 2026-08-24 `Thesis.R` run, because it comes
from a bespoke 25-path toggle experiment (buffer/defend/CPI switched off one at a time) that is
not part of the repo and would need rebuilding separately - a plain `Thesis.R` run does not
reproduce it. The investigation above (see "Investigated and resolved") found that the
*terminal* residual cash figure this table's own intro used to cite (R3,615,996) was itself a
stale, pre-dated-by-other-code-changes number, not a clean `cash_annual_rate`-driven figure - so
there is no longer a reason to expect this table's numbers to have moved by anything unusual
either; they are simply old and would need the toggle experiment rebuilt on the *current* engine
(at either rate) to be trustworthy again, the same as any other pre-refresh figure in this
document.

Measured by switching off one cause at a time (25 paths, medians, t0 real rands) — **at the OLD
`cash_annual_rate = 5%`, on an engine version that may predate other since-changed logic too**:

| Config | Median cash at that path's own ladder end |
|---|---|
| A base: buffer = 2, defend = 5%, stochastic CPI | R302,801 |
| B buffer = 0, defend = 5%, stochastic CPI | R209,114 |
| C buffer = 0, defend = 0%, stochastic CPI | R133,480 |
| D buffer = 0, defend = 0%, CPI pinned at 5.8% | R175,392 |

```
opening buffer              A - B = R 93,687   (the R100,000, eroded a little)
Defend over-funding         B - C = R 75,634
real-rate drift/dispersion  C - D = R-41,912   (NEGATIVE on the median)
STRUCTURAL, all else off        D = R175,392   (the largest single term)
```

Three things worth knowing:

- **A favourable real cash rate is not a cause.** With `inflation_rate` at 5.8% the assumed
  Fisher real rate is −0.756% and the realised mean is −0.794%, so drift *subtracts* from the
  median. It is what generates the **spread**, though — it is why some paths end at −R22,396.
- **The largest term is structural**, present with no buffer, no cuts, and inflation pinned
  exactly at the assumption. It is the extension design: the engine funds a shortfall but never
  sweeps a surplus, so an account that gets ahead stays ahead. In config D the residual still
  ranges from −R50,719 upward across paths, driven purely by *which years a path extends and
  when its anchor changes* — not by inflation at all.
- **It cuts both ways.** 12/1000 paths spend time below zero, and the minimum ladder-end balance
  in the base case is −R22,396.

### Ruin definition

**Ruin is measured on TOTAL WEALTH: terminal equity PLUS the residual cash balance.**

It used to be measured on `EPort` alone, which understated terminal wealth *systematically*
rather than randomly. In the ARVA phase the annual draw moves money out of equity and into the
cash account, and the annuity factor approaches 1 as age approaches `max_age`, so the last
withdrawals move nearly everything across. On the base case the same portfolio scored **80.60%
ruin on equity alone and 40.00% on equity plus cash** — a 40-point gap that was pure
measurement.

It also closes a loophole. The cash account is allowed to go negative (nothing harvests equity
to cover a shortfall — a deliberate choice, see limitations). On the old metric an overdraft was
**free**, because ruin never looked at the cash balance. It is now netted off terminal wealth,
so a path that finances its income by running the account down is scored on it.

The bond ladder IS a third term in `Wealth_history` as of 2026-08-26, but it contributes exactly
zero here: by month 360 every path's ladder has emptied itself through its own redemptions, so
the terminal row is 0 on every path and ruin is unchanged by that. The equity-only figure is
still printed alongside, so the size of the measurement effect stays visible.

The comparison lives in **one place**, `ruin_flags()` in `Functions/Invariants.R`, because it is
consumed by four separate call sites that must agree exactly — `Thesis.R`,
`Sensitivity_Analysis.R`'s `run_config()`, that file's graph-12 `permanent_ruin_month` block
(which asserts `n_permanent_ruin == round(ruin_prob * num_sims)`), and `Summarise_Run.R`:

```r
ruin_flags <- function(wealth, target_path, target_real, tol = 1e-6) {
  if (target_real <= 0) wealth <= target_path + tol else wealth < target_path
}

bequeathment_target_real <- bequeathment_pct * pot                     # R1,000,000, today's rands
bequeathment_target_path <- bequeathment_target_real * nfac_all[horizon + 1, ]
ruin_prob <- mean(ruin_flags(Wealth, bequeathment_target_path, bequeathment_target_real))
```

i.e. **R1m of today's purchasing power**, inflated to month-360 rands by **each path's own
realized CPI**. A high-inflation path is judged against a target that kept up with its own
inflation, exactly as the withdrawals are.

#### The zero-target case is special, deliberately (changed 2026-08-26)

Against a **positive** target the test is strict (`<`): landing exactly on the bequest goal
*met* the goal and is not ruin. That is unchanged, and every recorded figure in this document
computed against a positive target is unaffected — re-measured at `wd = 6%`, ladder 8y: **48.00%
both before and after**.

With the target set to **zero**, the strict test says a path holding exactly R0 has *succeeded* —
it cleared a bar of nothing by having nothing. That is not hypothetical. ARVA's own withdrawal
clamp (`w <- min(w, max(0, portfolio))`) makes negative terminal wealth **structurally
impossible**, so `Wealth < 0` can never fire, and at `bequeathment_pct = 0` ruin read **0.00%**
on runs where paths had already been driven to exactly zero and were paying the retiree nothing
(measured, 100 paths, ladder 8y: 10/100 depleted at `wd = 6%`, **61/100** at `wd = 9%`, all of
them *before* month 360).

So when the target is zero — and only then — the test becomes `<=` and running out of money
counts as ruin. **Consequence, and it is correct rather than a collision:** at
`target_real == 0`, `ruin_prob` and `depletion_prob` are the same number by construction. With no
bequest to fail, the only way to fail is to run out.

`depletion_prob` is now `mean(ruin_flags(Wealth, 0, 0))` rather than `mean(Wealth <= 0)`, in both
`Thesis.R` and `Summarise_Run.R`. It had the identical defect: it printed **0.00%** on runs where
61% of paths were broke, because a depleted portfolio never reaches exactly `0.0`. That went
beyond the literal zero-bequest change deliberately - leaving it would have printed
"complete depletion 0.00%" directly beneath "ruin 61.00%", in the same block, about the same
paths.


**A depleted portfolio never lands on exactly R0**, so the zero branch carries a tolerance. ARVA
drives the balance to zero and equity then keeps compounding a zero-ish number, so what reaches
month 360 is floating-point residue — measured, the smallest terminal wealths on a zero-target
run are `7.3e-24, 6.1e-23, 2.1e-22 … 1.1e-06`. A bare `<= 0` fires on **nothing**: 0 of 100 paths
even where 61 are broke.

`tol = 1e-6` is **where "numerically zero" ends, not a policy threshold**, and it was picked by
measurement rather than taste — on two independent configs it reproduces the count of paths that
actually hit zero at some month *exactly*:

| threshold | ruin, wd 6% | ruin, wd 9% |
|---|---|---|
| `<= 0` | 0% | 0% |
| **`<= 1e-6`** | **10%** | **61%** |
| paths that hit zero at any month | **10** | **61** |
| `<= R0.01` | 21% | 71% |
| `<= R1` | 28% | 74% |
| `<= R100` | 30% | 81% |

Anything looser starts sweeping in paths that never depleted. It also matches `audit_new()`'s own
`tol_abs`, so the project keeps one notion of "too small to be a real rand". The **positive**
branch stays strict and untoleranced: R1,000,000 ± a millionth of a rand is not a distinction
worth drawing, and loosening it would start calling paths that *met* the bequest goal ruined.
`target_real` is passed to `ruin_flags()` as the **scalar** rather than inferred from
`target_path`, so the branch is explicit about which case it is in — inferring it from a vector
that happens to be all zeros would let a path-level accident look like a policy choice.

The headline figure is the **equity-plus-residual-cash** one. The old equity-only number is
still printed beside it so the size of the measurement effect stays visible, and terminal values
are reported in today's rands as well as nominal.

---

## Saving and re-reading a run

`Thesis.R` prints a full report and then throws the results away. At ~30 minutes for 1,000
paths, re-checking a single figure — or comparing the dynamic strategy against a static arm —
used to mean paying the 30 minutes again. Two files fix that. Neither is sourced by `Thesis.R`;
both sit outside the model.

**`Run_And_Save.R`** — a wrapper entry point. Sets `RUN_LABEL`, checks the working directory is
the project root, `source()`s `Thesis.R` **unmodified**, then writes an `.rds` **bundle** to
`Runs/`: a timestamped file that is never overwritten, plus `Runs/latest.rds` as the handle.

The bundle is deliberately **not** just `sim_result`. It carries `nfac_all`, `res_ilb`,
`audit_ok`, and a `params` list holding every parameter the run actually used, alongside `meta`
(label, timestamps, elapsed, R version, git commit). The pairing is the point: a summary
computed against parameters the run did not use is exactly the class of silent error the
invariant layer exists to prevent, and it is trivially easy to make by hand six weeks later.
`audit_ok` travels *with* the numbers rather than in a console log that scrolled away — a bundle
whose audit failed is a bundle whose numbers must not be quoted.

**`Functions/Summarise_Run.R`** — `summarise_run(x)` takes either a bundle or a bare
`sim_result` and reprints the income / terminal-wealth / ruin / mechanics report, returning the
values invisibly. It re-derives **nothing**: every figure is computed the way `Thesis.R`
computes it, from the same fields. It reads the CPI bridge off `sim_result$nominal_factor` (the
engine's own copy of `nfac_all`) so it works in a fresh session with none of the model sourced.
`compare_runs(list(dynamic = ..., static = ...))` tabulates two or more bundles side by side —
which is how the `decisions_enabled = FALSE` arm gets compared.

```r
source("Functions/Summarise_Run.R")
summarise_run(readRDS("Runs/latest.rds"))
```

`Runs/` is gitignored. Bundles are ~19 MB each and are run **output**, not source.

**Ordering that matters:** `Run_And_Save.R` writes the bundle *before* it runs its round-trip
summary, so a crash in the reporting layer never costs the run. That ordering has already paid
for itself once.

### The off-by-one in the reporting layer

`summarise_run()` originally took the horizon as `nrow(sim_result$EPort_history)`. **The balance
histories are `horizon + 1` rows deep** — row 1 is the t0 opening balance (`Dynamic_Ladder.R`
allocates them that way) — while the *flow* histories (`Income_real_history`, the cash flows)
are exactly `horizon`. So `horizon` came out as 361 and `nominal_factor[horizon + 1, ]` ran one
row past the end: `subscript out of bounds`.

It now reads the horizon off a flow history and **asserts** the two shapes agree:

```r
horizon  <- nrow(sim_result$Income_real_history)
num_sims <- ncol(sim_result$Income_real_history)
stopifnot(nrow(sim_result$EPort_history)  == horizon + 1L,
          nrow(sim_result$nominal_factor) >= horizon + 1L)
```

Worth noting *why* this one was harmless where the five real/nominal defects were not: it threw
immediately. `nfac_all[horizon + 1, ]` in `Thesis.R` is correct — there `horizon` is the
parameter, 360, not a row count. **Anything reading a month index off a matrix must know which
of the two shapes it is holding**; the two conventions are stated in the month-convention
section above and are load-bearing here too.

---

## The income mechanic

Stated once, and it does not move:

```
real_income[s]   a T0-REAL annual level. Set at t0 = wd * pot. Changed ONLY by a Defend cut.
payment(m, s)  = real_income[s] / 12 * factor(m, s)
```

`income_reset_month` **is gone**. Indexation always runs from t0, so the real income is flat
under *any* realized inflation path rather than only under one.

**Extend & Harvest does not touch income.** It extends the ladder and harvests equity to pay
for it; purchasing power is already preserved by indexing from t0. `decision_matrix()` returns
`withdrawal = current_income` unchanged on that branch, and `inflation_raise = FALSE`.

**A Defend cut is permanent, and it is a LADDER-PHASE guardrail only** — `real_income *=
(1 - defend_cut)`, never restored while the ladder runs. Ten Defend years compound to
0.95¹⁰ = 60% of the original standard of living *for the remainder of the ladder phase*.
Deliberate: it is a ratchet-down guardrail.

**It does NOT follow the retiree into ARVA (changed 2026-08-25).** ARVA's income floor is the
original `wd * pot`, not `real_income` — see "Why there is an income floor" under `ARVA.R`'s
section for the full reasoning. So `real_income` governs what the ladder phase pays and what the
funded ratio and extension sizing are computed against; it has no effect on the post-ladder rule.
A path that defended steps back **up** to the full level at its first ARVA withdrawal, the same
way the `static_drawdown` arm's `Z` does.

`Income_real_history` records the actual monthly payment deflated back to t0 rands. On a path
that never defends it is a flat line at `wd * pot` — the visual statement of "level real
income" the whole strategy is built on.

---

## The static withdrawal rule (`post_ladder_rule = "static_drawdown"`)

The post-ladder comparator against ARVA. **Rewritten 2026-08-25**; the previous version is
described at the end of this section, because published figures produced under it are not
comparable and the argument name still carries its fingerprints.

```
Z              = static_drawdown_pct * (t0 bonds at cost + t0 cash + t0 equity)    # == pct * pot
w(m, s)        = min( Z * nfac[m, s],  max(0, EPort[s] + cash_open[s]) )
transfer(m, s) = max(0, min(w - cash_open[s], EPort[s]))                           # CASH FIRST
```

Struck on each 12-month anniversary of **that path's own** `ladder_end_month`, then paid out
flat as `w/12` over the following year.

**`Z` is the static thing — not the percentage.** The input percentage is applied **once**, at
t0, to **full assets** (all three sleeves), yielding a real rand amount in t0 rands. It is never
applied to a balance again. At `wd = 6%` on a R10m pot, `Z = R600,000` real, and the first
post-ladder withdrawal is worth exactly that.

**Escalation is by each path's own REALIZED CPI** (`nfac`), not the flat `inflation_rate`
assumption — the same convention the ladder's own withdrawals use. A path that realized hotter
inflation draws a correspondingly larger nominal amount, so `Z` holds its purchasing power under
*any* inflation path rather than only under the assumed one. This is the same fix as defect 4:
the assumption sets expectations, realized CPI moves money.

**Cash first, equity for the shortfall only.** The full year's `w` must be in the bank account at
the start of the withdrawal year, so the equity sale is the *gap*: with `w = 1000` against a cash
balance of 500, 500 of equity is sold, not 1000. The three t0 sleeves therefore all reach the
retiree — the ladder-phase cash residual is consumed rather than riding to month 360, and cash
interest is spent through the **funding** side even though it never enters the **sizing** side.
A negative `cash_open` makes the transfer larger by exactly the overdraft, repaying it out of
equity, exactly as under ARVA.

**It CAN deplete, and that is the point.** A fixed real liability is not self-limiting the way a
percentage-of-balance rule is, so `w` is clamped to `max(0, EPort + cash_open)` — a withdrawal
cannot manufacture assets that are not there. Measured on a 30-path smoke test at `wd = 6%`,
ladder 8y: 54 of 518 post-ladder withdrawal-years hit that clamp. Under the old rule the number
was structurally zero.

### `Z` is NOT `real_income`

They are numerically equal at t0 when `static_drawdown_pct == wd`, and they diverge the moment a
Defend fires. `real_income[s]` is the **ladder's** secured income and a Defend cut lowers it
permanently; `Z` is fixed at t0 and no decision ever moves it. **A path that Defended during the
ladder phase steps back UP to the full `Z` at its first post-ladder withdrawal.** That follows
directly from the specification ("this is what will remain static") and is deliberate, but it
means the static arm is not income-comparable with the ARVA arm on Defend-heavy paths: ARVA's
floor tracks the cut, `Z` does not.

### What it replaced, and why the old figures are void

The old rule drew `static_drawdown_pct × EPort` — a fixed **percentage of the current nominal
equity balance**, excluding cash, with no indexation. Three consequences, all now gone:

- **It could not ruin.** `EPort ← EPort × (1 − p)` is geometric, so the balance approaches zero
  only asymptotically. Against this project's bootstrap (SA equity Jan 1994 – Jun 2026, **15.07%
  compound nominal / 8.74% compound real**, 17.3% vol) the portfolio *grew* at `0.94 × 1.0874 ≈
  +2.2%/yr real` while paying income. Measured ruin was **0.00% at both `wd = 6%` and `wd = 9%`**
  — a floor artifact, not a finding.
- **It never touched cash**, so the ladder-phase residual plus its 7% interest rode untouched to
  month 360 (terminal cash R6.17m vs R106k under ARVA) and was scored as terminal wealth.
- **"Static" meant static *percentage***, the opposite of the retirement literature's usual sense
  (a constant inflation-adjusted rand amount — the 4%/SAFEMAX family). A reader would have
  assumed a fixed liability and been shown a rule with none.

**Any recorded `_RULE=static*` result predates the rewrite.** The cache's schema check does NOT
catch this — the cached *fields* are unchanged, only their meaning moved — so
`rm Runs/sensitivity_cache/*RULE=static*` before the next sweep.

---

## Function reference

### `Functions/Bond Selection ILB.R` — the ILB selector

**Almost unchanged by the rewrite**, because the selector was never the source of the problem:
it is internally consistent in t0-real rands, and only its *consumers* were mis-reading its
output.

The changes:

- **`cash_buffer_months`** added (default 0, so nothing existing moves). The solve is *exactly*
  binding by construction — `C*` is the smallest opening balance that keeps every closing
  balance non-negative, so `min_balance` is 0 at the binding month and 9 of 96 months sit below
  one month of income. That is fine in the selector's own world, where cash earns the Fisher
  rate by assumption, and fatal once the simulation credits a **fixed nominal** rate against a
  **stochastic** realised CPI. This adds a stated margin of *n* months of real income on top of
  `C*`; the bond purchase is untouched. Returns `solved_cash_at_start` and `cash_buffer`
  alongside `cash_at_start` so the two halves stay legible. Base case at 2 months:
  R813,942 solved + R100,000 buffer, ~1% of the pot diverted from equity, and negative-cash
  paths fall from 308/1000 to near zero.
- `ILB_FILE` casing corrected to the on-disk `Data/ILB Bond data.xlsx`.
- **`ilb_fixed$index_ratio_t0`** added — the t0 index ratio frozen under its own name.
  `index_ratio` is an *as-at-a-date* quantity that `reprice_universe()` overwrites; `units` are
  struck off the **t0** ratio and never re-based, so anything converting units ↔ original par
  must read `index_ratio_t0`. Before this, `base_par` read the live column and silently
  reported par off the wrong date after a repricing.
- `base_par` and the allocation table use it.

Runs on source: reads the workbook into **`ilb_fixed`**, asserts **`ILB_MODEL_START_DATE`**
(1 Aug 2026) and **`ILB_REFERENCE_CPI`** (107.5), and guards prices/ratios/coupons.

**The algorithm — backward dedication, one bond per maturity gap.** Not an LP.

> Cut the ladder into **blocks at the redemption months** of the eligible ILBs. Block *g* opens
> the month its bond redeems and closes the month before the next bond redeems. Walk
> **backwards**. For each block: work out what it still needs (its real withdrawals, less what
> the already-bought later-maturing bonds pay into it as coupons); if that is ≥ 0 it is covered
> by carry, buy nothing; otherwise buy exactly enough of the bond redeeming in its first month
> to close the gap to zero.

Walking backwards makes each block's answer final. Long only; surplus carry flows back to
earlier blocks and is never sold short.

**Why blocks are cut at redemption months** (measured, not assumed): calendar-year buckets with
no carry-back cost R4.56m of t0 outlay on the base case; carry-back onto annual buckets,
R4.39m; cutting on redemption months, **R4.21m**.

**Where `inflation_rate` is and is not used**: **not** to escalate the liability — the real
liability is level by construction. **Only** to derive the real rate credited on idle cash, via
Fisher: `real = (1 + nominal)/(1 + inflation) − 1`. At `cash_annual_rate = 7%` (raised from 5%,
see Analysis workflow step 5) against `inflation_rate = 5.8%` that is now **≈+1.13% real**
(it was exactly 0% real at the earlier 5%/5.8% pairing — the number moves with the rate, the
mechanism does not).

**UNITS.** One unit = **R100 of start-date-indexed par**. In that unit real flows are the plain
quoted numbers and the real price is `market_price / index_ratio` — *and*, critically, the
money is denominated in **t0 rands**. This is the fact defect 1 turned on. Base par is
`units × 100 / index_ratio_t0`, reported as `bond_units_base_par`.

Key functions: `fisher_real_rate()`, `months_elapsed_ilb()` / `month_index_from_date_ilb()` /
`year_period_from_date()` (floored at month 2), `single_ilb_real_cashflows()` (coupon cycle
anchored **backwards from the bond's own redemption date** in exact 6-month steps computed
directly, not chained), `ilb_liability()` (level real monthly **annuity-due**, first instalment
at t = 0), `ilb_ladder_real_schedule()`, `optimize_ilb_ladder()`, `print_ilb_ladder()`,
`test_ilb_ladder()` (run by hand; nothing runs at source time except the data load).

`ilb_ladder_real_schedule()`'s within-month order — **this is now load-bearing**, because the
engine matches it exactly:

```
opening(m) = closing(m-1) * (1 + r)      [no interest in month 1]
closing(m) = opening(m) + bond inflows - withdrawal
```

Minimum opening cash is closed-form: `C* = max(0, max_m[−D_m / (1+r)^(m−1)])`. Since no bond
pays in month 1 while a withdrawal is due, `C* ≥ W` always.

#### Two behaviours that look like bugs and are not

**1. `feasible` is ALWAYS `FALSE` on this universe, and that is correct.** It means only "is
the set of cash-only months empty". Nothing redeems before Mar 2028, so months 1–19 are always
cash-only. That is a fact about the market. It emits a `warning()` on every call — which is why
a full run produces "50 or more warnings". **Do not hang a "freeze this path" branch off
`feasible`.**

**2. `tie_break` is nearly inert.** Ties are *same-month* redemption ties, which this universe
never has. `"cheapest"` is the only rule that can move the answer, and it makes selection
price-dependent. Default `"earliest"`.

### `Functions/ILB_Indexation.R` — Reference CPI and the ONE bridge

Rewritten. Turns the shared CPI bootstrap into what the ladder needs, and owns the single
real→nominal crossing.

- **`reference_cpi_path(inflation_monthly_ratios, cpi_anchor)`** — `[horizon × n_sims]`
  absolute CPI levels, `cpi_anchor × cumprod`. Row `k` is the level `k` months after t0.
- **`assert_cpi_anchor(cpi_anchor, cpi_t0)`** — stops if the bootstrap anchor and
  `ILB_REFERENCE_CPI` are not the same price level.
- **`nominal_factor_matrix(reference_cpi, cpi_t0)`** — `[(horizon+1) × n_sims]`, row `k+1` is
  the factor for elapsed month `k`, row 1 a literal `1`. **This replaced `Dynamic_Ladder.R`'s
  `cum_inflation`**, which was a second copy of the same numbers reached by a different route —
  two objects that had to agree, now one that cannot disagree.
- **`real_to_nominal_factor(elapsed_months, sim, reference_cpi, cpi_t0)`** — the accessor.
- **`index_ratio_matrix()` / `index_ratio_for_bond()`** — the *market's* ratio. For prices per
  R100 base par and for par conversion. **Not** for converting the selector's money.
- **`nominal_bond_deposits()` / `nominal_deposits_for_holdings()`** — contractual real flows →
  the nominal rands that actually land in the cash account. **No yield curve involved.**
  `base_cpi` is no longer an argument; that was the bug. Note the two-date signature:
  `purchase_date` controls *which flows exist*, `global_valuation_date` (always
  `ILB_MODEL_START_DATE`) controls *how those dates map to month indices*.
- **`real_bond_deposits()` / `real_deposits_for_holdings()`** — NEW. The same schedule with the
  conversion left off, in t0 rands. Path-independent by construction. Exists so the audit can
  hold the nominal schedule to account and so the reporting layer can deflate without
  re-deriving anything.

### `Functions/ILB_Repricing.R`

Month convention: `month` is the **elapsed-month index `k`**; `k = 0` is t0 and uses
`ilb_fixed`'s static columns with a conversion factor of exactly 1.

- **`real_curve_yield()`** — clamped linear interpolation. Generic despite the name.
- **`reprice_bond_real_price()`** — PV of remaining real flows at each flow's own remaining
  term. Already dirty/all-in. Returns 0 for a redeemed bond. **The result reads two ways and
  they are the same number**: the real price per R100 base par, *and* the t0-real price of one
  unit. Which one you want decides which factor converts it — that ambiguity is the whole
  defect.
- **`reprice_universe()`** — an `ilb_fixed`-shaped frame for that date. `real_price` is the
  t0-real price per unit (what the selector spends, in the same money as
  `annual_real_withdrawal`); `index_ratio` is the market's ratio at that date; `index_ratio_t0`
  is carried through untouched; `market_price` is nominal per R100 base par; and a new
  **`nominal_price_per_unit`** column is what a unit actually costs the nominal engine today.
- **`reprice_ladder()`** — marks held bonds. Now returns `real_price`, **`real_value`**
  (t0 rands), **`factor`**, `index_ratio` (reporting only) and `rand_value = real_value ×
  factor`. At `month = 0` factor is 1 and `sum(rand_value) == total_cost` by construction.
- **`extend_ilb_ladder()`** — the annual additive purchase. Returns `incremental_units`,
  `bond_cost_real` / `bond_cost` / `factor`, and then — deliberately — a *requirement* rather
  than a payment: `cash_required_real`, `solve_start_date` and `solve_start_month`.
  **There is no `cash_top_up` or `harvest_needed` any more.** Those were spendable figures that
  were wrong (defect 7), and the shortfall genuinely cannot be computed here: it depends on what
  the pooled cash account will hold on `solve_start_date`, which is engine state. Removing them
  rather than deprecating them is the point — leaving a wrong number in a return list is what
  lets it be spent. `fresh` is diagnostics only: **do not read `total_cost`/`bond_units` off
  it**, they double-count the anchor's already-held portion, and its money is real.
- **`build_repricing_table()`** — still explicitly **TODO / PLACEHOLDER**. Feeds nothing.

#### How `extend_ilb_ladder()` works, and why it tops up rather than rebuilds

The held bond with the **latest** redemption date (the "anchor") pays its entire remaining
value as **one lump sum** on its redemption date. Buying **more of that same bond today, at
today's price** lets that lump sum stretch further — strictly more capital-efficient than
starting a fresh sub-ladder at the boundary date, which would treat the anchor as
already-spent (wrongly — it is still buyable today) and demand an unnecessary cash top-up.

Two subtleties:

- **`solve_start_date <- anchor_date - 1`.** `optimize_ilb_ladder()`'s eligibility test is
  `redemption_date > start_date` (strict), so using the anchor's own redemption date would make
  it fail its own test. Backing off one day keeps it eligible without pulling in its earlier
  coupons (~6 months back) and — since no ILB here redeems on the 1st — without shifting any
  bond's month bucket.
- **Incremental units are computed only over `fresh$eligible_bonds`.** Every other held bond
  redeems strictly before `solve_start_date`, so it is out of scope, not "reduced to zero".
  Comparing the full held vector would misread that as "sell this back".

It re-solves the whole open block at **this year's** withdrawal level — deliberate, so an
income change is picked up for the anchor's already-open block too. It works across a sequence
of yearly extensions with no lookahead: the anchor is re-derived from current holdings every
call, never tracked as state.

### `Functions/Real_Yield_Curve.R`

`real curve(t, path) = nominal curve(t, path) − breakeven(t, path)`.

- **`simulate_breakeven_inflation(horizon_months, n_sims, theta = 4.5, kappa = 0.15,
  sigma = 1.0, x0 = theta, seed = 4501)`** — monthly Euler discretisation of an OU process, in
  **percentage points** (matching the nominal curve's units).
- **`build_real_yield_curve(yc, breakeven_sim)`** — returns `get_real_curve(month, sim,
  include_residual)`, mirroring `yc$get_curve()` exactly. Validates shape against `yc`.

**`kappa` and `sigma` are explicitly flagged in-file as uncalibrated placeholders**, exposed as
named arguments so they can be swept. `theta = 4.5` is from the brief. Also simplified:
breakeven is a **single scalar per (month, sim) subtracted flat across every tenor**.

### `Functions/ARVA.R`

Reads the mortality table into a global `data` (age + male `qx`) at source time.

- **`survival_probability(age_now)`** — `1 − qx`.
- **`arva_annuity_factor(age, nominal_curve_vec, nominal_tenors_months, max_age = 90)`** —
  `Σ_t tPx / (1+y_t)^t`, discounted at the **NOMINAL** curve. `EPort` is nominal, so `EPort/af`
  only means something if `af` is built off a nominal curve. Supplied per path, per year.
- **`run_arva_strategy(...)`** — standalone single-path reference implementation. **Not used**
  by the Monte Carlo, which implements the same mechanic inline.

### `Functions/Decision_Matrix.R`

**`decision_matrix(funded_ratio, equity_return, inflation_rate, current_income, defend_cut)`** —
a 2×2 on *funded ratio ≥ 1* × *trailing 12-month equity return > 0*.

| | Market up | Market down |
|---|---|---|
| **Surplus** | **Extend & Harvest** — extend the ladder, harvest equity. **Income unchanged.** | **Wait & Hold** — change nothing |
| **Deficit** | **Repair** — change nothing, let equity recover | **Defend** — cut real income by `defend_cut` |

`current_income` is a **t0-real** level. `inflation_rate` is now used only to classify state, not
to escalate anything.

### `Functions/yield_curve_simulation.R`

**`simulate_yield_curves(data, start_date = "1994-01-01", n_pca_components = 3, block_size = 6,
horizon_months = 360, n_sims = 200, seed = 2026)`** — PCA on historical curves, AR(1)-simulated
PC scores, block-bootstrapped residuals via the shared `moving_block_bootstrap()`. Returns
`get_curve(month, sim, include_residual = TRUE)` (named vector, tenor labels like `"120M"`),
plus `mean_curve`, `loadings_k`, `ar1_fits`, `pc_sim`, `resid_sim`, `tenors_months`, `k`,
`var_explained`.

### `Functions/Dynamic_Ladder.R` — the simulation engine

- **`compute_funded_ratio(...)`** — total assets ÷ PV of the retiree's **whole** liability:
  every future expected expense to `max_age` **plus the bequest**. **Every input is nominal**, as
  at this path's current month; `expected_annual_expense` must be `real_income[s] * factor(m, s)`
  and `bequest_nominal_now` must be `bequest_target_real * factor(m, s)`.

  **The bequest leg was added deliberately.** The retiree stated two goals — an income *and*
  something left at the end — so "funded" has to mean able to meet both. Pricing only the income
  made the ratio flatter than the retiree's own objective, and is a large part of why Extend &
  Harvest fired on most reviews even on paths that ended far below target. The bequest is
  projected forward at the flat `inflation_rate` and discounted on the nominal curve — the same
  convention as the income leg, so one calculation never uses two conventions. Returns
  `pv_income` and `pv_bequest` separately so the split is inspectable.
- **`run_dynamic_ladder_simulation(..., cpi_t0, decisions_enabled = TRUE, audit = NULL)`** —
  one monthly loop over `horizon`, every path carrying its own state.

Per-path state: `phase`, `ladder_years_current`, **`real_income`** (t0-real), `bond_sale_amount`,
`ladder_end_month`, `arva_year_index`, `ladder_locked`, `bond_holdings` (sized to the **full**
universe), `cash_account`, `EPort`.

**Two deposit schedules** are carried: `real_deposits` (contractual, t0 rands,
path-independent for the initial ladder so computed once) and `deposits_by_month` (nominal, per
path). The nominal one is **not** derived from the real one — it is built independently from
the same cash flows, so the `deposit conversion` audit genuinely tests
`nominal_bond_deposits()` rather than restating its own arithmetic.

**Annual check** at months 13, 25, 37… (`m > 12 && (m−1) %% 12 == 0`), ladder-phase paths only:

1. **Exit check FIRST, unconditionally.** If `remaining_years <= 1e-9`, liquidate into equity,
   flip to ARVA, stamp `ladder_end_month`. Must precede any other use of `remaining_years` — in
   R, `1:0` is `c(1, 0)`, not empty. **Hitting `max_ladder_years` does not end the ladder** — it
   only caps further extension.
2. **Reprice per path, inside the per-path loop** at `month = k`. The real curve is stochastic
   *per path*; **hoisting this out would silently apply one path's curve to every path**. It is
   also why the run is slow.
3. Funded ratio (on `real_income × factor`) + trailing 12-month equity return →
   `decision_matrix()` → log.
4. **Wait & Hold / Repair** → nothing. **Defend** → cut `real_income`; no holdings change.
   **Extend & Harvest** → if `ladder_locked` or `capped`, fully inert. Otherwise: build the
   increment's deposit schedules, **size the cash top-up as a shortfall** (below), check
   affordability (`harvest_needed > EPort` → skipped and logged), then pull `harvest_needed`
   from equity, add `cash_top_up` to cash, **ADD** (never swap) the incremental units, and add
   the increment's deposits to **both** schedules. Income is not touched.

**Sizing the extension's cash top-up.** `extend_ilb_ladder()` hands back a *requirement* — the
opening balance its sub-ladder needs on `solve_start_date` — not a payment. The engine projects
its own pooled account forward to that month in closed form, through the deposit schedule it
already holds (including the coupons of the bonds being bought right now):

```
opening(m*) = cash * g^(n+1) + SUM_j net_(m+j) * g^(n-j),    g = 1 + i,  n = m* - m
net_mm      = deposits_by_month[mm] + incremental_deposits[mm]
              - real_income/12 * factor(mm)
cash_top_up = max(0, cash_required_real * factor(m*) - opening(m*))
```

and harvests only the gap. In most years the account is already carrying enough and the gap is
zero — which is the whole point, since an anchor that has not moved does not need its bridge
bought a second time. The withdrawal leg assumes today's real income holds, which is the right
forward assumption: a later Defend cut only reduces it.

This is also why `cash_buffer_months` is **not** passed down to the sub-solves. The initial
ladder is bought with a stated margin; each extension is then sized against the margin the
account is projected to still be carrying, rather than stacking a fresh one on top every year.

**Monthly cash mechanics**, every path, every month:

```
opening(m) = closing(m-1) * (1 + i)        [no interest in month 1]
closing(m) = opening(m) + deposits(m) - withdrawal(m)
```

- *Ladder*: `withdrawal = real_income[s]/12 * factor(m, s)`.
- *ARVA*: on each 12-month anniversary **of that path's own** ladder end, strike the entitlement
  on the **whole investment portfolio net of the bequest reserve**, floor it at the secured real
  income, then fund it from the cash already held before touching equity:

  ```
  portfolio  <- EPort[s] + cash_open[s]         # equity AND the bank account
  years_left <- max_age - age_now
  pv_bequest <- bequest_target_real * factor(m,s) * (1+inflation_rate)^years_left *
                (1 + y_T)^(-years_left)         # y_T off the NOMINAL curve
  w_target   <- max(0, (portfolio - pv_bequest) / af)
  w_floor    <- wd * pot * factor(m, s)         # the level they RETIRED on, never Defend-cut
  w          <- min(max(w_target, min(w_floor, max(0, portfolio))), max(0, portfolio))
  transfer   <- max(0, min(w - cash_open[s], EPort[s]))   # only the shortfall
  EPort[s]   <- EPort[s] - transfer
  current_monthly_withdrawal[s] <- w / 12
  ```

  **Why it amortises to the bequest, not to zero.** A plain ARVA spends the portfolio to nothing
  by `max_age`, which put it in direct conflict with the success criterion: any efficiency gain
  was converted into consumption and scored as a *worse* bequest. Striking the annuity on the
  portfolio net of the PV of the target — the classic "annuity with a reserve" — makes the ladder
  phase and the ARVA phase pursue one goal. `af` itself is untouched: still mortality-weighted,
  still on the nominal curve, still running to `max_age`. Only the amount being amortised changes.

  **The reserve is NOT survival-weighted, and `af` is.** That is a real inconsistency and it is
  the honest one: `af` prices a life annuity, but this model has no stochastic death — every path
  runs all 360 months — and a retiree wants the full bequest left whenever they die, not the
  bequest times the probability of reaching `max_age`.

  **Why there is an income floor.** As `years_left` shrinks the reserve approaches the full
  target, so a portfolio only just above it would otherwise pay almost nothing for the last few
  years — a retiree starving to protect their own estate. The floor is **the level the retiree
  retired on — the original `wd * pot` in t0 rands**, indexed to today by that path's own
  realized CPI. It has a sharp consequence, measured and accepted: it converts a *gracefully
  declining* income into *full income until the money runs out, then zero*. At 15 paths the
  median path's worst year improved (R465,973 → R570,000) while the 5th percentile worst year
  fell to **R0** (from R191,950). The floor protects the middle and cliff-edges the tail.
  `arva_floor_years` counts, per path, the ARVA years where it bound — i.e. the years the bequest
  was deliberately sacrificed to keep eating.

  **The floor is NOT Defend-cut (changed 2026-08-25).** It used to be `real_income[s]`, the
  ladder's income, which a Defend cut lowers permanently — so a ladder-phase cut followed the
  retiree into a decumulation phase that has no ladder left to defend and no mechanism to ever
  restore the income. It also made the ARVA arm and the `static_drawdown` arm structurally
  non-comparable: the static rule's `Z` is fixed at t0 and ignores Defend (see "The static
  withdrawal rule"), so on any path that defended the two rules were being asked to deliver
  *different incomes* while being scored on the same ruin metric. Both floors are now the same
  t0-real level, `wd * pot`.

  **Defend is therefore a LADDER-PHASE guardrail only.** It still cuts the payments actually made
  while the ladder runs, and still feeds the funded ratio and the extension sizing through
  `real_income` — but it no longer binds the post-ladder rule, so a path that defended steps back
  **up** to the full level at its first ARVA withdrawal. `real_income_final` is now a record of
  what the ladder phase paid, not a predictor of the ARVA floor. **This raises ARVA's measured
  ruin**, because it removes the relief that defended — i.e. already struggling — paths used to
  carry into ARVA; every ARVA figure recorded before this date is stale (see "Results recorded
  before 2026-08-25" below).

  **Why the base is equity + cash.** The cash account is part of the retiree's wealth, not a
  conduit bolted to it. Pricing the annuity off equity alone both understates what they can
  afford and ignores a balance that is already sitting there — which is precisely how the
  ladder-phase residual used to survive untouched all the way to month 360.

  `cash_open[s]` is the right cash figure: the closing balance of month `m-1` with this month's
  interest already credited. `cash_account[s]` has not been updated for month `m` at that point
  in the loop.

  **Why it spends cash first.** `transfer` is only what the existing balance cannot cover, so
  equity is left invested wherever the bank account can carry the year alone. This is what
  progressively drains the residual instead of letting it ride to the end. It also self-heals an
  overdraft: a negative `cash_open` makes `transfer` larger by exactly the overdraft, repaying it
  out of equity.

  The clamps matter. `min(..., EPort[s])` stops the transfer manufacturing equity that is not
  there; `max(0, ...)` stops a negative equity balance being "sold". A shortfall neither sleeve
  can meet simply drives cash negative, which is the accepted behaviour everywhere else. The
  clamp is on the **withdrawal**, never on `EPort` — the old `max(EPort - w, 0)` wrote off a
  negative equity balance and broke the terminal reconciliation.

  **Interest is not paid out separately, and does not need to be.** It accrues in the account,
  and because the entitlement is struck on equity *plus* cash, every rand of interest raises next
  year's `w` and is spent through that. An earlier revision added the interest directly to each
  month's payment; sizing ARVA on the full portfolio subsumes it, so that was reverted.

  Measured effect of sizing on equity + cash (15 paths, vs the equity-only rule): terminal
  **residual cash collapses from R692,441 to R60,060** nominal, terminal **equity rises**
  R1,883,676 → R2,132,722, total real income is marginally **higher**, and paths ending in
  overdraft go from 2/15 to 0/15. Returned per path as `arva_equity_drawn`.

  Measured effect of adding the bequest reserve on top (15 paths, vs amortising to zero):

  | | ARVA → zero | ARVA → R1m bequest |
  |---|---|---|
  | Terminal equity (nominal median) | R2,132,722 | **R7,490,968** |
  | Terminal wealth, real (median) | — | **R1,333,258** (clears the R1m target) |
  | Ruin | 80.00% | **46.67%** |
  | Total real income (median) | R24,846,466 | **R25,360,058** |
  | ARVA years where the floor bound | — | 69 of 246 (28.0%) |

  **Both income and terminal wealth rose, and that is not a free lunch.** Withdrawing less early
  leaves more invested, and the bootstrap's equity returns comfortably exceed the nominal curve
  the annuity factor discounts at — so amortising at the nominal rate was front-loading
  consumption relative to what the portfolio could sustain. The reserve slows that down. The
  result depends on that spread holding; it would reverse under equity returns below the discount
  curve.

  **A rejected alternative, kept for the writeup.** Disbursing ARVA monthly straight out of equity
  (no float at all) was prototyped and measured: it pays 6.76% more real income than the
  float-payout rule, but raises measured ruin from 52% to 64%, because ARVA is a spend-down rule
  and converts efficiency gains into consumption rather than bequest. That trade is the clearest
  illustration of why income leads the reporting — see below.
- **No equity top-up if cash runs dry** — it simply goes negative, counted and reported.
- Equity compounds for everyone, both phases.

Returns `EPort_history`, `Cash_history`, **`Bond_value_history`**, **`Wealth_history`**
(= equity + cash + bonds, the series ruin is measured on), `Cash_deposit_history`,
`Cash_withdrawal_history`, **`Cash_interest_history`**,
**`Income_real_history`**, `ARVA_withdrawal_history`, **`deposits_by_month`**,
**`real_deposits`**, **`nominal_factor`**, `ladder_end_month`, `ladder_years_final`,
`bond_sale_amount`, `ladder_locked`, **`real_income_final`**, **`cash_negative_months`**,
**`extension_bond_cost`**, **`extension_cash_topup`**, **`n_extensions`**,
**`arva_equity_drawn`**, **`arva_floor_years`**, **`n_unaffordable`**, `decision_log`, `EPort`,
**`Cash`**, **`Wealth`**.

### `Wealth_history` now includes the bond ladder (changed 2026-08-26)

It used to be `EPort_history + Cash_history` only, so during the ladder phase it omitted the
entire bond sleeve — **R3,404,649 of a R10m pot at t0, 34% of the portfolio**, and the one asset
the whole strategy is built around. Any reading of mid-run "wealth" was of a retiree's equity and
bank account while ignoring their bonds. `Sensitivity_Analysis.R`'s graph 10 (overdraft) and
graph 12 (permanent-ruin month) both scan this matrix, so both were measuring that partial
quantity.

It is now `EPort_history + Cash_history + Bond_value_history`, where
**`Bond_value_history[k + 1, s]`** is the nominal mark of path `s`'s holdings at elapsed month
`k` — the same instant the other two record.

- **No headline number moves.** Every path's ladder empties itself through its own redemptions
  well before month 360 (see "the ladder-exit step is a no-op" below), so the last row of
  `Bond_value_history` is zero on every path and terminal `Wealth`, `ruin_prob` and everything
  derived from them are unchanged. Confirmed by re-running the base case: ruin identical to the
  pre-change figure. What changes is the **shape** of the series between t0 and the ladder's end.
- **Repriced monthly, not carried forward from the annual review.** A stale annual mark would
  still contain coupons that have since been paid into the cash account — a double count, and
  exactly the class of defect this codebase exists to prevent. The month convention makes the
  handover clean: a coupon landing in simulation month `m` is credited to cash in
  `Cash_history[m + 1, ]`, while the mark at elapsed month `m` keeps only flows strictly after
  `t0 + m` months, so it is already excluded from `Bond_value_history[m + 1, ]`. No ILB in this
  universe redeems on the 1st and t0 is the 1st, so no flow ever lands exactly on a boundary and
  slips past both filters.
- **It is affordable because of a lean marker, not because the mark is approximated.**
  `reprice_ladder()` costs ~13.6 ms per call on this universe against ~1 ms of actual arithmetic;
  the rest is per-call `data.frame` construction, the `bonds[bonds$bond_code %in% held, ]` subset
  and lubridate's `%m+%`. At ~132 ladder-phase months × 1,000 paths that overhead alone is
  ~30 minutes on a run that otherwise takes ~9. **`ladder_rand_value()`** (`ILB_Repricing.R`)
  returns the same number as a scalar, reusing per-bond cashflow schedules precomputed once by
  **`ilb_flow_schedules()`**. That precompute is exact rather than approximate:
  `single_ilb_real_cashflows()` anchors its coupon grid backwards from the bond's own redemption
  date, so the grid does not depend on `start_date` — `start_date` only filters it.
- **The two implementations are held to each other, not trusted.**
  **`boundary_check_ladder_rand_value()`** (`Invariants.R`, wired into `run_boundary_checks()`
  via a new optional `real_yc` argument) asserts
  `ladder_rand_value(...) == sum(reprice_ladder(...)$rand_value)` over a grid of `(month, sim)`
  pairs — deliberately not just t0, where they agree trivially off the same static column — and
  **stops** on any mismatch. Change one and the check fails until you change the other.

`decision_log` is now collected as a list and bound **once** — the old `rbind`-per-row was
quadratic (30,000 reallocations on a full run).

Because every path extends on its own schedule there is **no single "end of ladder" month**;
plots show the median across paths, labelled as such.

#### `ladder_locked` — near-universal at the cap, not rare

`ladder_locked` becomes `TRUE` once a path's anchor has matured with no replacement bought.
Once set, no further purchase is ever attempted.

The in-file comment used to call this rare. **It is not**: with `max_ladder_years = 15` on this
universe it is close to structural. A path that extends steadily hits the cap around year 10;
its anchor by then is **I2038** (redeems month 138); the ladder runs to month 180. There is
nothing between I2038 and I2043 to buy, so the anchor matures ~3.5 years before the ladder ends
and the path locks. The comment in the file now says so.

---

## Known limitations / active placeholders

1. **`Sensitivity_Analysis.R` is migrated onto the current API.** Every sweep point runs the real
   `run_dynamic_ladder_simulation()` — no `Reddington.R`, no duplicated
   `run_dynamic_ladder_simulation_toggle()`. Built around a single **143-point grid** (ladder
   5–15y × wd 4–10% by **0.5%**, 13 wd values, `decisions_enabled = TRUE`) plus a separately-built
   **no-ladder baseline arm** (wd 4–10%, 100% of the pot in equity at t0, decumulated by the
   engine's own ARVA code unmodified — see `Dynamic_Ladder.R`'s `no_ladder` argument, `FALSE` by
   default so every other caller, Thesis.R included, is unaffected). Every plot pulls from those
   two building blocks via `run_config()`'s cache — nothing downstream triggers a fresh
   simulation. **12 numbered graphs + 6 lettered ones (A-F), 24 PNGs + 1 CSV** (Graphs 4 and 11 each produce 5 of the PNGs, one
   per ladder length — see below). All axis/title text now reads **"Target Withdrawal (%)"**, not
   "Withdrawal Rate (%)" — relabeled throughout the file (every plot, every heatmap, every
   section-header comment) to make clear this is the swept parameter, not a realized amount.
   Two mentions of "withdrawal rate" survive elsewhere in the codebase, deliberately: `Thesis.R`'s
   `wd` parameter comment and its outlay-exceeds-pot error message both describe the actual `wd`
   value in the single-run model, not this file's sweep axis.
   - **1–2**: target-withdrawal and ladder-length multi-line sweeps, read off the grid.
   - **3**: ruin-probability heatmap, empirical optimum annotated.
   - **4**: **Decision matrix ON vs. OFF** — static vs. dynamic ladder, **2 lines**, produced
     **once per ladder length in `G4_LADDER_LINES <- c(5, 8, 10, 12, 15)`** (all five already sit
     inside `ladder_vals_grid` (5:15), so no grid extension was needed to add this). Five separate
     PNGs, same two-line format/styling throughout, ladder length in the title: the
     `BASE_LADDER_YEARS` (10y) case keeps the original filename `04_ladder_vs_noladder.png`
     unchanged; the other four get a `_<LL>y` suffix (`04_ladder_vs_noladder_5y.png`, `_8y`,
     `_12y`, `_15y`) — a naming choice, not something the task text specified, flagged when made.
     The no-ladder arm was deliberately removed from this graph and its wealth table (it still
     feeds graphs 6/8/9) — an earlier version had 3 lines here; if you're looking at old output
     expecting a no-ladder line on this specific plot, that was intentionally cut. `G4_LADDER_LINES`
     is defined once, near `BASE_LADDER_YEARS`, and reused by both the Graph 4 loop and the
     up-front config-count printout, so the two can never drift apart on which lengths are swept.
   - **5**: optimal ladder length by wd — **a table, not a plot** (`05_optimal_ladder_full_ranking.csv`
     + console), one row per wd: wd, optimal ladder length, ruin% at that optimum. Ties broken
     toward the *shorter* ladder (less capital tied up in the lower-yielding sleeve for the same
     outcome).
   - **6, 8**: terminal-Wealth and NPV small-multiple histograms, 4 combos (base case, grid
     optimum, grid worst-ruin, no-ladder) — x-axis in proper `R5,000,000`-style Rand formatting
     (`fmt_r()`, reused everywhere the file prints money), not R's default scientific notation.
     **Padding fix (2026-08-24):** `hist()` defaults to zero-padding (`xaxs = "i"`) around
     explicit `breaks`, so the outermost bar in every panel used to sit flush against the panel
     border — visually indistinguishable from the largest values being clipped, even though
     `hist()`'s own binning never actually dropped any data (verified directly:
     `sum(hist(v, breaks = brk, plot = FALSE)$counts) == length(v)` held for every combo before
     the fix). `plot_hist_grid()` now passes an explicit `xlim` padded 4% beyond the real data
     range on each side (R's own default `xaxs = "r"` padding, made explicit), computed
     independently per call — graph 6 (Wealth) and graph 8 (NPV) each get their own range, since
     the two quantities aren't comparable and shouldn't share one.
   - **9**: NPV heatmap, single-hue sequential scale, prints whether the ruin-optimal and
     NPV-optimal grid points agree (on one recorded run they **diverged**: ruin minimized at
     14y/wd 4%, NPV at 9y/wd 4% — a shorter ladder leaves more of the pot compounding in equity,
     higher expected payout at the cost of thinner downside protection).
   - **10**: **overdraft-month heatmap** — `min_overdraft_month` per config: the earliest
     simulation month (1–360) any sufficiently-sampled path had **absolute** Wealth
     (EPort + Cash + bonds, since 2026-08-26 — this metric previously read a Wealth_history that
     excluded the bond sleeve entirely, so during the ladder phase it was testing a retiree's
     equity and bank account while ignoring their bonds; every recorded run of this heatmap
     predates that fix and found zero breaches, which is now even more expected)
     touch or cross zero, distinct from graph 3's target-relative terminal `ruin_prob` — see
     defect 6 above, the ladder/cash account are solved to never breach under the *assumed*
     inflation rate, so a breach means realized conditions outran that buffer. **Never called
     "ruin" in code.** **Threshold is `Wealth <= 0`, not `Wealth < 0`** — touching zero counts as
     a breach, not just crossing below it. `overdraft_month` is derived from
     `sim_result$Wealth_history` *inside* `run_config()`, before that full history matrix is
     discarded (only the derived length-`num_sims` vector is cached, matching the file's stated
     memory discipline). LOWER is worse (earlier failure) — the opposite direction from
     `ruin_prob` — so the color palette runs the **opposite** way too (un-reversed `"RdYlGn"`, not
     `rev()`'d): confirmed by tracing the code, not just relabeled. Both extremes are annotated
     (worst = earliest failure anywhere plotted; best = latest first-failure *among plotted cells*,
     explicitly caveated in its own label since a blank cell — too few breaching paths — is at
     least as good and arguably better). A config's `min_overdraft_month` is NA (blank/grey, never
     zero) unless `n_overdraft >= MIN_OVERDRAFT_N <- ceiling(0.05 * num_sims)` — a single-path
     extreme statistic is far noisier than a mean at the same sample size, so 5% was chosen sized
     for an eventual 1,000-sims/point run (50 breaching paths, non-noisy) rather than whatever
     `SWEEP_NUM_SIMS` happens to be on a given test run.

     **Every breach is also classified ladder-phase vs. post-ladder**, per path, per config:
     `ladder_phase_overdraft_count <- sum(overdraft_month <= ladder_end_month)` (a breach exactly
     *at* `ladder_end_month` counts as ladder-phase — that is the last simulation month still in
     ladder phase, confirmed by tracing `months_into_arva <- m - ladder_end_month[s] - 1` in
     `Dynamic_Ladder.R` and by a synthetic boundary-case unit test). Summed across every config
     into one end-of-run headline line rather than a plot or a blocking gate — the point is a
     validation signal, not an expected outcome: the ladder/cash account is solved to never
     breach before its own end under the assumed inflation rate, so a materially nonzero count
     here would mean that design assumption is failing in practice, not that the model found a
     bug. Staleness is keyed specifically on this field (not on `overdraft_month`'s mere presence)
     precisely because a large batch of pre-existing cache files already had `overdraft_month`
     from before this field was added — keying on the older field would have wrongly accepted
     those as current.

     **On the full run recorded at `SWEEP_NUM_SIMS = 50` (234 configs, ~53 min including one
     external kill and a clean disk-checkpoint resume): zero paths breached anywhere across the
     entire run, 0/0 of those during the ladder phase** — the heatmap renders its "nothing to
     plot" panel. Consistent with an earlier `169`-config run's finding (also zero breaches) and
     the most direct empirical confirmation yet that overdraft is a much rarer failure mode than
     terminal ruin (which hit 90–100% at the same grid's most stressed cells in the same run).
     Whether either heatmap or the breach count shows anything at `SWEEP_NUM_SIMS = 1,000` is
     still open. Building this also surfaced and fixed a latent crash in the shared
     `bilinear_upsample()` helper (used by all three heatmaps): it errored if any row/column had
     fewer than 2 non-NA points — never hit by the denser ruin/NPV heatmaps, but a near-certainty
     here given how sparse overdraft data is; now degrades to NA instead.
   - **11**: **ARVA vs. static withdrawal (post-ladder)** — a second post-ladder decumulation
     rule, and deliberately the *fixed-liability* opposite of ARVA rather than a simpler cousin
     of it. **Rewritten 2026-08-25** (see "The static withdrawal rule" below for the full
     mechanic and for what it replaced): the retiree draws a **constant REAL amount `Z`**, struck
     once at t0 as `static_drawdown_pct` × **full t0 assets** (bonds at cost + opening cash +
     equity, which sum to `pot` by construction), escalated thereafter by **each path's own
     realized CPI** — never by the flat `inflation_rate` assumption. No income floor, no
     bequest-reserve amortization, no mortality/annuity-factor weighting, and **no percentage
     ever re-applied to a later balance** — the percentage sets `Z` and is then done. Like ARVA
     it funds the year **cash first**, selling equity only for the shortfall, and the **full
     year's withdrawal sits in the cash account at the start of the withdrawal year**.
     Implemented as a `post_ladder_rule = c("ARVA", "static_drawdown")` argument on
     `run_dynamic_ladder_simulation()` (`Dynamic_Ladder.R`), branching only inside the existing
     annual post-ladder block — the monthly cash mechanics and everything ladder-phase are
     untouched. `static_drawdown_pct` defaults to the config's own `wd` when swept at that value,
     so `Z = wd × pot` — numerically the same real income the ladder itself secures.
     `run_config()`'s cache key includes both `post_ladder_rule` and `static_drawdown_pct` so the
     two rules' results can never collide. **The rewrite invalidates every cached
     `_RULE=static*` entry** — those hold results from the old percentage-of-equity rule and are
     NOT detected as stale by the schema check (the cached *fields* are unchanged; only their
     meaning moved), so delete them by hand before the next sweep:
     `rm Runs/sensitivity_cache/*RULE=static*`. Plotted as its own standalone 2-line graph, swept
     across the same target-withdrawal grid, same `ruin_prob` metric. **Extended (2026-08-24) to
     every length in `G4_LADDER_LINES`**, not just `BASE_LADDER_YEARS` — `G4_LADDER_LINES` is
     reused from Graph 4's own definition, not redefined, and the two graphs share a single
     `ladder_suffixed_filename()` helper (factored out of what was Graph 4's inline naming
     ternary) so their five-file naming convention can never drift apart: `BASE_LADDER_YEARS`
     (10y) keeps the original `10_arva_vs_static_drawdown.png` filename, the other four lengths
     get a `_<LL>y` suffix.
   - **12 (NEW, 2026-08-24)**: **permanent-ruin-month heatmap** — `min_permanent_ruin_month` per
     config, same grid/axes/direction/palette/annotation conventions as graph 10 (both now share
     one generic `plot_worst_best_month_heatmap()` helper, parameterized on title/key/path-noun
     text only - graph 10's own call passes the original wording unchanged, so its output is
     byte-for-byte identical to before the refactor). Distinct from BOTH graph 10
     (`overdraft_month`: absolute Wealth vs. zero, no target, any breach counts, typically sparse)
     and graph 3 (`ruin_prob`: target-relative but terminal-only, no timing of *when* a path
     became irrecoverable). `permanent_ruin_month[s]` is found by scanning backward from month
     `horizon` for the latest month a path's Wealth was still `>= ` that month's own
     bequeathment target; the month right after is `permanent_ruin_month`, or month 1 if the path
     was never above target. NA if the path is not terminally ruined - a path that dips below
     target and recovers by month `horizon` does not count, however long or deep the dip. The
     target series is `bequeathment_target_real` (the identical real figure `ruin_prob` is tested
     against) reinterpreted nominal at *every* month via `nfac_all[t+1, ]`, rather than only once
     at `nfac_all[horizon+1, ]` as the terminal-only test does - not a different or new target,
     see the fuller note on this in "The bequeathment target, reinterpreted per-month" below.
     **A path qualifies here if and only if it fails the exact same terminal test `ruin_prob`
     already uses**, so `n_permanent_ruin` must always exactly equal `round(ruin_prob *
     num_sims)` for the same config - enforced with `stopifnot()` inside `run_config()` on
     **every single config**, not just asserted in a comment. Verified twice on real data: held
     with zero mismatches across all 270 feasible configs in the 2026-08-24 real run (checked both
     by the assertion itself, which would have halted the run on failure, and independently by
     re-parsing the console log after the fact), and separately in a 30-sim smoke test beforehand.
     Same `MIN_OVERDRAFT_N`-style min-n gating as graph 10, reusing that constant unchanged (not a
     new threshold) - but unlike graph 10, this heatmap is **well-populated, not sparse**, exactly
     because of the invariant above: `ruin_prob` already reaches 90-100% at this grid's most
   - **A–F (NEW, 2026-08-26)**: **three metrics × two post-ladder rules, by ladder length** —
     six plots sharing one x-axis (target withdrawal), one line set **{0, 5, 8, 12, 15} years**,
     and one set of held-fixed settings (decision matrix ON, bequest **R1,000,000 in T0-real
     rands** — the file-wide default, not a per-graph override). Only (metric) × (rule) varies:

     | | ruin | NPV | terminal wealth |
     |---|---|---|---|
     | **static real withdrawal** | A `12_ruin_vs_wd_static.png` | B `13_npv_vs_wd_static.png` | C `14_terminal_wealth_vs_wd_static.png` |
     | **ARVA** | D `15_ruin_vs_wd_arva.png` | E `16_npv_vs_wd_arva.png` | F `17_terminal_wealth_vs_wd_arva.png` |

     **Ladder = 0 is the `no_ladder` arm**, not a zero-length ladder: 100% of the pot in equity
     at t0, decumulated by the post-ladder rule **from month 1**, so the static 0y line pays a
     constant real `Z = wd × pot` for the whole 30 years.

     **The decision matrix setting is deliberately not uniform across the lines.** The four real
     ladders (5, 8, 12, 15y) run with it **ON**; the 0y arm runs with it **OFF**, and
     `af_config()` passes `decisions_enabled = FALSE` explicitly rather than leaning on
     `run_config()`'s internal forcing (the two are equivalent today — the `no_ladder` cache key
     omits the DM flag entirely — but the explicit form puts the intent in the code and survives
     any future change to that default). This is not a caveat on the graphs, it is what the 0y
     line *means*: it stands for having no bond ladder at all, so it must not extend, hold,
     repair or defend anything. An arm with no ladder that could still take ladder decisions
     would not be the comparator these six graphs exist to provide. Both the legend
     ("No ladder (0y, decisions OFF)" vs "Ladder 8y (decisions ON)") and the subtitle say so on
     the plot itself.

     **Not a duplicate of graph 1**, though A and D look close: graph 1 plots ruin vs wd for
     ladder {5, 8, **10**, 12, 15} under **ARVA only**. D swaps 10y for the no-ladder arm, and A
     has no equivalent at all — graph 11 compares ARVA vs static at a *fixed* ladder length, one
     plot per length, and never puts the lengths together on a single static-rule axis.

     **Units: B/C/E/F are all T0-real medians**, so the four are comparable to each other. NPV is
     real by construction; terminal wealth uses a new **`Wealth_real`** vector cached by
     `run_config()` (`sim_result$Wealth / nominal_factor[horizon + 1, ]`, the same conversion
     `compute_npv()` makes internally), *not* the nominal `Wealth` that graph 6 plots. This
     deliberately does not inherit graph 6's nominal convention — see the units caveat above.

     **`Wealth_real` is a cache schema change**, so it is now the field `run_config()`'s staleness
     check keys on, replacing `n_permanent_ruin` per this file's own rule of always keying on the
     *newest* field. Every pre-existing cache entry is therefore stale and will be re-simulated.

     **New simulation cost: 13 configs** — the static `no_ladder` arm only (one per wd). The ARVA
     lines reuse the main grid and the existing no-ladder arm; the static 5/8/12/15y lines reuse
     graph 11's sweep, which already covers all four via `G4_LADDER_LINES`. Total configs the file
     may simulate moves **286 → 299**.

     stressed cells, so `n_permanent_ruin` clears the threshold easily there.
   **The NPV metric** (`NPV_path = PV(withdrawal stream) + PV(terminal Wealth)`) is computed
   entirely in T0-real rands — the withdrawal leg reuses the engine's own `Income_real_history`
   rather than re-deriving a real/nominal conversion, and terminal Wealth is deflated by the
   engine's own `nominal_factor` before discounting — at a fixed `DISCOUNT_RATE_REAL = 3%`,
   deliberately *not* `cash_annual_rate`, on two grounds that hold **regardless of its current
   sign**: it is a live policy rate (see `Thesis.R`'s own comment, which explicitly flags it for
   revisiting whenever it's next recalibrated), not a structural valuation assumption, so tying a
   30-year NPV benchmark to it would make that benchmark move every time the policy rate does; and
   it prices a specific instrument (the ladder's cash bridge, via the Fisher real rate) rather than
   a general cost of capital suitable for comparing strategies. (At the earlier `cash_annual_rate =
   5%` against 5.8% inflation the implied real rate was negative, −0.756% — which would have made
   NPV read backwards as a success metric on its own; at the current 7% it is positive, ≈+1.13%, so
   that specific failure mode no longer applies, but the two reasons above hold either way — see
   the fuller version of this note in `Sensitivity_Analysis.R`'s own header comment.)
   Runs at `SWEEP_NUM_SIMS` — **not a fixed value**; it has been changed repeatedly during
   development (200 → 1,000 → 50, at various points, sometimes by direct edits outside any
   session) — check the constant rather than assuming a number. `run_config()`'s in-memory cache
   holds `ruin_prob`, `n_overdraft`, `ladder_phase_overdraft_count`, `n_permanent_ruin`,
   `min_permanent_ruin_month`, and three length-`num_sims` vectors (`Wealth`, `NPV`,
   `overdraft_month`; `permanent_ruin_month` is a fourth) per config, not the full `sim_result` —
   a few hundred KB total across the whole grid, not the few-hundred-MB a full-`sim_result` cache
   would need; checked explicitly each time a version of this file has added another field, not
   assumed. **The cache key
   includes `num_sims`** (`wd=..._LL=..._DM=..._N=<num_sims>`) specifically so a `SWEEP_NUM_SIMS`
   change can never silently reload results computed at a different precision — different sim
   counts coexist independently in `Runs/sensitivity_cache/`. **Cache schema changes are detected,
   not silently accepted**: a cached config missing a field the current code expects is treated as
   a cache miss and re-simulated, not returned as an incomplete object. Staleness is keyed on the
   **newest** field a schema change introduces, never an older one that might exist under a stale
   definition — when the overdraft threshold changed from `Wealth < 0` to `Wealth <= 0` and
   `ladder_phase_overdraft_count` was added, ~432 existing cache files already had the *older*
   `overdraft_month` field (from before that redefinition), so keying staleness on
   `overdraft_month`'s mere presence would have wrongly accepted them as current; keying on
   `ladder_phase_overdraft_count` instead correctly forced a full re-simulation of the grid.
   **Disk checkpointing**: each config's result is written to `Runs/sensitivity_cache/*.rds` as it
   completes. This was added mid-development after the sweep's background process was killed by
   the environment three times in one run (external stops, not bugs — every kill left a clean log
   with no R error); a plain re-run of the file after a kill reloads every already-completed config
   from disk and resumes from the first missing one. It has since paid for itself again: the
   234-config real run that validated the overdraft-threshold change, the ladder-phase breach
   count, the static-drawdown comparator and the per-ladder-length Graph 4 was itself killed once
   partway through (at ladder=8y of 11) and resumed cleanly with zero lost work. Individual config
   runtimes have been observed to range from under 10 seconds to over 5 minutes for the *same*
   config on different runs, purely from shared system load (see limitation 2) — plan for that
   variance, not the best case.
2. **The run is slow: ~1.8 s/path → roughly 30 minutes for 1,000.** The cost is the
   per-(path, month) repricing that path-dependent curves *require*. Vectorising
   `reprice_ladder()` across paths is the obvious win and is what would make a 1,000-path
   sensitivity sweep practical.
3. **Breakeven inflation is uncalibrated.** `kappa = 0.15`, `sigma = 1.0` are explicit
   placeholders; the breakeven has no term structure. Both flagged in-file.
4. **The cash account can go negative — deliberately.** Nothing tops it up from equity mid-ladder; the ladder
   is solved to be solvent under the *assumed* inflation rate, so hotter realized inflation
   outspends the buffer. Counted and reported per run, not treated as an audit failure.
5. **The additive-only extension cannot shrink or patch an already-bought block.** A Defend cut
   leaves existing bonds over-funding their committed months. Known, accepted.
6. **A Defend cut is permanent** and compounds (0.95¹⁰ = 60%). Deliberate — see "The income
   mechanic".
7. **Mortality uses male `qx` only.** It feeds only the ARVA annuity factor — no survival
   weighting of outcomes, no stochastic death, so every path runs all 360 months.
8. **Ruin is a terminal-wealth test only.** It asks whether month-360 wealth clears the real
   bequest target; it says nothing about the *path* — a retiree who spent years in overdraft and
   recovered scores identically to one who never did. The income block, not the ruin figure, is
   where path quality shows up.
9. **The bootstrapped bond return series is computed and never used** (`bond_monthly_returns`).
10. **Fractional bond units** — the backward pass is continuous, not integer.
11. **No baseline comparator against a *named* strategy.** Hulett & Swanepoel (2024), named in
    the proposal, is not implemented. `decisions_enabled = FALSE` gives a static-ladder arm and
    `Sensitivity_Analysis.R`'s no-ladder arm (100% equity, ARVA from month 1 — see limitation 1)
    gives a no-ladder-at-all arm; both are now run and compared on ruin, terminal wealth and NPV,
    which covers the *comparison* half of this job even though the *specific* Hulett & Swanepoel
    rule still is not implemented.
12. **ILBs are treated as exactly real.** SA ILBs index off a 4-month-lagged, daily-interpolated
    CPI, so a flow is fixed to the price level of four months earlier and is not exactly
    constant in real terms. Flagged in-file as second-order — and note that the model's
    start-of-month indexing convention errs in the same direction as the real lag.
13. **The funded ratio flatters.** It discounts a 5%-escalating expense stream at nominal curve
    yields (~9–10%), so `funded_ratio ≥ 1` is common even on paths that end far below target.
    That is a modelling question, not an arithmetic one — the audit confirms the ratio is
    computed on the right money, not that the rule is a good rule.

### The bequeathment target, reinterpreted per-month (`Sensitivity_Analysis.R`'s graph 12)

Written so a future revisit can understand exactly what graph 12's `permanent_ruin_month` does
with the bequeathment target without re-deriving it, or cleanly remove the per-month extension
and fall back to the terminal-only lookup if it turns out not to be wanted.

**What exists everywhere else in this file (and in `Thesis.R`):** `bequeathment_target_real`
(`= bequeathment_pct * pot`, a single fixed T0-real rand figure) is converted to nominal terms
**once**, at the very end of the horizon, via `nfac_all[horizon + 1, ]` — that is
`bequeathment_target_path`, and it is what `ruin_prob` is tested against
(`Sensitivity_Analysis.R` line ~298: `bequeathment_target_path <- bequeathment_target_real *
nfac_all[horizon + 1, ]`).

**What graph 12 does differently:** inside `run_config()` (`Functions/Sensitivity_Analysis.R`,
around line 646-647), the exact same `bequeathment_target_real` is converted to nominal terms at
**every** month of the horizon instead of only the last one:

```r
wealth_hist <- sim_result$Wealth_history[-1, , drop = FALSE]           # [horizon x n_sims]
target_hist <- bequeathment_target_real * nfac_all[-1, , drop = FALSE]  # SAME shape, SAME rows
```

`nfac_all[-1, ]` drops the row-1 (t0) entry the same way `Wealth_history[-1, ]` drops its row-1
opening balance, so row `t` of each lines up with simulation month `t` with no re-indexing.
**This is the same real target, reinterpreted at each month via that path's own realized CPI —
not a different or newly-invented target.** Row `horizon` of `target_hist` is, by construction,
identical to the existing `bequeathment_target_path` (both are `bequeathment_target_real *
nfac_all[horizon + 1, ]`), which is exactly why the CRITICAL INVARIANT in graph 12's own
description above holds: `terminally_ruined <- wealth_hist[horizon, ] < target_hist[horizon, ]`
is not a second derivation of `ruin_prob`, it is a re-read of the identical terminal test.

**Why per-month, not just terminal:** `ruin_prob` alone says whether a path ends below target; it
says nothing about *when* it became irrecoverable, which is what graph 12 exists to show (the
motivation matching graph 10's absolute-Wealth timing, but target-relative and non-recovering
instead of absolute-zero and any-breach).

**To cleanly revert to the terminal-only lookup** (remove the per-month extension entirely,
should it turn out not to be wanted): in `run_config()`, replace the `target_hist` line above
with a single terminal-only value (`target_final <- bequeathment_target_real * nfac_all[horizon +
1, ]`), replace every other reference to `target_hist[m, ]` inside the `permanent_ruin_month`
loop with `target_final` (there is no other timing information to preserve once the target is
terminal-only, so the backward scan over months becomes meaningless — `permanent_ruin_month`
would collapse to "does this path ever cross below target and never come back," which is a
different, cheaper question than what graph 12 currently answers), and remove graph 12's own
section and the `permanent_ruin_mat` grid-loop block that feeds it. `ruin_prob` itself is
untouched either way — it already used only the terminal row.

---

## Suggested next steps

1. **Run `Sensitivity_Analysis.R` at full precision.** The migration is done (see limitation 1);
   `SWEEP_NUM_SIMS` has been changed repeatedly during development (200 → 1,000 → 50 at various
   points) — check the constant rather than assuming a value, and raise it once thesis-quality
   sweep numbers are needed. Nothing else in the file has to change to do that. Note the schema
   caveat under limitation 1: a change that adds a new cached field (like `n_permanent_ruin`)
   makes *every* existing cache entry stale regardless of `SWEEP_NUM_SIMS`, so the next run after
   such a change is a genuine full re-simulation even if the sim count itself hasn't moved — this
   has now happened twice for real: first when the overdraft threshold changed to `<= 0` (234
   configs, ~53 min at `SWEEP_NUM_SIMS = 50`), then again when graph 12's `permanent_ruin_month`
   was added and Graph 11 was extended to all five `G4_LADDER_LINES` (**the current total is 286
   configs**, up from 234 - Graph 11 now contributes 5× the configs it used to), which
   re-simulated the entire grid again from scratch (~53 min at the same sim count, one external
   kill and a clean checkpoint resume mid-run). **The 286-config figure, not 234, is current** as
   of 2026-08-24 - re-check `n_grid + n_extra_configs`'s own printed total rather than assuming
   either number, since a future schema or grid change will move it again.
2. **Wire the grid/no-ladder comparators into a full bundle comparison.**
   `Sensitivity_Analysis.R` compares the static ladder (`decisions_enabled = FALSE`) against the
   dynamic ladder on ruin, terminal wealth and NPV (graph 4), and separately compares both against
   a no-ladder-at-all baseline (graphs 6, 8–9) — a strict superset of the old "build a static
   comparator" ask, though graph 4 itself no longer includes the no-ladder line (deliberately cut
   — see limitation 1). What is still missing: `Run_And_Save.R` + `compare_runs()`, the machinery
   for saving each arm as its own labelled *bundle* the way Thesis.R's headline run is inspected,
   are untouched (`Run_And_Save.R` still hardcodes `decisions_enabled = TRUE` in its saved
   `params`), and Hulett & Swanepoel (2024) specifically is still not implemented as a named
   strategy — the no-ladder arm is a useful floor, not a stand-in for that rule.
3. **Sanity-check the NPV metric's discount-rate assumption.** `DISCOUNT_RATE_REAL = 3%` is a
   single fixed constant (`Sensitivity_Analysis.R`), chosen as a reasonable real-terms assumption
   but not calibrated or swept. Graph 9 already shows the ruin-optimal and NPV-optimal grid points
   can diverge (14y/wd 4% vs 9y/wd 4% on one run) — worth checking whether that ordering is stable
   across a plausible range of discount rates before leaning on it, and whether the NPV metric
   belongs in Thesis.R's own reporting alongside the income/ruin figures, not just the sensitivity
   sweep.
4. **Re-run the overdraft-month heatmap (graph 10) at higher precision.** Three full runs recorded
   so far at `SWEEP_NUM_SIMS = 50` — an earlier 169-config grid, a 234-config grid, and the
   current 286-config grid (under the `Wealth <= 0` threshold, with
   `ladder_phase_overdraft_count` classification) — have **all three** found **zero** breaching
   paths anywhere, ladder-phase or post-ladder. `MIN_OVERDRAFT_N` (5% of `num_sims`) has never
   been cleared at this sim count, so the heatmap is currently empty every time. Whether it finds
   anything real at `SWEEP_NUM_SIMS = 1,000` (50 breaching paths needed per cell to plot) is still
   an open question, not yet answered. **Graph 12 (permanent-ruin-month) is the useful contrast
   here**: same min-n gating, same sim count, but well-populated on the same 286-config run — its
   target-relative test is a much less rare event than an absolute-Wealth breach on this universe,
   so it is already a meaningful diagnostic at `SWEEP_NUM_SIMS = 50` even while graph 10 is not.
5. **Speed up the simulation** — vectorising repricing across paths is the obvious win.
6. **Calibrate the breakeven process** against real SA breakeven data.
7. **Revisit `ladder_locked` at the cap** — on this universe a 15-year cap makes locking
   near-inevitable, and a locked path's Extend decisions are silently inert.
8. **Interrogate the funded-ratio rule itself** (limitation 13) now that the arithmetic under it
   is trustworthy. It is the last big unexamined piece: it discounts a 5.8%-escalating expense
   stream at nominal curve yields, so `funded_ratio >= 1` — and therefore Extend & Harvest —
   fires on most reviews even on paths that end far below target.
9. **Sweep surplus cash back into equity during the LADDER phase.** ARVA now consumes the
   residual — it prices the annuity on equity plus cash and spends the cash first — so the
   *terminal* problem is solved. Confirmed 2026-08-24 (see "Investigated and resolved" under
   Headline results): terminal residual cash is down to R63,117–R92,308 (5% and 7% respectively,
   current engine) either way, a rounding error next to median equity — so this problem is solved
   regardless of `cash_annual_rate`, not something that specific rate happens to fix. What remains
   is that the surplus sits idle for the whole ladder phase, up to 15 years; at 5% that was
   roughly −0.8% real, at 7% the Fisher real rate on ladder cash is positive, ≈+1.13%, which
   changes the sign of the argument for sweeping and should be re-checked before acting on it (the
   ladder-phase decomposition below is still on an old, and now confirmed *stale-beyond-the-rate*,
   engine version — see item 10). Its largest component was structural (R175,392 of the median
   R302,801, on that old run): each extension sub-solve assumes it opens with
   `fresh$cash_at_start`, and the engine tops up a shortfall but **never removes a surplus**, so an
   account that gets ahead stays ahead. Whether that structural leak is still the dominant term on
   the current engine, at either rate, is unmeasured. An annual sweep of cash above a stated
   ceiling back into equity would fix it and close the Defend over-funding leak in the same move.
10. **Rebuild the ladder-phase cash-residual decomposition (the A/B/C/D toggle table) on the
    CURRENT engine.** It is a bespoke 25-path experiment, not part of the repo, and — per the
    2026-08-24 investigation — its own "5%" baseline almost certainly predates one or more
    unrelated code changes made since it was captured, the same way "Headline results"' old
    figures did (see "Investigated and resolved" there). Rebuilding it is now understood to be
    about refreshing it onto the *current, already-fixed* engine, at whichever rate is live -
    not specifically about `cash_annual_rate`, which the same investigation showed moves this
    kind of figure only modestly.
11. **(Optional, lower priority) Identify which earlier code change moved the "Headline results"
    numbers.** The 2026-08-24 investigation confirmed `cash_annual_rate` 5%→7% is NOT the cause of
    the large swing in extensions-per-path (6→3), terminal residual cash (R3.6M→R63k, at a
    *matched* 5%), or the equity-only-vs-total ruin gap (35pts→0.2pts, also at matched 5%) — a
    same-seed, same-bootstrap, current-engine run at the OLD 5% rate reproduces the *small*
    modern figures, not the old documented ones (see the comparison table). Something else
    changed the engine's behavior between whenever those old headline numbers were captured and
    now, and was never re-measured. Finding the exact change would need a `git bisect`-style walk
    re-running the base case at each candidate commit - not attempted, and not blocking (the
    current numbers are internally consistent and trustworthy regardless of which past change
    caused the drift), but would close out the historical record if someone wants it precisely
    attributed.

## Key references

- Jonathan Brummer, "The Retirement Income Blueprint" (Substack) — source of the decision-matrix
  concept implemented in `Decision_Matrix.R`
- Waring & Siegel (2015) — ARVA methodology
- Redington (1952) — immunization conditions (the *removed* approach; kept for the writeup)
- Hulett & Swanepoel (2024) — intended dynamic baseline strategy (not yet implemented)
- ASSA / SAIML98–SAIFL98 mortality tables
