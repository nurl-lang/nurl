# arima

Seasonal ARIMA for NURL: SARIMA(p, d, q)(P, D, Q)_s fitted by exact maximum
likelihood, stepwise order selection, forecasts with standard errors, and a
model state that absorbs one new observation at a time.

**Status:** stable. **Requires:** NURL 0.91.0 or later (through the `gpu`
dependency).

## Install

```toml
[dependencies]
arima = "^0.6"
```

```nurl
$ `deps/arima/src/arima.nu`
```

`arima.nu` uses only the standard library. `arima_gpu.nu`
(`arima_fit_many_gpu`) uses the `gpu` and `gpukit` packages, which the
manifest declares, so they are installed with `arima`.

## Example

```nurl
$ `stdlib/core/vec.nu`
$ `stdlib/core/string.nu`
$ `stdlib/ext/json.nu`
$ `deps/arima/src/arima.nu`

@ main → i {
    // a monthly series with a yearly season
    : ( Vec f ) y ( vec_new [f] )
    : ~ i k 0
    ~ < k 120 {
        ( vec_push [f] y + * 0.1 # f k # f % k 12 )
        = k + k 1
    }
    : ArimaModel m ( arima_fit y ( arima_spec_seasonal 0 1 1 0 1 1 12 ) )
    : ArimaForecast fc ( arima_forecast m 12 )        // . fc mean, . fc se
    : ArimaUpdate u ( arima_update m 13.0 )           // one new observation
    : Json report ( arima_coef m )                    // coefficients, σ², log-likelihood, AIC, AICc, BIC, se
    : String saved ( arima_to_json m )                // the model and its state
    : ArimaModel best ( arima_auto y 12 )             // order chosen by AICc
    ^ 0
}
```

## The model

    φ(B) Φ(B^s) (1 − B)^d (1 − B^s)^D (y_t − μ) = θ(B) Θ(B^s) ε_t

The seasonal factors multiply the plain ones. The mean μ is estimated only
when nothing is differenced (`d + D = 0`); a mean under a differenced series
would be a drift, which is a regressor (see `trend` below).

**Estimation (CSS-ML).** Conditional sum of squares first, then exact
Gaussian maximum likelihood over the state-space form, started at the
model's own stationary covariance, so the likelihood is that of the
differenced series and does not depend on how the series began. The
likelihood is computed with the Chandrasekhar recursions: with a
time-invariant model and a stationary start each step costs O(r) instead of
the covariance filter's O(r²), and once the recursion's increment falls
below 10⁻¹⁴ the gain is held fixed. σ² is concentrated out. The optimizer is
BFGS with a backtracking line search over parameters mapped through the
Jones (1980) partial-autocorrelation transform, as R does, so every AR
polynomial it tries is stationary and every MA polynomial invertible.
CSS starts from zero coefficients (the mean at the sample mean) and ML from
the CSS estimate; `ARIMA_CSS` stops after the first stage. Standard errors
come from the numerical Hessian.

