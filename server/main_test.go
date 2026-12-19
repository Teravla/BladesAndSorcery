package main

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestAuthenticate(t *testing.T) {
	status := http.StatusOK
	body := `{"user":{"id":29789}}`
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("Authorization") != "Bearer test-token" {
			t.Error("missing bearer credential")
		}
		w.WriteHeader(status)
		_, _ = w.Write([]byte(body))
	}))
	defer server.Close()
	provider := &itchProvider{client: server.Client(), url: server.URL}
	payload := map[string]any{"access_token": "test-token"}
	result, err := provider.Authenticate(context.Background(), nil, nil, nil, payload)
	if err != nil || result.GetProviderUserID() != "29789" {
		t.Fatalf("valid profile rejected: %v", err)
	}
	for _, invalid := range []string{`{"user":{"id":0}}`, `{"user":{"id":"abc"}}`, `{"errors":["invalid"]}`, `{`} {
		body = invalid
		if _, err := provider.Authenticate(context.Background(), nil, nil, nil, payload); err == nil {
			t.Errorf("accepted invalid profile %s", invalid)
		}
	}
	status = http.StatusUnauthorized
	if _, err := provider.Authenticate(context.Background(), nil, nil, nil, payload); err == nil {
		t.Error("accepted rejected credential")
	}
	if _, err := provider.Authenticate(context.Background(), nil, nil, nil, map[string]any{}); err == nil {
		t.Error("accepted missing credential")
	}
}
