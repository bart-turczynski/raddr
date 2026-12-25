# Run `code` with LC_CTYPE set to the first of `locales` this machine has.
with_ctype <- function(locales, code) {
  old <- Sys.getlocale("LC_CTYPE")
  on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  for (locale in locales) {
    if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", locale)))) {
      return(force(code))
    }
  }
  skip(sprintf("none of %s is available", toString(locales)))
}

utf8_locales <- c("C.UTF-8", "en_US.UTF-8", "C.utf8", "en_US.utf8")
