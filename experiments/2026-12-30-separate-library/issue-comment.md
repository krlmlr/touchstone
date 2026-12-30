Thanks for being open to this! Here are the details, with an experiment.

**Problem.** touchstone and the benchmarked package share a library and the measured process. So both must agree on versions (this issue), and 21 of the 49 packages in touchstone's dependency tree can't be benchmarked at all, among them cli, rlang, vctrs, tibble and pillar.

**Proposal.** Run each iteration in a plain `Rscript` process, the worker, that uses base R only.

- `benchmark_run_iteration()` passes the expressions to the worker, a file in `inst/`, and writes the record from its result. The worker times the expression once with `Sys.time()`, after a `gc()`, so that garbage from loading packages isn't counted. I'd use `Rscript` rather than `callr::r()` with a base-only function, which would be a smaller change, because callr loads otel into the measured process.
- The worker checks that the package was loaded from the library of its branch. This replaces `assert_no_global_installation()`, and the action must no longer remove the global installation.
- `branch_install_impl()` runs remotes in a child process with the library path of the benchmark.
- The action installs touchstone from current repositories into its own library. The repositories that the user configured stay in effect for everything else: the dependencies of the benchmarked package go into a second library, and the branches are installed with them.

**Results** ([scripts and results](https://github.com/krlmlr/touchstone/tree/claude/separate-library/experiments/2026-12-30-separate-library)):

- All 49 packages run, most of them copied instead of installed. For pillar and cli, an added 50 ms is measured as 50.3 to 51.6 ms.
- pillar 1.8.1 runs with cli 3.6.0, while touchstone uses cli 3.6.6.
- An iteration with an empty benchmark takes 0.20 s instead of 0.50 s.
- For `sum()` and `sort()` at 8 µs to 40 ms, timings agree with today's to within 10%. Code that allocates a lot gets faster, because today it also pays for collecting the garbage from loading packages: 56 ms instead of 106 ms in one example.
- touchstone's tests pass, except the one for `assert_no_global_installation()`.

I haven't tested Windows, macOS, or a real GitHub Actions run.

**What changes for `touchstone/script.R`.**

- Expressions can use `path_pinned_asset()`, but no other touchstone functions.
- A `.Rprofile` in the package is no longer read for the benchmark.
- Outside of `benchmark_run()`, calls to a package that touchstone needs itself can get another version than the head branch. `branch_install()` would warn.

**Steps.** Three small PRs: (1) the worker with its check, the warning in `branch_install()`, and the action without "Remove global installation", enough for pillar and cli; (2) an option for a second library, and the child process; (3) the second library in the action, which closes this issue.

**Questions.**

1. Should the worker load the imports of the benchmarked package before the clock starts? Today cli, rlang and others happen to be loaded. Without them, a first call to a tidyselect function takes 135 ms instead of 6 ms; with the imports loaded, 5 ms. I'd say yes, with an option to turn it off, but then the load time of a new import isn't measured.
2. Is it okay if `path_pinned_asset()` comes from a tiny package without dependencies, also called touchstone, in a temporary library? Only this variant supports `touchstone::path_pinned_asset()` everywhere without loading the real one.
3. Should the action always use two libraries? I'd say yes, and keep one library for local use.
