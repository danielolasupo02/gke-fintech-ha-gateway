package main

import (
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync/atomic"
	"testing"
)

func post(t *testing.T, h http.Handler, key, body string) *httptest.ResponseRecorder {
	t.Helper()
	r := httptest.NewRequest("POST", "/v1/transactions", strings.NewReader(body))
	r.Header.Set("X-API-Key", key)
	w := httptest.NewRecorder()
	h.ServeHTTP(w, r)
	return w
}

func TestGateway(t *testing.T) {
	leaked := false
	engine := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		leaked = leaked || r.Header.Get("X-API-Key") != ""
		newEngine().ServeHTTP(w, r)
	}))
	target, _ := url.Parse(engine.URL)
	keyFile := filepath.Join(t.TempDir(), "api-key")
	h := newGateway(target, keyFile, "pod-1")
	tx := `{"amount":100,"currency":"NGN"}`

	if w := post(t, h, "", tx); w.Code != 401 {
		t.Fatalf("missing key file must refuse an empty key, got %d", w.Code)
	}
	_ = os.WriteFile(keyFile, []byte("first"), 0o600)
	if w := post(t, h, "first", tx); w.Code != 200 || !strings.Contains(w.Body.String(), "APPROVED") {
		t.Fatalf("valid key: %d %s", w.Code, w.Body)
	}
	if w := post(t, h, "wrong", tx); w.Code != 401 {
		t.Fatalf("wrong key: %d", w.Code)
	}
	if w := post(t, h, "first", `{"amount":-1}`); w.Code != 400 {
		t.Fatalf("bad transaction: %d", w.Code)
	}
	_ = os.WriteFile(keyFile, []byte("second"), 0o600)
	if a, b := post(t, h, "first", tx).Code, post(t, h, "second", tx).Code; a != 401 || b != 200 {
		t.Fatalf("after rotation: old %d, new %d", a, b)
	}
	if leaked {
		t.Fatal("API key was forwarded to the engine")
	}
	engine.Close()
	if w := post(t, h, "second", tx); w.Code != 502 {
		t.Fatalf("engine down: %d", w.Code)
	}
}

func TestReadinessDropsWhileDraining(t *testing.T) {
	var draining atomic.Bool
	h := withHealth(newEngine(), &draining, func() bool { return true })
	code := func(path string) int {
		w := httptest.NewRecorder()
		h.ServeHTTP(w, httptest.NewRequest("GET", path, nil))
		return w.Code
	}
	if code("/readyz") != 200 {
		t.Fatal("should be ready")
	}
	draining.Store(true)
	if code("/readyz") != 503 || code("/healthz") != 200 {
		t.Fatal("draining must fail readiness and keep liveness")
	}
}
