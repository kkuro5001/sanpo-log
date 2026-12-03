// Package overpass は OpenStreetMap の Overpass API から、マス目 1 つ分のスポットを取得する。
//
// サーバーがまだ持っていないマス目をアプリに頼まれたとき、service.SpotService がこれで取りに行く
// (docs/adr/0027)。どのタグを採用し、どのカテゴリに振り分けるかは、調査に使った
// data/overpass_probe.py(classify / is_chain)と、アセットへの変換 data/to_asset.py と同じにしている
// (docs/adr/0007)。片方を変えたら、もう片方も合わせる。
//
// 使い方:
//
//	c := overpass.NewClient("https://overpass-api.de/api/interpreter", http.DefaultClient)
//	spots, err := c.FetchCell(ctx, "xn0m3k")
//
// 公開の Overpass API には利用制限がある(同時に 2 本程度まで)。同時に何本投げるかは呼び出し側で抑える。
package overpass

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"sort"
	"strings"

	"github.com/kkuro5001/sanpo-log/internal/geohash"
	"github.com/kkuro5001/sanpo-log/internal/repository"
)

// DefaultEndpoint は公開の Overpass API。
const DefaultEndpoint = "https://overpass-api.de/api/interpreter"

// queryTimeoutSeconds は Overpass 側に伝える処理の上限([timeout:N])。
// アプリを待たせすぎないよう、1 マス(約 600m × 1km)には十分な短さにしている。
const queryTimeoutSeconds = 25

// userAgent は Overpass の利用者がアプリを見分けられるようにするための名前。
// 個人を特定する情報(メールアドレスなど)は入れない。
const userAgent = "sanpo-plus-api/0.1"

// 採用するサブタグの値。data/overpass_probe.py の *_OK と同じ。
var (
	historicOK = set("memorial", "monument", "archaeological_site", "wayside_shrine", "ruins",
		"castle", "tomb", "city_gate", "milestone", "aqueduct", "bridge")
	tourismOK = set("artwork", "gallery", "museum", "viewpoint", "attraction", "zoo",
		"aquarium", "theme_park", "picnic_site")
	leisureOK = set("park", "garden", "nature_reserve")
	naturalOK = set("water", "spring", "peak", "beach", "cliff", "cape", "wood", "rock")
	cultureOK = set("library", "theatre", "arts_centre", "community_centre")
	plazaOK   = set("marketplace", "fountain")
	manmadeOK = set("tower", "lighthouse", "water_tower", "windmill", "watermill")
)

// keepTags はアプリの詳細表示に使うため残すタグ。data/to_asset.py の KEEP_TAGS と同じ。
var keepTags = []string{"wikipedia", "wikidata", "website", "opening_hours", "description"}

// Client は Overpass API を呼ぶ。
type Client struct {
	endpoint string
	http     *http.Client
}

// NewClient は endpoint(例 DefaultEndpoint)に問い合わせる Client を作る。
// 応答を待つ上限は、呼び出し側が ctx か httpClient の Timeout で決める。
func NewClient(endpoint string, httpClient *http.Client) *Client {
	return &Client{endpoint: endpoint, http: httpClient}
}

// FetchCell は geohash のマス目 cell に入るスポットを Overpass から取得する。
//
// Overpass にはマス目の範囲(四角形)で問い合わせる。way・relation は代表点(center)で位置を決め、
// 代表点がマス目の外にあるもの(隣のマス目にまたがる大きな公園など)は、隣のマス目のほうで扱う。
// 1 件もなければ空のスライスを返す。通信の失敗や 200 以外の応答はエラーにする。
func (c *Client) FetchCell(ctx context.Context, cell string) ([]repository.Spot, error) {
	box, err := geohash.Bounds(cell)
	if err != nil {
		return nil, err
	}

	form := url.Values{"data": {BuildQuery(box)}}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, c.endpoint, strings.NewReader(form.Encode()))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/x-www-form-urlencoded")
	req.Header.Set("User-Agent", userAgent)

	res, err := c.http.Do(req)
	if err != nil {
		return nil, fmt.Errorf("Overpass への問い合わせ(マス目 %s): %w", cell, err)
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		// 混雑時は 429・504 が返る。本文の先頭だけをログ用に残す
		body, _ := io.ReadAll(io.LimitReader(res.Body, 300))
		return nil, fmt.Errorf("Overpass がマス目 %s に %d を返しました: %s", cell, res.StatusCode, body)
	}

	var data response
	if err := json.NewDecoder(res.Body).Decode(&data); err != nil {
		return nil, fmt.Errorf("Overpass の応答の読み取り(マス目 %s): %w", cell, err)
	}
	return toSpots(data.Elements, cell), nil
}

