package handler

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestAllowOrigins(t *testing.T) {
	ok := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {})
	h := AllowOrigins([]string{"http://localhost:8787"}, ok)

	for _, tc := range []struct {
		origin string
		want   string
	}{
		{"http://localhost:8787", "http://localhost:8787"},
		{"http://evil.example", ""},
		{"", ""}, // スマホのアプリは Origin を付けない
	} {
		req := httptest.NewRequest(http.MethodGet, "/cells/xn0m7m/spots", nil)
		if tc.origin != "" {
			req.Header.Set("Origin", tc.origin)
		}
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)

		if got := rec.Header().Get("Access-Control-Allow-Origin"); got != tc.want {
			t.Errorf("Origin %q: Access-Control-Allow-Origin = %q, want %q", tc.origin, got, tc.want)
		}
	}
}
