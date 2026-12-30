Thanks for being open to this! Here are the details, backed by an experiment.

**Problem.** touchstone loads its own dependencies in the process that it measures, and it needs them in the same library as the benchmarked package. So they must agree on versions (this issue), and 21 of the 49 packages in touchstone's dependency tree can't be benchmarked at all, among them cli, rlang, vctrs, tibble and pillar: with a global installation `assert_no_global_installation()` stops, and without it touchstone doesn't load or fails later.

**Proposal.** Run the benchmark in a plain `Rscript` process that uses base R only.

- `benchmark_run_iteration()` saves the expressions with `saveRDS()`, runs a script from `inst/` instead of the `callr::r()` call, and writes the record from the result. The script evaluates `expr_before_benchmark`, times the expression once with `Sys.time()`, and returns the time and the loaded packages, or the error with a traceback.
- `assert_no_global_installation()` becomes a check in that script that the package was loaded from the library of its branch. The action no longer needs to remove the global installation.
- `branch_install_impl()` runs `remotes` in a child process with the library path of the benchmark.
- The action installs touchstone with current packages into a library of its own, and the dependencies of the benchmarked package into another one with the configured repositories. `pak::pkg_install(lib = )` can do this.

`touchstone/script.R`, the records, the analysis and the comment stay the same.

**What the experiment shows** ([record with scripts and results](https://github.com/krlmlr/touchstone/tree/claude/separate-library/experiments/2026-12-30-separate-library), Linux only, with a prototype that replaces functions from outside):

- All 49 packages run (in a sweep that copies the packages instead of installing them). For pillar and cli, with two branches installed from source, an added 50 ms is measured as 50.3 to 51.6 ms.
- pillar 1.8.1 runs with cli 3.6.0 and rlang 1.0.6, while touchstone itself uses cli 3.6.6 and rlang 1.3.0. Today `pak` refuses this installation.
- 18 packages are loaded before the benchmark today, and only a small stub and the package's own imports with the prototype. An iteration takes 0.18 s instead of 0.52 s.
- `Sys.time()` agrees with `bench::mark()` within the noise for 1 ms and 50 ms, and within a few microseconds for very fast code. Code that allocates a lot gets faster (66 ms instead of 179 ms in one example), probably because the garbage collector no longer has touchstone's packages to look after.
- touchstone's tests pass, except the one for `assert_no_global_installation()`.

**What changes for users.**

- Today cli, rlang, vctrs and others are already loaded when the clock starts. Without them, a first call to a tidyselect function takes 162 ms instead of 9 ms. If the script loads the imports of the benchmarked package first, it is 6 ms.
- Expressions can still use `path_pinned_asset()`, but no other touchstone functions.
- A `.Rprofile` in the package is no longer read for the benchmark.
- With separate libraries, a script that calls the benchmarked package outside of `benchmark_run()` gets touchstone's own version if touchstone depends on it.

I haven't tested Windows, macOS, or a real GitHub Actions run.

**Steps.** I'd split this into three small PRs: (1) the script and the check, still with one library, which is enough to benchmark pillar and cli; (2) an option for the library of the dependencies, and the installation in a child process; (3) the second library in the action, which closes this issue.

**Questions.**

1. Should the script load the imports of the benchmarked package before the clock starts? I'd say yes, with an option to turn it off: the figures stay in the range of today's. The price is that the load time of a new import isn't measured.
2. `path_pinned_asset()` would come from a tiny package without dependencies, also called touchstone, that is installed into a temporary library. It is the only variant I tried that supports `touchstone::path_pinned_asset()` everywhere without loading the real one. Is that okay for you?
3. Should the action always use two libraries? I'd say yes, and keep one library for local use, where nothing needs to be set up.
