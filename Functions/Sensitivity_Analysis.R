###############################################################################
# SENSITIVITY ANALYSIS - Probability of Ruin & NPV vs. Strategy Parameters
###############################################################################
# Companion script to Thesis.R. Every sweep point below runs the REAL
# run_dynamic_ladder_simulation() engine (Functions/Dynamic_Ladder.R) - full
# ladder mechanics: coupons, cash buffer, extend/defend/repair, ARVA. This is
# NOT a simplified shadow model - see that file's own header for why.
#
# THE GRID (single source of truth): ladder_length in 5..15y (11) x wd in
# 4-10% by 0.5% (13) = 143 points, decisions_enabled = TRUE, 200 sims/point.
# run_config() below caches by (wd, ladder_length, decisions_enabled,
# no_ladder), so every plot that draws from a (wd, ladder) combination inside
# this range reuses the grid's own stored results rather than re-simulating -
# see the DEDUPLICATION note below.
#
# THE NO-LADDER ARM (built separately, same discipline): 100% of pot into
# equity at t=0, no bonds, no cash account, decumulated by the SAME ARVA
# mechanics the engine already uses post-ladder - starting the annual review
# at month 1 instead of at ladder-end. This reuses the engine's own ARVA code
# UNCHANGED (Dynamic_Ladder.R's `no_ladder` argument - see that file's header
# note), not a second implementation of the same mechanic. This project has a
# documented history (CLAUDE.md's "five defects") of exactly that kind of
# shortcut producing silently wrong numbers, so it was deliberately avoided.
#
# TWELVE NUMBERED things plus SIX LETTERED ones (A-F, see section 21) are
# produced from those two building blocks, all through run_config()'s cache -
# no plot below triggers a fresh simulation outside the grid/no-ladder builds
# and the ONE new arm A-F needs (static no_ladder):
#   1. Target withdrawal sweep (multi-line) - 5 ladder-length lines, from the grid.
#   2. Ladder length sweep (multi-line)     - 4 wd lines, from the grid.
#   3. Ruin-probability heatmap             - the whole grid, smoothed, optimum annotated.
#   4. Decision matrix ON vs. OFF (2 lines) - grid's ladder=LL column (ON) + one new
#                                              decisions=FALSE sweep at ladder=LL (OFF,
#                                              not in the ON-only grid), for EACH LL in
#                                              {5,8,10,12,15} (all already inside
#                                              ladder_vals_grid). Five separate plots,
#                                              one per LL; BASE_LADDER_YEARS (10y) keeps
#                                              the original filename, the other four get
#                                              a "_<LL>y" suffix. Wealth table alongside
#                                              each. No-ladder is NOT part of this graph
#                                              (see graphs 6/8 for it).
#   5. Optimal ladder length by wd (TABLE,  - argmin over each grid column (see the
#      not a plot - "05_optimal_ladder_       tie-break note at that section). One row
#      full_ranking.csv" + console)          per wd: wd, optimal ladder length, ruin%.
#   6. Terminal-Wealth histograms           - 2x2 small multiples: base case, the
#                                              grid's best/worst ruin points, and the
#                                              no-ladder arm at wd = 4%. Zero new sims.
#   7. NPV metric (see below)               - computed once per config inside
#                                              run_config(), including for every grid
#                                              point (median NPV feeds graph 9).
#   8. NPV histograms                       - same 2x2 structure and combos as #6.
#   9. NPV heatmap                          - same grid/axes as #3, color = median
#                                              NPV, single-hue sequential scale (NPV
#                                              is a magnitude, not pass/fail). Prints
#                                              whether the ruin-optimal and NPV-optimal
#                                              grid points agree.
#  10. Overdraft-month heatmap              - same grid/axes as #3, color =
#                                              min_overdraft_month (first month absolute
#                                              Wealth <= 0, distinct from #3's target-
#                                              relative terminal ruin_prob - see CLAUDE.md
#                                              defect 6). LOWER is worse here, so the
#                                              color palette runs the OPPOSITE direction
#                                              from #3's, not just relabeled - see
#                                              plot_overdraft_heatmap()'s own header.
#                                              Cells with fewer than MIN_OVERDRAFT_N
#                                              breaching paths render blank, not zero.
#                                              Every breach is also flagged ladder-phase
#                                              vs post-ladder (ladder_phase_overdraft_count
#                                              per config, summed into one headline figure
#                                              at the end of the run) - a materially nonzero
#                                              ladder-phase count is a validation signal
#                                              (the ladder is solved to never breach before
#                                              its own end), not expected tail risk.
#  11. ARVA vs. static withdrawal (2 lines) - post-ladder rule comparison, decisions ON:
#                                              the existing ARVA rule (mortality-weighted,
#                                              bequest-reserve amortized, income floor) vs.
#                                              the static_drawdown post_ladder_rule - a
#                                              CONSTANT REAL amount Z = static_drawdown_pct
#                                              x FULL t0 assets, escalated by each path's
#                                              own realized CPI, funded cash-first. No
#                                              floor, no reserve, no mortality weighting,
#                                              and no percentage re-applied to a later
#                                              balance. REWRITTEN 2026-08-25 - it was a flat
#                                              % of current nominal EPort; delete any cached
#                                              *RULE=static* entries, which the schema check
#                                              does NOT flag (the fields did not change,
#                                              only their meaning). See CLAUDE.md, "The
#                                              static withdrawal rule".
#                                              Swept across the same wd grid; same ruin_prob
#                                              metric. Produced once per length in
#                                              G4_LADDER_LINES (reused from graph 4, not
#                                              redefined) - same 5-file naming convention as
#                                              graph 4, via the same ladder_suffixed_filename()
#                                              helper.
#  12. Permanent-ruin-month heatmap          - same grid/axes/direction/palette/annotation
#                                              conventions as #10 (via the shared
#                                              plot_worst_best_month_heatmap() helper), color
#                                              = min_permanent_ruin_month: the earliest month
#                                              any sufficiently-sampled path's Wealth fell
#                                              PERMANENTLY below its own bequeathment target
#                                              (never recovers by month 360) - target-relative
#                                              AND non-recovering, distinct from BOTH #10
#                                              (absolute Wealth vs. zero, any breach counts)
#                                              and #3 (target-relative but terminal-only, no
#                                              timing). The target is bequeathment_target_real
#                                              (the SAME real figure #3's ruin_prob uses)
#                                              reinterpreted nominal at every month via
#                                              nfac_all, not a different target - see
#                                              CLAUDE.md's note on this file. Enforces, via
#                                              stopifnot() inside run_config() on every single
#                                              config: n_permanent_ruin must exactly equal
#                                              round(ruin_prob * num_sims), since a path
#                                              qualifies here iff it fails the exact same
#                                              terminal test ruin_prob already uses. Same
#                                              MIN_OVERDRAFT_N-style min-n gating as #10,
#
#  A-F. Three metrics x two post-ladder rules, by ladder length (SIX plots):
#                                            - one shared x-axis (target withdrawal), one
#                                              shared line set {0, 5, 8, 12, 15} years, and
#                                              one shared set of held-fixed settings
#                                              (decision matrix ON, R1m REAL bequest).
#                                              Only (metric) x (rule) varies:
#                                                        ruin   NPV    terminal wealth
#                                                static |  A     B     C     (12_/13_/14_)
#                                                ARVA   |  D     E     F     (15_/16_/17_)
#                                              LADDER 0 IS THE no_ladder ARM - 100% equity
#                                              at t0, decumulated by the post-ladder rule
#                                              from month 1, so the static 0y line pays a
#                                              constant real Z for the full 30 years.
#                                              DECISION MATRIX SETTING IS NOT UNIFORM AND
#                                              THAT IS THE POINT: the four real ladders run
#                                              with it ON, the 0y arm runs with it OFF,
#                                              passed explicitly. The 0y line represents
#                                              having NO BOND LADDER, so it must not extend,
#                                              hold, repair or defend anything.
#                                              NOT a duplicate of #1: that plots ruin vs wd
#                                              for {5,8,10,12,15} under ARVA only - D swaps
#                                              10y for the no-ladder arm, and A has no
#                                              equivalent (#11 compares the two rules at a
#                                              FIXED ladder length, one plot per length).
#                                              B/C/E/F are in T0-REAL rands (medians), so
#                                              they are comparable to each other and to the
#                                              NPV metric below; graph 6's nominal terminal
#                                              wealth is a separate quantity.
#                                              reusing that constant unchanged.
#
# THE NPV METRIC - computed entirely in T0-REAL rands, never mixing units.
# NPV_path = PV(monthly withdrawal stream) + PV(terminal Wealth), discounted
# monthly at DISCOUNT_RATE_REAL (a fixed real rate, see the constant below).
# Two deliberate choices, both following the real-vs-nominal discipline
# CLAUDE.md's boundary section is built around:
#   - The withdrawal stream is sim_result$Income_real_history - the engine's
#     OWN monthly payment already deflated to T0-real rands. Reused, not
#     re-derived: a second real/nominal conversion here would be exactly the
#     class of defect the invariant layer exists to catch.
#   - Terminal Wealth is NOMINAL (EPort + Cash at month 360). It is deflated
#     to T0-real via the engine's own nominal_factor (its per-run copy of
#     nfac_all) BEFORE discounting - so the whole NPV stays in one unit
#     (T0-real rands) throughout, and a real discount rate is never applied
#     to a nominal cash flow.
# cash_annual_rate is NOT used as the discount rate, on two grounds that hold
# regardless of its current sign:
#   - it is a LIVE POLICY RATE (see Thesis.R's own comment on it, which
#     explicitly flags it for revisiting whenever it's next recalibrated), not
#     a structural valuation assumption - tying a 30-year NPV benchmark to it
#     would make that benchmark move every time the policy rate does;
#   - it prices a specific instrument (the ladder's cash bridge, via the
#     Fisher real rate credited on idle cash - see Bond Selection ILB.R), not
#     a general cost of capital suitable for comparing income streams across
#     strategies.
# (Historical note: an earlier version of this project ran cash_annual_rate at
# 5% against a 5.8% inflation assumption, an implied NEGATIVE real rate
# (-0.756%) - discounting at a negative rate would have inflated future values
# above present ones, inverting NPV as a success metric. At the current 7%
# nominal / 5.8% inflation the implied real rate is positive (+1.13%), so that
# specific failure mode no longer applies - but the two reasons above hold
# either way.) DISCOUNT_RATE_REAL is a separate, explicit, stable real-terms
# assumption instead.
#
# RUIN DEFINITION - identical to Thesis.R, not re-derived:
#   Wealth = EPort + Cash + bonds. The bond sleeve IS marked monthly as of
#     2026-08-26 (Dynamic_Ladder.R's Bond_value_history); it used to be omitted
#     mid-run, so any ladder-phase reading of Wealth understated a R10m pot by
#     the R3.4m bond leg. TERMINAL Wealth, and therefore ruin_prob, is unchanged
#     either way: every path's ladder has emptied itself through its own
#     redemptions well before month 360, so the bond term is exactly zero at the
#     one month where ruin is measured.
#   ruin_prob <- mean(Wealth < bequeathment_target_path)
#   bequeathment_target_path <- bequeathment_pct * pot * nfac_all[horizon+1, ]
#     i.e. R1m of TODAY'S purchasing power, inflated to month-360 rands by
#     EACH PATH'S OWN realized CPI - never a fixed nominal number.
#
# SIMS PER SWEEP POINT: SWEEP_NUM_SIMS below, 200 (vs Thesis.R's 1,000) - a
# deliberate speed/precision tradeoff, agreed explicitly rather than assumed.
#
# MEMORY: run_config()'s cache stores only ruin_prob, n_overdraft,
# ladder_phase_overdraft_count, and three length-num_sims vectors (Wealth,
# NPV, overdraft_month) per config - NOT the full sim_result (EPort_history,
# Cash_history, Wealth_history, etc., several
# MB per config, several hundred MB across the whole grid). overdraft_month
# is derived from sim_result$Wealth_history INSIDE run_config(), before
# sim_result falls out of scope - the full history matrix itself is never
# retained. Across the ~169 unique configs this file simulates the cache
# stays on the order of a few hundred KB total. Explicitly checked rather
# than assumed given each version of this file has added another vector.
#
# ONE BOOTSTRAP, SHARED: the equity/CPI bootstrap and the nominal/real yield
# curves are built ONCE, fixed seed, and reused by every sweep point on every
# graph - so every curve/grid cell is compared against the exact same 200
# simulated paths, and only the strategy parameters differ between points.
###############################################################################

library(readxl)
library(dplyr)
library(here)

# Source order matters - identical to Thesis.R. Bond Selection ILB.R and
# ARVA.R both run code at source time and create globals the rest depends on
# (ilb_fixed, ILB_MODEL_START_DATE, ILB_REFERENCE_CPI, the mortality table
# `data`); ILB_Repricing.R / ILB_Indexation.R call functions defined in Bond
# Selection ILB.R. Directory names are Functions/ and Data/, cased exactly.
source("Functions/moving_block_bootstrap.R")
source("Functions/Bond Selection ILB.R")
source("Functions/ARVA.R")
source("Functions/Decision_Matrix.R")
source("Functions/Dynamic_Ladder.R")
source("Functions/yield_curve_simulation.R")
source("Functions/Real_Yield_Curve.R")
source("Functions/ILB_Indexation.R")
source("Functions/ILB_Repricing.R")
source("Functions/Invariants.R")

