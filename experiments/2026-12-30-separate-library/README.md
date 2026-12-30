# Run the benchmark without touchstone in the process

_What it measures:_ whether `benchmark_run()` can time its expression in a plain `Rscript` process without touchstone's packages,
what this makes possible, and what it changes for the figures and for existing scripts.

_When and on what:_ 2026-12-30, touchstone 0.0.0.9002 as in this branch, R 4.5.3, Ubuntu 24.04, 4 cores.
Packages are from the CRAN snapshot of 2026-12-29, and those of the "old" case from the snapshot of 2023-03-01.
All versions are in [`results/setup.txt`](results/setup.txt).

_What it supports:_ the proposal for issue 109 of `lorenzwalthert/touchstone`, "Decouple touchstone dependencies from benchmarkee",
in [`issue-comment.md`](issue-comment.md).
Nothing in `R/` changes: [`prototype/`](prototype) replaces functions of the installed package from outside.

## Conclusion

- Today, 21 of the 49 packages in touchstone's dependency tree cannot be benchmarked, among them cli, rlang, vctrs, tibble and pillar.
  With the prototype, all 49 run, most of them in a sweep that copies the package instead of installing it.
- For this, a worker process with base R only is enough.
  It needs no second library: the library of the branch is first on the path, so another installation of the package does no harm.
- A second library is needed only for the case of the issue, dependencies older than touchstone accepts.
- `Sys.time()` can replace `bench::mark()`, `proc.time()` cannot.
- The worker should call `gc()` before the clock starts, so that the benchmark does not pay for what loading packages left behind.
- One change needs a decision.
  Today touchstone happens to have loaded cli, rlang, vctrs and others before the clock starts.
  Without them, a first call to a function of tidyselect takes 135 ms instead of 6 ms.
  If the worker loads the imports of the benchmarked package first, it takes 5 ms.

## The design that was tested

- **Worker**, [`prototype/worker.R`](prototype/worker.R).
  The runner writes the job with `saveRDS()` and starts `Rscript --vanilla worker.R job.rds result.rds`.
  `R_LIBS` holds the library of the branch, then the shared library.
  `R_LIBS_USER` and `R_LIBS_SITE` are `NULL`, which means an empty list from R 4.2 on.
  In older versions it should name a directory that does not exist, which `.libPaths()` drops; this was not tested.
  Packages in `.Library`, the library of R itself, stay visible to the worker.
  The worker evaluates `expr_before_benchmark`, calls `gc()`, warms up the clock, and times the expression once.
  It writes the time and the loaded namespaces with version and path, or the error.
  The runner writes the record as before.
- **Preloading**.
  Before that, the worker loads the packages in `Depends` and `Imports` of the benchmarked package, but not the package itself.
- **Check**.
  The worker fails if the benchmarked package was loaded from elsewhere than the library of the branch.
  It says nothing if the benchmark never loaded the package.
  This replaces `assert_no_global_installation()` and the step "Remove global installation" of the action.
  That step must go together with the introduction of the worker, since touchstone does not load without cli or pillar, see A.
- **Pinned assets**, [`prototype/stub/`](prototype/stub).
  A package without dependencies, also called touchstone, that has only `path_pinned_asset()`.
  The runner installs it once per session into a temporary library, behind the library of the branch.
- **Installation of the branches**, [`prototype/install.R`](prototype/install.R), in a child process with the same library path.
  remotes is loaded from touchstone's library by path.
- **Runner**.
  With separate libraries, its path is touchstone's library, then the head branch, then the shared library.
  It cannot see its own library only, because scripts may call the benchmarked package outside of `benchmark_run()`.
  `branch_install()` warns if such calls would get another version than that of a branch.

`callr::r()` with a function that uses base R only would also work, and is a smaller change.
`Rscript` leaves less in the measured process: with callr 3.8.0, the otel package is loaded and `tools:callr` is attached, see B.

## A. What cannot be benchmarked today

[`a-today.R`](a-today.R), [results](results/a-today.txt).

- With a global installation of pillar or cli, `branch_install()` stops in `assert_no_global_installation()`.
- With it removed, as the action does, touchstone does not load: "there is no package called 'pillar'".
- Of the 49 packages in the tree, 20 fail when they are missing in touchstone's library and present in the libraries of the branches:
  callr, cli, dplyr, fs, generics, glue, lifecycle, magrittr, otel, pillar,
  pkgconfig, processx, ps, purrr, R6, rlang, tibble, tidyselect, vctrs, withr.
  remotes is the 21st, it fails in `branch_install()`.
- The other 28 run, for example ggplot2, bench and gert.
  They are first needed when the library of a branch is on the path, so touchstone then uses the benchmarked version itself.
  This was a surprise: the expectation was that all 49 fail.

