package service

import (
	"context"
	"errors"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/kkuro5001/sanpo-log/internal/repository"
)

// fakeStore は DB の代わり。マス目ごとのスポットと、取得済みのマス目を覚える。
type fakeStore struct {
	mu      sync.Mutex
	cells   map[string][]repository.Spot
	fetched map[string]bool
}

func newFakeStore() *fakeStore {
	return &fakeStore{cells: map[string][]repository.Spot{}, fetched: map[string]bool{}}
}

func (f *fakeStore) ListByCell(_ context.Context, cell string) ([]repository.Spot, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.cells[cell], nil
}

func (f *fakeStore) IsCellFetched(_ context.Context, cell string) (bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	return f.fetched[cell], nil
}

func (f *fakeStore) ReplaceCell(_ context.Context, cell string, spots []repository.Spot) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.cells[cell] = spots
	f.fetched[cell] = true
	return nil
}

// fakeFetcher は Overpass の代わり。呼ばれた回数を数え、wait が閉じるまで返さない。
type fakeFetcher struct {
	calls atomic.Int32
	spots []repository.Spot
	err   error
	wait  chan struct{}
}

func (f *fakeFetcher) FetchCell(ctx context.Context, _ string) ([]repository.Spot, error) {
	f.calls.Add(1)
	if f.wait != nil {
		select {
		case <-f.wait:
		case <-ctx.Done():
			return nil, ctx.Err()
		}
	}
	return f.spots, f.err
}

var park = repository.Spot{ID: "w1", Name: "テスト公園", Category: "公園・庭園"}

func TestListByCellFetchesMissingCell(t *testing.T) {
	store, fetcher := newFakeStore(), &fakeFetcher{spots: []repository.Spot{park}}
	svc := NewSpotService(store, fetcher, time.Second)

	spots, err := svc.ListByCell(context.Background(), "xn0m3k")
	if err != nil {
		t.Fatal(err)
	}
	if len(spots) != 1 || spots[0].ID != "w1" {
		t.Errorf("spots = %+v", spots)
	}
	if !store.fetched["xn0m3k"] {
		t.Error("取得したマス目が取得済みにならない")
	}

	// 2 回目は DB から返し、Overpass には行かない
	if _, err := svc.ListByCell(context.Background(), "xn0m3k"); err != nil {
		t.Fatal(err)
	}
	if n := fetcher.calls.Load(); n != 1 {
		t.Errorf("Overpass への問い合わせ = %d 回, want 1", n)
	}
}

func TestListByCellEmptyCellIsFetched(t *testing.T) {
	store, fetcher := newFakeStore(), &fakeFetcher{spots: []repository.Spot{}}
	svc := NewSpotService(store, fetcher, time.Second)

	spots, err := svc.ListByCell(context.Background(), "xn0m3k")
	if err != nil || len(spots) != 0 {
		t.Fatalf("spots = %+v, err = %v", spots, err)
	}
	if !store.fetched["xn0m3k"] {
		t.Error("スポットが 0 件のマス目も取得済みにする")
	}
}

func TestListByCellFetchError(t *testing.T) {
	store, fetcher := newFakeStore(), &fakeFetcher{err: errors.New("429")}
	svc := NewSpotService(store, fetcher, time.Second)

	_, err := svc.ListByCell(context.Background(), "xn0m3k")
	if !errors.Is(err, ErrFetchFailed) {
		t.Fatalf("err = %v, want ErrFetchFailed", err)
	}
	if store.fetched["xn0m3k"] {
		t.Error("取得に失敗したマス目を取得済みにした")
	}
}

func TestListByCellConcurrentRequestsShareOneFetch(t *testing.T) {
	store := newFakeStore()
	fetcher := &fakeFetcher{spots: []repository.Spot{park}, wait: make(chan struct{})}
	svc := NewSpotService(store, fetcher, time.Second)

	var wg sync.WaitGroup
	errs := make(chan error, 5)
	for range 5 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, err := svc.ListByCell(context.Background(), "xn0m3k")
			errs <- err
		}()
	}
	// 全員が取得を待ち始めてから Overpass の応答を返す
	time.Sleep(50 * time.Millisecond)
	close(fetcher.wait)
	wg.Wait()
	close(errs)

	for err := range errs {
		if err != nil {
			t.Error(err)
		}
	}
	if n := fetcher.calls.Load(); n != 1 {
		t.Errorf("Overpass への問い合わせ = %d 回, want 1", n)
	}
}

func TestListByCellKeepsFetchingAfterClientGivesUp(t *testing.T) {
	store := newFakeStore()
	fetcher := &fakeFetcher{spots: []repository.Spot{park}, wait: make(chan struct{})}
	svc := NewSpotService(store, fetcher, time.Second)

	// アプリが待ちきれずに切った
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Millisecond)
	defer cancel()
	if _, err := svc.ListByCell(ctx, "xn0m3k"); !errors.Is(err, context.DeadlineExceeded) {
		t.Fatalf("err = %v, want DeadlineExceeded", err)
	}

	// 取得は続いていて、終われば保存される
	close(fetcher.wait)
	deadline := time.Now().Add(time.Second)
	for fetched, _ := store.IsCellFetched(context.Background(), "xn0m3k"); !fetched; fetched, _ = store.IsCellFetched(context.Background(), "xn0m3k") {
		if time.Now().After(deadline) {
			t.Fatal("アプリが切ったあと、取得が最後まで進まない")
		}
		time.Sleep(5 * time.Millisecond)
	}
}

func TestListByCellWithoutFetcher(t *testing.T) {
	store := newFakeStore()
	store.cells["xn0m7m"] = []repository.Spot{park} // 調査用アセットから投入した分
	svc := NewSpotService(store, nil, time.Second)

	// 投入済みのスポットは返す。取得済みにはせず、取得先を設定したら取り直せるようにする
	spots, err := svc.ListByCell(context.Background(), "xn0m7m")
	if err != nil || len(spots) != 1 {
		t.Fatalf("spots = %+v, err = %v", spots, err)
	}
	if store.fetched["xn0m7m"] {
		t.Error("取得していないマス目を取得済みにした")
	}

	// 1 件もないマス目は、空ではなくエラーにする
	if _, err := svc.ListByCell(context.Background(), "xn0m3k"); !errors.Is(err, ErrFetchFailed) {
		t.Errorf("err = %v, want ErrFetchFailed", err)
	}
}
