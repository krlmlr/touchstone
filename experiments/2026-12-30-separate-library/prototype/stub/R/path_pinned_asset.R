# The function of the same name in touchstone, with base R only
path_pinned_asset <- function(..., branch = Sys.getenv("GITHUB_HEAD_REF")) {
  dir <- getOption(paste0("touchstone.dir_assets_", branch))
  if (is.null(dir)) stop("Temporary directory for branch '", branch, "' not found.", call. = FALSE)
  path <- file.path(dir, ...)
  if (!file.exists(path)) stop("Asset '", file.path(...), "' not pinned at '", branch, "'.", call. = FALSE)
  path
}