In the sweep over all packages, the installation of the branches is skipped and replaced by copies.
Real installations from source were tried for pillar, cli, gtable and remotes.

## B. Namespaces and cost

[`b-namespaces.R`](b-namespaces.R), [results](results/b-namespaces.txt).

- Today, 18 namespaces beyond base R are loaded in the measured process before the benchmark loads any.
  With the prototype it is one, the stub, plus the imports of the benchmarked package.
- An iteration with an empty benchmark takes 0.50 s today and 0.20 s with the prototype (medians of 20).
- `callr::r()` with an empty function takes 0.16 s, and loads otel.

## C. A dependency older than touchstone accepts

[`c-old-dependency.R`](c-old-dependency.R), [results](results/c-old-dependency.txt).
The benchmarked package is pillar 1.8.1 with all its dependencies from the snapshot of 2023-03-01, which has cli 3.6.0.
touchstone needs cli 3.6.1.

- Today, pak refuses to install: "Can't install dependency cli (>= 3.6.1)".
- Forcing cli 3.6.0 into the library fails when the packages are loaded.
- Two libraries on one path do not help.
  With the snapshot first, touchstone's functions fail because rlang 1.0.6 is loaded already.
  With touchstone's library first, its pillar counts as a global installation.
- With the prototype it works.
  The runner had cli 3.6.6, rlang 1.3.0, vctrs 0.7.4 and pillar 1.11.1 loaded.
  The worker had cli 3.6.0, rlang 1.0.6, vctrs 0.5.2 and pillar 1.8.1.
- The branches must be installed with the repositories of the snapshot.
  With current ones, `install_deps(upgrade = "always")` puts all seven dependencies into the library of the branch, in front of the snapshot.

## D. The prototype on pillar and cli

[`d-prototype.R`](d-prototype.R), [results](results/d-prototype.txt).
The branch `slow` sleeps for 50 ms in one function.

- pillar and cli run in three setups:
  only the worker and the check, the same with the installation in a child process, and separate libraries.
  All six report the slowdown, with a difference of 50.3 to 51.6 ms.
  In the last iteration of each, the worker loaded the package from the library of its branch.
- The sweep of A succeeds for all 49 packages, with one library and the global installation in place.
- If the branch libraries are empty and a global installation exists, the check stops the run.

## E. Timing

### The clock

[`e-clock.R`](e-clock.R), [results](results/e-clock.txt), [data](results/e-clock.csv).
Each figure is the median of 30 fresh processes, in random order, "today" against `Sys.time()` in the worker.

- 50 ms, `sort()`: 40.8 and 40.9 ms.
  The 95% bootstrap interval of the difference is -1.6% to 2.7%.
- 1 ms, `sort()`: 1.18 and 1.24 ms.
  The worker is slower by 1% to 9%, probably because `gc()` has displaced the data from the processor cache.
- Microseconds, `sum()`: 8.4 and 8.3 µs, with an interval of -7% to 7%.
- Smaller differences than these are not excluded.
  They apply to both branches alike.
- The smallest step seen was 1.4 µs for `Sys.time()`, 0.2 µs for `bench::hires_time()`, and 1 ms for `proc.time()`.
  This rules out `proc.time()` and `system.time()`, which gave 0 for `sum()`.

### Garbage

The same script times `lapply()` over 1e5 elements, which allocates enough to trigger the garbage collector.
Medians in milliseconds, with nothing loaded before, with the imports of dplyr, and with touchstone:

- today: 106, 108 and 106;
- worker without `gc()` before the clock: 61, 136 and 154;
- worker: 56, 56 and 60.

Loading packages leaves garbage, and the benchmark pays for collecting it.
So the smaller number of packages is no gain by itself, since the worker preloads the imports.
`gc()` before the clock makes the figure nearly independent of what was loaded.

### Preloaded packages

[`e-preload.R`](e-preload.R), [results](results/e-preload.txt), [data](results/e-preload.csv).
Medians of 30 fresh processes in milliseconds, today and with the worker, for two packages that touchstone does not load itself.

- `tidyselect::eval_select()`
  - nothing loaded before: 6.0 today, 135 with the worker
  - imports loaded before: 5.9 and 5.3
  - `library(tidyselect)` before: 3.2 and 26
  - package and imports loaded before: 3.1 and 2.8
  - called once before: 0.51 and 0.50
- `gtable::gtable()`
  - nothing loaded before: 15 and 123
  - imports loaded before: 15 and 13
  - `library(gtable)` before: 0.47 and 0.47
  - package and imports loaded before: 0.48 and 0.50
  - called once before: 0.10 and 0.11

What follows:

- The default of the template, `yourpkg::f()` without `library()`, is the case "nothing loaded before".
  Its standard deviation goes from 1.3 and 1.5 ms to 15 and 20 ms, which would hide most changes in `f()` itself.
