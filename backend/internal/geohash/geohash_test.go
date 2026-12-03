package geohash

import (
	"math"
	"testing"
)

func TestEncode(t *testing.T) {
	// geohash の説明でよく使われる例(アプリの test/geohash_test.dart と同じ値)
	if got := Encode(57.64911, 10.40744, 11); got != "u4pruydqqvj" {
		t.Errorf("Encode = %q, want u4pruydqqvj", got)
	}
	// 豊中駅。マス目(6 文字)は 11 文字の先頭と一致する
	full := Encode(34.7817, 135.4694, 11)
	if cell := Encode(34.7817, 135.4694, 6); full[:6] != cell {
		t.Errorf("6 文字 %q が 11 文字 %q の先頭と一致しない", cell, full)
	}
}

func TestBounds(t *testing.T) {
	b, err := Bounds("u4pruydqqvj")
	if err != nil {
		t.Fatal(err)
	}
	if !(b.MinLat <= 57.64911 && 57.64911 <= b.MaxLat && b.MinLon <= 10.40744 && 10.40744 <= b.MaxLon) {
		t.Errorf("元の座標が範囲に入らない: %+v", b)
	}

	// 6 文字のマス目は、緯度 約 0.0055 度 × 経度 約 0.011 度(約 600m × 1km)
	cell, err := Bounds(Encode(34.7817, 135.4694, 6))
	if err != nil {
		t.Fatal(err)
	}
	if h := cell.MaxLat - cell.MinLat; math.Abs(h-180.0/(1<<15)) > 1e-12 {
		t.Errorf("緯度の幅 = %v", h)
	}
	if w := cell.MaxLon - cell.MinLon; math.Abs(w-360.0/(1<<15)) > 1e-12 {
		t.Errorf("経度の幅 = %v", w)
	}
	// 範囲の中心を geohash にすると元のマス目に戻る
	if got := Encode((cell.MinLat+cell.MaxLat)/2, (cell.MinLon+cell.MaxLon)/2, 6); got != Encode(34.7817, 135.4694, 6) {
		t.Errorf("範囲の中心が別のマス目 %q になった", got)
	}
}

func TestBoundsInvalid(t *testing.T) {
	// a・i・l・o は geohash に使わない文字
	if _, err := Bounds("xn0ma1"); err == nil {
		t.Error("使えない文字があってもエラーにならない")
	}
}
