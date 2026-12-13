// NUL-delimited parser adapter for Go net/netip.ParseAddr.
//
// Input:  literal NUL literal NUL ...
// Output: expanded_addr NUL zone NUL ... (two empty fields on rejection)
package main

import (
	"bytes"
	"fmt"
	"io"
	"net/netip"
	"os"
)

func expand6(a netip.Addr) string {
	b := a.As16()
	out := make([]byte, 0, 39)
	for i := 0; i < 16; i += 2 {
		if i > 0 {
			out = append(out, ':')
		}
		out = append(out, []byte(fmt.Sprintf("%02x%02x", b[i], b[i+1]))...)
	}
	return string(out)
}

func reading(literal string) (string, string) {
	a, err := netip.ParseAddr(literal)
	if err != nil {
		return "", ""
	}
	if a.Is4() {
		return a.String(), a.Zone()
	}
	return expand6(a), a.Zone()
}

func main() {
	in, err := io.ReadAll(os.Stdin)
	if err != nil {
		fmt.Fprintln(os.Stderr, "parse-go:", err)
		os.Exit(1)
	}
	parts := bytes.Split(in, []byte{0})
	if len(parts) > 0 && len(parts[len(parts)-1]) == 0 {
		parts = parts[:len(parts)-1]
	}

	out := bytes.NewBuffer(nil)
	for _, p := range parts {
		addr, zone := reading(string(p))
		out.WriteString(addr)
		out.WriteByte(0)
		out.WriteString(zone)
		out.WriteByte(0)
	}
	if _, err := os.Stdout.Write(out.Bytes()); err != nil {
		fmt.Fprintln(os.Stderr, "parse-go:", err)
		os.Exit(1)
	}
}