**Forecasting and streaming.** After the fit the ARMA state is extended with
the differencing (as R's `makeARIMA` does) and filtered over the raw series
with a diffuse start for the differencing states. A forecast's means and
standard errors come from that state. `arima_update` is one filter step: it
returns the one-step prediction, the innovation, its variance and the
z-score, and the next forecast starts from the updated state. The state after
`n` updates equals the state of a filter run over the whole series. A NaN
observation is a gap: the state moves on and its variance grows, and the
answer carries the prediction with a NaN innovation and z. The coefficients
never change after the fit; refit to re-estimate them. `arima_restart`
returns the state to where a fresh fit leaves it, so stored history can be
replayed; `arima_clone` copies a model with its state.

**Order selection** (`arima_auto`) is the Hyndman–Khandakar stepwise search:
the number of differences from the KPSS test (level stationarity, 5 %), a
seasonal difference when the autocorrelation at the seasonal lag exceeds
0.5, then from four starting orders the best model by AICc, trying each
neighbour (one more or one fewer of p, q, P or Q, the mean on or off) until
none is better, with p, q ≤ 5 and P, Q ≤ 2. With more than 150 points or a
season longer than 12, candidates are screened by conditional sum of squares
(as `auto.arima`'s approximation does) and the winner is refitted exactly;
every screened candidate is conditioned on the largest order in play, so all
are scored on the same observations.

**Long and multiple seasons as Fourier terms.** A seasonal polynomial at lag
`s` puts `s` rows into the state, which is impractical for a day of
minute-step data (1 440 rows). `arima_fit_harmonic` / `arima_auto_harmonic`
fit K sine and cosine harmonics per period by least squares and an ARIMA on
the residual (regression with ARIMA errors, as Hyndman's `fourier()`), for
any period length and several periods at once. `arima_fit_regress` /
`arima_auto_regress` with `trend` add a linear drift. The terms belong to the
model: `arima_update` subtracts a row's regressors before the filter step,
`arima_forecast` adds them back, the regressors' row clock counts from the
fit's origin (`arima_restart_at` sets it for a replay that starts
elsewhere), and the JSON stores them. Fourier terms have a fixed shape; a
seasonal polynomial lets the season change over time.

**Persistence.** `arima_to_json` writes every float as its IEEE bits, the
filtered state included, so a model read back with `arima_from_json`
continues bit for bit.

**Many series at once.** `arima_fit_many series spec method` fits K series
under one specification together: each model's optimizer states which
likelihoods it needs, the requests of all models form one batch, and the
batch is evaluated on the machine's threads. `arima_fit_many_gpu` sends the
batch to a device through the `gpu` package (a CUDA device, or the package's
host C++ backend) and falls back to `arima_fit_many` when none opens. The
device runs the CPU's recursion in the CPU's order with every operation
rounded once (no fused multiply-add), so its fits equal the CPU's bit for
bit. A single fit evaluates its numerical gradient on threads once one
likelihood evaluation is large enough to be worth a thread.

## API

```text
( arima_spec p d q )                          → ArimaSpec
( arima_spec_seasonal p d q P D Q s )         → ArimaSpec   (mean on when d + D = 0)
( arima_spec_with_mean spec on )              → ArimaSpec
( arima_fit y spec )                          → ArimaModel   CSS-ML
( arima_fit_method y spec ARIMA_CSS|ARIMA_ML ) → ArimaModel
( arima_auto y s )                            → ArimaModel   s = season, 0 = none
( arima_auto_d y s d D )                      → ArimaModel   with the differences given
( arima_forecast m h )                        → ArimaForecast { mean se }
( arima_update m y )                          → ArimaUpdate { predicted innovation variance z }; NaN y = a gap
( arima_restart m )                           the state back to a fresh fit's
( arima_restart_at m t0 )                     the same, the regressors' clock at row t0
( arima_clone m )                             → ArimaModel   an independent copy, state included
( arima_fit_harmonic y periods k spec method ) → ArimaModel   k harmonics of each period (in rows), ARIMA on the rest
( arima_auto_harmonic y periods k s )         → ArimaModel   the same, residual order searched
( arima_fit_regress y periods k trend spec method ) → ArimaModel   Fourier terms and, with trend, a linear drift
( arima_auto_regress y periods k trend s )    → ArimaModel   the same, residual order searched
( arima_coef m )                              → Json
( arima_to_json m ) / ( arima_from_json s )   → String / ?ArimaModel
( arima_phi m ) ( arima_theta m ) ( arima_sphi m ) ( arima_stheta m ) ( arima_mu m )
( arima_sigma2 m ) ( arima_loglik m ) ( arima_aic m ) ( arima_aicc m ) ( arima_n m ) ( arima_converged m )
( arima_evals m ) ( arima_se m ) ( arima_spec_of m )
( arima_xk m ) ( arima_xcoef m ) ( arima_xt m ) ( arima_xtr m )   the regressors
( arima_fit_many series spec method )         → ( Vec ArimaModel )
( arima_fit_many_gpu series spec method )     → ( Vec ArimaModel )   src/arima_gpu.nu
( arima_difference y d D s ) ( arima_kpss x ) ( arima_ndiffs y ) ( arima_nsdiffs y s d ) ( arima_acf x k )
( arima_free m ) ( arima_forecast_free fc ) ( arima_models_free ms )   early releases (optional)
```

An `ArimaModel` is a handle on the model's state, behind a lock: every copy
is the same model (stepping one steps them all; `arima_clone` makes an
independent one), any thread may use it, and its last owner releases it. An
`ArimaForecast` is a plain value.

## CLI

```text
arima fit  FILE --order p,d,q [--seasonal P,D,Q,s] [--mean] [--css] [--horizon h]
arima auto FILE [--season s] [--horizon h]
```

FILE holds one number per line; of a CSV line the first column is read, and
a first line that is not a number is skipped. The output is `arima_coef`'s
JSON and, with `--horizon`, the forecast means and standard errors under
`forecast`.

## Limits

- No exogenous regressors other than Fourier terms and a linear trend.
- A seasonal polynomial's state grows with the season length `s`; use
  Fourier terms for long seasons.
- The coefficients of a streaming model are fixed at the fit; drift in the
  process is handled only by refitting.
- On a device, `arima_fit_many_gpu` re-uploads its inputs every optimizer
  round; the threaded CPU route is usually faster.

## Tests

`tests/arima_test.sh` runs `tests/arima_test.nu` (the algebra, the
statsmodels oracle, streaming, JSON round trips, the batch driver, order
selection and the Fourier terms), `tests/gpu_test.nu` (the device fits equal
the CPU's bit for bit, on the `gpu` package's host C++ backend with
`NURL_GPU=cpu` and on a CUDA device when present) and the CLI on the airline
fixture. `NURL_SAN=1` builds them with AddressSanitizer.

The oracle is `tests/fixtures/statsmodels_cases.json`: eight series (AR(1),
MA(1), ARMA(2,1), ARMA(1,1) with a mean, ARIMA(1,1,1) on a random walk, the
airline model (0,1,1)(0,1,1)₁₂ on log passengers, (1,0,0)(1,0,0)₁₂, and
ARMA(2,1) with 10 000 points) with statsmodels' exact-ML fits
(`tests/fixtures/make_fixtures.py` regenerates it). The test requires
coefficients within 0.002 (σ² within 0.1 %), log-likelihoods within 0.01,
forecast means within `0.001 × (1 + |reference|)` and standard errors within
`0.002 × (1 + reference)` (relative, with an absolute floor that matters
near zero). The compiled tests need no Python; `tests/arima_test.sh` uses
`python3` to prepare and check the CLI run. `tests/bench.nu` and `tests/bench_gpu.nu` time
fits and searches.
