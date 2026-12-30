// Load generator for the autoscaling test. Sends transactions at a fixed rate, in stages,
// and prints one JSON summary line at the end.
//
// The rate does not slow down when the gateway does, the way real clients behave. Requests it
// could not send on time are counted as missed. Connections are replaced every few seconds,
// because a kept-alive connection would never reach Pods added during the test.
package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net"
	"net/http"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	workers  = 200
	connLife = 5 * time.Second
	maxMS    = 5000
)

type stage struct {
	d    time.Duration
	rate int
}

// parseStages reads "60s@50,360s@2500".
func parseStages(s string) ([]stage, error) {
	var out []stage
	for _, part := range strings.Split(s, ",") {
		dur, rate, ok := strings.Cut(strings.TrimSpace(part), "@")
		d, err1 := time.ParseDuration(dur)
		r, err2 := strconv.Atoi(rate)
		if !ok || err1 != nil || err2 != nil || d <= 0 || r <= 0 {
			return nil, fmt.Errorf("bad stage %q", part)
		}
		out = append(out, stage{d, r})
	}
	return out, nil
}

type stats struct {
	ok, failed, missed atomic.Int64
	hist               [maxMS + 1]atomic.Int64
}

func (s *stats) percentile(p float64) int {
	var total, seen int64
	for i := range s.hist {
		total += s.hist[i].Load()
	}
	for i := range s.hist {
		seen += s.hist[i].Load()
		if total > 0 && float64(seen) >= p*float64(total) {
			return i
		}
	}
	return 0
}

func worker(url, key string, jobs <-chan struct{}, s *stats, wg *sync.WaitGroup) {
	defer wg.Done()
	tr := &http.Transport{DialContext: (&net.Dialer{Timeout: 3 * time.Second}).DialContext}
	client := &http.Client{Transport: tr, Timeout: 5 * time.Second}
	born := time.Now()
	for range jobs {
		if time.Since(born) > connLife {
			tr.CloseIdleConnections()
			born = time.Now()
		}
		req, _ := http.NewRequest("POST", url, strings.NewReader(`{"amount":2500,"currency":"NGN"}`))
		req.Header.Set("X-API-Key", key)
		start := time.Now()
		resp, err := client.Do(req)
		if err == nil {
			_, _ = io.Copy(io.Discard, resp.Body)
			resp.Body.Close()
		}
		ms := min(int(time.Since(start).Milliseconds()), maxMS)
		s.hist[ms].Add(1)
		if err == nil && resp.StatusCode == http.StatusOK {
			s.ok.Add(1)
		} else {
			s.failed.Add(1)
		}
	}
}

func main() {
	stages, err := parseStages(os.Getenv("STAGES"))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(2)
	}
	key, err := os.ReadFile(os.Getenv("API_KEY_FILE"))
	if err != nil {
		fmt.Fprintln(os.Stderr, "cannot read API key file:", err)
		os.Exit(2)
	}

	var s stats
	var wg sync.WaitGroup
	jobs := make(chan struct{}, workers)
	for range workers {
		wg.Add(1)
		go worker(os.Getenv("TARGET"), strings.TrimSpace(string(key)), jobs, &s, &wg)
	}
	for _, st := range stages {
		fmt.Printf("stage: %d requests/s for %s\n", st.rate, st.d)
		start, sent := time.Now(), 0
		tick := time.NewTicker(10 * time.Millisecond)
		for now := range tick.C {
			elapsed := min(now.Sub(start), st.d)
			for due := int(elapsed.Seconds() * float64(st.rate)); sent < due; sent++ {
				select {
				case jobs <- struct{}{}:
				default:
					s.missed.Add(1)
				}
			}
			if elapsed >= st.d {
				break
			}
		}
		tick.Stop()
	}
	close(jobs)
	wg.Wait()

	total := s.ok.Load() + s.failed.Load() + s.missed.Load()
	_ = json.NewEncoder(os.Stdout).Encode(map[string]any{
		"total": total, "ok": s.ok.Load(), "failed": s.failed.Load(), "missed": s.missed.Load(),
		"success_pct": float64(int(float64(s.ok.Load())/float64(max(total, 1))*100000)) / 1000,
		"p50_ms":      s.percentile(0.50), "p95_ms": s.percentile(0.95), "p99_ms": s.percentile(0.99),
	})
}