- `library(tidyselect)` in `expr_before_benchmark` is not enough.
  tidyselect loads some of its imports only when a function needs them.
- So the worker should load the imports by default, as the prototype does.
  An option turns it off for benchmarks of the load time.
  The figures are then in the range of today's, 11 to 14% lower in these two cases.
  The load time of the package itself is still included, as it is today.
- The price: if a branch adds an expensive import, its load time is not seen.
  Today this is seen for packages that touchstone does not import, and hidden for those that it does.
- Independent of this change, `library(yourpkg)` in the template takes the load time out of the figure.
  One call of the function before does so too.

## F. Compatibility

[`f-compat.R`](f-compat.R), [results](results/f-compat.txt), [`f-tests.R`](f-tests.R), [results](results/f-tests.txt).

touchstone's own tests: 48 tests with 148 expectations pass today.
With the prototype one fails, "can assert no global installation", as intended.

Unchanged:

- quasiquotation with values, data frames and functions;
- variables from `expr_before_benchmark` in the benchmark;
- environment variables, which are passed on, and options, which are not;
- directories with spaces and branches with slashes;
- warnings and output, which are not shown if the benchmark succeeds.

Breaks:

- Expressions can no longer use other functions of touchstone than `path_pinned_asset()`.
  Its internal variables such as `branch` and `block` are gone too.
- `.Rprofile` in the root of the package is no longer read in the measured process.
- A script may call the benchmarked package outside of `benchmark_run()`.
  It gets the head branch as before, unless the runner has loaded the package already.
  With one library, this concerns the packages that touchstone loads, such as pillar: the script gets the global installation.
  They cannot be benchmarked at all today, so no existing script changes.
  With separate libraries, it concerns every package in touchstone's library, such as gtable, which works today.
  The prototype warns at the end of `branch_install()`, with the path that is used.
  An error would be too strict, since most scripts do not make such calls and the benchmarks are not affected.

Improves:

- An error names the benchmark, the branch and the step, and shows the traceback and the last output of the worker.
  Today it is only the message, without the calls in the benchmark.
- A benchmark that calls `quit()` is an error; today the script just ends with status 0.
- R processes that the benchmark starts find the package of the branch; today they do not.
- The option `touchstone.dir` applies to the records; today the worker ignores it.
- A timeout is possible; the prototype has one, off by default.

`path_pinned_asset()` was tried in three ways, each with four forms of the call:
with and without `touchstone::`, in the expression and in a file that it sources.
All four work today.

- (a) A function on the search path, with `touchstone::` rewritten in the runner, fails for `touchstone::` in a sourced file.
- (a') The stub package handles all four, with one namespace without dependencies.
  This is the recommendation.
- (b) touchstone's library at the end of the path also handles all four.
  But `touchstone::` then loads 16 namespaces into the measured process.
  With the snapshot of C, it mixes packages of both libraries in one process.
- (c) Resolving the call in the runner was not tried.
  It has the limit of (a), and cannot evaluate arguments that depend on `expr_before_benchmark`.

## G. Two libraries in the action

[`g-pak.R`](g-pak.R), [results](results/g-pak.txt).

- `pak::pkg_install(lib = )` ignores the other libraries on the path and installs all dependencies into `lib`.
  It takes the repositories from `options(repos = )`.
  So the action can fill two libraries from two repository settings.
- The current repositories must apply only to touchstone's own library.
  The configured ones apply to the shared library and to the step that runs the benchmarks, because that installs the branches, see C.
- `pak::lockfile_create(lib = NULL)` is a trap.
  It considers the first library on the path, and a dependency found there was missing in the target after `lockfile_install(lib = )`.

## Not tested

- Windows and macOS.
- A real run in GitHub Actions; the changes to the action are derived from G and from reading `setup-r-dependencies`.
- R versions other than 4.5.3, renv, and benchmarks that need user input or a display.
- Adjustments of the system clock during a run, to which `Sys.time()` is exposed and `bench::mark()` is not.
- Installing all 49 packages from source, see A.

## Rerun

```sh
experiments/2026-12-30-separate-library/run.sh
```

It needs a Linux distribution that Posit Package Manager has binaries for, a C and C++ compiler, git and access to the internet.
It takes about 20 minutes on 4 cores and rewrites [`results/`](results).
All libraries, the home directory and the Git configuration are temporary,
the latter also because the credentials package, a dependency of gert, writes to the global Git configuration when it is loaded.
`run.sh setup a-today` runs only the named scripts, which need `setup` once;
`TOUCHSTONE_EXP_WORK=<directory>` keeps the libraries between calls.
touchstone is installed from the last commit, without uncommitted changes.
