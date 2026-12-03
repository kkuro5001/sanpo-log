package repository

import (
	"context"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/kkuro5001/sanpo-log/internal/geohash"
)

// 実際の DB に対するテスト。TEST_DATABASE_URL が設定されているときだけ動く。
//
//	TEST_DATABASE_URL=postgres://sanpo:sanpo-dev@localhost:5433/sanpo go test ./...
//
// 書き込みはトランザクション内で行い、最後にロールバックする。
func TestListByCell(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL が未設定")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()

	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)

	// 南極付近の、実データが入らない座標に置く
	_, err = tx.Exec(ctx, `
		INSERT INTO spots (id, name, category, location, is_chain, tags) VALUES
		('test1', 'テスト公園', '公園・庭園',
		 ST_SetSRID(ST_MakePoint(0.001, -89.999), 4326)::geography, true, '{"website": "https://example.com"}'),
		('test2', 'テスト喫茶', '喫茶',
		 ST_SetSRID(ST_MakePoint(0.002, -89.999), 4326)::geography, false, '{}')`)
	if err != nil {
		t.Fatal(err)
	}
	var cell string
	if err := tx.QueryRow(ctx, `SELECT left(geohash, 6) FROM spots WHERE id = 'test1'`).Scan(&cell); err != nil {
		t.Fatal(err)
	}

	spots, err := NewSpotRepository(tx).ListByCell(ctx, cell)
	if err != nil {
		t.Fatal(err)
	}

	if len(spots) != 2 {
		t.Fatalf("spots = %d 件, want 2: %+v", len(spots), spots)
	}
	s := spots[0]
	if s.ID != "test1" || s.Lat != -89.999 || s.Lon != 0.001 || !s.IsChain ||
		s.Tags["website"] != "https://example.com" {
		t.Errorf("想定外の内容: %+v", s)
	}
}

// マス目の入れ替え(Overpass から取得した結果の保存)。TEST_DATABASE_URL が設定されているときだけ動く。
// spot_cells は backend/db/init/002_spot_cells.sql で作る(CI は db/init/*.sql をすべて流す)。
func TestReplaceCell(t *testing.T) {
	dsn := os.Getenv("TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("TEST_DATABASE_URL が未設定")
	}
	ctx := context.Background()
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()

	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(ctx)

	// 南極付近の、実データが入らない座標に置く
	cell := geohash.Encode(-89.999, 0.001, 6)
	repo := NewSpotRepository(tx)

	if fetched, err := repo.IsCellFetched(ctx, cell); err != nil || fetched {
		t.Fatalf("入れる前から取得済みになっている: fetched=%v err=%v", fetched, err)
	}

	first := []Spot{
		{ID: "test1", Name: "テスト公園", Category: "公園・庭園", Lat: -89.999, Lon: 0.001,
			Tags: map[string]string{"website": "https://example.com"}},
		{ID: "test2", Name: "テスト喫茶", Category: "喫茶", Lat: -89.999, Lon: 0.0011, IsChain: true},
	}
	if err := repo.ReplaceCell(ctx, cell, first); err != nil {
		t.Fatal(err)
	}
	if fetched, err := repo.IsCellFetched(ctx, cell); err != nil || !fetched {
		t.Fatalf("入れたあとに取得済みにならない: fetched=%v err=%v", fetched, err)
	}
	spots, err := repo.ListByCell(ctx, cell)
	if err != nil {
		t.Fatal(err)
	}
	if len(spots) != 2 || spots[0].Tags["website"] != "https://example.com" || !spots[1].IsChain {
		t.Fatalf("入れた内容と違う: %+v", spots)
	}

	// 取り直したら喫茶がなくなり、公園の名前が変わっていた
	second := []Spot{{ID: "test1", Name: "テスト公園(改名)", Category: "公園・庭園", Lat: -89.999, Lon: 0.001}}
	if err := repo.ReplaceCell(ctx, cell, second); err != nil {
		t.Fatal(err)
	}
	spots, err = repo.ListByCell(ctx, cell)
	if err != nil {
		t.Fatal(err)
	}
	if len(spots) != 1 || spots[0].Name != "テスト公園(改名)" || len(spots[0].Tags) != 0 {
		t.Fatalf("入れ替えたあとの内容と違う: %+v", spots)
	}
	var count int
	if err := tx.QueryRow(ctx, `SELECT spot_count FROM spot_cells WHERE cell = $1`, cell).Scan(&count); err != nil || count != 1 {
		t.Errorf("spot_count = %d, err = %v, want 1", count, err)
	}
}
