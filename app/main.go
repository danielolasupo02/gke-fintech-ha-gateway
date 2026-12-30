// Transaction gateway and simulated transaction engine, one binary with two modes.
//
//	gateway: checks the API key, then routes /v1/transactions to the engine
//	engine:  approves every well-formed transaction
package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"encoding/hex"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"os/signal"
	"strings"
	"sync/atomic"
	"syscall"
	"time"
)

const maxBody = 64 << 10

func writeJSON(w http.ResponseWriter, code int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(code)
	_ = json.NewEncoder(w).Encode(v)
}

// readKey reads the mounted secret on every call, so a rotated key applies without a restart.
func readKey(path string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func newGateway(engine *url.URL, keyFile, pod string) http.Handler {
	proxy := &httputil.ReverseProxy{
		Rewrite: func(r *httputil.ProxyRequest) {
			r.SetURL(engine)
			r.Out.Header.Del("X-API-Key") // the engine never sees the client's key
		},
		ErrorHandler: func(w http.ResponseWriter, _ *http.Request, err error) {
			slog.Error("engine unreachable", "error", err)
			writeJSON(w, http.StatusBadGateway, map[string]string{"error": "transaction engine unavailable"})
		},
		Transport: &http.Transport{
			MaxIdleConnsPerHost:   100,
			IdleConnTimeout:       30 * time.Second,
			ResponseHeaderTimeout: 5 * time.Second,
		},
	}

	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/transactions", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("X-Gateway-Pod", pod)
		want := readKey(keyFile)
		if want == "" || subtle.ConstantTimeCompare([]byte(r.Header.Get("X-API-Key")), []byte(want)) != 1 {
			writeJSON(w, http.StatusUnauthorized, map[string]string{"error": "invalid API key"})
			return
		}
		r.Body = http.MaxBytesReader(w, r.Body, maxBody)
		proxy.ServeHTTP(w, r)
	})
	return mux
}

func newEngine() http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("POST /v1/transactions", func(w http.ResponseWriter, r *http.Request) {
		var tx struct {
			Amount   float64 `json:"amount"`
			Currency string  `json:"currency"`
		}
		if json.NewDecoder(http.MaxBytesReader(w, r.Body, maxBody)).Decode(&tx) != nil || tx.Amount <= 0 || tx.Currency == "" {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "amount and currency are required"})
			return
		}
		id := make([]byte, 8)
		_, _ = rand.Read(id)
		writeJSON(w, http.StatusOK, map[string]any{
			"id": hex.EncodeToString(id), "status": "APPROVED", "amount": tx.Amount, "currency": tx.Currency,
		})
	})
	return mux
}

// withHealth adds the probe endpoints. Liveness only says the process responds. Readiness
// turns false while draining, so traffic stops arriving before the process exits.
func withHealth(next http.Handler, draining *atomic.Bool, ready func() bool) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, _ *http.Request) {
		writeJSON(w, http.StatusOK, map[string]string{"status": "alive"})
	})
	mux.HandleFunc("GET /readyz", func(w http.ResponseWriter, _ *http.Request) {
		if draining.Load() || !ready() {
			writeJSON(w, http.StatusServiceUnavailable, map[string]string{"status": "not ready"})
			return
		}
		writeJSON(w, http.StatusOK, map[string]string{"status": "ready"})
	})
	mux.Handle("/", next)
	return mux
}

func env(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func main() {
	slog.SetDefault(slog.New(slog.NewJSONHandler(os.Stdout, nil)))
	mode := env("MODE", "gateway")
	drain, err := time.ParseDuration(env("DRAIN", "20s"))
	if err != nil {
		slog.Error("bad DRAIN", "error", err)
		os.Exit(1)
	}

	var handler http.Handler
	ready := func() bool { return true }
	switch mode {
	case "gateway":
		engine, err := url.Parse(env("ENGINE_URL", "http://transaction-engine"))
		if err != nil {
			slog.Error("bad ENGINE_URL", "error", err)
			os.Exit(1)
		}
		keyFile := env("API_KEY_FILE", "/var/secrets/api-key")
		ready = func() bool { return readKey(keyFile) != "" }
		handler = newGateway(engine, keyFile, env("POD_NAME", "unknown"))
	case "engine":
		handler = newEngine()
	default:
		slog.Error("MODE must be gateway or engine", "mode", mode)
		os.Exit(1)
	}

	var draining atomic.Bool
	srv := &http.Server{
		Addr:              env("ADDR", ":8080"),
		Handler:           withHealth(handler, &draining, ready),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		// Longer than the 600s keepalive of a Google Cloud load balancer (Phase 05).
		IdleTimeout: 620 * time.Second,
	}

	stop := make(chan os.Signal, 1)
	signal.Notify(stop, syscall.SIGTERM, syscall.SIGINT)
	done := make(chan struct{})
	go func() {
		defer close(done)
		<-stop
		slog.Info("draining", "for", drain.String())
		draining.Store(true)
		time.Sleep(drain)
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		if err := srv.Shutdown(ctx); err != nil {
			slog.Error("shutdown", "error", err)
		}
	}()

	slog.Info("listening", "mode", mode, "addr", srv.Addr)
	if err := srv.ListenAndServe(); !errors.Is(err, http.ErrServerClosed) {
		slog.Error("server failed", "error", err)
		os.Exit(1)
	}
	<-done
}