script_start_time <- Sys.time()

save_plots <- TRUE
plot_dir   <- "sensitivity_plots"
if (save_plots && !dir.exists(plot_dir)) dir.create(plot_dir)

# Stale output from earlier versions of this file - the original Redington-era
# five-graph version, the first migration's combination-scatter / decision-
# matrix plots, and the second migration's heatmap/ladder-vs-no-ladder plots
# under their old filenames (renamed in this version to match the numbering
# below). Removed rather than left behind to be mistaken for current output.
for (stale in c("03_bond_cost.png", "05_bequeathment.png",
                "03_combination.png", "04_decision_matrix.png",
                "03_ladder_wd_heatmap.png", "04_ladder_vs_no_ladder.png",
                "05_optimal_ladder.png")) {
  stale_path <- file.path(plot_dir, stale)
  if (file.exists(stale_path)) file.remove(stale_path)
}

SWEEP_NUM_SIMS     <- 1000    # sims per sweep point - see header for the tradeoff.
DISCOUNT_RATE_REAL <- 0.03   # Real discount rate for the NPV metric - see header.

# =============================================================================
# 1. DATA (identical to Thesis.R)
# =============================================================================
Bond_Equity_Data <- read_excel(here("Data", "Bond & Equity Data.xlsx"), sheet = "LT_DATA", skip = 1)
CPI_Data         <- read_excel(here("Data", "CPI_Index_Long_Format.xlsx"))
Yield_Data       <- read_excel(here("Data", "SA Nominal Yield Curves - 1989-2026.xlsx"))

colnames(Bond_Equity_Data)[1] <- "Date"
colnames(Bond_Equity_Data)    <- make.names(colnames(Bond_Equity_Data))
Bond_Equity_Data$Date         <- as.Date(Bond_Equity_Data$Date)

Bond_Equity_Data <- na.omit(Bond_Equity_Data[-1:-407, 1:3])
prices       <- Bond_Equity_Data[, c("SA.Equity.ZAR", "SA.Bonds.ZAR")]
temp_returns <- prices[-1, ] / prices[-nrow(prices), ]
BE_Returns <- data.frame(
  YearMon       = format(Bond_Equity_Data$Date[-1], "%Y-%m"),
  SA.Equity.ZAR = temp_returns$SA.Equity.ZAR,
  SA.Bonds.ZAR  = temp_returns$SA.Bonds.ZAR
)

CPI_sub    <- CPI_Data[168:558, ]
cpi_dates  <- as.Date(paste0("01 ", CPI_sub$Date), format = "%d %b %Y")
cpi_values <- CPI_sub$`CPI Index`
inf_growth_ratios <- cpi_values[-1] / cpi_values[-length(cpi_values)]
Inf_index_clean <- data.frame(
  YearMon    = format(cpi_dates[-1], "%Y-%m"),
  Inf_Growth = inf_growth_ratios
)

combined_data       <- merge(BE_Returns, Inf_index_clean, by = "YearMon")
combined_data_clean <- combined_data[complete.cases(combined_data), ]
returns_matrix <- as.matrix(combined_data_clean[, c("SA.Equity.ZAR", "SA.Bonds.ZAR", "Inf_Growth")])

# =============================================================================
# 2. BOOTSTRAP + YIELD CURVES - run ONCE, fixed seed (392, matching Thesis.R),
#    shared across every sweep point on every graph below.
# =============================================================================
set.seed(392)
horizon  <- 360
num_sims <- SWEEP_NUM_SIMS

bootstrap_start_time <- Sys.time()
sim_paths <- moving_block_bootstrap(returns_matrix, block_size = 6, horizon = horizon, n_sims = num_sims)
cat(sprintf("Bootstrap runtime: %s\n", format(Sys.time() - bootstrap_start_time)))

equity_monthly_returns   <- sim_paths[, "SA.Equity.ZAR", ]
inflation_monthly_ratios <- sim_paths[, "Inf_Growth", ]

yc <- simulate_yield_curves(data = Yield_Data, horizon_months = horizon, n_sims = num_sims, seed = 392)

breakeven_sim <- simulate_breakeven_inflation(horizon_months = horizon, n_sims = num_sims)
real_yc       <- build_real_yield_curve(yc, breakeven_sim)

cpi_anchor    <- cpi_values[length(cpi_values)]
reference_cpi <- reference_cpi_path(inflation_monthly_ratios, cpi_anchor)
assert_cpi_anchor(cpi_anchor, ILB_REFERENCE_CPI)

# The shared real -> nominal bridge, [horizon+1 x n_sims] - see
# Functions/ILB_Indexation.R. Used for the ruin target below and nowhere else
# in this file (run_dynamic_ladder_simulation() builds its own internal copy,
# which compute_npv() below reuses for its own real/nominal crossing).
nfac_all <- nominal_factor_matrix(reference_cpi, ILB_REFERENCE_CPI)

# =============================================================================
# 3. BASE-CASE PARAMETERS
#    Confirmed against Thesis.R's own defaults at the time this file was
#    written, rather than hardcoded independently - this file has a history of
#    drifting out of sync with the main model. BASE_WD and BASE_LADDER_YEARS
#    are this analysis's own stated base case (4%/10y), deliberately different
#    from Thesis.R's headline case (6%/8y). Every other parameter matches
#    Thesis.R exactly.
# =============================================================================
pot                <- 10000000
BASE_WD            <- 0.04
BASE_LADDER_YEARS  <- 10
# Graph 4 (decision matrix ON vs. OFF) AND Graph 11 (ARVA vs. static
# drawdown) are each produced once per length here, not just at
# BASE_LADDER_YEARS - all five already sit inside ladder_vals_grid (5:15)
# below, so no grid extension is needed for either. Defined once, up here,
# and reused (not redefined) by both graphs' loops, so the extra-configs
# count above the grid (section 7) and the two graphs' own loops can never
# drift apart on which lengths are actually swept.
G4_LADDER_LINES    <- c(5, 8, 10, 12, 15)

# Shared by Graph 4 and Graph 11: both produce one PNG per length in
# G4_LADDER_LINES, both using the SAME naming convention - the length
# matching BASE_LADDER_YEARS keeps the graph's original (pre-per-length)
# filename unchanged; every other length gets a "_<LL>y" suffix on the same
# stem. One function so the two call sites can never drift on the
# convention.
ladder_suffixed_filename <- function(base_filename, LL) {
  if (LL == BASE_LADDER_YEARS) return(base_filename)
  sprintf("%s_%dy.png", sub("\\.png$", "", base_filename), LL)
}
max_ladder_years   <- 15
extend_by          <- 1
defend_cut         <- 0.05
inflation_rate     <- 0.058
cash_buffer_months <- 2
bequeathment_pct   <- 0.10
cash_annual_rate   <- 0.07  # see Thesis.R's own definition for the full rationale (SARB repo
                            # rate / money-market yield as at Aug 2026 - a live policy rate,
                            # revisit if writing up much later). Kept in sync manually since
                            # this file does not source Thesis.R.
start_age          <- 60
max_age            <- 90

bequeathment_target_real <- bequeathment_pct * pot
# Per-path, in month-360 rands - each path's own realized CPI, exactly the
# target Thesis.R's ruin figure is measured against.
bequeathment_target_path <- bequeathment_target_real * nfac_all[horizon + 1, ]

cat(sprintf("\nBase case for this sweep: wd = %.0f%%, ladder = %d years, %d sims/point, inflation_rate = %.1f%%\n",
            BASE_WD * 100, BASE_LADDER_YEARS, num_sims, inflation_rate * 100))
cat(sprintf("max_ladder_years = %d, extend_by = %d, defend_cut = %.1f%%, cash_buffer_months = %d, bequeathment_pct = %.0f%%, cash_annual_rate = %.1f%%\n",
            max_ladder_years, extend_by, defend_cut * 100, cash_buffer_months, bequeathment_pct * 100, cash_annual_rate * 100))
cat(sprintf("NPV discount rate (real): %.1f%%\n", DISCOUNT_RATE_REAL * 100))

# =============================================================================
# 4. SHARED HELPERS
# =============================================================================
# scientific = FALSE is not optional here: format() picks scientific notation
# for a whole vector based on which representation is more compact for its
# widest element, which silently kicks in for exactly the kind of large-value
# vector axTicks(1) returns on a Rand-denominated axis (e.g. "5.0e+06"
# instead of "5,000,000") even though every scalar call to fmt_r() elsewhere
# in this file happened to avoid it.
fmt_r <- function(x) format(round(x), big.mark = ",", scientific = FALSE)

# ---- compute_npv() ----------------------------------------------------------
# NPV_path = PV(monthly withdrawal stream) + PV(terminal Wealth), both legs in
# T0-real rands, both discounted monthly at DISCOUNT_RATE_REAL. See the file
# header for why this stays in real terms throughout rather than mixing a real
# discount rate with nominal cash flows.
compute_npv <- function(sim_result) {
  monthly_disc   <- (1 + DISCOUNT_RATE_REAL)^(1 / 12) - 1
  disc_factors   <- (1 + monthly_disc)^(-(1:horizon))                 # length horizon
  pv_withdrawals <- colSums(sim_result$Income_real_history * disc_factors)

  wealth_real_terminal <- sim_result$Wealth / sim_result$nominal_factor[horizon + 1, ]
  pv_terminal <- wealth_real_terminal * (1 + monthly_disc)^(-horizon)

  pv_withdrawals + pv_terminal
}

# ---- bilinear_upsample() -----------------------------------------------------
# Shared by both heatmaps (graphs 3 and 9). Base R only (approx() along each
# axis in turn, no new interpolation-package dependency) - upsamples an
# 11 x 13 grid onto a finer one before filled.contour() draws it, so the raw
# grid reads as a smooth gradient rather than 143 flat blocks.
bilinear_upsample <- function(x, y, z, nx_out, ny_out) {
  x_out <- seq(min(x), max(x), length.out = nx_out)
  y_out <- seq(min(y), max(y), length.out = ny_out)
  # approx() errors ("need at least two non-NA values to interpolate") if a
  # row/column has fewer than 2 finite points along the interpolation axis -
  # a real risk for a sparse matrix (e.g. the overdraft heatmap's rare
  # events can leave a whole wd column below the plotting threshold), even
  # though the ruin/NPV heatmaps never happened to hit it. Return NA for
  # that output vector instead of crashing the whole plot over one thin row.
  safe_approx <- function(xi, yi, xout) {
    if (sum(!is.na(yi)) < 2) return(rep(NA_real_, length(xout)))
    approx(xi, yi, xout = xout)$y
  }
  z1 <- apply(z, 2, function(col) safe_approx(x, col, x_out))      # [nx_out x ny(orig)]
  z2 <- t(apply(z1, 1, function(row) safe_approx(y, row, y_out)))  # [nx_out x ny_out]
  list(x = x_out, y = y_out, z = z2)
}

# =============================================================================
# 5. run_config() - THE REAL ENGINE, cached by (wd, ladder_length, decisions, no_ladder)
# =============================================================================
# Builds the ILB ladder via optimize_ilb_ladder() - the identical call
# Thesis.R makes - then runs the full run_dynamic_ladder_simulation(). No
# per-(path,month) audit here (audit = NULL): Thesis.R's own run already
# proves the arithmetic once at 1,000 paths; re-running it on every one of the
# dozens of sweep configs below would roughly double the cost of every
# decisions_enabled = TRUE config (see the "extension conserves wealth" note
# in Dynamic_Ladder.R) for no new information.
#
# no_ladder = TRUE bypasses optimize_ilb_ladder() entirely and hands the
# engine a zero-cost stub (no bonds, no cash) - see no_ladder_stub below and
# Dynamic_Ladder.R's header note on the parameter. wd is the only argument
# that matters for that arm; ladder_length/decisions_enabled are ignored.
#
# An infeasible ladder (cost + opening cash > pot) is flagged and skipped, not
# silently dropped - collected in infeasible_configs and reported at the end.
#
# sim_result is deliberately NOT cached - see the MEMORY note in the file
# header. Only ruin_prob and the two vectors downstream plots actually need
# (Wealth, NPV) survive past this function; sim_result falls out of scope and
# is garbage-collected once those are extracted.
no_ladder_stub <- list(
  bond_units    = setNames(rep(0, nrow(ilb_fixed)), ilb_fixed$bond_code),
  cash_at_start = 0,
  total_outlay  = 0,
  total_cost    = 0
)

.config_cache       <- new.env(parent = emptyenv())
infeasible_configs  <- list()

