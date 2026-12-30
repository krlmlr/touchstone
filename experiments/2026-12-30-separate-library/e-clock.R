# E1. Is a timing with base R equivalent to one with bench::mark()?
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))
source(file.path(exp_dir, "timing.R"))

alloc <- quote(lapply(1:1e5, function(i) c(i, i)))
# What dplyr imports stands for the imports of a benchmarked package.
imports <- intersect(tools::package_dependencies("dplyr", installed.packages(lib("touchstone")), "Imports")[[1]], list.files(lib("touchstone")))
exprs <- list(
  fast = list(quote(x <- runif(1000)), quote(sum(x))),
  "1 ms" = list(quote(x <- runif(1.5e4)), quote(sort(x))),
  "50 ms" = list(quote(x <- runif(6e5)), quote(sort(x))),
  "allocating, nothing loaded" = list(NULL, alloc),
  "allocating, imports of dplyr loaded" = list(bquote(for (p in .(imports)) loadNamespace(p)), alloc),
  "allocating, touchstone loaded" = list(quote(loadNamespace("touchstone")), alloc)
)
clocks <- c("today", "bench alone", "worker", "worker with proc.time()")
grid <- rbind(
  expand.grid(expr = names(exprs)[1:3], design = clocks, stringsAsFactors = FALSE),
  expand.grid(expr = names(exprs)[4:6], design = c("today", "worker", "worker without gc()"), stringsAsFactors = FALSE)
)
reps <- 30
runs <- run_grid(grid, reps, function(run) time_fresh(run$design, exprs[[run$expr]][[1]], exprs[[run$expr]][[2]], lib("touchstone")))
write.csv(transform(runs, elapsed = signif(elapsed, 6)), file.path(exp_dir, "results", "e-clock.csv"), row.names = FALSE, quote = FALSE)

heading("Milliseconds for one evaluation in a fresh process, ", reps, " processes per cell")
us <- function(x) formatC(x * 1000, format = "f", digits = 4)
for (e in names(exprs)) {
  cat("- ", e, ": `", deparse(exprs[[e]][[2]]), "`\n", sep = "")
  today <- runs$elapsed[runs$expr == e & runs$design == "today"]
  for (d in unique(grid$design[grid$expr == e])) {
    x <- runs$elapsed[runs$expr == e & runs$design == d]
    q <- us(quantile(x, c(0.25, 0.75)))
    cat("  - ", d, ": median ", us(median(x)), ", quartiles ", q[1], " to ", q[2], ", mean ", us(mean(x)), ", sd ", us(sd(x)), sep = "")
    if (d != "today") {
      delta <- us(diff_medians(x, today))
      cat("; median minus today ", delta[1], " [", delta[2], ", ", delta[3], "]", sep = "")
    }
    cat("\n")
  }
}

heading("Resolution of the clocks: smallest step seen in 1e5 readings, in microseconds")
steps <- function(read) {
  x <- numeric(1e5)
  for (i in seq_along(x)) x[i] <- read()
  d <- diff(x)
  signif(min(d[d > 0]) * 1e6, 3)
}
cat("- Sys.time(): ", steps(function() as.numeric(Sys.time())), "\n", sep = "")
cat("- proc.time(): ", steps(function() proc.time()[[3]]), "\n", sep = "")
.libPaths(lib("touchstone"))
cat("- bench::hires_time(): ", steps(function() as.numeric(bench::hires_time())), "\n", sep = "")
cat("- spacing of doubles at the current Unix time: ", signif(2^(floor(log2(as.numeric(Sys.time()))) - 52) * 1e6, 3), "\n", sep = "")
