# The IPv6 multicast scope and flags fields. See docs/architecture.md section
# 5.3.1, which reserved the word `scope` for exactly this.
#
# These are read from the address and not from a registry, so they are not fields
# of `raddr_class`: that record holds no address, and the column nearest to scope
# is `category`, which answers `multicast` for all of `ff00::/8`.

# RFC 4291 section 2.7: bits 0-7 are all ones, bits 8-11 are `flgs` and bits
# 12-15 are `scop`, bit 0 being the most significant.
multicast_fields <- list(
  flags = c(offset = 8L, length = 4L),
  scope = c(offset = 12L, length = 4L)
)

# The names of RFC 7346 section 2, indexed by scope value plus one. RFC 4291
# section 2.7 is the older table and calls scope 3 reserved; RFC 7346 updates it
# to Realm-Local, and IANA's registry follows RFC 7346.
multicast_scope_names <- c(
  "reserved", "interface_local", "link_local", "realm_local", # 0-3
  "admin_local", "site_local", "unassigned", "unassigned", # 4-7
  "organization_local", "unassigned", "unassigned", "unassigned", # 8-B
  "unassigned", "unassigned", "global", "reserved" # C-F
)

# Narrowest to widest between the two names that are not a scope.
multicast_scope_levels <- c(
  "reserved", "interface_local", "link_local", "realm_local", "admin_local",
  "site_local", "organization_local", "global", "unassigned"
)

#' Read the scope and flags of an IPv6 multicast address
#'
#' An IPv6 multicast address states its own scope and flags in the two
#' hexadecimal digits after `ff` (RFC 4291 section 2.7). [addr_classify()]
#' answers from registry blocks, and `ff00::/8` is one block, so it reports
#' `ff02::1` (link-local) and `ff0e::1` (global) alike as `multicast`. This
#' function reads the digits that differ.
#'
#' @section Scope names:
#'
#' `scope_name` follows the table in RFC 7346 section 2, which updates RFC
#' 4291's: scope 3 is `realm_local`, where RFC 4291 had it reserved. The name is
#' coarser than the number. Scopes 0 and 15 are both `reserved`, and 6, 7 and 9
#' to 13 are all `unassigned`.
#'
#' A scope bounds where a group's traffic may go. It does not say that the group
#' is reachable, and [addr_global_reachability()] answers `NA` for multicast
#' whatever the scope.
#'
#' @section Flags:
#'
#' `flags` is the whole field as a number, and the four logical columns are its
#' bits, highest first:
#'
#' \describe{
#'   \item{`x`}{no meaning assigned. RFC 4291 section 2.7 says it must be
#'     initialized to 0; RFC 7371 section 4 lets it be 0 or 1.}
#'   \item{`r`}{the address embeds the address of a rendezvous point (RFC 3956
#'     section 3).}
#'   \item{`p`}{the address is assigned based on a unicast network prefix (RFC
#'     3306 section 4).}
#'   \item{`t`}{the address is not permanently assigned, also called transient
#'     or dynamically assigned (RFC 4291 section 2.7). `FALSE` means a
#'     well-known address assigned by IANA.}
#' }
#'
#' The bits are reported as they stand. Two combinations break a rule: `p`
#' without `t` (RFC 3306 section 4: "If P = 1, T MUST be set to 1"), and `r`
#' without both `p` and `t` (RFC 3956 section 3). Neither is refused or marked
#' here, and no reason code is emitted.
#'
#' RFC 7371 section 2 defines a second flag field, at bits 17 to 20 counting
#' from 1. All of its bits are still unassigned, and this function does not
#' report it.
#'
#' @param x A `raddr_address` vector.
#'
#' @return A data frame with one row per element of `x`, in the same order:
#'
#' \describe{
#'   \item{`scope`}{integer, 0 to 15.}
#'   \item{`scope_name`}{factor, with levels `reserved`, `interface_local`,
#'     `link_local`, `realm_local`, `admin_local`, `site_local`,
#'     `organization_local`, `global` and `unassigned`.}
#'   \item{`flags`}{integer, 0 to 15.}
#'   \item{`x`, `r`, `p`, `t`}{logical, the four bits of `flags`.}
#' }
#'
#' Every column is `NA` for an address outside `ff00::/8` and for a missing one.
#' That includes IPv4 multicast (`224.0.0.0/4`), bare or inside an IPv4-mapped
#' IPv6 address: the IPv4 format has neither field.
#'
#' @seealso [addr_category()] for the registry's answer, and [addr_zone()] for
#'   the zone ID, which says *which* link or site a scoped address belongs to.
#'
#' @examples
#' # One category, five scopes
#' a <- addr_pton(c("ff01::1", "ff02::1", "ff05::1", "ff08::1", "ff0e::1"))
#' addr_category(a)
#' addr_multicast(a)
#'
#' # Transient, prefix-based, and embedding a rendezvous point
#' addr_multicast(addr_pton(c("ff12::1", "ff32::1", "ff72::1")))
#'
#' # Not IPv6 multicast: no scope and no flags to read
#' addr_multicast(addr_pton(c("fe80::1", "224.0.0.1")))
#'
#' @export
addr_multicast <- function(x) {
  check_raddr_address(x)
  n <- vec_size(x)

  # `addr_within()` is NA for a missing address, and `which()` drops it.
  at <- which(addr_within(x, "ff00::/8"))

  # Widened and then divided, never bitwAnd(): see the header of R/embedding.R.
  words <- list(widen_word(field(x, "w1")))
  read <- function(name) {
    geometry <- multicast_fields[[name]]
    out <- rep(NA_integer_, n)
    out[at] <- as.integer(
      read_bits(words, geometry[["offset"]], geometry[["length"]], at)
    )
    out
  }

  scope <- read("scope")
  flags <- read("flags")
  bit <- function(value) (flags %/% value) %% 2L == 1L

  new_data_frame(
    list(
      scope = scope,
      scope_name = factor(
        multicast_scope_names[scope + 1L],
        levels = multicast_scope_levels
      ),
      flags = flags,
      x = bit(8L),
      r = bit(4L),
      p = bit(2L),
      t = bit(1L)
    ),
    n = n
  )
}
