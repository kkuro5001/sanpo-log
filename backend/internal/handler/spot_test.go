package handler

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/kkuro5001/sanpo-log/internal/repository"
	"github.com/kkuro5001/sanpo-log/internal/service"
)

type fakeSpots struct {
	spots     []repository.Spot
	err       error
	requested []string
}

func (f *fakeSpots) ListByCell(_ context.Context, cell string) ([]repository.Spot, error) {
	f.requested = append(f.requested, cell)
	return f.spots, f.err
}

func serve(t *testing.T, lister SpotLister, path string) *httptest.ResponseRecorder {
	t.Helper()
	mux := http.NewServeMux()
	mux.HandleFunc("GET /cells/{geohash}/spots", NewSpotHandler(lister).ListByCell)
	rec := httptest.NewRecorder()
	mux.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, path, nil))
	return rec
}

func TestListByCell_アプリが読める形で返す(t *testing.T) {
	fake := &fakeSpots{spots: []repository.Spot{
		{ID: "n1", Name: "近い公園", Category: "公園・庭園", Lat: 34.782, Lon: 135.4694},
		{ID: "n2", Name: "近い喫茶", Category: "喫茶", Lat: 34.7819, Lon: 135.4695,
			IsChain: true, Tags: map[string]string{"website": "https://example.com"}},
	}}

	rec := serve(t, fake, "/cells/xn0m7m/spots")

	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	var body struct {
		Spots []map[string]any `json:"spots"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
		t.Fatal(err)
	}
	if len(body.Spots) != 2 {
		t.Fatalf("spots = %d 件, want 2", len(body.Spots))
	}
	cafe := body.Spots[1]
	if cafe["category"] != "喫茶" || cafe["lat"] != 34.7819 || cafe["isChain"] != true {
		t.Errorf("想定外の内容: %v", cafe)
	}
	// チェーンでない・タグがないスポットは項目ごと省く(アセットの JSON と同じ形)
	if _, ok := body.Spots[0]["isChain"]; ok {
		t.Errorf("isChain=false は省くはず: %v", body.Spots[0])
	}
	if len(fake.requested) != 1 || fake.requested[0] != "xn0m7m" {
		t.Errorf("問い合わせたマス目 = %v", fake.requested)
	}
}

func TestListByCell_スポットがなければ空配列(t *testing.T) {
	rec := serve(t, &fakeSpots{}, "/cells/xn0m7m/spots")

	if rec.Code != http.StatusOK {
		t.Fatalf("status = %d, want 200", rec.Code)
	}
	if got := rec.Body.String(); got != "{\"spots\":[]}\n" {
		t.Errorf("body = %q", got)
	}
}

func TestListByCell_不正なマス目は400(t *testing.T) {
	for _, cell := range []string{
		"xn0m7",   // 短い(広い範囲を読ませない)
		"xn0m7mm", // 長い
		"xn0m7a",  // geohash に使わない文字(a)
		"XN0M7M",  // 大文字
	} {
		t.Run(cell, func(t *testing.T) {
			fake := &fakeSpots{}
			rec := serve(t, fake, "/cells/"+cell+"/spots")

			if rec.Code != http.StatusBadRequest {
				t.Errorf("status = %d, want 400", rec.Code)
			}
			if len(fake.requested) != 0 {
				t.Errorf("DB に問い合わせてはいけない: %v", fake.requested)
			}
		})
	}
}

func TestListByCell_DBエラーは500で詳細を返さない(t *testing.T) {
	rec := serve(t, &fakeSpots{err: errors.New("connection refused 10.0.0.1")}, "/cells/xn0m7m/spots")

	if rec.Code != http.StatusInternalServerError {
		t.Fatalf("status = %d, want 500", rec.Code)
	}
	var body map[string]string
	json.Unmarshal(rec.Body.Bytes(), &body)
	if body["error"] != "スポットを取得できませんでした" {
		t.Errorf("error = %q", body["error"])
	}
}

func TestListByCell_取得できなかったマス目は503(t *testing.T) {
	err := fmt.Errorf("%w(マス目 xn0m7m): 429", service.ErrFetchFailed)
	rec := serve(t, &fakeSpots{err: err}, "/cells/xn0m7m/spots")

	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("status = %d, want 503", rec.Code)
	}
}