# DISK CHECKPOINTING: this grid takes over an hour and has already been
# killed mid-run once (an external stop, not a bug - the log showed 47/91
# configs done cleanly with no errors up to that point). Runs/ is already
# gitignored (see CLAUDE.md), so one small .rds per config lands there and
# survives a restart: re-running this file after an interruption reloads
# every already-computed config from disk instead of re-simulating it, and
# only resumes fresh computation from the first missing one. A key like
# "wd=0.0400_LL=5_DM=1" is sanitized before use as a filename purely for
# filesystem safety, not because it collides with anything.
CACHE_DIR <- file.path("Runs", "sensitivity_cache")
if (!dir.exists(CACHE_DIR)) dir.create(CACHE_DIR, recursive = TRUE)
.cache_file_for_key <- function(key) file.path(CACHE_DIR, paste0(gsub("[^A-Za-z0-9_.-]", "_", key), ".rds"))

run_config <- function(wd, ladder_length = NA, decisions_enabled = TRUE, no_ladder = FALSE,
                       post_ladder_rule = "ARVA", static_drawdown_pct = NULL) {
  # static_drawdown_pct defaults to wd itself, so the static arm's fixed real
  # level Z works out to wd * pot - numerically the same real income the
  # ladder itself secures at t0. Resolved here, before the key is built, so
  # the resolved value (not a NULL placeholder) is what distinguishes cache
  # entries. NOTE this pct is applied ONCE, at t0, to full assets; it is not
  # an annual drawdown rate (see CLAUDE.md, "The static withdrawal rule").
  if (post_ladder_rule == "static_drawdown" && is.null(static_drawdown_pct)) {
    static_drawdown_pct <- wd
  }

  # num_sims is part of the key deliberately: it is fixed at SWEEP_NUM_SIMS
  # globally, not passed as an argument here, so without it in the key a
  # change to SWEEP_NUM_SIMS followed by a re-run would silently reload
  # results computed at the OLD sim count from cache instead of re-simulating
  # - the run would look successful while quietly reusing the wrong
  # precision. Including it means a 200-sim run and a 1,000-sim run keep
  # separate cache entries (in memory and on disk) and never collide.
  # post_ladder_rule (and, for static_drawdown, its own pct) is in the key
  # for the identical reason: an ARVA config and a static-drawdown config at
  # the same (wd, ladder, decisions) must never collide or silently overwrite
  # each other in the cache.
  rule_suffix <- if (post_ladder_rule == "static_drawdown") {
    sprintf("_RULE=static%.4f", static_drawdown_pct)
  } else {
    ""
  }
  key <- if (no_ladder) {
    sprintf("wd=%.4f_NOLADDER_N=%d%s", wd, num_sims, rule_suffix)
  } else {
    sprintf("wd=%.4f_LL=%d_DM=%d_N=%d%s", wd, ladder_length, decisions_enabled, num_sims, rule_suffix)
  }
  if (exists(key, envir = .config_cache, inherits = FALSE)) {
    return(get(key, envir = .config_cache, inherits = FALSE))
  }

  cache_file <- .cache_file_for_key(key)
  if (file.exists(cache_file)) {
    out <- readRDS(cache_file)
    # Cache files written before the overdraft_month feature existed have
    # only feasible/ruin_prob/Wealth/NPV. An infeasible config never had
    # overdraft data to begin with (the sim never ran), so it is complete
    # as-is; a FEASIBLE config missing the newest field this file's schema
    # expects is a STALE cache entry, not legitimate "no data" - treated as
    # a cache miss and re-run, rather than silently caching an incomplete
    # object forever (the class of bug the num_sims-in-the-key fix earlier
    # in this file exists to prevent, applied to a schema change instead of
    # a precision change). Deliberately keyed on the NEWEST field
    # (Wealth_real, added last for graphs C/F; not n_permanent_ruin, not
    # ladder_phase_overdraft_count, not overdraft_month): a config that already has an older field is not
    # necessarily current - e.g. it may predate the permanent_ruin_month
    # metric entirely, or predate ladder-phase tracking, or predate the
    # switch from < 0 to <= 0 - and every one of those stale-DEFINITION
    # cases needs the exact same re-simulate treatment as a config missing
    # a field outright. Keying on the newest field catches all of them at
    # once; keying on an older field would wrongly accept a cache entry
    # that is stale under a NEWER definition than the one it was written
    # under.
    stale <- isTRUE(out$feasible) && !("Wealth_real" %in% names(out))
    if (!stale) {
      assign(key, out, envir = .config_cache)
      if (!out$feasible) {
        infeasible_configs[[key]] <<- sprintf(
          "wd=%.1f%%, ladder=%s, decisions=%s: (loaded from disk cache, infeasible)",
          wd * 100, if (is.na(ladder_length)) "NA" else ladder_length, decisions_enabled
        )
        cat(sprintf("  wd=%.1f%%%s ... loaded from disk cache, INFEASIBLE\n",
                    wd * 100, if (no_ladder) ", NO LADDER" else sprintf(", ladder=%dy, decisions=%s", ladder_length, decisions_enabled)))
      } else {
        cat(sprintf("  wd=%.1f%%%s ... loaded from disk cache, ruin = %.1f%%, median NPV R%s, n_overdraft = %d (%d ladder-phase), n_permanent_ruin = %d\n",
                    wd * 100, if (no_ladder) ", NO LADDER" else sprintf(", ladder=%dy, decisions=%s", ladder_length, decisions_enabled),
                    out$ruin_prob * 100, fmt_r(median(out$NPV)), out$n_overdraft, out$ladder_phase_overdraft_count, out$n_permanent_ruin))
      }
      return(out)
    }
    cat(sprintf("  wd=%.1f%%%s ... disk cache predates n_permanent_ruin, re-simulating\n",
                wd * 100, if (no_ladder) ", NO LADDER" else sprintf(", ladder=%dy, decisions=%s", ladder_length, decisions_enabled)))
  }

  cat(sprintf("  running wd=%.1f%%%s ... ",
              wd * 100,
              if (no_ladder) ", NO LADDER (100% equity, ARVA from month 1)"
              else sprintf(", ladder=%dy, decisions=%s", ladder_length, decisions_enabled)))
  t0 <- Sys.time()

  if (no_ladder) {
    res_ilb <- no_ladder_stub
  } else {
    res_ilb <- optimize_ilb_ladder(
      ladder_years          = ladder_length,
      total_pot_value       = pot,
      withdrawal_rate_pct   = wd * 100,
      nominal_interest_rate = cash_annual_rate,
      inflation_rate        = inflation_rate,
      cash_buffer_months    = cash_buffer_months,
      on_infeasible         = "flag"
    )

    if (res_ilb$total_outlay > pot) {
      out <- list(feasible = FALSE, ruin_prob = NA_real_, Wealth = NULL, NPV = NULL,
                  overdraft_month = NULL, n_overdraft = NA_integer_,
                  ladder_phase_overdraft_count = NA_integer_,
                  permanent_ruin_month = NULL, n_permanent_ruin = NA_integer_,
                  min_permanent_ruin_month = NA_integer_)
      assign(key, out, envir = .config_cache)
      saveRDS(out, cache_file)
      infeasible_configs[[key]] <<- sprintf(
        "wd=%.1f%%, ladder=%dy, decisions=%s: outlay R%s > pot R%s",
        wd * 100, ladder_length, decisions_enabled,
        format(round(res_ilb$total_outlay), big.mark = ","),
        format(pot, big.mark = ",")
      )
      cat("INFEASIBLE, skipped\n")
      return(out)
    }
  }

  sim_result <- run_dynamic_ladder_simulation(
    pot                    = pot,
    wd                     = wd,
    ladder_length          = if (no_ladder) 0 else ladder_length,
    max_ladder_years       = max_ladder_years,
    extend_by              = extend_by,
    ilb_bonds              = ilb_fixed,
    valuation_date         = ILB_MODEL_START_DATE,
    equity_monthly_returns = equity_monthly_returns,
    horizon                = horizon,
    cash_annual_rate       = cash_annual_rate,
    defend_cut             = defend_cut,
    inflation_rate         = inflation_rate,
    start_age              = start_age,
    max_age                = max_age,
    res_ilb_initial        = res_ilb,
    yc                     = yc,
    real_yc                = real_yc,
    reference_cpi          = reference_cpi,
    cpi_t0                 = ILB_REFERENCE_CPI,
    bequest_target_real    = bequeathment_target_real,
    decisions_enabled      = if (no_ladder) FALSE else decisions_enabled,
    no_ladder              = no_ladder,
    post_ladder_rule       = post_ladder_rule,
    static_drawdown_pct    = static_drawdown_pct,
    audit                  = NULL
  )

  ruin_prob <- mean(ruin_flags(sim_result$Wealth, bequeathment_target_path, bequeathment_target_real))
  npv_vec   <- compute_npv(sim_result)

  # Terminal wealth in T0-REAL rands, deflated by each path's OWN realized CPI -
  # the engine's own nominal_factor, the identical conversion compute_npv() makes
  # internally, not a second derivation. Cached because graphs C and F plot it
  # and would otherwise have no way to reach nominal_factor: sim_result is
  # deliberately discarded here (see the MEMORY note in the file header), so any
  # quantity a downstream plot needs has to be derived BEFORE that happens.
  # REAL rather than nominal so it shares NPV's unit and the two are comparable
  # panel-to-panel; sim_result$Wealth (nominal) is still cached alongside it for
  # graph 6, which plots the nominal distribution.
  wealth_real_vec <- sim_result$Wealth / sim_result$nominal_factor[horizon + 1, ]

  # overdraft_month[s]: the first SIMULATION MONTH t in 1:horizon where
  # Wealth_history[t+1, s] <= 0 (absolute Wealth = EPort + Cash + bonds touching
  # or crossing zero - the bond term is new as of 2026-08-26; this metric used
  # to scan a bond-free Wealth_history, so during the ladder phase it tested a
  # retiree's equity and bank account while ignoring their bonds. ANY CACHED
  # overdraft_month OR permanent_ruin_month PREDATING THAT CHANGE IS STALE and
  # is NOT caught by the schema check - the fields are unchanged, only their
  # meaning moved. Clear Runs/sensitivity_cache/ before the next sweep.)
  # Wealth_history's row 1 is the t0 OPENING balance, not a
  # decumulation month - row k+1 is the closing balance after simulation
  # month k (see Dynamic_Ladder.R / CLAUDE.md's month-convention note) - so
  # row 1 is deliberately excluded from the scan via the [-1, ] below. NA if
  # the path never breaches. No recovery logic: first breach only, whatever
  # happens after is irrelevant to this metric (see CLAUDE.md defect 6 - the
  # ladder/cash account are solved to never go negative under the model's
  # ASSUMED inflation rate, so any breach means realized conditions outran
  # that buffer). sim_result (and its full Wealth_history matrix) is
  # deliberately NOT cached - see the MEMORY note in the file header - so
  # this derived length-num_sims vector is computed here, before sim_result
  # falls out of scope, and only IT survives into the cached object.
  #
  # THRESHOLD IS <= 0, NOT < 0, DELIBERATELY: optimize_ilb_ladder()'s solve is
  # EXACTLY BINDING by construction (min_balance = 0 at the binding month - see
  # Bond Selection ILB.R) under the model's ASSUMED inflation rate, so a path
  # whose realized conditions matched the assumption almost exactly would
  # touch zero without ever going negative - a genuine "the buffer was fully
  # consumed" event that a strict < 0 test would silently miss entirely. A
  # prior version of this metric used < 0 and found zero breaches across a
  # full 169-config run; this is one likely cause (the other being sample size
  # at low SWEEP_NUM_SIMS).
  overdraft_month <- apply(sim_result$Wealth_history[-1, , drop = FALSE], 2, function(col) {
    neg <- which(col <= 0)
    if (length(neg) == 0) NA_integer_ else neg[1]
  })
  n_overdraft <- sum(!is.na(overdraft_month))

  # ladder_phase_overdraft_count: of the paths that breached, how many did so
  # AT OR BEFORE their own ladder_end_month - i.e. while still in the ladder
  # phase, not after transitioning to ARVA. ladder_end_month[s] is the LAST
  # simulation month still counted as ladder phase (simulation month
  # ladder_end_month[s] + 1 is already the path's first ARVA month - see
  # Dynamic_Ladder.R's months_into_arva formula, which is 0 exactly at that
  # month), so the comparison is <=, not <. For no_ladder paths
  # ladder_end_month is 0 for every path, so this is always 0 for that arm -
  # correctly, since there is no ladder phase to breach during.
  #
  # This is a VALIDATION SIGNAL, not an expected outcome: the ladder/cash
  # account are solved to never breach during the ladder phase under the
  # model's assumed inflation rate (CLAUDE.md defect 6), so a materially
  # nonzero count here would indicate either a bug or a design assumption
  # that does not hold as stated, not routine tail risk.
  ladder_end <- sim_result$ladder_end_month
  ladder_phase_overdraft_count <- sum(!is.na(overdraft_month) & !is.na(ladder_end) &
                                       overdraft_month <= ladder_end)

  # permanent_ruin_month[s]: distinct from BOTH overdraft_month (absolute
  # Wealth vs. zero, ANY breach counts, no target) and ruin_prob (target-
  # relative, but terminal-only - no timing). This is target-relative AND
  # permanent: scan backward from month `horizon` for the latest month m
  # where Wealth was still >= that month's own target; permanent_ruin_month
  # is the month right after (m + 1), i.e. the first month of the LAST
  # unbroken run of below-target months that survives all the way to
  # horizon. A path that dips below target and recovers by month `horizon`
  # is NOT counted, however long the dip - only irrecoverable (as of month
  # `horizon`) breaches count.
  #
  # THE TARGET SERIES: bequeathment_target_real (a single fixed T0-real
  # rand figure, bequeathment_pct * pot - identical to what ruin_prob is
  # tested against) reinterpreted at EVERY month via nfac_all, instead of
  # only once at nfac_all[horizon + 1, ] as ruin_prob's terminal-only test
  # does. NOT a different or newly-invented target - see CLAUDE.md's note
  # on this file for the fuller explanation and the exact lines to revert
  # if the per-month version is ever unwanted.
  #
  # Wealth_history and nfac_all are both [(horizon+1) x n_sims] and share
  # the identical row convention (row k+1 = simulation month k's closing
  # figure), so dropping row 1 from each with the same [-1, ] gives two
  # matrices whose rows line up month-for-month with no re-indexing.
  wealth_hist <- sim_result$Wealth_history[-1, , drop = FALSE]           # [horizon x n_sims]
  target_hist <- bequeathment_target_real * nfac_all[-1, , drop = FALSE]  # SAME shape, SAME rows

  # terminally_ruined MUST be the exact same test ruin_prob is built from -
  # row `horizon` of wealth_hist/target_hist IS sim_result$Wealth /
  # bequeathment_target_path (see the shape/row-convention note above), so
  # this is not a second derivation of ruin_prob, it is a re-read of the
  # same one.
  terminally_ruined <- ruin_flags(wealth_hist[horizon, ], target_hist[horizon, ], bequeathment_target_real)
  permanent_ruin_month <- rep(NA_integer_, num_sims)
  for (s in which(terminally_ruined)) {
    # the complement of ruin_flags(), never a separately-typed comparison - at
    # target_real == 0 "still solvent" is wealth > 0, not wealth >= 0.
    above <- which(!ruin_flags(wealth_hist[, s], target_hist[, s], bequeathment_target_real))
    m <- if (length(above) == 0) 0L else max(above)
    permanent_ruin_month[s] <- m + 1L
  }
  n_permanent_ruin <- sum(!is.na(permanent_ruin_month))
  min_permanent_ruin_month <- if (n_permanent_ruin == 0) NA_integer_ else min(permanent_ruin_month, na.rm = TRUE)

  stopifnot(
    "overdraft_month, where non-NA, must be a valid simulation month (1..horizon)" =
      all(is.na(overdraft_month) | (overdraft_month >= 1 & overdraft_month <= horizon)),
    "n_overdraft must equal the count of non-NA overdraft_month values" =
      n_overdraft == sum(!is.na(overdraft_month)),
    "ladder_phase_overdraft_count must never exceed n_overdraft" =
      ladder_phase_overdraft_count <= n_overdraft,
    "permanent_ruin_month, where non-NA, must be a valid simulation month (1..horizon)" =
      all(is.na(permanent_ruin_month) | (permanent_ruin_month >= 1 & permanent_ruin_month <= horizon)),
    # CRITICAL INVARIANT (see the task this was added for): a path is
    # permanent_ruin_month-eligible IFF it fails the exact same terminal
    # test ruin_prob already uses, so the two counts can never legitimately
    # disagree. A failure here means the target-series derivation or
    # ruin_prob's own computation has a bug - it is not something the two
    # metrics are allowed to just "differ" on. Do not relax this assertion.
    "n_permanent_ruin must exactly equal round(ruin_prob * num_sims) - same terminal test as ruin_prob, re-read" =
      n_permanent_ruin == round(ruin_prob * num_sims)
  )

  out <- list(feasible = TRUE, ruin_prob = ruin_prob, Wealth = sim_result$Wealth, NPV = npv_vec,
              Wealth_real = wealth_real_vec,
              overdraft_month = overdraft_month, n_overdraft = n_overdraft,
              ladder_phase_overdraft_count = ladder_phase_overdraft_count,
              permanent_ruin_month = permanent_ruin_month, n_permanent_ruin = n_permanent_ruin,
              min_permanent_ruin_month = min_permanent_ruin_month)
  assign(key, out, envir = .config_cache)
  saveRDS(out, cache_file)
  cat(sprintf("done (%.1fs), ruin = %.1f%%, median NPV R%s, n_overdraft = %d (%d ladder-phase), n_permanent_ruin = %d\n",
              as.numeric(Sys.time() - t0, units = "secs"), ruin_prob * 100, fmt_r(median(npv_vec)),
              n_overdraft, ladder_phase_overdraft_count, n_permanent_ruin))
  out
}

