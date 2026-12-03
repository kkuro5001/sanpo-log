// Package geohash は geohash の文字列と緯度経度を行き来する。
//
// サーバーはスポットを geohash 6 文字のマス目単位で配る(docs/adr/0008)。
// マス目をまだ取得していないとき、そのマス目の範囲(Bounds)を Overpass に問い合わせ、
// 返ってきたスポットのうち、そのマス目に入るもの(Encode の先頭 6 文字が一致するもの)だけを保存する。
// アプリ側の実装(frontend/lib/core/geo/geohash.dart)と同じ標準の geohash。
package geohash

import (
	"fmt"
	"strings"
)

const base32 = "0123456789bcdefghjkmnpqrstuvwxyz"

// Box はマス目の範囲(南西の角と北東の角)。
type Box struct {
	MinLat, MinLon, MaxLat, MaxLon float64
}

// Encode は緯度経度を precision 文字の geohash にする。
func Encode(lat, lon float64, precision int) string {
	latLo, latHi := -90.0, 90.0
	lonLo, lonHi := -180.0, 180.0
	var sb strings.Builder
	sb.Grow(precision)
	bit, ch := 0, 0
	even := true // 偶数番目のビットは経度、奇数番目は緯度
	for sb.Len() < precision {
		if even {
			mid := (lonLo + lonHi) / 2
			if lon >= mid {
				ch = ch<<1 | 1
				lonLo = mid
			} else {
				ch <<= 1
				lonHi = mid
			}
		} else {
			mid := (latLo + latHi) / 2
			if lat >= mid {
				ch = ch<<1 | 1
				latLo = mid
			} else {
				ch <<= 1
				latHi = mid
			}
		}
		even = !even
		if bit++; bit == 5 {
			sb.WriteByte(base32[ch])
			bit, ch = 0, 0
		}
	}
	return sb.String()
}

// Bounds は geohash の文字列が表すマス目の範囲を返す。geohash の文字でない文字があればエラー。
func Bounds(hash string) (Box, error) {
	b := Box{MinLat: -90, MaxLat: 90, MinLon: -180, MaxLon: 180}
	even := true
	for _, c := range hash {
		v := strings.IndexRune(base32, c)
		if v < 0 {
			return Box{}, fmt.Errorf("geohash %q に使えない文字 %q があります", hash, c)
		}
		for mask := 16; mask > 0; mask >>= 1 {
			on := v&mask != 0
			if even {
				mid := (b.MinLon + b.MaxLon) / 2
				if on {
					b.MinLon = mid
				} else {
					b.MaxLon = mid
				}
			} else {
				mid := (b.MinLat + b.MaxLat) / 2
				if on {
					b.MinLat = mid
				} else {
					b.MaxLat = mid
				}
			}
			even = !even
		}
	}
	return b, nil
}
