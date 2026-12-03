// Package handler は HTTP リクエストを受けて応答を返す。
package handler

import (
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"strings"

	"github.com/kkuro5001/sanpo-log/internal/repository"
	"github.com/kkuro5001/sanpo-log/internal/service"
)

// cellPrecision はアプリの spotCellPrecision と合わせたマス目の文字数。
const cellPrecision = 6

const geohashChars = "0123456789bcdefghjkmnpqrstuvwxyz"

// SpotLister はマス目のスポットを返すもの。本番では service.SpotService(未取得のマス目は
// Overpass から取ってくる)。テストで差し替えるためのインターフェース。
type SpotLister interface {
	ListByCell(ctx context.Context, cell string) ([]repository.Spot, error)
}

type SpotHandler struct {
	spots SpotLister
}

func NewSpotHandler(spots SpotLister) *SpotHandler {
	return &SpotHandler{spots: spots}
}

// spotJSON はアプリの Spot.fromJson(app/lib/features/spots/spot.dart)が読む形。
// アセットの JSON(data/to_asset.py の出力)とも同じ形にしている。
type spotJSON struct {
	ID       string            `json:"id"`
	Name     string            `json:"name"`
	Category string            `json:"category"`
	Lat      float64           `json:"lat"`
	Lon      float64           `json:"lon"`
	IsChain  bool              `json:"isChain,omitempty"`
	Tags     map[string]string `json:"tags,omitempty"`
}

// ListByCell は GET /cells/{geohash}/spots を処理する。
// スポットが 1 件もないマス目でも 200 と空配列を返す(アプリはそのマス目を取得済みにする)。
// まだ取得していないマス目を Overpass から取れなかったときは 503 を返す。アプリはそのマス目を
// 取得済みにせず、あとで取り直す。
func (h *SpotHandler) ListByCell(w http.ResponseWriter, r *http.Request) {
	cell := r.PathValue("geohash")
	if !isValidCell(cell) {
		writeError(w, http.StatusBadRequest, "geohash は 6 文字の geohash で指定してください")
		return
	}

	spots, err := h.spots.ListByCell(r.Context(), cell)
	if errors.Is(err, service.ErrFetchFailed) || errors.Is(err, context.DeadlineExceeded) {
		// Overpass の混雑・停止。サーバーの不具合ではないので 503 にする
		slog.WarnContext(r.Context(), "スポットをまだ取得できない", "cell", cell, "err", err)
		writeError(w, http.StatusServiceUnavailable, "スポットを取りに行けませんでした。時間をおいて取り直します")
		return
	}
	if err != nil {
		slog.ErrorContext(r.Context(), "スポットの取得に失敗", "cell", cell, "err", err)
		writeError(w, http.StatusInternalServerError, "スポットを取得できませんでした")
		return
	}

	res := struct {
		Spots []spotJSON `json:"spots"`
	}{Spots: make([]spotJSON, 0, len(spots))}
	for _, s := range spots {
		res.Spots = append(res.Spots, spotJSON(s))
	}
	writeJSON(w, http.StatusOK, res)
}

// isValidCell は 6 文字の geohash かを確かめる。
// 短い文字列を許すと 1 回で広い範囲を読ませられるため、文字数を固定している。
func isValidCell(s string) bool {
	if len(s) != cellPrecision {
		return false
	}
	for _, c := range s {
		if !strings.ContainsRune(geohashChars, c) {
			return false
		}
	}
	return true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	if err := json.NewEncoder(w).Encode(v); err != nil {
		slog.Error("レスポンスの書き込みに失敗", "err", err)
	}
}

func writeError(w http.ResponseWriter, status int, message string) {
	writeJSON(w, status, map[string]string{"error": message})
}
