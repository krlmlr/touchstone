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
- One change needs a decision.
  Today touchstone happens to have loaded cli, rlang, vctrs and others before the clock starts.
  Without them, a first call to a function of tidyselect takes 162 ms instead of 9 ms.
  If the worker loads the imports of the benchmarked package first, it takes 6 ms.

## The design that was tested

- **Worker**, [`prototype/worker.R`](prototype/worker.R).
  The runner writes the job with `saveRDS()` and starts `Rscript --vanilla worker.R job.rds result.rds`.
  `R_LIBS` holds the library of the branch, then the shared library.
  `R_LIBS_USER` and `R_LIBS_SITE` are `NULL`, which R documents as an empty list.
  The worker evaluates `expr_before_benchmark` and times the expression once.
  It writes the time and the loaded namespaces with version and path, or the error.
  The runner writes the record as before.
- **Preloading**.
  Before that, the worker loads the packages in `Depends` and `Imports` of the benchmarked package, but not the package itself.
- **Check**.
  The worker fails if the benchmarked package was loaded from elsewhere than the library of the branch.
  This replaces `assert_no_global_installation()` and the step "Remove global installation" of the action.
- **Pinned assets**, [`prototype/stub/`](prototype/stub).
  A package without dependencies, also called touchstone, that has only `path_pinned_asset()`.
  The runner installs it once per session into a temporary library, behind the library of the branch.
- **Installation of the branches**, [`prototype/install.R`](prototype/install.R), in a child process with the same library path.
  remotes is loaded from touchstone's library by path.
- **Runner**.
  With separate libraries, its path is touchstone's library, then the head branch, then the shared library.
  It cannot see its own library only, because scripts may call the benchmarked package outside of `benchmark_run()`.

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
- An iteration with an empty benchmark takes 0.52 s today and 0.18 s with the prototype (medians of 20).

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

- 1 ms and 50 ms, `sort()`: 1.25 and 1.15 ms, 41.9 and 42.0 ms.
  The 95% bootstrap intervals of the differences include zero, and are 0.2 ms and 7 ms wide.
  The standard deviations are similar.
- Microseconds, `sum()`: 10.0 and 10.8 µs.
  The offset is not stable: two earlier complete runs had -1.6 and +2.6 µs.
  It applies to both branches alike, but a single evaluation in this range is not a useful benchmark with either clock.
- Allocating, `lapply()` over 1e5 elements: 179 and 66 ms.
  With touchstone loaded, `Sys.time()` also gives 175 ms, so this is not the clock.
  The likely reason is the garbage collector, which has more objects to visit.
  Where a full collection falls differs between setups: an earlier run had 119 and 63 ms.
- The smallest step seen was 1.7 µs for `Sys.time()`, 0.5 µs for `bench::hires_time()`, and 1 ms for `proc.time()`.
  This rules out `proc.time()` and `system.time()`, which gave 0 for `sum()`.

### Preloaded packages

[`e-preload.R`](e-preload.R), [results](results/e-preload.txt), [data](results/e-preload.csv).
Medians of 30 fresh processes in milliseconds, today and with the worker, for two packages that touchstone does not load itself.

- `tidyselect::eval_select()`
  - nothing loaded before: 9.2 today, 162 with the worker
  - imports loaded before: 9.3 and 5.7
  - `library(tidyselect)` before: 3.4 and 33
  - package and imports loaded before: 3.2 and 2.9
  - called once before: 0.59 and 0.41
- `gtable::gtable()`
  - nothing loaded before: 20 and 150
  - imports loaded before: 18 and 15
  - `library(gtable)` before: 0.47 and 0.53
  - package and imports loaded before: 0.52 and 0.55
  - called once before: 0.13 and 0.06

What follows:

- The default of the template, `yourpkg::f()` without `library()`, is the case "nothing loaded before".
  Its standard deviation goes from 2 to 4 ms up to 22 to 31 ms, which would hide most changes in `f()` itself.
- `library(tidyselect)` in `expr_before_benchmark` is not enough.
  tidyselect loads some of its imports only when a function needs them.
- So the worker should load the imports by default, as the prototype does.
  An option turns it off for benchmarks of the load time.
  The figures are then in the range of today's, 23 to 38% lower in these two cases.
  The load time of the package itself is still included, as it is today.
- The price: if a branch adds an expensive import, its load time is not seen.
  Today this is seen for packages that touchstone does not import, and hidden for those that it does.
- Independent of this change, `library(yourpkg)` in the template or one call of the function before
  takes the load time out of the figure.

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
- With separate libraries, a script that calls the benchmarked package outside of `benchmark_run()` gets the head branch as before,
  unless touchstone itself has loaded the package.
  For pillar it silently gets the version in touchstone's library.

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
