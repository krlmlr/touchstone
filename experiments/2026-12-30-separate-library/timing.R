# Shared by e-clock.R and e-preload.R: one timing in a fresh process, in one of several designs.

# What the process of an iteration does today, see benchmark_run_iteration() in R/core.R, or with bench alone.
# The driver starts it with Rscript in place of callr.
body_bench <- function(touchstone) c(
  "local({",
  "  args <- commandArgs(TRUE)",
  "  job <- readRDS(args[[1]])",
  if (touchstone) "  withr::local_namespace('touchstone')",
  "  dots <- list(job$expr)",
  "  eval(job$before)",
  "  res <- bench::mark(eval(dots[[1]]), check = FALSE, memory = FALSE, iterations = 1)",
  "  saveRDS(list(elapsed = as.numeric(res$median)), args[[2]])",
  "})"
)
worker <- readLines(file.path(exp_dir, "prototype", "worker.R"))
worker_proc_time <- gsub("as.numeric(start)", "start[[3L]]", fixed = TRUE, x = worker)
worker_proc_time <- gsub("as.numeric(Sys.time())", "proc.time()[[3L]]", fixed = TRUE, x = worker_proc_time)
worker_proc_time <- gsub("start <- Sys.time()", "start <- proc.time()", fixed = TRUE, x = worker_proc_time)
stopifnot(sum(worker != worker_proc_time) == 2)

worker_no_gc <- grep("^ *gc\\(\\)$", worker, invert = TRUE, value = TRUE)
stopifnot(length(worker_no_gc) == length(worker) - 1)

designs <- list(
  "today" = body_bench(TRUE),
  "bench alone" = body_bench(FALSE),
  "worker" = worker,
  "worker without gc()" = worker_no_gc,
  "worker with proc.time()" = worker_proc_time
)
script_dir <- tempfile("designs")
dir.create(script_dir)
script_of <- vapply(seq_along(designs), function(i) {
  file <- file.path(script_dir, paste0(i, ".R"))
  writeLines(designs[[i]], file)
  file
}, "")
names(script_of) <- names(designs)

time_fresh <- function(design, before, expr, libs) {
  job <- tempfile(fileext = ".rds")
  result <- tempfile(fileext = ".rds")
  on.exit(unlink(c(job, result)))
  saveRDS(list(before = before, expr = expr, package = "none", lib_branch = ""), job)
  status <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", script_of[[design]], job, result),
    env = paste0("R_LIBS=", shQuote(paste(libs, collapse = ":"))))
  stopifnot(status == 0)
  readRDS(result)$elapsed
}

# All cells in random order within each repetition
run_grid <- function(grid, reps, time) {
  set.seed(20261230)
  runs <- do.call(rbind, lapply(seq_len(reps), function(i) cbind(rep = i, grid[sample(nrow(grid)), ])))
  runs$elapsed <- vapply(seq_len(nrow(runs)), function(i) time(runs[i, ]), 0)
  runs
}
# Bootstrap interval for the difference of the medians
diff_medians <- function(x, y) {
  boot <- replicate(5000, median(sample(x, replace = TRUE)) - median(sample(y, replace = TRUE)))
  c(median(x) - median(y), quantile(boot, c(0.025, 0.975), names = FALSE))
}