# =============================================================================
# 6. PLOT HELPERS
# =============================================================================

# ---- 6a. Multi-curve sweep: named list of data.frames(x, ruin_prob) -------
# Handles NA gracefully (an infeasible grid cell breaks a line rather than
# stopping the plot - the heatmap below leaves the same cells as visible gaps).
# ---- 6b0. Generic multi-line sweep plot -------------------------------------
# The drawing engine behind plot_ruin_multi() and behind graphs A-F, which plot
# NPV and terminal wealth on the y-axis instead of a probability. Curves carry a
# plain `y` column already in DISPLAY units - the caller scales, this only draws -
# so one implementation serves a percentage, a rand NPV and a rand wealth without
# any of them special-casing the others.
#
# money_axis = TRUE relabels the y axis with fmt_r() ("R5,000,000") instead of
# R's default, which would otherwise render a 30-year NPV in scientific notation.
plot_metric_multi <- function(curve_list, xlab, ylab, main, filename,
                              legend_pos = "topleft", money_axis = FALSE) {
  cols <- c("steelblue", "firebrick", "darkgreen", "purple", "darkorange", "black")
  ltys <- c(1, 2, 3, 4, 5, 6)
  pchs <- c(16, 17, 15, 18, 3, 4)

  x_all <- unlist(lapply(curve_list, function(d) d$x))
  y_all <- unlist(lapply(curve_list, function(d) d$y))

  draw <- function() {
    plot(NA, xlim = range(x_all, na.rm = TRUE), ylim = range(y_all, na.rm = TRUE),
        xlab = xlab, ylab = ylab, main = main, yaxt = if (money_axis) "n" else "s")
    if (money_axis) {
      at <- pretty(range(y_all, na.rm = TRUE))
      axis(2, at = at, labels = vapply(at, fmt_r, character(1)), las = 1, cex.axis = 0.75)
    }
    grid(col = "grey85")
    for (i in seq_along(curve_list)) {
      d <- curve_list[[i]][order(curve_list[[i]]$x), ]
      lines(d$x, d$y, type = "b",
           pch = pchs[((i - 1) %% length(pchs)) + 1],
           col = cols[((i - 1) %% length(cols)) + 1],
           lty = ltys[((i - 1) %% length(ltys)) + 1], lwd = 2.5)
    }
    legend(legend_pos, legend = names(curve_list),
          col = cols[seq_along(curve_list)], lty = ltys[seq_along(curve_list)],
          pch = pchs[seq_along(curve_list)], lwd = 2.5, bg = "white", cex = 0.8)
  }
  draw()
  if (save_plots) {
    png(file.path(plot_dir, filename), width = 1100, height = 750, res = 120)
    draw()
    dev.off()
  }
}

# plot_ruin_multi() is now a thin adapter over the generic one rather than a
# second copy of the same drawing code: it maps each curve's `ruin_prob`
# fraction onto the generic `y` column in percent. Graphs 1, 2, 4 and 11 call it
# unchanged and their output is identical - same colours, symbols, line types,
# axis and legend, because it is literally the same code path with
# money_axis = FALSE.
plot_ruin_multi <- function(curve_list, xlab, ylab, main, filename,
                            legend_pos = "topleft") {
  plot_metric_multi(
    lapply(curve_list, function(d) data.frame(x = d$x, y = d$ruin_prob * 100)),
    xlab = xlab, ylab = ylab, main = main, filename = filename,
    legend_pos = legend_pos, money_axis = FALSE
  )
}

# ---- 6c0. Corner-safe label placement, shared by both heatmaps -------------
# The empirical optimum can land anywhere on the grid, including a corner. A
# fixed text(pos = 3) ("always above, centered") clips badly when the point
# sits near the left/right edge and the label is wide - observed directly on
# the NPV heatmap's "max median NPV: R32,610,536" label, which is long enough
# that HALF of it (the centered overflow) ran past even the outer margin
# (xpd = NA alone was not enough; that only stops the PANEL from clipping it).
# This instead anchors the label so it extends TOWARD the plot's interior
# from whichever corner (x, y) is nearest - i.e. adj is chosen per-quadrant
# rather than a fixed pos, and xpd = NA still allows it to spill into the
# margin on the outward side without being cut off.
place_corner_label <- function(x, y, x_range, y_range, labels, cex = 0.85, font = 2, nudge_frac = 0.015) {
  x_mid <- mean(x_range); y_mid <- mean(y_range)
  hjust <- if (x < x_mid) 0 else 1   # 0: text extends right of x; 1: extends left of x
  vjust <- if (y < y_mid) 0 else 1   # 0: text extends above y;   1: extends below y
  dx <- nudge_frac * diff(x_range) * (if (hjust == 0) 1 else -1)
  dy <- nudge_frac * diff(y_range) * (if (vjust == 0) 1 else -1)
  op <- par(xpd = NA)
  text(x + dx, y + dy, labels = labels, adj = c(hjust, vjust), cex = cex, font = font)
  par(op)
}

