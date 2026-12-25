# The release check rows, run without Docker

Each section below is the output of `data-raw/check-row.sh` for one row, unedited,
at commit `d7d83bc` on 2026-12-25 (#29). The package code at that commit is that of
`main` at `2b12dfb`.

| Row | R | Status | Skip check |
| --- | --- | --- | --- |
| `floor` | 4.1.0 | OK | passed |
| `dep-floor` | 4.1.0, with vctrs 0.7.0 and rlang 1.1.7 | OK | passed |
| `release` | 4.6.2 | 1 NOTE | passed |
| `devel` | R-devel, 2026-12-24 r91153 | 1 NOTE | passed |

The NOTE is the CRAN incoming one: the development version number, and, on R 4.6.2,
the form of the `BugReports` address, which `docs/check-matrix.md` explains.

With `hedgehog` left out, the skip check failed on `floor`, `dep-floor` and
`release`, as it should: six tests in `test-property.R` skipped. Those three runs
used an earlier form of the script and are not transcribed here.

The macOS row, `host`, runs on a Mac before a release and is not part of this file.

## floor

Status: OK. Build exit 0, check exit 0, skip check exit 0.

```
R version 4.1.0 (2021-05-18)
platform: x86_64-pc-linux-gnu
locale:   en_US.UTF-8
R from:   https://cdn.posit.co/r/ubuntu-2404/pkgs/r-4.1.0_1_amd64.deb
packages: https://packagemanager.posit.co/cran/__linux__/noble/2026-03-15
commit:   d7d83bccdd02e930d20a24e9d9cc5e68d634c189
system:   Linux 6.8.0-155-generic x86_64, "Ubuntu 24.04.5 LTS"
date:     2026-12-25

askpass 1.2.1, base64enc 0.1-6, BH 1.90.0-1, bignum 0.3.2, bit 4.6.0, bit64
4.6.0-1, brio 1.1.5, bslib 0.10.0, cachem 1.1.0, callr 3.7.6, cli 3.6.5,
commonmark 2.0.0, cpp11 0.5.3, crayon 1.5.3, curl 7.0.0, desc 1.4.3, diffobj
0.3.6, digest 0.6.39, evaluate 1.0.5, fastmap 1.2.0, fontawesome 0.5.3, fs
1.6.7, furrr 0.3.1, future 1.70.0, globals 0.19.1, glue 1.8.0, hedgehog 0.2,
highr 0.12, htmltools 0.5.9, httr2 1.2.2, hunspell 3.0.6, jquerylib 0.1.4,
jsonlite 2.0.0, knitr 1.51, lifecycle 1.0.5, listenv 0.10.1, magrittr 2.0.4,
memoise 2.0.1, mime 0.13, openssl 2.3.5, parallelly 1.46.1, pillar 1.11.1,
pkgbuild 1.4.8, pkgload 1.5.0, praise 1.0.0, processx 3.8.6, ps 1.9.1, purrr
1.2.1, R6 2.6.1, rappdirs 0.3.4, Rcpp 1.1.1, rlang 1.1.7, rmarkdown 2.30,
rosv 0.5.1, rprojroot 2.1.1, sass 0.4.10, spelling 2.3.2, sys 3.4.3, testthat
3.3.2, tinytex 0.58, utf8 1.2.6, vctrs 0.7.1, waldo 0.6.2, withr 3.0.2, xfun
0.56, xml2 1.5.2, yaml 2.3.12
```

```
* checking for file ‘/home/ci/jobs/20261225-234205-d416/tmp/raddr-row.w4QOJm/src/DESCRIPTION’ ... OK
* preparing ‘raddr’:
* checking DESCRIPTION meta-information ... OK
* installing the package to build vignettes
* creating vignettes ... OK
* checking for LF line-endings in source and make files and shell scripts
* checking for empty or unneeded directories
Removed empty directory ‘raddr/tools’
* looking to see if a ‘data/datalist’ file should be added
* building ‘raddr_0.1.2.9000.tar.gz’

* using log directory ‘/home/ci/jobs/20261225-234205-d416/tmp/raddr-row.w4QOJm/out/raddr.Rcheck’
* using R version 4.1.0 (2021-05-18)
* using platform: x86_64-pc-linux-gnu (64-bit)
* using session charset: UTF-8
* using options ‘--no-manual --as-cran’
* checking for file ‘raddr/DESCRIPTION’ ... OK
* checking extension type ... Package
* this is package ‘raddr’ version ‘0.1.2.9000’
* package encoding: UTF-8
* checking package namespace information ... OK
* checking package dependencies ... OK
* checking if this is a source package ... OK
* checking if there is a namespace ... OK
* checking for .dll and .exe files ... OK
* checking for hidden files and directories ... OK
* checking for portable file names ... OK
* checking for sufficient/correct file permissions ... OK
* checking whether package ‘raddr’ can be installed ... OK
* checking installed package size ... OK
* checking package directory ... OK
* checking for future file timestamps ... OK
* checking ‘build’ directory ... OK
* checking DESCRIPTION meta-information ... OK
* checking top-level files ... OK
* checking for left-over files ... OK
* checking index information ... OK
* checking package subdirectories ... OK
* checking R files for non-ASCII characters ... OK
* checking R files for syntax errors ... OK
* checking whether the package can be loaded ... OK
* checking whether the package can be loaded with stated dependencies ... OK
* checking whether the package can be unloaded cleanly ... OK
* checking whether the namespace can be loaded with stated dependencies ... OK
* checking whether the namespace can be unloaded cleanly ... OK
* checking loading without being on the library search path ... OK
* checking dependencies in R code ... OK
* checking S3 generic/method consistency ... OK
* checking replacement functions ... OK
* checking foreign function calls ... OK
* checking R code for possible problems ... OK
* checking Rd files ... OK
* checking Rd metadata ... OK
* checking Rd line widths ... OK
* checking Rd cross-references ... OK
* checking for missing documentation entries ... OK
* checking for code/documentation mismatches ... OK
* checking Rd \usage sections ... OK
* checking Rd contents ... OK
* checking for unstated dependencies in examples ... OK
* checking R/sysdata.rda ... OK
* checking installed files from ‘inst/doc’ ... OK
* checking files in ‘vignettes’ ... OK
* checking examples ... OK
* checking for unstated dependencies in ‘tests’ ... OK
* checking tests ...
  Running ‘spelling.R’
  Running ‘testthat.R’ [112s/117s]
 OK
* checking for unstated dependencies in vignettes ... OK
* checking package vignettes in ‘inst/doc’ ... OK
* checking re-building of vignette outputs ... OK
* checking for non-standard things in the check directory ... OK
* checking for detritus in the temp directory ... OK
* DONE

Status: OK

```

```
Skipped tests:
  On CRAN (2): 'test-osv.R:23:3', 'test-security.R:77:5'
  docs/architecture.md is not in the tarball (3): 'test-codes.R:253:3', 'test-codes.R:257:3', 'test-ipv4.R:263:3'
  package sources not available (1): 'test-registry.R:321:3'
Every skip is expected.
```

## dep-floor

Status: OK. Build exit 0, check exit 0, skip check exit 0.

```
R version 4.1.0 (2021-05-18)
platform: x86_64-pc-linux-gnu
locale:   en_US.UTF-8
R from:   https://cdn.posit.co/r/ubuntu-2404/pkgs/r-4.1.0_1_amd64.deb
packages: https://packagemanager.posit.co/cran/__linux__/noble/2026-03-15, vctrs 0.7.0 from CRAN's archive
commit:   d7d83bccdd02e930d20a24e9d9cc5e68d634c189
system:   Linux 6.8.0-155-generic x86_64, "Ubuntu 24.04.5 LTS"
date:     2026-12-25

askpass 1.2.1, base64enc 0.1-6, BH 1.90.0-1, bignum 0.3.2, bit 4.6.0, bit64
4.6.0-1, brio 1.1.5, bslib 0.10.0, cachem 1.1.0, callr 3.7.6, cli 3.6.5,
commonmark 2.0.0, cpp11 0.5.3, crayon 1.5.3, curl 7.0.0, desc 1.4.3, diffobj
0.3.6, digest 0.6.39, evaluate 1.0.5, fastmap 1.2.0, fontawesome 0.5.3, fs
1.6.7, furrr 0.3.1, future 1.70.0, globals 0.19.1, glue 1.8.0, hedgehog 0.2,
highr 0.12, htmltools 0.5.9, httr2 1.2.2, hunspell 3.0.6, jquerylib 0.1.4,
jsonlite 2.0.0, knitr 1.51, lifecycle 1.0.5, listenv 0.10.1, magrittr 2.0.4,
memoise 2.0.1, mime 0.13, openssl 2.3.5, parallelly 1.46.1, pillar 1.11.1,
pkgbuild 1.4.8, pkgload 1.5.0, praise 1.0.0, processx 3.8.6, ps 1.9.1, purrr
1.2.1, R6 2.6.1, rappdirs 0.3.4, Rcpp 1.1.1, rlang 1.1.7, rmarkdown 2.30,
rosv 0.5.1, rprojroot 2.1.1, sass 0.4.10, spelling 2.3.2, sys 3.4.3, testthat
3.3.2, tinytex 0.58, utf8 1.2.6, vctrs 0.7.0, waldo 0.6.2, withr 3.0.2, xfun
0.56, xml2 1.5.2, yaml 2.3.12
```

```
* checking for file ‘/home/ci/jobs/20261225-234208-9803/tmp/raddr-row.AJMwWX/src/DESCRIPTION’ ... OK
* preparing ‘raddr’:
* checking DESCRIPTION meta-information ... OK
* installing the package to build vignettes
* creating vignettes ... OK
* checking for LF line-endings in source and make files and shell scripts
* checking for empty or unneeded directories
Removed empty directory ‘raddr/tools’
* looking to see if a ‘data/datalist’ file should be added
* building ‘raddr_0.1.2.9000.tar.gz’

* using log directory ‘/home/ci/jobs/20261225-234208-9803/tmp/raddr-row.AJMwWX/out/raddr.Rcheck’
* using R version 4.1.0 (2021-05-18)
* using platform: x86_64-pc-linux-gnu (64-bit)
* using session charset: UTF-8
* using options ‘--no-manual --as-cran’
* checking for file ‘raddr/DESCRIPTION’ ... OK
* checking extension type ... Package
* this is package ‘raddr’ version ‘0.1.2.9000’
* package encoding: UTF-8
* checking package namespace information ... OK
* checking package dependencies ... OK
* checking if this is a source package ... OK
* checking if there is a namespace ... OK
* checking for .dll and .exe files ... OK
* checking for hidden files and directories ... OK
* checking for portable file names ... OK
* checking for sufficient/correct file permissions ... OK
* checking whether package ‘raddr’ can be installed ... OK
* checking installed package size ... OK
* checking package directory ... OK
* checking for future file timestamps ... OK
* checking ‘build’ directory ... OK
* checking DESCRIPTION meta-information ... OK
* checking top-level files ... OK
* checking for left-over files ... OK
* checking index information ... OK
* checking package subdirectories ... OK
* checking R files for non-ASCII characters ... OK
* checking R files for syntax errors ... OK
* checking whether the package can be loaded ... OK
* checking whether the package can be loaded with stated dependencies ... OK
* checking whether the package can be unloaded cleanly ... OK
* checking whether the namespace can be loaded with stated dependencies ... OK
* checking whether the namespace can be unloaded cleanly ... OK
* checking loading without being on the library search path ... OK
* checking dependencies in R code ... OK
* checking S3 generic/method consistency ... OK
* checking replacement functions ... OK
* checking foreign function calls ... OK
* checking R code for possible problems ... OK
* checking Rd files ... OK
* checking Rd metadata ... OK
* checking Rd line widths ... OK
* checking Rd cross-references ... OK
* checking for missing documentation entries ... OK
* checking for code/documentation mismatches ... OK
* checking Rd \usage sections ... OK
* checking Rd contents ... OK
* checking for unstated dependencies in examples ... OK
* checking R/sysdata.rda ... OK
* checking installed files from ‘inst/doc’ ... OK
* checking files in ‘vignettes’ ... OK
* checking examples ... OK
* checking for unstated dependencies in ‘tests’ ... OK
* checking tests ...
  Running ‘spelling.R’
  Running ‘testthat.R’ [120s/150s]
 OK
* checking for unstated dependencies in vignettes ... OK
* checking package vignettes in ‘inst/doc’ ... OK
* checking re-building of vignette outputs ... OK
* checking for non-standard things in the check directory ... OK
* checking for detritus in the temp directory ... OK
* DONE

Status: OK

```

```
Skipped tests:
  On CRAN (2): 'test-osv.R:23:3', 'test-security.R:77:5'
  docs/architecture.md is not in the tarball (3): 'test-codes.R:253:3', 'test-codes.R:257:3', 'test-ipv4.R:263:3'
  package sources not available (1): 'test-registry.R:321:3'
Every skip is expected.
```

## release

Status: 1 NOTE. Build exit 0, check exit 0, skip check exit 0.

```
R version 4.6.2 (2026-10-29)
platform: x86_64-pc-linux-gnu
locale:   en_US.UTF-8
R from:   https://cdn.posit.co/r/ubuntu-2404/pkgs/r-4.6.2_1_amd64.deb
packages: https://packagemanager.posit.co/cran/__linux__/noble/latest
commit:   d7d83bccdd02e930d20a24e9d9cc5e68d634c189
system:   Linux 6.8.0-155-generic x86_64, "Ubuntu 24.04.5 LTS"
date:     2026-12-25

askpass 1.2.1, base64enc 0.1-6, BH 1.93.0-1, bignum 0.3.2, bit 4.6.0, bit64
4.8.6, brio 1.1.5, bslib 0.12.0, cachem 1.1.0, callr 3.8.0, carrier 0.4.0,
cli 3.6.6, commonmark 2.0.0, cpp11 0.5.5, crayon 1.5.3, curl 8.3.0, desc
1.4.3, diffobj 0.3.10, digest 0.6.39, evaluate 1.0.5, fastmap 1.2.0,
fontawesome 0.5.3, fs 2.1.0, furrr 0.4.0, future 1.83.0, globals 0.21.0, glue
1.8.1, hedgehog 0.2, highr 0.12, htmltools 0.5.9, httr2 1.3.0, hunspell
3.0.6, jquerylib 0.1.4, jsonlite 2.1.0, knitr 1.53, lifecycle 1.0.5, listenv
1.2.0, lobstr 1.2.2, magrittr 2.0.5, memoise 2.0.1, mime 0.13, mirai 2.7.4,
nanonext 1.10.4, openssl 3.0.0, otel 0.3.0, parallelly 1.50.0, pillar 1.11.1,
pkgbuild 1.4.8, pkgload 1.5.3, praise 1.0.0, prettyunits 1.2.0, processx
3.10.0, ps 1.9.3, purrr 1.3.0, R6 2.6.1, rappdirs 0.3.4, Rcpp 1.1.2, rlang
1.3.0, rmarkdown 2.33, rosv 0.5.1, rprojroot 2.1.2, sass 0.5.0, spelling
2.3.2, sys 3.4.3, testthat 3.3.2, tinytex 0.62, utf8 1.2.6, vctrs 0.7.4,
waldo 0.6.2, withr 3.0.3, xfun 0.64, xml2 1.6.0, yaml 2.3.12
```

```
* checking for file ‘/home/ci/jobs/20261225-234211-c388/tmp/raddr-row.N4b5iX/src/DESCRIPTION’ ... OK
* preparing ‘raddr’:
* checking DESCRIPTION meta-information ... OK
* installing the package (it is needed to build vignettes)
* creating vignettes ... OK
* checking for LF line-endings in source and make files and shell scripts
* checking for empty or unneeded directories
Removed empty directory ‘raddr/tools’
* looking to see if a ‘data/datalist’ file should be added
* building ‘raddr_0.1.2.9000.tar.gz’

* using log directory ‘/home/ci/jobs/20261225-234211-c388/tmp/raddr-row.N4b5iX/out/raddr.Rcheck’
* using R version 4.6.2 (2026-10-29)
* using platform: x86_64-pc-linux-gnu
* R was compiled by
    gcc (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0
    GNU Fortran (Ubuntu 13.3.0-6ubuntu2~24.04.1) 13.3.0
* running under: Ubuntu 24.04.5 LTS
* using session charset: UTF-8
* current time: 2026-12-25 22:46:48 UTC
* using options ‘--no-manual --as-cran’
* checking for file ‘raddr/DESCRIPTION’ ... OK
* checking extension type ... Package
* this is package ‘raddr’ version ‘0.1.2.9000’
* package encoding: UTF-8
* checking CRAN incoming feasibility ... [9s/24s] NOTE
Maintainer: ‘Bart Turczynski <bartek@turczynski.pl>’

Version contains large components (0.1.2.9000)

The BugReports field in DESCRIPTION has
  https://gitlab.com/bart-turczynski/raddr/-/work_items
which should likely be
  https://gitlab.com/bart-turczynski/raddr/-/work_items/issues
instead.
* checking package namespace information ... OK
* checking package dependencies ... OK
* checking if this is a source package ... OK
* checking if there is a namespace ... OK
* checking for .dll and .exe files ... OK
* checking for hidden files and directories ... OK
* checking for portable file names ... OK
* checking for sufficient/correct file permissions ... OK
* checking whether package ‘raddr’ can be installed ... OK
* checking installed package size ... OK
* checking package directory ... OK
* checking for future file timestamps ... OK
* checking ‘build’ directory ... OK
* checking DESCRIPTION meta-information ... OK
* checking top-level files ... OK
* checking for left-over files ... OK
* checking index information ... OK
* checking package subdirectories ... OK
* checking code files for non-ASCII characters ... OK
* checking R files for syntax errors ... OK
* checking whether the package can be loaded ... OK
* checking whether the package can be loaded with stated dependencies ... OK
* checking whether the package can be unloaded cleanly ... OK
* checking whether the namespace can be loaded with stated dependencies ... OK
* checking whether the namespace can be unloaded cleanly ... OK
* checking loading without being on the library search path ... OK
* checking use of S3 registration ... OK
* checking dependencies in R code ... OK
* checking S3 generic/method consistency ... OK
* checking replacement functions ... OK
* checking foreign function calls ... OK
* checking R code for possible problems ... [13s/23s] OK
* checking Rd files ... OK
* checking Rd metadata ... OK
* checking Rd line widths ... OK
* checking Rd cross-references ... OK
* checking for missing documentation entries ... OK
* checking for code/documentation mismatches ... OK
* checking Rd \usage sections ... OK
* checking Rd contents ... OK
* checking for unstated dependencies in examples ... OK
* checking R/sysdata.rda ... OK
* checking installed files from ‘inst/doc’ ... OK
* checking files in ‘vignettes’ ... OK
* checking examples ... OK
* checking for unstated dependencies in ‘tests’ ... OK
* checking tests ...
  Running ‘spelling.R’
  Running ‘testthat.R’ [169s/249s]
 [169s/250s] OK
* checking for unstated dependencies in vignettes ... OK
* checking package vignettes ... OK
* checking re-building of vignette outputs ... [8s/13s] OK
* checking for non-standard things in the check directory ... OK
* checking for detritus in the temp directory ... OK
* DONE

Status: 1 NOTE
See
  ‘/home/ci/jobs/20261225-234211-c388/tmp/raddr-row.N4b5iX/out/raddr.Rcheck/00check.log’
for details.

```

```
Skipped tests:
  On CRAN (2): 'test-osv.R:23:3', 'test-security.R:77:5'
  docs/architecture.md is not in the tarball (3): 'test-codes.R:253:3', 'test-codes.R:257:3', 'test-ipv4.R:263:3'
  package sources not available (1): 'test-registry.R:321:3'
Every skip is expected.
```

## devel

Status: 1 NOTE. Build exit 0, check exit 0, skip check exit 0.

```
R Under development (unstable) (2026-12-24 r91153)
platform: x86_64-pc-linux-gnu
locale:   en_US.UTF-8
R from:   https://cdn.posit.co/r/ubuntu-2404/pkgs/r-devel_1_amd64.deb
packages: https://cloud.r-project.org
commit:   d7d83bccdd02e930d20a24e9d9cc5e68d634c189
system:   Linux 6.8.0-155-generic x86_64, "Ubuntu 24.04.5 LTS"
date:     2026-12-25

askpass 1.2.1, base64enc 0.1-6, BH 1.93.0-1, bignum 0.3.2, bit 4.6.0, bit64
4.8.6, brio 1.1.5, bslib 0.12.0, cachem 1.1.0, callr 3.8.0, carrier 0.4.0,
cli 3.6.6, commonmark 2.0.0, cpp11 0.5.5, crayon 1.5.3, curl 8.3.0, desc
1.4.3, diffobj 0.3.10, digest 0.6.39, evaluate 1.0.5, fastmap 1.2.0,
fontawesome 0.5.3, fs 2.1.0, furrr 0.4.0, future 1.83.0, globals 0.21.0, glue
1.8.1, hedgehog 0.2, highr 0.12, htmltools 0.5.9, httr2 1.3.0, hunspell
3.0.6, jquerylib 0.1.4, jsonlite 2.1.0, knitr 1.53, lifecycle 1.0.5, listenv
1.2.0, lobstr 1.2.2, magrittr 2.0.5, memoise 2.0.1, mime 0.13, mirai 2.7.4,
nanonext 1.10.4, openssl 3.0.0, otel 0.3.0, parallelly 1.50.0, pillar 1.11.1,
pkgbuild 1.4.8, pkgload 1.5.3, praise 1.0.0, prettyunits 1.2.0, processx
3.10.0, ps 1.9.3, purrr 1.3.0, R6 2.6.1, rappdirs 0.3.4, Rcpp 1.1.2, rlang
1.3.0, rmarkdown 2.33, rosv 0.5.1, rprojroot 2.1.2, sass 0.5.0, spelling
2.3.2, sys 3.4.3, testthat 3.3.2, tinytex 0.62, utf8 1.2.6, vctrs 0.7.4,
waldo 0.6.2, withr 3.0.3, xfun 0.64, xml2 1.6.0, yaml 2.3.12
```

```
* checking for file ‘/home/ci/jobs/20261225-234214-4969/tmp/raddr-row.YYOecL/src/DESCRIPTION’ ... OK
* preparing ‘raddr’:
* checking DESCRIPTION meta-information ... OK
* installing the package (it is needed to build vignettes)
* creating vignettes ... OK
* checking for LF line-endings in source and make files and shell scripts
* checking for empty or unneeded directories
Removed empty directory ‘raddr/tools’
* checking if a ‘data/datalist’ file should be added ... no
* building ‘raddr_0.1.2.9000.tar.gz’

* using log directory ‘/home/ci/jobs/20261225-234214-4969/tmp/raddr-row.YYOecL/out/raddr.Rcheck’
* using R Under development (unstable) (2026-12-24 r91153)
* using platform: x86_64-pc-linux-gnu
* R was compiled by
    gcc (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0
    GNU Fortran (Ubuntu 13.3.0-6ubuntu2~24.04.2) 13.3.0
* running under: Ubuntu 24.04.5 LTS
* using session charset: UTF-8
* current time: 2026-12-25 23:01:56 UTC
* using options ‘--no-manual --as-cran’
* checking for file ‘raddr/DESCRIPTION’ ... OK
* checking extension type ... Package
* this is package ‘raddr’ version ‘0.1.2.9000’
* package encoding: UTF-8
* checking CRAN incoming feasibility ... [6s/14s] NOTE
Maintainer: ‘Bart Turczynski <bartek@turczynski.pl>’

Version contains large components (0.1.2.9000)
* checking package namespace information ... OK
* checking package dependencies ... OK
* checking if this is a source package ... OK
* checking if there is a namespace ... OK
* checking for .dll and .exe files ... OK
* checking for hidden files and directories ... OK
* checking for portable file names ... OK
* checking for sufficient/correct file permissions ... OK
* checking serialization versions ... OK
* checking whether package ‘raddr’ can be installed ... OK
* checking installed package size ... OK
* checking package directory ... OK
* checking for future file timestamps ... OK
* checking ‘build’ directory ... OK
* checking DESCRIPTION meta-information ... OK
* checking top-level files ... OK
* checking for left-over files ... OK
* checking index information ... OK
* checking package subdirectories ... OK
* checking code files for non-ASCII characters ... OK
* checking R files for syntax errors ... OK
* checking whether the package can be loaded ... OK
* checking whether the package can be loaded with stated dependencies ... OK
* checking whether the package can be unloaded cleanly ... OK
* checking whether the namespace can be loaded with stated dependencies ... OK
* checking whether the namespace can be unloaded cleanly ... OK
* checking loading without being on the library search path ... OK
* checking use of S3 registration ... OK
* checking dependencies in R code ... OK
* checking S3 generic/method consistency ... OK
* checking replacement functions ... OK
* checking foreign function calls ... OK
* checking R code for possible problems ... OK
* checking Rd files ... OK
* checking Rd metadata ... OK
* checking Rd line widths ... OK
* checking Rd cross-references ... OK
* checking for missing documentation entries ... OK
* checking for code/documentation mismatches ... OK
* checking Rd \usage sections ... OK
* checking Rd contents ... OK
* checking for unstated dependencies in examples ... OK
* checking R/sysdata.rda ... OK
* checking installed files from ‘inst/doc’ ... OK
* checking files in ‘vignettes’ ... OK
* checking examples ... OK
* checking for unstated dependencies in ‘tests’ ... OK
* checking tests ...
  Running ‘spelling.R’
  Running ‘testthat.R’ [126s/130s]
 [127s/130s] OK
* checking for unstated dependencies in vignettes ... OK
* checking package vignettes ... OK
* checking re-building of vignette outputs ... OK
* checking for non-standard things in the check directory ... OK
* checking for detritus in the temp directory ... OK
* DONE

Status: 1 NOTE
See
  ‘/home/ci/jobs/20261225-234214-4969/tmp/raddr-row.YYOecL/out/raddr.Rcheck/00check.log’
for details.

```

```
Skipped tests:
  On CRAN (2): 'test-osv.R:23:3', 'test-security.R:77:5'
  docs/architecture.md is not in the tarball (3): 'test-codes.R:253:3', 'test-codes.R:257:3', 'test-ipv4.R:263:3'
  package sources not available (1): 'test-registry.R:321:3'
Every skip is expected.
```
