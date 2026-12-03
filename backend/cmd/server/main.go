// sanpo+ の API サーバー。
//
//	cd backend && go run ./cmd/server
package main

import (
	"context"
	"errors"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/kkuro5001/sanpo-log/internal/config"
	"github.com/kkuro5001/sanpo-log/internal/handler"
	"github.com/kkuro5001/sanpo-log/internal/overpass"
	"github.com/kkuro5001/sanpo-log/internal/repository"
	"github.com/kkuro5001/sanpo-log/internal/service"
)

// fetchTimeout は、まだ取得していないマス目を Overpass から取るのにかける上限(順番待ちを含む)。
// Overpass 側の上限([timeout:25])に、通信と DB への保存の分を足している。
const fetchTimeout = 30 * time.Second

func main() {
	if err := run(); err != nil {
		slog.Error("サーバーが異常終了しました", "err", err)
		os.Exit(1)
	}
}

func run() error {
	if err := config.LoadDotEnv(".env"); err != nil {
		return err
	}
	cfg := config.Load()

	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()

	pool, err := pgxpool.New(ctx, cfg.DatabaseURL)
	if err != nil {
		return err
	}
	defer pool.Close()
	if err := pool.Ping(ctx); err != nil {
		return errors.Join(errors.New("DB に接続できません(docker compose up -d で起動しているか確認)"), err)
	}

	// まだ取得していないマス目は、その場で Overpass から取って保存してから返す(docs/adr/0027)。
	// OVERPASS_URL がなければ取りに行かない(docs/adr/0028)
	var fetcher service.SpotFetcher
	if cfg.OverpassURL != "" {
		fetcher = overpass.NewClient(cfg.OverpassURL, &http.Client{Timeout: fetchTimeout})
	} else {
		slog.Warn("OVERPASS_URL が未設定のため、DB にないマス目のスポットは取りに行きません")
	}
	spotService := service.NewSpotService(
		repository.NewSpotRepository(pool),
		fetcher,
		fetchTimeout,
	)
	spots := handler.NewSpotHandler(spotService)

	mux := http.NewServeMux()
	mux.HandleFunc("GET /cells/{geohash}/spots", spots.ListByCell)
	mux.HandleFunc("GET /healthz", func(w http.ResponseWriter, r *http.Request) {
		if err := pool.Ping(r.Context()); err != nil {
			http.Error(w, "db unavailable", http.StatusServiceUnavailable)
			return
		}
		w.Write([]byte("ok"))
	})

	// WriteTimeout は、初めてのマス目で Overpass からの取得を待って返すため、取得の上限より少し長くする
	srv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           handler.LogRequests(handler.AllowOrigins(cfg.AllowedOrigins, mux)),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      fetchTimeout + 5*time.Second,
		IdleTimeout:       60 * time.Second,
	}

	// ポートを確保できてから「起動した」と出すため、Listen と Serve を分ける
	ln, err := net.Listen("tcp", cfg.Addr)
	if err != nil {
		return err
	}
	errCh := make(chan error, 1)
	go func() {
		slog.Info("API サーバーを起動しました", "addr", ln.Addr().String())
		errCh <- srv.Serve(ln)
	}()

	select {
	case err := <-errCh:
		return err
	case <-ctx.Done():
	}

	// 処理中のリクエストを待ってから終了する
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	return srv.Shutdown(shutdownCtx)
}