// BuildQuery は範囲 box の中の、採用するタグを持つ要素をまとめて取るクエリを作る。
// data/overpass_probe.py の build_query を、円(around)ではなく四角形([bbox])にしたもの。
func BuildQuery(b geohash.Box) string {
	filters := []string{
		`[historic~"^(` + alternation(historicOK) + `)$"]`,
		`[tourism~"^(` + alternation(tourismOK) + `)$"]`,
		`[leisure~"^(` + alternation(leisureOK) + `)$"]`,
		`[natural~"^(` + alternation(naturalOK) + `)$"]`,
		`[amenity=place_of_worship]`,
		`[amenity~"^(` + alternation(cultureOK) + `)$"]`,
		`[amenity~"^(` + alternation(plazaOK) + `)$"]`,
		`[place=square]`,
		`[man_made~"^(` + alternation(manmadeOK) + `)$"]`,
		`[amenity=cafe]`,
	}
	var sb strings.Builder
	fmt.Fprintf(&sb, "[out:json][timeout:%d][bbox:%.7f,%.7f,%.7f,%.7f];\n(\n",
		queryTimeoutSeconds, b.MinLat, b.MinLon, b.MaxLat, b.MaxLon)
	for _, f := range filters {
		// 名前のない要素は使わないので、Overpass 側で落として応答を小さくする
		fmt.Fprintf(&sb, "  nwr%s[name];\n", f)
	}
	sb.WriteString(");\nout center tags;")
	return sb.String()
}

// Classify は要素のタグを独自カテゴリに振り分ける。該当しなければ空文字。
// data/overpass_probe.py の classify と同じ順で判定する(上にあるものが優先)。
func Classify(tags map[string]string) string {
	switch {
	case historicOK[tags["historic"]]:
		return "歴史"
	case tourismOK[tags["tourism"]]:
		return "観光・文化財"
	case leisureOK[tags["leisure"]]:
		return "公園・庭園"
	case naturalOK[tags["natural"]]:
		return "自然"
	case tags["amenity"] == "place_of_worship":
		return "寺社・信仰"
	case cultureOK[tags["amenity"]]:
		return "文化施設"
	case plazaOK[tags["amenity"]] || tags["place"] == "square":
		return "市場・広場"
	case manmadeOK[tags["man_made"]]:
		return "建造物"
	case tags["amenity"] == "cafe":
		return "喫茶"
	}
	return ""
}

// IsChain はチェーン店かどうか。brand 系のタグの有無で判定する(data/overpass_probe.py の is_chain)。
func IsChain(tags map[string]string) bool {
	for k := range tags {
		if k == "brand" || strings.HasPrefix(k, "brand:") {
			return true
		}
	}
	return false
}

type response struct {
	Elements []element `json:"elements"`
}

type element struct {
	Type   string                      `json:"type"`
	ID     int64                       `json:"id"`
	Lat    *float64                    `json:"lat"`
	Lon    *float64                    `json:"lon"`
	Center *struct{ Lat, Lon float64 } `json:"center"`
	Tags   map[string]string           `json:"tags"`
}

// toSpots は Overpass の要素を、マス目 cell に入るスポットにする(data/to_asset.py と同じ変換)。
// 名前がない・カテゴリに当てはまらない・座標がない・マス目の外にある要素は落とす。
func toSpots(elements []element, cell string) []repository.Spot {
	seen := map[string]bool{}
	spots := []repository.Spot{}
	for _, el := range elements {
		name := el.Tags["name"]
		category := Classify(el.Tags)
		if name == "" || category == "" || el.Type == "" {
			continue
		}
		var lat, lon float64
		switch {
		case el.Lat != nil && el.Lon != nil:
			lat, lon = *el.Lat, *el.Lon
		case el.Center != nil:
			lat, lon = el.Center.Lat, el.Center.Lon
		default:
			continue
		}
		lat, lon = round7(lat), round7(lon)
		if geohash.Encode(lat, lon, len(cell)) != cell {
			continue
		}
		// OSM の type の頭文字 + id。全世界で一意(docs/adr/0006)。複数のフィルタに当たると同じ要素が 2 回返る
		id := fmt.Sprintf("%c%d", el.Type[0], el.ID)
		if seen[id] {
			continue
		}
		seen[id] = true

		s := repository.Spot{ID: id, Name: name, Category: category, Lat: lat, Lon: lon, IsChain: IsChain(el.Tags)}
		for _, k := range keepTags {
			if v, ok := el.Tags[k]; ok {
				if s.Tags == nil {
					s.Tags = map[string]string{}
				}
				s.Tags[k] = v
			}
		}
		spots = append(spots, s)
	}
	sort.Slice(spots, func(i, j int) bool { return spots[i].ID < spots[j].ID })
	return spots
}

// round7 は座標を小数点以下 7 桁(約 1cm)にそろえる。data/to_asset.py と同じ。
func round7(v float64) float64 { return math.Round(v*1e7) / 1e7 }

func set(values ...string) map[string]bool {
	m := make(map[string]bool, len(values))
	for _, v := range values {
		m[v] = true
	}
	return m
}

// alternation は正規表現の選択肢(a|b|c)を、毎回同じ順になるよう並べて作る。
func alternation(m map[string]bool) string {
	values := make([]string, 0, len(m))
	for v := range m {
		values = append(values, v)
	}
	sort.Strings(values)
	return strings.Join(values, "|")
}
