# Installs one branch, in a process with the library path of its benchmarks.
# remotes comes from the library of touchstone, by path; it has no dependencies, so nothing else does.

local({
  job <- readRDS(commandArgs(trailingOnly = TRUE)[[1]])
  options(job$options)
  options(warn = 2)
  loadNamespace("remotes", lib.loc = job$lib_remotes)
  remotes::install_deps(pkgdir = job$path_pkg, upgrade = "always")
  remotes::install_local(job$path_pkg, upgrade = "never", dependencies = job$dependencies, force = job$force)
})
