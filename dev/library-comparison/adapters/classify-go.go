// Classification probe for Go net/netip and net.IP.
//
// Input:  one canonical IP literal per line on stdin.
// Output: CSV with exact predicate results (TRUE / FALSE / NA).
package main

import (
	"bufio"
	"encoding/csv"
	"fmt"
	"net"
	"net/netip"
	"os"
	"strings"
)

func fmtBool(v bool) string {
	if v {
		return "TRUE"
	}
	return "FALSE"
}

func main() {
	w := csv.NewWriter(os.Stdout)
	header := []string{
		"address",
		"go_netip_is_private",
		"go_netip_is_global_unicast",
		"go_netip_is_loopback",
		"go_netip_is_link_local_unicast",
		"go_netip_is_multicast",
		"go_netip_is_unspecified",
		"go_netip_is_4in6",
		"go_net_is_private",
		"go_net_is_global_unicast",
		"go_net_is_unspecified",
	}
	if err := w.Write(header); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}

	sc := bufio.NewScanner(os.Stdin)
	for sc.Scan() {
		lit := strings.TrimSpace(sc.Text())
		if lit == "" {
			continue
		}
		a, err := netip.ParseAddr(lit)
		if err != nil {
			fmt.Fprintf(os.Stderr, "classify-go: failed to parse %q: %v\n", lit, err)
			os.Exit(1)
		}
		nip := net.ParseIP(lit)
		row := []string{
			lit,
			fmtBool(a.IsPrivate()),
			fmtBool(a.IsGlobalUnicast()),
			fmtBool(a.IsLoopback()),
			fmtBool(a.IsLinkLocalUnicast()),
			fmtBool(a.IsMulticast()),
			fmtBool(a.IsUnspecified()),
			fmtBool(a.Is4In6()),
			fmtBool(nip.IsPrivate()),
			fmtBool(nip.IsGlobalUnicast()),
			fmtBool(nip.IsUnspecified()),
		}
		if err := w.Write(row); err != nil {
			fmt.Fprintln(os.Stderr, err)
			os.Exit(1)
		}
	}
	if err := sc.Err(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	w.Flush()
	if err := w.Error(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
