package main

import (
	"context"
	"database/sql"
	"encoding/json"
	"io"
	"net/http"
	"regexp"
	"time"

	"github.com/heroiclabs/nakama-common/runtime"
)

var itchID = regexp.MustCompile(`^[1-9][0-9]{0,19}$`)

type itchProvider struct {
	client *http.Client
	url    string
}

func InitModule(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, initializer runtime.Initializer) error {
	client := &http.Client{
		Timeout: 10 * time.Second,
		CheckRedirect: func(_ *http.Request, _ []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
	return initializer.RegisterAuthenticateProvider("itchio", &itchProvider{client: client, url: "https://api.itch.io/profile"})
}

func (p *itchProvider) Authenticate(ctx context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, payload map[string]any) (runtime.AuthenticateProviderResult, error) {
	token, ok := payload["access_token"].(string)
	if !ok || len(token) == 0 || len(token) > 8192 {
		return nil, runtime.NewError("Invalid itch.io credential", 16)
	}
	request, err := http.NewRequestWithContext(ctx, http.MethodGet, p.url, nil)
	if err != nil {
		return nil, runtime.NewError("itch.io verification unavailable", 14)
	}
	request.Header.Set("Authorization", "Bearer "+token)
	response, err := p.client.Do(request)
	if err != nil {
		return nil, runtime.NewError("itch.io verification unavailable", 14)
	}
	defer response.Body.Close()
	if response.StatusCode == http.StatusUnauthorized || response.StatusCode == http.StatusForbidden {
		return nil, runtime.NewError("Invalid itch.io credential", 16)
	}
	if response.StatusCode != http.StatusOK {
		return nil, runtime.NewError("itch.io verification unavailable", 14)
	}
	var profile struct {
		User struct {
			ID json.Number `json:"id"`
		} `json:"user"`
		Errors []string `json:"errors"`
	}
	decoder := json.NewDecoder(io.LimitReader(response.Body, 65537))
	decoder.UseNumber()
	if err := decoder.Decode(&profile); err != nil || len(profile.Errors) != 0 || !itchID.MatchString(profile.User.ID.String()) {
		return nil, runtime.NewError("Invalid itch.io profile response", 14)
	}
	return &runtime.DefaultAuthenticateProviderResult{ProviderUserID: profile.User.ID.String()}, nil
}

func (p *itchProvider) GetFriends(_ context.Context, _ runtime.Logger, _ *sql.DB, _ runtime.NakamaModule, _ map[string]any, _ runtime.AuthenticateProviderResult) ([]string, bool, error) {
	return nil, false, nil
}
