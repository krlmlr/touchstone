# E2. What changes because the packages that touchstone imports are no longer loaded in the measured process?
source(file.path(Sys.getenv("EXP_DIR"), "common.R"))
source(file.path(exp_dir, "timing.R"))

exprs <- list(
  tidyselect = quote(tidyselect::eval_select(quote(a), c(a = 1))),
  gtable = quote(gtable::gtable())
)
imports <- lapply(names(exprs), function(pkg) {
  intersect(tools::package_dependencies(pkg, installed.packages(lib("touchstone")), "Imports")[[1]], list.files(lib("touchstone")))
})
names(imports) <- names(exprs)
befores <- list(
  "nothing loaded before" = function(pkg) NULL,
  "imports loaded before" = function(pkg) bquote(for (p in .(imports[[pkg]])) loadNamespace(p)),
  "package loaded before" = function(pkg) bquote(library(.(as.name(pkg)))),
  "package and imports loaded before" = function(pkg) bquote(for (p in .(c(imports[[pkg]], pkg))) loadNamespace(p)),
  "called once before" = function(pkg) exprs[[pkg]]
)
grid <- expand.grid(pkg = names(exprs), before = names(befores), design = c("today", "Sys.time()"), stringsAsFactors = FALSE)
reps <- 30
runs <- run_grid(grid, reps, function(run) time_fresh(run$design, befores[[run$before]](run$pkg), exprs[[run$pkg]], lib("touchstone")))
runs$design[runs$design == "Sys.time()"] <- "prototype"
write.csv(transform(runs, elapsed = signif(elapsed, 6)), file.path(exp_dir, "results", "e-preload.csv"), row.names = FALSE, quote = FALSE)

heading("Milliseconds for one evaluation in a fresh process, ", reps, " processes per cell")
for (pkg in names(exprs)) {
  cat("- `", deparse(exprs[[pkg]]), "`, imports ", paste(imports[[pkg]], collapse = ", "), "\n", sep = "")
  for (b in names(befores)) for (d in c("today", "prototype")) {
    x <- runs$elapsed[runs$pkg == pkg & runs$before == b & runs$design == d]
    cat("  - ", b, ", ", d, ": median ", ms(median(x)), ", mean ", ms(mean(x)), ", sd ", ms(sd(x)), "\n", sep = "")
  }
}
