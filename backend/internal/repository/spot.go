// Package repository は DB へのアクセスをまとめる。
package repository

import (
	"context"
	"fmt"

	"github.com/jackc/pgx/v5"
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
// テストではトランザクションを渡し、終わったらロールバックする。
type Querier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

// SpotRepository は spots テーブルを読む。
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
