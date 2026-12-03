// Package service は、handler(HTTP の受け口)と repository(DB)・overpass(外部 API)の間の処理をまとめる。
//
// SpotService はマス目のスポットを返す。まだ取得していないマス目なら、その場で Overpass API から取得して
// DB に保存してから返す(docs/adr/0027)。これで、事前に投入していない場所でもアプリにスポットが出る。
//
//   - 取得済みかどうかは spot_cells で決める。スポットが 0 件のマス目も取得済みにする
//   - 同じマス目を同時に頼まれても、Overpass への問い合わせは 1 回にまとめる
//   - Overpass への問い合わせは同時に 1 本まで(取得先に負荷をかけすぎないため)
//   - 取得は頼んだリクエストとは別の期限で行う。アプリが待ちきれずに切っても取得は最後まで続け、
//     次に頼まれたときは DB から返せるようにする
//   - 取得先がない(fetcher が nil、OVERPASS_URL が未設定)ときは外に取りに行かず、DB にある分だけを返す。
//     1 件もなければ ErrFetchFailed にする(空で返すと、アプリが 0 件で取得済みにしてしまうため。docs/adr/0028)
//   - 取得に失敗したら ErrFetchFailed を返し、取得済みにはしない(次に頼まれたときに取り直す)
package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"sync"
	"time"

	"github.com/kkuro5001/sanpo-log/internal/repository"
)

// ErrFetchFailed は、まだ取得していないマス目を Overpass から取れなかったことを表す。
// handler はこれを 503 にし、アプリはそのマス目を飛ばして、あとで取り直す。
var ErrFetchFailed = errors.New("スポットを取得できませんでした")

// SpotStore はスポットを保存する DB。repository.SpotRepository が満たす。
type SpotStore interface {
	ListByCell(ctx context.Context, cell string) ([]repository.Spot, error)
	IsCellFetched(ctx context.Context, cell string) (bool, error)
	ReplaceCell(ctx context.Context, cell string, spots []repository.Spot) error
}

// SpotFetcher はマス目のスポットを外から取ってくるもの。overpass.Client が満たす。
type SpotFetcher interface {
	FetchCell(ctx context.Context, cell string) ([]repository.Spot, error)
}

// SpotService はマス目のスポットを返す。
type SpotService struct {
	store        SpotStore
	fetcher      SpotFetcher
	fetchTimeout time.Duration

	// Overpass に同時に投げる数を 1 本に抑えるための枠
	slot chan struct{}

	mu       sync.Mutex
	inFlight map[string]*fetchCall
}

// fetchCall は取得中のマス目 1 つ分。同じマス目を待つリクエストは done が閉じるのを待つ。
type fetchCall struct {
	done chan struct{}
	err  error
}

// NewSpotService は SpotService を作る。fetcher が nil なら外に取りに行かない。fetchTimeout は 1 マスの取得(順番待ちを含む)にかける上限。
func NewSpotService(store SpotStore, fetcher SpotFetcher, fetchTimeout time.Duration) *SpotService {
	return &SpotService{
		store:        store,
		fetcher:      fetcher,
		fetchTimeout: fetchTimeout,
		slot:         make(chan struct{}, 1),
		inFlight:     map[string]*fetchCall{},
	}
}

// ListByCell はマス目 cell のスポットを返す。まだ取得していなければ、先に Overpass から取得して保存する。
func (s *SpotService) ListByCell(ctx context.Context, cell string) ([]repository.Spot, error) {
	fetched, err := s.store.IsCellFetched(ctx, cell)
	if err != nil {
		return nil, err
	}
	if !fetched && s.fetcher == nil {
		return s.listStored(ctx, cell)
	}
	if !fetched {
		if err := s.fetchOnce(ctx, cell); err != nil {
			return nil, err
		}
	}
	return s.store.ListByCell(ctx, cell)
}

// listStored は、取得先がないときに、DB に投入済みのスポット(調査用アセットなど)だけを返す。
func (s *SpotService) listStored(ctx context.Context, cell string) ([]repository.Spot, error) {
	spots, err := s.store.ListByCell(ctx, cell)
	if err != nil {
		return nil, err
	}
	if len(spots) == 0 {
		return nil, fmt.Errorf("%w(マス目 %s: 取得先の OVERPASS_URL が未設定)", ErrFetchFailed, cell)
	}
	return spots, nil
}

// fetchOnce はマス目を取得して保存する。同じマス目の取得が進んでいれば、それが終わるのを待つ。
// ctx(リクエスト)が先に切れたら待つのをやめるが、取得そのものは続ける。
func (s *SpotService) fetchOnce(ctx context.Context, cell string) error {
	s.mu.Lock()
	call, ok := s.inFlight[cell]
	if !ok {
		call = &fetchCall{done: make(chan struct{})}
		s.inFlight[cell] = call
		go s.fetch(cell, call)
	}
	s.mu.Unlock()

	select {
	case <-call.done:
		return call.err
	case <-ctx.Done():
		return ctx.Err()
	}
}

func (s *SpotService) fetch(cell string, call *fetchCall) {
	ctx, cancel := context.WithTimeout(context.Background(), s.fetchTimeout)
	defer cancel()
	defer func() {
		s.mu.Lock()
		delete(s.inFlight, cell)
		s.mu.Unlock()
		close(call.done)
	}()

	select {
	case s.slot <- struct{}{}:
		defer func() { <-s.slot }()
	case <-ctx.Done():
		call.err = fmt.Errorf("%w(マス目 %s: Overpass の順番待ちで時間切れ)", ErrFetchFailed, cell)
		return
	}

	start := time.Now()
	spots, err := s.fetcher.FetchCell(ctx, cell)
	if err != nil {
		slog.Warn("マス目の取得に失敗", "cell", cell, "err", err)
		call.err = fmt.Errorf("%w(マス目 %s): %v", ErrFetchFailed, cell, err)
		return
	}
	if err := s.store.ReplaceCell(ctx, cell, spots); err != nil {
		call.err = err
		return
	}
	slog.Info("マス目を Overpass から取得", "cell", cell, "spots", len(spots), "took", time.Since(start).Round(time.Millisecond))
}
