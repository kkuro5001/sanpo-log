package overpass

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strings"
	"testing"

	"github.com/kkuro5001/sanpo-log/internal/geohash"
)

// 豊中駅のマス目。テストの要素はこのマス目の中(またはすぐ外)に置く。
var cell = geohash.Encode(34.7817, 135.4694, 6)

func TestClassify(t *testing.T) {
	cases := []struct {
		tags map[string]string
		want string
	}{
		{map[string]string{"historic": "memorial"}, "歴史"},
		{map[string]string{"tourism": "artwork"}, "観光・文化財"},
		{map[string]string{"leisure": "park"}, "公園・庭園"},
		{map[string]string{"natural": "spring"}, "自然"},
		{map[string]string{"amenity": "place_of_worship"}, "寺社・信仰"},
		{map[string]string{"amenity": "library"}, "文化施設"},
		{map[string]string{"place": "square"}, "市場・広場"},
		{map[string]string{"man_made": "tower"}, "建造物"},
		{map[string]string{"amenity": "cafe"}, "喫茶"},
		// 上にあるものが優先(公園の中の碑のように両方持つ要素)
		{map[string]string{"historic": "memorial", "leisure": "park"}, "歴史"},
		// 採用しない値
		{map[string]string{"natural": "tree"}, ""},
		{map[string]string{"tourism": "hotel"}, ""},
		{map[string]string{}, ""},
	}
	for _, c := range cases {
		if got := Classify(c.tags); got != c.want {
			t.Errorf("Classify(%v) = %q, want %q", c.tags, got, c.want)
		}
	}
}

func TestIsChain(t *testing.T) {
	if !IsChain(map[string]string{"brand:wikidata": "Q37158"}) || !IsChain(map[string]string{"brand": "スターバックス"}) {
		t.Error("brand 系のタグがあるのにチェーン店にならない")
	}
	if IsChain(map[string]string{"name": "喫茶 ひだまり"}) {
		t.Error("brand 系のタグがないのにチェーン店になった")
	}
}

func TestBuildQuery(t *testing.T) {
	box, _ := geohash.Bounds(cell)
	q := BuildQuery(box)
	for _, want := range []string{
		"[out:json][timeout:25][bbox:",
		`nwr[historic~"^(aqueduct|archaeological_site|bridge|`,
		"nwr[amenity=cafe][name];",
		"out center tags;",
	} {
		if !strings.Contains(q, want) {
			t.Errorf("クエリに %q がない:\n%s", want, q)
		}
	}
}

// 豊中駅のマス目に対する Overpass の応答の例。
const sampleResponse = `{"elements": [
  {"type": "node", "id": 1, "lat": 34.78171234567, "lon": 135.4694,
   "tags": {"name": "テスト喫茶", "amenity": "cafe", "brand": "チェーン", "website": "https://example.com", "phone": "000"}},
  {"type": "way", "id": 2, "center": {"lat": 34.7816, "lon": 135.4695},
   "tags": {"name": "テスト公園", "leisure": "park"}},
  {"type": "node", "id": 3, "lat": 34.7817, "lon": 135.4694, "tags": {"amenity": "cafe"}},
  {"type": "node", "id": 4, "lat": 34.7817, "lon": 135.4694, "tags": {"name": "ホテル", "tourism": "hotel"}},
  {"type": "relation", "id": 5, "center": {"lat": 34.80, "lon": 135.50},
   "tags": {"name": "隣のマス目の公園", "leisure": "park"}},
  {"type": "node", "id": 1, "lat": 34.78171234567, "lon": 135.4694,
   "tags": {"name": "テスト喫茶", "amenity": "cafe", "brand": "チェーン"}}
]}`

func TestFetchCell(t *testing.T) {
	var gotQuery, gotUA string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		body, _ := io.ReadAll(r.Body)
		form, _ := url.ParseQuery(string(body))
		gotQuery, gotUA = form.Get("data"), r.UserAgent()
		io.WriteString(w, sampleResponse)
	}))
	defer srv.Close()

	spots, err := NewClient(srv.URL, srv.Client()).FetchCell(context.Background(), cell)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(gotQuery, "out center tags;") || gotUA != userAgent {
		t.Errorf("問い合わせが想定と違う: UA=%q query=%q", gotUA, gotQuery)
	}

	// 名前なし(n3)・採用しないタグ(n4)・マス目の外(r5)・重複(2 回目の n1)を落とす
	if len(spots) != 2 {
		t.Fatalf("spots = %d 件, want 2: %+v", len(spots), spots)
	}
	cafe, park := spots[0], spots[1]
	if cafe.ID != "n1" || cafe.Category != "喫茶" || !cafe.IsChain || cafe.Lat != 34.7817123 ||
		cafe.Tags["website"] != "https://example.com" || cafe.Tags["phone"] != "" {
		t.Errorf("喫茶が想定と違う: %+v", cafe)
	}
	if park.ID != "w2" || park.Category != "公園・庭園" || park.IsChain || park.Lat != 34.7816 || park.Tags != nil {
		t.Errorf("公園が想定と違う(way は center の座標を使う): %+v", park)
	}
}

func TestFetchCellError(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Error(w, "rate limited", http.StatusTooManyRequests)
	}))
	defer srv.Close()

	if _, err := NewClient(srv.URL, srv.Client()).FetchCell(context.Background(), cell); err == nil {
		t.Error("429 が返ってもエラーにならない")
	}
}
