// Package config は環境変数から設定を読む。
package config

import (
	"bufio"
	"fmt"
	"net/url"
	"os"
	"strings"
)

// Config はサーバーの設定。
type Config struct {
	// Addr は待ち受けるアドレス(例 :8080)。
	Addr string
	// DatabaseURL は PostgreSQL の接続先。
	DatabaseURL string
	// AllowedOrigins はブラウザからの呼び出しを許可するオリジン(開発中の Web 版用)。
	AllowedOrigins []string
	// OverpassURL は、まだ取得していないマス目のスポットを取りに行く Overpass API の URL。
	// 既定は公開の Overpass API(overpass.DefaultEndpoint)。自前で立てたときに変える。
	OverpassURL string
}

// Load は環境変数から設定を読む。
// DATABASE_URL がなければ、compose.yaml と共有している POSTGRES_* から組み立てる。
func Load() Config {
	cfg := Config{
		Addr:        getenv("ADDR", ":8080"),
		DatabaseURL: os.Getenv("DATABASE_URL"),
		OverpassURL: getenv("OVERPASS_URL", "https://overpass-api.de/api/interpreter"),
	}
	if cfg.DatabaseURL == "" {
		u := url.URL{
			Scheme: "postgres",
			User:   url.UserPassword(os.Getenv("POSTGRES_USER"), os.Getenv("POSTGRES_PASSWORD")),
			Host:   "localhost:" + getenv("POSTGRES_PORT", "5432"),
			Path:   os.Getenv("POSTGRES_DB"),
		}
		cfg.DatabaseURL = u.String()
	}
	for _, o := range strings.Split(os.Getenv("CORS_ALLOWED_ORIGINS"), ",") {
		if o = strings.TrimSpace(o); o != "" {
			cfg.AllowedOrigins = append(cfg.AllowedOrigins, o)
		}
	}
	return cfg
}

// LoadDotEnv は path の KEY=VALUE を環境変数に読み込む。既に設定済みの変数は上書きしない。
// ローカル開発で compose.yaml と同じ .env を使うためのもので、ファイルがなければ何もしない。
func LoadDotEnv(path string) error {
	f, err := os.Open(path)
	if os.IsNotExist(err) {
		return nil
	}
	if err != nil {
		return err
	}
	defer f.Close()

	sc := bufio.NewScanner(f)
	for sc.Scan() {
		line := strings.TrimSpace(sc.Text())
		if line == "" || strings.HasPrefix(line, "#") {
			continue
		}
		key, value, ok := strings.Cut(line, "=")
		if !ok {
			return fmt.Errorf("%s: KEY=VALUE の形式ではない行があります: %q", path, line)
		}
		key = strings.TrimSpace(key)
		if _, exists := os.LookupEnv(key); !exists {
			os.Setenv(key, strings.TrimSpace(value))
		}
	}
	return sc.Err()
}

func getenv(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}