# ---- 6c. Ruin-probability heatmap (graph 3) ---------------------------------
plot_ruin_heatmap <- function(ladder_vals, wd_vals, ruin_mat, filename, upsample = 10) {
  # wd_vals is in FRACTIONAL units (0.04-0.10) - the plot's actual y-coordinate
  # system must be built from the same units used for the axis() calls below.
  # Upsample in PERCENT units throughout, so up$y and the axis() tick
  # positions agree (building it from fractional wd_vals and then labelling
  # ticks at wd_vals*100 would place every tick outside the plotted range).
  wd_vals_pct <- wd_vals * 100
  up <- bilinear_upsample(ladder_vals, wd_vals_pct, ruin_mat,
                          nx_out = (length(ladder_vals) - 1) * upsample + 1,
                          ny_out = (length(wd_vals) - 1) * upsample + 1)

  # Green = low ruin (success), red = high ruin (failure): RColorBrewer's
  # "RdYlGn" runs red -> yellow -> green, so rev() is needed - low z (low
  # ruin) must land at the green end as z increases toward high ruin/red.
  pal <- if (requireNamespace("RColorBrewer", quietly = TRUE)) {
    rev(RColorBrewer::brewer.pal(11, "RdYlGn"))
  } else {
    c("#1a9850", "#66bd63", "#a6d96a", "#d9ef8b", "#ffffbf",
     "#fee08b", "#fdae61", "#f46d43", "#d73027", "#a50026")
  }
  ramp <- colorRampPalette(pal)

  best_idx    <- which(ruin_mat == min(ruin_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]
  best_ladder <- ladder_vals[best_idx[1]]
  best_wd     <- wd_vals[best_idx[2]]
  best_ruin   <- ruin_mat[best_idx[1], best_idx[2]]

  # filled.contour()'s main plot panel is narrower than the device (it
  # reserves a strip on the right for the color-scale key), so a long main=
  # string centered on that panel clips at the edges - two shorter lines via
  # plot.title (title() + mtext()) stay legible at any device width instead.
  draw <- function() {
    filled.contour(
      x = up$x, y = up$y, z = up$z * 100,
      color.palette = ramp,
      nlevels = 100,
      # xlab/ylab are NOT top-level filled.contour() arguments that do
      # anything - plot.title's own title() call is the only place axis
      # labels actually get drawn, since plot.title REPLACES the default
      # title-drawing call entirely. Passing xlab/ylab at the top level (as
      # an earlier version of this function did) is silently discarded - the
      # axes render with no labels at all. Both must go inside title() here.
      plot.title = {
        title(main = "Sensitivity: Probability of Ruin (%)",
             xlab = "Initial Ladder Length (years)", ylab = "Target Withdrawal (%)",
             cex.main = 1.05)
        mtext(sprintf("Ladder Length x Target Withdrawal  |  decision matrix ON, %d sims/point, %d x %d grid",
                      num_sims, length(ladder_vals), length(wd_vals)),
             side = 3, line = 0.4, cex = 0.75)
      },
      key.title = title(main = "Ruin Prob.\n(%)", cex.main = 0.85),
      plot.axes = {
        axis(1, at = ladder_vals)
        axis(2, at = wd_vals_pct)
        points(best_ladder, best_wd * 100, pch = 8, cex = 2, lwd = 2, col = "black")
        place_corner_label(best_ladder, best_wd * 100, range(ladder_vals), range(wd_vals_pct),
                           sprintf("min ruin: %.1f%%\n(%dy, wd %.1f%%)", best_ruin * 100, best_ladder, best_wd * 100))
      }
    )
  }
  draw()
  if (save_plots) {
    png(file.path(plot_dir, filename), width = 1200, height = 850, res = 120)
    draw()
    dev.off()
  }
  invisible(list(best_ladder = best_ladder, best_wd = best_wd, best_ruin = best_ruin))
}

# ---- 6d. NPV heatmap (graph 9) ----------------------------------------------
# Same grid/axes/upsampling as the ruin heatmap, but a sequential single-hue
# palette (light -> dark = low -> high NPV) rather than the red/green
# pass-fail scale - NPV is a continuous magnitude, not a success/failure call.
# Annotates the HIGHEST-NPV point (best_is_max), not the lowest.
plot_npv_heatmap <- function(ladder_vals, wd_vals, npv_mat, filename, upsample = 10) {
  wd_vals_pct <- wd_vals * 100
  up <- bilinear_upsample(ladder_vals, wd_vals_pct, npv_mat,
                          nx_out = (length(ladder_vals) - 1) * upsample + 1,
                          ny_out = (length(wd_vals) - 1) * upsample + 1)

  pal <- if (requireNamespace("RColorBrewer", quietly = TRUE)) {
    RColorBrewer::brewer.pal(9, "Blues")
  } else {
    c("#f7fbff", "#deebf7", "#c6dbef", "#9ecae1", "#6baed6",
     "#4292c6", "#2171b5", "#08519c", "#08306b")
  }
  ramp <- colorRampPalette(pal)

  best_idx    <- which(npv_mat == max(npv_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]
  best_ladder <- ladder_vals[best_idx[1]]
  best_wd     <- wd_vals[best_idx[2]]
  best_npv    <- npv_mat[best_idx[1], best_idx[2]]

  draw <- function() {
    filled.contour(
      x = up$x, y = up$y, z = up$z / 1e6,
      color.palette = ramp,
      nlevels = 100,
      # See plot_ruin_heatmap()'s identical note: plot.title replaces the
      # default title-drawing call entirely, so xlab/ylab only take effect
      # inside title() here - a top-level xlab/ylab argument is discarded.
      plot.title = {
        title(main = "Sensitivity: Median NPV (R millions, T0-real)",
             xlab = "Initial Ladder Length (years)", ylab = "Target Withdrawal (%)",
             cex.main = 1.05)
        mtext(sprintf("Ladder Length x Target Withdrawal  |  %.0f%% real discount rate, decision matrix ON, %d sims/point",
                      DISCOUNT_RATE_REAL * 100, num_sims),
             side = 3, line = 0.4, cex = 0.75)
      },
      key.title = title(main = "Median NPV\n(Rm)", cex.main = 0.85),
      plot.axes = {
        axis(1, at = ladder_vals)
        axis(2, at = wd_vals_pct)
        points(best_ladder, best_wd * 100, pch = 8, cex = 2, lwd = 2, col = "black")
        place_corner_label(best_ladder, best_wd * 100, range(ladder_vals), range(wd_vals_pct),
                           sprintf("max median NPV: R%s\n(%dy, wd %.1f%%)", fmt_r(best_npv), best_ladder, best_wd * 100))
      }
    )
  }
  draw()
  if (save_plots) {
    png(file.path(plot_dir, filename), width = 1200, height = 850, res = 120)
    draw()
    dev.off()
  }
  invisible(list(best_ladder = best_ladder, best_wd = best_wd, best_npv = best_npv))
}

# ---- 6d3. Overdraft-month heatmap (graph 10) --------------------------------
# Same grid/axes as the ruin heatmap - color = min_overdraft_month, the
# earliest month ANY sufficiently-sampled path in that config had Wealth
# (EPort + Cash) go negative (see CLAUDE.md defect 6: the ladder/cash account
# are solved to never breach under the model's ASSUMED inflation rate, so a
# breach means realized conditions outran that buffer).
#
# DIRECTION - read this before changing the palette or the rev(): for
# ruin_prob, HIGHER is worse and the palette is REVERSED so low z lands on
# green. For overdraft_month, LOWER is worse (earlier failure) - the palette
# is used in its NATURAL, un-reversed "RdYlGn" order instead, which already
# runs red (low index) -> yellow -> green (high index): low z (early/bad)
# lands on red, high z (late-or-never/good) lands on green, matching the same
# red=bad/green=good convention the ruin heatmap uses, via the opposite
# palette direction because the metric's own direction is opposite.
#
# ANNOTATION - both extremes are marked, not just one: WORST (min across
# plotted cells - the earliest failure anywhere on the grid, the actionable
# risk signal) and BEST (max across plotted cells - latest first-failure
# AMONG CONFIGS WITH ENOUGH DATA TO TRUST). "Best" is deliberately qualified
# in its own label: a blank/greyed cell (too few breaching paths to plot, see
# min_n below) is AT LEAST as good and arguably better, since it has no
# confirmed early failure at all - the marked "best" point is the best of
# what is actually plotted, not the best point on the whole grid.
#
# min_n: a config's min_overdraft_month is a single-path extreme statistic,
# far noisier than a mean at the same sample size - configs with fewer than
# min_n breaching paths (including zero) render as NA (blank/grey), never as
# zero and never at the color scale's low end.
#
# GENERALIZED (graph 12, permanent_ruin_month, reuses this unchanged): the
# direction/palette/annotation/min-n conventions above apply to ANY "lower
# month = worse, earlier failure" metric on this grid, not just
# overdraft_month specifically - so the drawing logic is one function,
# parameterized on title/key/path-noun text only. graph 10's own call below
# passes the exact original wording, so its output is byte-for-byte
# unchanged by this generalization.
plot_worst_best_month_heatmap <- function(ladder_vals, wd_vals, month_mat, filename, min_n,
                                          title_text, key_title, path_noun, upsample = 10) {
  wd_vals_pct <- wd_vals * 100
  has_data    <- any(!is.na(month_mat))

  if (has_data) {
    up <- bilinear_upsample(ladder_vals, wd_vals_pct, month_mat,
                            nx_out = (length(ladder_vals) - 1) * upsample + 1,
                            ny_out = (length(wd_vals) - 1) * upsample + 1)

    pal <- if (requireNamespace("RColorBrewer", quietly = TRUE)) {
      RColorBrewer::brewer.pal(11, "RdYlGn")   # NOT reversed - see the DIRECTION note above.
    } else {
      c("#a50026", "#d73027", "#f46d43", "#fdae61", "#fee08b", "#ffffbf",
       "#d9ef8b", "#a6d96a", "#66bd63", "#1a9850")
    }
    ramp <- colorRampPalette(pal)

    worst_idx <- which(month_mat == min(month_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]
    best_idx  <- which(month_mat == max(month_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]
    worst_ladder <- ladder_vals[worst_idx[1]]; worst_wd <- wd_vals[worst_idx[2]]
    worst_month  <- month_mat[worst_idx[1], worst_idx[2]]
    best_ladder  <- ladder_vals[best_idx[1]];  best_wd  <- wd_vals[best_idx[2]]
    best_month   <- month_mat[best_idx[1], best_idx[2]]
  }

  draw <- function() {
    if (!has_data) {
      plot(NA, xlim = range(ladder_vals), ylim = range(wd_vals_pct),
          xlab = "Initial Ladder Length (years)", ylab = "Target Withdrawal (%)",
          main = sprintf("Sensitivity: %s\nNo grid cell had >= %d %s at %d sims/point - nothing to plot",
                         title_text, min_n, path_noun, num_sims))
      return(invisible(NULL))
    }
    filled.contour(
      x = up$x, y = up$y, z = up$z,
      color.palette = ramp,
      nlevels = 100,
      plot.title = {
        title(main = sprintf("Sensitivity: %s", title_text),
             xlab = "Initial Ladder Length (years)", ylab = "Target Withdrawal (%)",
             cex.main = 1.05)
        mtext(sprintf("Ladder Length x Target Withdrawal  |  decision matrix ON, %d sims/point, min %d %s to plot a cell",
                      num_sims, min_n, path_noun),
             side = 3, line = 0.4, cex = 0.75)
      },
      key.title = title(main = key_title, cex.main = 0.8),
      plot.axes = {
        axis(1, at = ladder_vals)
        axis(2, at = wd_vals_pct)
        points(worst_ladder, worst_wd * 100, pch = 4, cex = 2, lwd = 2, col = "black")
        place_corner_label(worst_ladder, worst_wd * 100, range(ladder_vals), range(wd_vals_pct),
                           sprintf("WORST: month %d\n(%dy, wd %.1f%%)", worst_month, worst_ladder, worst_wd * 100))
        points(best_ladder, best_wd * 100, pch = 8, cex = 2, lwd = 2, col = "black")
        place_corner_label(best_ladder, best_wd * 100, range(ladder_vals), range(wd_vals_pct),
                           sprintf("BEST (of plotted): month %d\n(%dy, wd %.1f%%)", best_month, best_ladder, best_wd * 100))
      }
    )
  }
  draw()
  if (save_plots) {
    png(file.path(plot_dir, filename), width = 1200, height = 850, res = 120)
    draw()
    dev.off()
  }
  if (!has_data) return(invisible(NULL))
  invisible(list(worst_ladder = worst_ladder, worst_wd = worst_wd, worst_month = worst_month,
                best_ladder = best_ladder, best_wd = best_wd, best_month = best_month))
}

# graph 10's own wrapper - identical filename/title/key/wording to the
# pre-generalization version, so its output is unchanged.
plot_overdraft_heatmap <- function(ladder_vals, wd_vals, overdraft_mat, filename, min_n, upsample = 10) {
  plot_worst_best_month_heatmap(ladder_vals, wd_vals, overdraft_mat, filename, min_n,
                                title_text = "First Overdraft Month (Wealth <= 0)",
                                key_title  = "First\nOverdraft\nMonth",
                                path_noun  = "breaching paths",
                                upsample   = upsample)
}

# ---- 6e. 2x2 small-multiple histograms (graphs 6 and 8) --------------------
# combos: named list of 4 run_config() results (same 4 in both callers).
# value_extractor: function(cfg) -> numeric vector (Wealth or NPV).
# panel_subtitle_fn: function(name, cfg, values) -> subtitle string.
# Shared x-axis range and shared bin edges across all 4 panels, so the panels
# are visually comparable - 15 fixed bins (16 edges), agreed explicitly
# rather than left at hist()'s automatic Sturges' -rule default.
plot_hist_grid <- function(combos, value_extractor, xlab, filename, main_title,
                           panel_subtitle_fn, n_bins = 15) {
  values_list <- lapply(combos, value_extractor)
  x_range <- range(unlist(values_list), na.rm = TRUE)
  brk <- seq(x_range[1], x_range[2], length.out = n_bins + 1)
  # hist() defaults to xaxs = "i" (no padding) when given explicit breaks, so
  # the outermost bar in every panel sits flush against the panel's border -
  # visually indistinguishable from the largest values being cut off, even
  # though hist()'s own binning never actually drops any data (verified: for
  # every combo, sum(hist(v, breaks = brk, plot = FALSE)$counts) == length(v)).
  # An explicit xlim, padded 4% beyond the real data range on each side (the
  # same padding R's own default xaxs = "r" style uses for ordinary plots),
  # gives every bar visible clearance from the edge. x_range/brk/pad_xlim are
  # computed once per plot_hist_grid() call from THIS call's own
  # value_extractor - graph 6 (Wealth) and graph 8 (NPV) each get their own
  # range, not a shared one, since the two quantities aren't comparable.
  pad <- diff(x_range) * 0.04
  pad_xlim <- x_range + c(-pad, pad)

  draw <- function() {
    # mar's bottom margin (7, not the usual 4) leaves room for BOTH the
    # rotated (las = 2) Rand-formatted x-axis labels and the axis title below
    # them - the same fmt_r() used for console output and the heatmap corner
    # labels, not R's default scientific-notation axis (0.0e+00, 5.0e+06,
    # ...). xlab = "" suppresses hist()'s own title (which sits at a FIXED
    # line position that the rotated labels would otherwise collide with)
    # and mtext() places it explicitly below the rotated labels instead.
    op <- par(mfrow = c(2, 2), oma = c(0, 0, 3, 0), mar = c(7, 4, 3, 1))
    on.exit(par(op))
    for (nm in names(combos)) {
      v <- value_extractor(combos[[nm]])
      hist(v, breaks = brk, xlim = pad_xlim, col = "steelblue", border = "white",
          xlab = "", ylab = sprintf("Count (of %d paths)", num_sims), main = "",
          freq = TRUE, xaxt = "n")
      # trimws(): fmt_r() right-pads short numbers to a common width for
      # aligned console tables elsewhere in this file - here that padding
      # would just show up as a leading space ("R 0" vs "R20,000,000").
      axis(1, at = axTicks(1), labels = paste0("R", trimws(fmt_r(axTicks(1)))), cex.axis = 0.65, las = 2)
      mtext(xlab, side = 1, line = 5, cex = 0.8)
      title(main = sprintf("%s\n%s", nm, panel_subtitle_fn(nm, combos[[nm]], v)), cex.main = 0.85)
      abline(v = median(v), col = "firebrick", lwd = 2, lty = 2)
    }
    mtext(main_title, outer = TRUE, cex = 1.1, font = 2)
  }
  draw()
  if (save_plots) {
    png(file.path(plot_dir, filename), width = 1150, height = 950, res = 120)
    draw()
    dev.off()
  }
}

# =============================================================================
# 7. THE GRID: ladder 5-15y x wd 4-10% by 0.5% - the single source of truth
#    every plot below draws from. decisions_enabled = TRUE, 200 sims/point.
#    All through the real engine, no shortcuts.
# =============================================================================
ladder_vals_grid <- 5:15
wd_vals_grid      <- seq(0.04, 0.10, by = 0.005)
n_grid            <- length(ladder_vals_grid) * length(wd_vals_grid)

# THE FULL SCALE OF THIS RUN, printed before anything is simulated: the grid
# itself, plus three genuinely NEW blocks not covered by the ON-only grid
# (the grid is decisions_enabled = TRUE, post_ladder_rule = "ARVA" only, so
# none of these three are a subset of it - see the DEDUPLICATION note in the
# file header) - one config per wd for each:
#   - the no-ladder arm
#   - Graph 4's decisions = FALSE sweep, once per length in G4_LADDER_LINES
#     (five lengths, so five full wd sweeps, not one)
#   - Graph 11's post_ladder_rule = "static_drawdown" sweep, ALSO once per
#     length in G4_LADDER_LINES (reused, not redefined - see its definition
#     above), not just at BASE_LADDER_YEARS
#   - Graphs A-F's static no_ladder arm: one wd sweep of
#     (no_ladder = TRUE, post_ladder_rule = "static_drawdown"). That is the
#     ONLY genuinely new work those six graphs add - their ARVA lines reuse
#     the grid and the existing no-ladder arm, and their static 5/8/12/15y
#     lines reuse Graph 11's sweep, all through run_config()'s cache.
n_extra_configs <- length(wd_vals_grid) * (2 + 2 * length(G4_LADDER_LINES))
n_total_configs <- n_grid + n_extra_configs

# MIN_OVERDRAFT_N: minimum breaching paths (n_overdraft) a config needs
# before its min_overdraft_month is trusted enough to plot on the overdraft
# heatmap (graph 10) - below this, the cell renders NA (blank/grey), never
# zero and never the color scale's low end. A straight 5% of num_sims,
# deliberately scaled rather than a flat floor: agreed at 5% specifically
# because it is sized for the eventual 1,000-sims/point run (5% of 1,000 =
# 50 breaching paths, a solidly non-noisy sample for a min()), not for
# whatever SWEEP_NUM_SIMS happens to be on any given test run - at the
# current low sim count this threshold is intentionally easy to clear (and
# the resulting minimums intentionally noisy) so this is a preview, not the
# real read.
MIN_OVERDRAFT_N <- ceiling(0.05 * num_sims)

cat(sprintf("\n=== THE GRID: %d ladder lengths x %d target withdrawals = %d points ===\n",
            length(ladder_vals_grid), length(wd_vals_grid), n_grid))
cat(sprintf("Plus %d more configs not covered by the ON-only grid: %d no-ladder ARVA + %d no-ladder STATIC (Graphs A-F) + %d decisions-OFF across %d ladder lengths (Graph 4) + %d static-drawdown across %d ladder lengths (Graph 11).\n",
            n_extra_configs, length(wd_vals_grid), length(wd_vals_grid),
            length(wd_vals_grid) * length(G4_LADDER_LINES), length(G4_LADDER_LINES),
            length(wd_vals_grid) * length(G4_LADDER_LINES), length(G4_LADDER_LINES)))
cat(sprintf("TOTAL unique configs this run may simulate: %d, at %d sims/point.\n", n_total_configs, num_sims))
cat(sprintf("EXPECTED RUNTIME if every one of those were simulated fresh: ~%.1f hours (%d configs x %d sims x ~1.8s/path, Thesis.R's own figure).\n",
            n_total_configs * num_sims * 1.8 / 3600, n_total_configs, num_sims))
cat("(An equivalent-scale run of this file has previously completed well under that ceiling in practice - real per-config wall time varies a lot with shared system load, so treat the figure above as a conservative ceiling, not a prediction. Disk checkpointing in Runs/sensitivity_cache/ means an interrupted run can simply be re-launched to resume where it left off.)\n")

# dimnames use one decimal place (not %.0f) so half-percent wd values (e.g.
# 4.5%) get distinct labels instead of colliding with their neighbours when
# rounded to whole percent.
ruin_mat       <- matrix(NA_real_, nrow = length(ladder_vals_grid), ncol = length(wd_vals_grid),
                         dimnames = list(paste0(ladder_vals_grid, "y"), sprintf("%.1f%%", wd_vals_grid * 100)))
npv_median_mat <- matrix(NA_real_, nrow = length(ladder_vals_grid), ncol = length(wd_vals_grid),
                         dimnames = list(paste0(ladder_vals_grid, "y"), sprintf("%.1f%%", wd_vals_grid * 100)))
overdraft_mat  <- matrix(NA_real_, nrow = length(ladder_vals_grid), ncol = length(wd_vals_grid),
                         dimnames = list(paste0(ladder_vals_grid, "y"), sprintf("%.1f%%", wd_vals_grid * 100)))
# permanent_ruin_mat (graph 12): same grid, same MIN_OVERDRAFT_N-style
# minimum-n gating reused unchanged (not a new threshold - see that
# constant's own header) - here it gates on n_permanent_ruin instead of
# n_overdraft, but the noise-control reasoning is identical: a single-path
# extreme statistic (min()) is far noisier than a mean at the same n.
permanent_ruin_mat <- matrix(NA_real_, nrow = length(ladder_vals_grid), ncol = length(wd_vals_grid),
                             dimnames = list(paste0(ladder_vals_grid, "y"), sprintf("%.1f%%", wd_vals_grid * 100)))

for (i in seq_along(ladder_vals_grid)) {
  for (j in seq_along(wd_vals_grid)) {
    cfg <- run_config(wd_vals_grid[j], ladder_vals_grid[i], TRUE)
    ruin_mat[i, j]       <- if (cfg$feasible) cfg$ruin_prob        else NA_real_
    npv_median_mat[i, j] <- if (cfg$feasible) median(cfg$NPV)      else NA_real_
    # NA below MIN_OVERDRAFT_N (including n_overdraft == 0) - never zero,
    # never the color scale's low end - see plot_overdraft_heatmap()'s header.
    overdraft_mat[i, j]  <- if (cfg$feasible && cfg$n_overdraft >= MIN_OVERDRAFT_N) {
      min(cfg$overdraft_month, na.rm = TRUE)
    } else {
      NA_real_
    }
    permanent_ruin_mat[i, j] <- if (cfg$feasible && cfg$n_permanent_ruin >= MIN_OVERDRAFT_N) {
      cfg$min_permanent_ruin_month
    } else {
      NA_real_
    }
  }
}

if (any(is.na(ruin_mat))) {
  cat("WARNING: some grid points were infeasible and are NA - see the infeasible-configs list at the end. Both heatmaps below will leave gaps near those cells.\n")
}
cat(sprintf("Overdraft heatmap: %d / %d grid cells had >= %d breaching paths (MIN_OVERDRAFT_N) and will be plotted; the rest render blank.\n",
            sum(!is.na(overdraft_mat)), n_grid, MIN_OVERDRAFT_N))
cat(sprintf("Permanent-ruin heatmap: %d / %d grid cells had >= %d permanently-ruined paths (MIN_OVERDRAFT_N) and will be plotted; the rest render blank.\n",
            sum(!is.na(permanent_ruin_mat)), n_grid, MIN_OVERDRAFT_N))

# =============================================================================
# 8. THE NO-LADDER ARM: one point per wd on the grid, 200 sims/point, built
#    separately from the grid (it has no ladder_length axis).
# =============================================================================
cat(sprintf("\n=== Building THE NO-LADDER ARM (%d points) ===\n", length(wd_vals_grid)))
for (wdv in wd_vals_grid) run_config(wdv, no_ladder = TRUE)

# =============================================================================
# 9. GRAPH 1 - TARGET WITHDRAWAL SWEEP (multi-line)
#    x = wd (all grid points, i.e. length(wd_vals_grid) of them), one line
#    per ladder length in {5,8,10,12,15}. Pulled entirely from the grid - no
#    new sims.
# =============================================================================
cat("\n--- Graph 1: Target withdrawal sweep, by ladder length ---\n")

g1_ladder_lines <- c(5, 8, 10, 12, 15)
g1_curves <- list()
for (LL in g1_ladder_lines) {
  i <- match(LL, ladder_vals_grid)
  g1_curves[[sprintf("Ladder %dy", LL)]] <- data.frame(x = wd_vals_grid * 100, ruin_prob = ruin_mat[i, ])
}

plot_ruin_multi(
  g1_curves,
  xlab = "Target Withdrawal (%)", ylab = "Probability of Ruin (%)",
  main = sprintf("Sensitivity: Target Withdrawal vs. Probability of Ruin\n(decision matrix ON, %d sims/point)", num_sims),
  filename = "01_withdrawal_rate.png",
  legend_pos = "topleft"
)

# =============================================================================
# 10. GRAPH 2 - LADDER LENGTH SWEEP (multi-line)
#     x = ladder length (5-15), one line per wd in {4,6,8,10}%.
#     Pulled entirely from the grid - no new sims.
# =============================================================================
cat("\n--- Graph 2: Ladder length sweep, by target withdrawal ---\n")

g2_wd_lines <- c(0.04, 0.06, 0.08, 0.10)
g2_curves <- list()
for (wdv in g2_wd_lines) {
  j <- match(wdv, wd_vals_grid)
  g2_curves[[sprintf("wd %.0f%%", wdv * 100)]] <- data.frame(x = ladder_vals_grid, ruin_prob = ruin_mat[, j])
}

plot_ruin_multi(
  g2_curves,
  xlab = "Ladder Length (years)", ylab = "Probability of Ruin (%)",
  main = sprintf("Sensitivity: Ladder Length vs. Probability of Ruin\n(decision matrix ON, %d sims/point)", num_sims),
  filename = "02_ladder_length.png",
  legend_pos = "topright"
)

# =============================================================================
# 11. GRAPH 3 - RUIN-PROBABILITY HEATMAP
#     Replaces any older discrete wd x ladder scatter plot.
# =============================================================================
cat("\n--- Graph 3: Ruin-probability heatmap ---\n")

heatmap_result <- plot_ruin_heatmap(ladder_vals_grid, wd_vals_grid, ruin_mat, "03_ruin_heatmap.png")
cat(sprintf("Empirical optimum (min ruin) on this grid: ladder = %dy, wd = %.1f%%, ruin = %.1f%%\n",
            heatmap_result$best_ladder, heatmap_result$best_wd * 100, heatmap_result$best_ruin * 100))

# =============================================================================
# 12. GRAPH 4 - DECISION MATRIX ON vs. OFF (static vs. dynamic ladder)
#     wd 4-10% by 0.5% (all grid wd points). Two arms: ladder + decisions OFF
#     (static - the one genuinely NEW sweep in this section, since the grid
#     is ON-only), ladder + decisions ON (dynamic - the grid's own
#     ladder=LL column). The no-ladder arm is NOT part of this graph or its
#     table - it is still built separately (section 8) because graphs 6/8/9
#     use it, but was deliberately dropped from here.
#
#     Produced once per ladder length in {5,8,10,12,15} - all five already
#     sit inside ladder_vals_grid (5:15), so no grid extension is needed.
#     The BASE_LADDER_YEARS (10y) case keeps the original filename
#     "04_ladder_vs_noladder.png" unchanged; the other four lengths get a
#     "_<LL>y" suffix on the same stem so all five sort and group together.
#     Same two-line format/styling throughout - only the ladder length
#     (grid column) and the title/subtitle/filename change per iteration.
# =============================================================================
stopifnot("Graph 4's requested ladder lengths must all be in the grid" =
            all(G4_LADDER_LINES %in% ladder_vals_grid))

for (LL in G4_LADDER_LINES) {
  cat(sprintf("\n--- Graph 4: Decision matrix ON vs. OFF (ladder = %dy) ---\n", LL))

  g4_static_rows    <- list()
  g4_dynamic_rows   <- list()
  wealth_table_rows <- list()

  for (wdv in wd_vals_grid) {
    cfg_off <- run_config(wdv, LL, FALSE)            # new: not on the ON-only grid
    cfg_on  <- run_config(wdv, LL, TRUE)             # reused from the grid

    if (cfg_off$feasible) g4_static_rows[[length(g4_static_rows) + 1]]     <- data.frame(x = wdv * 100, ruin_prob = cfg_off$ruin_prob)
    if (cfg_on$feasible)  g4_dynamic_rows[[length(g4_dynamic_rows) + 1]]   <- data.frame(x = wdv * 100, ruin_prob = cfg_on$ruin_prob)

    if (cfg_off$feasible && cfg_on$feasible) {
      q_off <- quantile(cfg_off$Wealth, c(0.25, 0.5, 0.75))
      q_on  <- quantile(cfg_on$Wealth,  c(0.25, 0.5, 0.75))
      wealth_table_rows[[length(wealth_table_rows) + 1]] <- data.frame(
        wd_pct     = wdv * 100,
        median_OFF = q_off[["50%"]], iqr_lo_OFF = q_off[["25%"]], iqr_hi_OFF = q_off[["75%"]], ruin_OFF = cfg_off$ruin_prob,
        median_ON  = q_on[["50%"]],  iqr_lo_ON  = q_on[["25%"]],  iqr_hi_ON  = q_on[["75%"]],  ruin_ON  = cfg_on$ruin_prob
      )
    }
  }

  g4_static_df   <- do.call(rbind, g4_static_rows)
  g4_dynamic_df  <- do.call(rbind, g4_dynamic_rows)

  g4_filename <- ladder_suffixed_filename("04_ladder_vs_noladder.png", LL)

  plot_ruin_multi(
    list("Ladder, decisions OFF (static)"  = g4_static_df,
        "Ladder, decisions ON (dynamic)"   = g4_dynamic_df),
    xlab = "Target Withdrawal (%)", ylab = "Probability of Ruin (%)",
    main = sprintf("Sensitivity: Decision Matrix ON vs. OFF\n(Ladder = %dy, %d sims/point)",
                   LL, num_sims),
    filename = g4_filename,
    legend_pos = "topleft"
  )

  wealth_table_4 <- do.call(rbind, wealth_table_rows)

  cat(sprintf("\n--- Graph 4: terminal Wealth (equity + cash), median and IQR by wd - Static vs Dynamic (ladder = %dy) ---\n", LL))
  cat("(nominal ZAR; ruin_prob shown alongside so the two views can be read together)\n\n")
  for (i in seq_len(nrow(wealth_table_4))) {
    r <- wealth_table_4[i, ]
    cat(sprintf("wd = %4.1f%%   Static     median R%-15s IQR [R%s, R%s]  ruin %5.1f%%\n",
                r$wd_pct, fmt_r(r$median_OFF), fmt_r(r$iqr_lo_OFF), fmt_r(r$iqr_hi_OFF), 100 * r$ruin_OFF))
    cat(sprintf("          Dynamic    median R%-15s IQR [R%s, R%s]  ruin %5.1f%%\n",
                fmt_r(r$median_ON), fmt_r(r$iqr_lo_ON), fmt_r(r$iqr_hi_ON), 100 * r$ruin_ON))
  }
}

# =============================================================================
# 13. GRAPH 5 - OPTIMAL LADDER LENGTH BY TARGET WITHDRAWAL (table, not a plot)
#     argmin over each grid column (ladder length) of ruin probability, at
#     each wd. Read directly off the grid - no new sims. One row per wd: wd,
#     the optimal ladder length, and the ruin probability at that optimum.
# =============================================================================
cat("\n--- Graph 5: Optimal ladder length by target withdrawal ---\n\n")

g5_rows <- lapply(seq_along(wd_vals_grid), function(j) {
  col      <- ruin_mat[, j]
  min_ruin <- suppressWarnings(min(col, na.rm = TRUE))
  if (!is.finite(min_ruin)) return(NULL)   # every ladder length infeasible at this wd
  # TIE-BREAK: among ladder lengths achieving the same minimum ruin at this
  # wd, pick the SHORTEST. A shorter ladder ties up less capital in the
  # (lower-expected-return) bond/cash sleeve for the same ruin outcome, so
  # among equally-safe options it is the more capital-efficient choice, not
  # an arbitrary pick.
  tied_idx <- which(abs(col - min_ruin) < 1e-9)
  best_i   <- tied_idx[which.min(ladder_vals_grid[tied_idx])]
  data.frame(wd = wd_vals_grid[j], optimal_ladder_length = ladder_vals_grid[best_i], ruin_prob = col[best_i])
})
g5_df <- do.call(rbind, g5_rows)

for (i in seq_len(nrow(g5_df))) {
  r <- g5_df[i, ]
  cat(sprintf("wd = %4.1f%%   optimal ladder = %2dy   ruin = %5.1f%%\n",
              r$wd * 100, r$optimal_ladder_length, r$ruin_prob * 100))
}

g5_csv_path <- file.path(plot_dir, "05_optimal_ladder_full_ranking.csv")
write.csv(g5_df, g5_csv_path, row.names = FALSE)
cat(sprintf("\nWritten: %s\n", g5_csv_path))

# =============================================================================
# 14. GRAPH 6/8 SETUP - the four combos shared by both histogram graphs
#     Base case, the grid's best/worst ruin points, and the no-ladder arm at
#     wd = 4%. All reused from the grid/no-ladder arm above - zero new sims.
# =============================================================================
overall_best_idx  <- which(ruin_mat == min(ruin_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]
overall_worst_idx <- which(ruin_mat == max(ruin_mat, na.rm = TRUE), arr.ind = TRUE)[1, ]

combo_base     <- run_config(BASE_WD, BASE_LADDER_YEARS, TRUE)
combo_optimal  <- run_config(wd_vals_grid[overall_best_idx[2]],  ladder_vals_grid[overall_best_idx[1]],  TRUE)
combo_worst    <- run_config(wd_vals_grid[overall_worst_idx[2]], ladder_vals_grid[overall_worst_idx[1]], TRUE)
combo_noladder <- run_config(BASE_WD, no_ladder = TRUE)

combos_hist <- list()
combos_hist[[sprintf("Base Case (wd %.0f%%, %dy)", BASE_WD * 100, BASE_LADDER_YEARS)]] <- combo_base
combos_hist[[sprintf("Empirical Optimum (wd %.1f%%, %dy)",
                     wd_vals_grid[overall_best_idx[2]] * 100, ladder_vals_grid[overall_best_idx[1]])]] <- combo_optimal
combos_hist[[sprintf("Worst Ruin (wd %.1f%%, %dy)",
                     wd_vals_grid[overall_worst_idx[2]] * 100, ladder_vals_grid[overall_worst_idx[1]])]] <- combo_worst
combos_hist[[sprintf("No Ladder (wd %.0f%%)", BASE_WD * 100)]] <- combo_noladder

# =============================================================================
# 15. GRAPH 6 - TERMINAL WEALTH SMALL-MULTIPLE HISTOGRAMS
# =============================================================================
cat("\n--- Graph 6: Terminal Wealth distribution, 2x2 small multiples ---\n")

plot_hist_grid(
  combos_hist,
  value_extractor   = function(cfg) cfg$Wealth,
  xlab              = "Terminal Wealth (nominal ZAR)",
  filename          = "06_terminal_wealth_hist.png",
  main_title        = sprintf("Terminal Wealth Distribution by Strategy (%d sims/point)", num_sims),
  panel_subtitle_fn = function(nm, cfg, v) sprintf("ruin = %.1f%%", 100 * cfg$ruin_prob)
)

# =============================================================================
# 16. GRAPH 8 - NPV SMALL-MULTIPLE HISTOGRAMS (graph 7 is the NPV metric
#     itself, computed inline inside run_config() for every config already
#     run above - including every grid point, feeding graph 9 below)
# =============================================================================
cat("\n--- Graph 8: NPV distribution, 2x2 small multiples ---\n")

plot_hist_grid(
  combos_hist,
  value_extractor   = function(cfg) cfg$NPV,
  xlab              = "NPV (T0-real ZAR)",
  filename          = "07_npv_hist.png",
  main_title        = sprintf("NPV Distribution by Strategy (%d sims/point, %.0f%% real discount rate)", num_sims, DISCOUNT_RATE_REAL * 100),
  panel_subtitle_fn = function(nm, cfg, v) sprintf("median NPV R%s | ruin = %.1f%%", fmt_r(median(v)), 100 * cfg$ruin_prob)
)

cat("\n--- Graph 8: NPV (T0-real ZAR), median and IQR by strategy (alongside Graph 4's terminal-Wealth table) ---\n")
for (nm in names(combos_hist)) {
  v <- combos_hist[[nm]]$NPV
  q <- quantile(v, c(0.25, 0.5, 0.75))
  cat(sprintf("%-38s median R%-15s IQR [R%s, R%s]  ruin %5.1f%%\n",
              nm, fmt_r(q[["50%"]]), fmt_r(q[["25%"]]), fmt_r(q[["75%"]]), 100 * combos_hist[[nm]]$ruin_prob))
}

# =============================================================================
# 17. GRAPH 9 - NPV HEATMAP
# =============================================================================
cat("\n--- Graph 9: NPV heatmap ---\n")

npv_heatmap_result <- plot_npv_heatmap(ladder_vals_grid, wd_vals_grid, npv_median_mat, "08_npv_heatmap.png")

cat(sprintf("\nOptimal by ruin probability (Graph 3): ladder = %dy, wd = %.1f%% (ruin = %.1f%%)\n",
            heatmap_result$best_ladder, heatmap_result$best_wd * 100, heatmap_result$best_ruin * 100))
cat(sprintf("Optimal by median NPV (Graph 9):       ladder = %dy, wd = %.1f%% (median NPV = R%s)\n",
            npv_heatmap_result$best_ladder, npv_heatmap_result$best_wd * 100, fmt_r(npv_heatmap_result$best_npv)))
if (heatmap_result$best_ladder == npv_heatmap_result$best_ladder &&
    abs(heatmap_result$best_wd - npv_heatmap_result$best_wd) < 1e-9) {
  cat("The two metrics AGREE on the same grid point.\n")
} else {
  cat("The two metrics DIVERGE - ruin probability and NPV are optimized at different points on the grid (expected: NPV rewards a higher expected payout, ruin probability penalizes the downside tail - a strategy can win on one and lose on the other).\n")
}

# =============================================================================
# 18. GRAPH 10 - OVERDRAFT-MONTH HEATMAP
#     min_overdraft_month per config - see plot_overdraft_heatmap()'s own
#     header for the direction/annotation/threshold reasoning. NEVER call
#     this "ruin" in code or output - it is a distinct, absolute-Wealth-goes-
#     negative event, not the target-relative terminal ruin_prob graph 3
#     measures (see CLAUDE.md defect 6).
# =============================================================================
cat("\n--- Graph 10: Overdraft-month heatmap ---\n")

overdraft_heatmap_result <- plot_overdraft_heatmap(ladder_vals_grid, wd_vals_grid, overdraft_mat,
                                                    "09_overdraft_heatmap.png", min_n = MIN_OVERDRAFT_N)
if (is.null(overdraft_heatmap_result)) {
  cat(sprintf("No grid cell had >= %d breaching paths at %d sims/point - the heatmap is empty. This is expected at a low SWEEP_NUM_SIMS; re-run at a higher sim count for real coverage.\n",
              MIN_OVERDRAFT_N, num_sims))
} else {
  cat(sprintf("Worst (earliest overdraft, any plotted cell): month %d (ladder = %dy, wd = %.1f%%)\n",
              overdraft_heatmap_result$worst_month, overdraft_heatmap_result$worst_ladder, overdraft_heatmap_result$worst_wd * 100))
  cat(sprintf("Best (latest overdraft, of plotted cells only): month %d (ladder = %dy, wd = %.1f%%)\n",
              overdraft_heatmap_result$best_month, overdraft_heatmap_result$best_ladder, overdraft_heatmap_result$best_wd * 100))
}

# 19. GRAPH 11 (Part C, extended) - ARVA vs. STATIC REAL WITHDRAWAL, post-ladder
#     Two lines, both dynamic ladder + decision matrix ON, produced once per
#     length in G4_LADDER_LINES (reused from Graph 4's own definition, not
#     redefined - see that constant's comment above) - all five already sit
#     inside ladder_vals_grid, so no grid extension is needed here either.
#     ARVA is reused from the grid for each length (zero new sims - it's the
#     grid's own ladder=LL column, post_ladder_rule defaults to "ARVA"); the
#     static arm is genuinely new work at every length.
#
#     THE STATIC ARM WAS REWRITTEN 2026-08-25. It is now a fixed REAL
#     liability - a constant Z = static_drawdown_pct x full t0 assets,
#     escalated by each path's own realized CPI and funded cash-first - not
#     the old flat % of current nominal EPort. That old rule was geometric
#     and so could not deplete, which pinned its measured ruin at 0.00%;
#     the new one can and does. Any cached *RULE=static* entry predates the
#     rewrite and is NOT caught by the schema staleness check (its fields
#     are unchanged, only their meaning), so delete those by hand before
#     re-running. See CLAUDE.md, "The static withdrawal rule".
#
#     Same naming convention as Graph 4, via the same shared
#     ladder_suffixed_filename() helper: BASE_LADDER_YEARS keeps the original
#     "10_arva_vs_static_drawdown.png" filename (unchanged deliberately, so
#     existing references to it still resolve), the other four lengths get a
#     "_<LL>y" suffix. Same ruin_prob/Wealth definition as everywhere else in
#     this file - NOT touched by Part B's overdraft metric, a distinct thing.
# =============================================================================
for (LL in G4_LADDER_LINES) {
  cat(sprintf("\n--- Graph 11: ARVA vs. static real withdrawal (post-ladder), ladder = %dy ---\n", LL))

  g11_arva_rows   <- list()
  g11_static_rows <- list()
  for (wdv in wd_vals_grid) {
    cfg_arva   <- run_config(wdv, LL, TRUE)   # reused from the grid (ARVA default)
    cfg_static <- run_config(wdv, LL, TRUE, post_ladder_rule = "static_drawdown")
    if (cfg_arva$feasible)   g11_arva_rows[[length(g11_arva_rows) + 1]]     <- data.frame(x = wdv * 100, ruin_prob = cfg_arva$ruin_prob)
    if (cfg_static$feasible) g11_static_rows[[length(g11_static_rows) + 1]] <- data.frame(x = wdv * 100, ruin_prob = cfg_static$ruin_prob)
  }
  g11_arva_df   <- do.call(rbind, g11_arva_rows)
  g11_static_df <- do.call(rbind, g11_static_rows)

  g11_filename <- ladder_suffixed_filename("10_arva_vs_static_drawdown.png", LL)

  plot_ruin_multi(
    list("Ladder + Decision Matrix + ARVA"            = g11_arva_df,
        "Ladder + Decision Matrix + Static Real Withdrawal" = g11_static_df),
    xlab = "Target Withdrawal (%)", ylab = "Probability of Ruin (%)",
    main = sprintf("Sensitivity: ARVA vs. Static Real Withdrawal (post-ladder)\n(Ladder = %dy, decision matrix ON, %d sims/point)",
                   LL, num_sims),
    filename = g11_filename,
    legend_pos = "topleft"
  )
}

# =============================================================================
# 20. GRAPH 12 (Part 4) - PERMANENT-RUIN-MONTH HEATMAP
#     permanent_ruin_month per config - target-relative (vs. bequeathment_
#     target_real re-expressed nominal every month via nfac_all, the SAME
#     figure ruin_prob is tested against - see CLAUDE.md's note on this file
#     for the full derivation) AND non-recovering (only counts a path if it
#     is STILL below target at month `horizon` - a dip that recovers by then
#     does not count, however deep or long). Distinct from BOTH graph 10's
#     overdraft_month (absolute Wealth vs. zero, no target, any breach
#     counts) and graph 3's ruin_prob (target-relative, but terminal-only -
#     no timing of when a path became irrecoverable). Same grid/axes/
#     direction/palette/annotation/min-n-gating conventions as graph 10,
#     via the shared plot_worst_best_month_heatmap() helper - see that
#     function's header for the direction/annotation reasoning, which
#     applies unchanged here (lower month = worse, earlier irreversible
#     failure).
#
#     Expected to be well-populated, unlike graph 10's typically-sparse
#     overdraft data: by the CRITICAL INVARIANT enforced inside run_config()
#     (n_permanent_ruin == round(ruin_prob * num_sims), checked via
#     stopifnot() on every config, not just asserted in a comment), any grid
#     cell with a high ruin_prob has a correspondingly high n_permanent_ruin
#     - and ruin_prob already reaches 90-100% at this grid's most stressed
#     cells (see graph 3).
# =============================================================================
cat("\n--- Graph 12: Permanent-ruin-month heatmap ---\n")

permanent_ruin_heatmap_result <- plot_worst_best_month_heatmap(
  ladder_vals_grid, wd_vals_grid, permanent_ruin_mat,
  "11_permanent_ruin_heatmap.png", min_n = MIN_OVERDRAFT_N,
  title_text = "Permanent Ruin Month (Wealth Permanently Below Bequest Target)",
  key_title  = "Permanent\nRuin\nMonth",
  path_noun  = "permanently-ruined paths"
)
if (is.null(permanent_ruin_heatmap_result)) {
  cat(sprintf("No grid cell had >= %d permanently-ruined paths at %d sims/point - the heatmap is empty. This is expected at a low SWEEP_NUM_SIMS; re-run at a higher sim count for real coverage.\n",
              MIN_OVERDRAFT_N, num_sims))
} else {
  cat(sprintf("Worst (earliest permanent ruin, any plotted cell): month %d (ladder = %dy, wd = %.1f%%)\n",
              permanent_ruin_heatmap_result$worst_month, permanent_ruin_heatmap_result$worst_ladder, permanent_ruin_heatmap_result$worst_wd * 100))
  cat(sprintf("Best (latest permanent ruin, of plotted cells only): month %d (ladder = %dy, wd = %.1f%%)\n",
              permanent_ruin_heatmap_result$best_month, permanent_ruin_heatmap_result$best_ladder, permanent_ruin_heatmap_result$best_wd * 100))
}

# =============================================================================
# 21. GRAPHS A-F - THREE METRICS x TWO POST-LADDER RULES, BY LADDER LENGTH
#     Six plots sharing ONE x-axis (target withdrawal), ONE line set
#     (AF_LADDER_LINES) and ONE set of held-fixed settings, so the only thing
#     that varies across the six is (metric) x (post-ladder rule):
#
#              | ruin        | NPV         | terminal wealth
#       static |  A (12_)    |  B (13_)    |  C (14_)
#       ARVA   |  D (15_)    |  E (16_)    |  F (17_)
#
#     Held fixed in all six: decision matrix ON, bequest target R1,000,000 in
#     T0-REAL rands (bequeathment_pct * pot, the file-wide default - NOT a
#     per-graph override), and one line per ladder length in {0, 5, 8, 12, 15}.
#
#     LADDER = 0 IS THE no_ladder ARM, not a zero-length ladder: 100% of the pot
#     in equity at t0, decumulated by the post-ladder rule FROM MONTH 1. So the
#     static-rule 0y line draws a constant real Z = wd * pot for the whole 30
#     years, which is what "in the zero year case it uses static the whole way"
#     asks for.
#
#     THE DECISION MATRIX SETTING IS DELIBERATELY NOT UNIFORM ACROSS THE LINES.
#     The four real ladders (5, 8, 12, 15y) run with it ON. The 0y arm runs with
#     it OFF, and af_config() passes decisions_enabled = FALSE explicitly rather
#     than relying on run_config()'s internal forcing. That is not a caveat on
#     the graph, it is what the 0y line MEANS: it stands for having no bond
#     ladder at all, so it must not extend, hold, repair or defend anything. An
#     arm with no ladder that could still take ladder decisions would not be the
#     comparator these six graphs are drawn to provide.
#
#     NOT a duplicate of graph 1, though A/D look close: graph 1 plots ruin vs
#     wd for ladder {5,8,10,12,15} under ARVA only. D swaps 10y for the
#     no-ladder arm, and A has no equivalent at all (graph 11 compares ARVA vs
#     static at a FIXED ladder length, one plot per length - it never puts the
#     ladder lengths together on a single static-rule axis).
#
#     NEW SIMULATIONS: only the static no_ladder arm (13 configs, one per wd).
#     Everything else is already in the cache by this point - the ARVA lines
#     come from the main grid and the existing no-ladder arm, the static
#     5/8/12/15y lines from graph 11's own sweep (G4_LADDER_LINES covers all
#     four). run_config()'s cache makes that reuse automatic.
#
#     UNITS. NPV and terminal wealth are both plotted in T0-REAL rands so that
#     B/C and E/F are comparable panel-to-panel and against each other. NPV is
#     real by construction (compute_npv); terminal wealth uses the Wealth_real
#     vector cached by run_config(), NOT the nominal `Wealth` graph 6 plots.
#     Each config contributes its MEDIAN across paths, matching how graph 9
#     summarises NPV over the grid.
# =============================================================================
AF_LADDER_LINES <- c(0, 5, 8, 12, 15)   # 0 = the no_ladder arm, see above

# One accessor for all six graphs: fetch the config for (wd, ladder, rule),
# routing ladder 0 to the no_ladder arm. Keeping this in one place is what stops
# the six from drifting apart on which arm a "0y" line actually means.
# THE 0y LINE RUNS WITH THE DECISION MATRIX OFF, ON PURPOSE.
# decisions_enabled = FALSE is passed EXPLICITLY below rather than left to
# run_config()'s internal forcing, even though the two are equivalent today.
# The 0y line exists to represent HAVING NO BOND LADDER AT ALL, so it must not
# extend, hold, repair or defend anything - a ladder-less arm that could still
# take ladder decisions would not be the comparator this graph is for. Writing
# it out means the intent survives any future change to run_config()'s defaults,
# and means a reader does not have to know that internal forcing exists to see
# what this arm is.
#
# It costs nothing: the no_ladder cache key is "wd=..._NOLADDER_N=..." and
# deliberately omits the DM flag (precisely because that arm can only ever be
# decisions-OFF), so passing it changes no key, no cached entry and no result.
#
# The other four lines (5, 8, 12, 15y) carry the decision matrix ON, which is
# the actual contrast the six graphs are drawing: a real dynamic ladder against
# no ladder at all.
af_config <- function(wdv, LL, rule) {
  if (LL == 0) run_config(wdv, no_ladder = TRUE, decisions_enabled = FALSE,
                          post_ladder_rule = rule)
  else         run_config(wdv, LL, decisions_enabled = TRUE,
                          post_ladder_rule = rule)
}

# metric_fn maps one cached config to one plotted y value, already in display
# units. Returns NULL for an infeasible config so it is dropped from the line
# rather than plotted as a zero.
af_curves <- function(rule, metric_fn) {
  out <- list()
  for (LL in AF_LADDER_LINES) {
    rows <- list()
    for (wdv in wd_vals_grid) {
      cfg <- af_config(wdv, LL, rule)
      if (!isTRUE(cfg$feasible)) next
      rows[[length(rows) + 1]] <- data.frame(x = wdv * 100, y = metric_fn(cfg))
    }
    if (length(rows)) {
      label <- if (LL == 0) "No ladder (0y, decisions OFF)" else sprintf("Ladder %dy (decisions ON)", LL)
      out[[label]] <- do.call(rbind, rows)
    }
  }
  out
}

af_metrics <- list(
  list(key = "ruin",
       fn  = function(cfg) cfg$ruin_prob * 100,
       lab = "Probability of Ruin (%)",
       ttl = "Probability of Ruin",
       money = FALSE, legend = "topleft"),
  list(key = "npv",
       fn  = function(cfg) median(cfg$NPV),
       lab = "Median NPV (ZAR, today's rands)",
       ttl = "Median NPV",
       money = TRUE, legend = "topright"),
  list(key = "wealth",
       fn  = function(cfg) median(cfg$Wealth_real),
       lab = "Median Terminal Wealth (ZAR, today's rands)",
       ttl = "Median Terminal Wealth",
       money = TRUE, legend = "topright")
)

af_rules <- list(
  list(rule = "static_drawdown", tag = "static", nice = "Static Real Withdrawal",
       files = c(ruin = "12_ruin_vs_wd_static.png",
                 npv  = "13_npv_vs_wd_static.png",
                 wealth = "14_terminal_wealth_vs_wd_static.png")),
  list(rule = "ARVA",            tag = "arva",   nice = "ARVA",
       files = c(ruin = "15_ruin_vs_wd_arva.png",
                 npv  = "16_npv_vs_wd_arva.png",
                 wealth = "17_terminal_wealth_vs_wd_arva.png"))
)

for (rl in af_rules) {
  for (mt in af_metrics) {
    cat(sprintf("\n--- Graphs A-F: %s vs. target withdrawal, post-ladder rule = %s ---\n",
                mt$ttl, rl$nice))
    curves <- af_curves(rl$rule, mt$fn)
    if (!length(curves)) {
      cat("  no feasible configs - skipped\n")
      next
    }
    plot_metric_multi(
      curves,
      xlab = "Target Withdrawal (%)",
      ylab = mt$lab,
      main = sprintf("%s vs. Target Withdrawal, by Ladder Length\n(post-ladder rule: %s; decision matrix ON for every ladder, OFF for the 0y no-ladder arm; R1m real bequest; %d sims/point)",
                     mt$ttl, rl$nice, num_sims),
      filename = rl$files[[mt$key]],
      legend_pos = mt$legend,
      money_axis = mt$money
    )
    cat(sprintf("  wrote %s (%d lines)\n", rl$files[[mt$key]], length(curves)))
  }
}

# =============================================================================
# 22. INFEASIBLE CONFIGS AND TOTAL RUNTIME
# =============================================================================
if (length(infeasible_configs) > 0) {
  cat("\n--- Infeasible configs, skipped (ladder + cash > pot) ---\n")
  for (msg in infeasible_configs) cat("  ", msg, "\n")
} else {
  cat("\nAll swept configs were feasible.\n")
}

cat(sprintf("\nUnique configs simulated: %d\n", length(ls(.config_cache))))

# LADDER-PHASE BREACH SUMMARY (Part B): the ladder/cash account are solved to
# never go negative during the ladder phase under the model's ASSUMED
# inflation rate (CLAUDE.md defect 6) - a validation signal, not expected
# tail risk, so this is a single headline figure across the whole run rather
# than something buried per-config.
all_cached             <- mget(ls(.config_cache), envir = .config_cache)
total_n_overdraft      <- sum(sapply(all_cached, function(x) if (isTRUE(x$feasible)) x$n_overdraft else 0))
total_ladder_phase_od  <- sum(sapply(all_cached, function(x) if (isTRUE(x$feasible)) x$ladder_phase_overdraft_count else 0))
cat(sprintf("\nOverdraft breaches across the whole run: %d paths breached (Wealth <= 0) at some point, of which %d breached DURING the ladder phase (at or before their own ladder_end_month).\n",
            total_n_overdraft, total_ladder_phase_od))

script_end_time <- Sys.time()
cat("\n=======================================================\n")
cat(sprintf("Total sensitivity analysis runtime: %s\n", format(script_end_time - script_start_time)))
cat("=======================================================\n")
