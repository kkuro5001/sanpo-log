package repository

import (
	"context"
	"os"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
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
