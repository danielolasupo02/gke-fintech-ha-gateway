package main

import "testing"

func TestParseStages(t *testing.T) {
	got, err := parseStages("60s@50, 6m@2500")
	if err != nil || len(got) != 2 || got[1].rate != 2500 || got[1].d.Minutes() != 6 {
		t.Fatalf("got %v, %v", got, err)
	}
	for _, bad := range []string{"", "60s", "x@5", "60s@0", "-1s@5"} {
		if _, err := parseStages(bad); err == nil {
			t.Errorf("%q should be rejected", bad)
		}
	}
}

func TestPercentile(t *testing.T) {
	var s stats
	s.hist[10].Store(95)
	s.hist[300].Store(5)
	if s.percentile(0.95) != 10 || s.percentile(0.99) != 300 {
		t.Fatal(s.percentile(0.95), s.percentile(0.99))
	}
}
