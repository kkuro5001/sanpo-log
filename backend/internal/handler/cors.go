package handler

import "net/http"

// AllowOrigins は、許可したオリジンのブラウザからの呼び出しを受け付ける。
//
// スマホのアプリには関係なく、開発中に Web 版(例 http://localhost:8787)から
// 別ポートの API を呼ぶためのもの。origins が空なら何もしない。
// API は GET のみで独自ヘッダも使わないため、プリフライト(OPTIONS)は扱わない。
func AllowOrigins(origins []string, next http.Handler) http.Handler {
	if len(origins) == 0 {
		return next
	}
	allowed := make(map[string]bool, len(origins))
	for _, o := range origins {
		allowed[o] = true
	}
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		// オリジンごとに応答が変わるため、キャッシュがまとめて扱わないようにする
		w.Header().Add("Vary", "Origin")
		if origin := r.Header.Get("Origin"); allowed[origin] {
			w.Header().Set("Access-Control-Allow-Origin", origin)
		}
		next.ServeHTTP(w, r)
	})
}
