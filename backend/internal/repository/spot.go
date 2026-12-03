// Package repository は DB へのアクセスをまとめる。
package repository

import (
	"context"
	"encoding/json"
	"fmt"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// Spot は DB に保存したスポット 1 件。
type Spot struct {
	ID       string
	Name     string
	Category string
	Lat      float64
	Lon      float64
	IsChain  bool
	Tags     map[string]string
}

// Querier はクエリを投げられるもの。*pgxpool.Pool と pgx.Tx の両方が満たす。
// テストではトランザクションを渡し、終わったらロールバックする(pgx.Tx の Begin はセーブポイントになる)。
type Querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Begin(ctx context.Context) (pgx.Tx, error)
}

// SpotRepository は spots テーブルと spot_cells テーブルを読み書きする。
type SpotRepository struct {
	db Querier
}

func NewSpotRepository(db Querier) *SpotRepository {
	return &SpotRepository{db: db}
}

// ListByCell は geohash のマス目 cell(6 文字)に含まれるスポットを返す。
// 条件は式インデックス spots_cell_idx に合わせて left(geohash, 6) で書く。
func (r *SpotRepository) ListByCell(ctx context.Context, cell string) ([]Spot, error) {
	rows, err := r.db.Query(ctx, `
		SELECT id, name, category,
		       ST_Y(location::geometry), ST_X(location::geometry),
		       is_chain, tags
		FROM spots
		WHERE left(geohash, 6) = $1
		ORDER BY id`, cell)
	if err != nil {
		return nil, fmt.Errorf("マス目 %s のスポット取得: %w", cell, err)
	}
	spots, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (Spot, error) {
		var s Spot
		err := row.Scan(&s.ID, &s.Name, &s.Category, &s.Lat, &s.Lon, &s.IsChain, &s.Tags)
		return s, err
	})
	if err != nil {
		return nil, fmt.Errorf("マス目 %s のスポット読み取り: %w", cell, err)
	}
	return spots, nil
}

// IsCellFetched は、マス目 cell を Overpass から取得済み(spot_cells にある)かを返す。
func (r *SpotRepository) IsCellFetched(ctx context.Context, cell string) (bool, error) {
	var fetched bool
	err := r.db.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM spot_cells WHERE cell = $1)`, cell).Scan(&fetched)
	if err != nil {
		return false, fmt.Errorf("マス目 %s の取得済みの確認: %w", cell, err)
	}
	return fetched, nil
}

// upsertSpots は data/import_spots.py と同じ書き方で、スポットをまとめて入れる。
// 同じ ID は上書きし、中身が変わっていないスポットは updated_at を進めない(差分同期で無駄に配らないため)。
const upsertSpots = `
INSERT INTO spots (id, name, category, location, is_chain, tags)
SELECT
    s.id, s.name, s.category,
    ST_SetSRID(ST_MakePoint(s.lon, s.lat), 4326)::geography,
    s.is_chain,
    COALESCE(s.tags, '{}'::jsonb)
FROM jsonb_to_recordset($1::jsonb) AS s(
    id text, name text, category text, lat float8, lon float8, is_chain boolean, tags jsonb
)
ON CONFLICT (id) DO UPDATE SET
    name       = EXCLUDED.name,
    category   = EXCLUDED.category,
    location   = EXCLUDED.location,
    is_chain   = EXCLUDED.is_chain,
    tags       = EXCLUDED.tags,
    updated_at = now()
WHERE (spots.name, spots.category, spots.location, spots.is_chain, spots.tags)
    IS DISTINCT FROM
      (EXCLUDED.name, EXCLUDED.category, EXCLUDED.location, EXCLUDED.is_chain, EXCLUDED.tags)`

type spotRecord struct {
	ID       string            `json:"id"`
	Name     string            `json:"name"`
	Category string            `json:"category"`
	Lat      float64           `json:"lat"`
	Lon      float64           `json:"lon"`
	IsChain  bool              `json:"is_chain"`
	Tags     map[string]string `json:"tags,omitempty"`
}

// ReplaceCell は、マス目 cell のスポットを spots の内容に入れ替え、取得済みとして記録する。
//
// spots はすべて cell の中にある前提(overpass.Client.FetchCell が保証する)。
// 新しい取得結果にないスポット(OSM で消された・名前が外されたなど)は、そのマス目から消す。
// 1 つのトランザクションで行うので、途中で失敗したら何も変わらない。
func (r *SpotRepository) ReplaceCell(ctx context.Context, cell string, spots []Spot) error {
	records := make([]spotRecord, 0, len(spots))
	ids := make([]string, 0, len(spots))
	for _, s := range spots {
		records = append(records, spotRecord(s))
		ids = append(ids, s.ID)
	}
	payload, err := json.Marshal(records)
	if err != nil {
		return err
	}

	tx, err := r.db.Begin(ctx)
	if err != nil {
		return fmt.Errorf("マス目 %s の入れ替えの開始: %w", cell, err)
	}
	defer tx.Rollback(ctx)

	if _, err := tx.Exec(ctx, upsertSpots, payload); err != nil {
		return fmt.Errorf("マス目 %s のスポットの保存: %w", cell, err)
	}
	if _, err := tx.Exec(ctx,
		`DELETE FROM spots WHERE left(geohash, 6) = $1 AND NOT (id = ANY($2))`, cell, ids); err != nil {
		return fmt.Errorf("マス目 %s の古いスポットの削除: %w", cell, err)
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO spot_cells (cell, spot_count) VALUES ($1, $2)
		ON CONFLICT (cell) DO UPDATE SET spot_count = EXCLUDED.spot_count, fetched_at = now()`,
		cell, len(spots)); err != nil {
		return fmt.Errorf("マス目 %s の取得済みの記録: %w", cell, err)
	}
	return tx.Commit(ctx)
}
